as_model_tsibble <- function(data, frequency) {
  x <- tibble::tibble(period = if (frequency == "Monthly") tsibble::yearmonth(data$date)
    else tsibble::yearquarter(data$date), value = data$value)
  tsibble::as_tsibble(x, index = period)
}

fit_model <- function(model_id, data, frequency, horizon, seasonal = TRUE, seed = 2026L) {
  set.seed(seed)
  t0 <- proc.time()[["elapsed"]]
  warnings <- character()
  result <- withCallingHandlers({
    if (model_id == "chronos") {
      # Pretrained inference: preserve the exact JSON response for offline replay.
      response <- chronos_request(data, horizon)
      list(response = response, context_hash = digest::digest(data, algo = "sha256"))
    } else if (model_id == "laplace") {
      # Replay only this training window. Never feed holdout values to the state.
      sk <- skaters::laplace(k = as.integer(horizon))
      state <- NULL
      for (y in data$value) {
        out <- sk(y, state)
        state <- out$state
      }
      list(state = state, distributions = out$dists)
    } else if (model_id == "prophet") {
      # Monthly / quarterly data have no estimable daily or weekly seasonality.
      # Low Fourier order avoids overparameterizing quarter-of-year effects.
      m <- prophet::prophet(df = NULL, backend = "rstan", yearly.seasonality = FALSE,
        weekly.seasonality = FALSE, daily.seasonality = FALSE,
        uncertainty.samples = 1000L, mcmc.samples = 0L)
      if (seasonal) m <- prophet::add_seasonality(m, name = "annual", period = 365.25,
        fourier.order = if (frequency == "Monthly") 5L else 2L)
      prophet::fit.prophet(m, data.frame(ds = data$date, y = data$value), seed = seed)
    } else {
      x <- as_model_tsibble(data, frequency)
      spec <- switch(model_id,
        naive = fable::NAIVE(value),
        snaive = fable::SNAIVE(value ~ lag("year")),
        drift = fable::RW(value ~ drift()),
        arima = if (seasonal) fable::ARIMA(value, approximation = FALSE)
          else fable::ARIMA(value ~ pdq() + PDQ(0, 0, 0), approximation = FALSE),
        stop("Unknown model.", call. = FALSE))
      fitted <- fabletools::model(x, fit = spec)
      # fable can return a null model instead of throwing after a fit failure.
      probe <- fabletools::forecast(fitted, h = 1L)
      if (!is.finite(probe$.mean[[1]])) stop(paste(c("Model fitting did not produce a valid forecast.", warnings), collapse = " "), call. = FALSE)
      fitted
    }
  }, warning = function(w) {
    warnings <<- unique(c(warnings, conditionMessage(w)))
    invokeRestart("muffleWarning")
  })
  structure(list(id = model_id, engine = result, frequency = frequency,
    horizon = as.integer(horizon), seasonal = seasonal, seed = seed,
    train_start = min(data$date), train_end = max(data$date), n_train = nrow(data),
    warnings = warnings, fit_seconds = unname(proc.time()[["elapsed"]] - t0),
    versions = list(R = as.character(getRversion()), package = switch(model_id,
      chronos = result$response$service_version,
      laplace = as.character(utils::packageVersion("skaters")),
      prophet = as.character(utils::packageVersion("prophet")),
      as.character(utils::packageVersion("fable"))))), class = "nowcast_fit")
}

predict_model <- function(fit, horizon = fit$horizon) {
  if (!inherits(fit, "nowcast_fit")) stop("Not a saved forecasting model.", call. = FALSE)
  horizon <- as.integer(horizon)
  if (length(horizon) != 1L || is.na(horizon) || horizon < 1L) stop("Invalid forecast horizon.", call. = FALSE)
  dates <- future_dates(fit$train_end, horizon, fit$frequency)
  probs <- c(0.025, 0.1, 0.5, 0.9, 0.975)
  set.seed(fit$seed)
  if (fit$id == "chronos") {
    if (horizon > fit$horizon) stop("Refresh Chronos with a new request to increase the horizon.", call. = FALSE)
    out <- chronos_prediction_table(fit$engine$response, fit$train_end, fit$frequency, fit$horizon)
    out <- out[seq_len(horizon), , drop = FALSE]
    check_prediction(out, horizon)
    return(out)
  } else if (fit$id == "laplace") {
    if (horizon > fit$horizon) stop("Laplace must be replayed to change its horizon.", call. = FALSE)
    ds <- fit$engine$distributions[seq_len(horizon)]
    point <- vapply(ds, skaters::dist_mean, numeric(1))
    qs <- t(vapply(ds, function(d) vapply(probs, function(p)
      skaters::dist_quantile(d, p), numeric(1)), numeric(5)))
  } else if (fit$id == "prophet") {
    future <- data.frame(ds = dates)
    point <- as.numeric(stats::predict(fit$engine, future)$yhat)
    draws <- prophet::predictive_samples(fit$engine, future)$yhat
    qs <- t(apply(draws, 1L, stats::quantile, probs = probs, names = FALSE))
  } else {
    fc <- fabletools::forecast(fit$engine, h = horizon)
    point <- as.numeric(fc$.mean)
    qs <- t(vapply(seq_len(horizon), function(i)
      as.numeric(stats::quantile(fc$value[i], p = probs)[[1]]), numeric(5)))
  }
  out <- data.frame(model = fit$id, origin = fit$train_end, date = dates,
    step = seq_len(horizon), mean = point, median = qs[, 3],
    point = qs[, 3], point_statistic = "median",
    lo80 = qs[, 2], hi80 = qs[, 4], lo95 = qs[, 1], hi95 = qs[, 5])
  check_prediction(out, horizon)
  out
}

normalize_predictions <- function(x) {
  # Old saved runs used means; display them as originally evaluated.
  if (!"point" %in% names(x)) x$point <- x$mean
  if (!"point_statistic" %in% names(x)) x$point_statistic <- "mean"
  x
}

check_prediction <- function(x, horizon) {
  x <- normalize_predictions(x)
  fields <- c("point", "median", "lo80", "hi80")
  if (nrow(x) != horizon || any(!is.finite(as.matrix(x[fields])))) {
    stop("Model produced incomplete or non-finite predictions.", call. = FALSE)
  }
  if (any(!x$point_statistic %in% c("mean", "median")) ||
      (!all(is.na(x$mean)) && any(!is.finite(x$mean)))) stop("Model produced an invalid point statistic.", call. = FALSE)
  missing95 <- all(is.na(x$lo95)) && all(is.na(x$hi95))
  if (!missing95 && any(!is.finite(c(x$lo95, x$hi95)))) stop("Model produced incomplete 95% intervals.", call. = FALSE)
  if (any(x$lo80 > x$median | x$median > x$hi80) ||
      (!missing95 && any(x$lo95 > x$lo80 | x$hi80 > x$hi95))) {
    stop("Model produced unordered prediction quantiles.", call. = FALSE)
  }
  invisible(TRUE)
}
