new_run_spec <- function(snapshot, start, end, holdout = 12L, horizon = 12L,
    models = c("arima", "prophet", "laplace"), seasonal = TRUE, seed = 2026L,
    imputation = NULL) {
  integer_input <- function(x, name, upper) {
    if (length(x) != 1L || !is.numeric(x) || is.na(x) || !is.finite(x) ||
      x != floor(x) || x < 1 || x > upper) stop(name, " must be an integer between 1 and ", upper, ".", call. = FALSE)
    as.integer(x)
  }
  holdout <- integer_input(holdout, "Holdout length", 60L)
  horizon <- integer_input(horizon, "Forecast horizon", 60L)
  if (any(!models %in% names(model_labels))) stop("Unknown forecasting method.", call. = FALSE)
  if (!is.null(imputation)) {
    if (!is.list(imputation) || !imputation$method %in% names(imputation_methods())) {
      stop("Unknown imputation method.", call. = FALSE)
    }
    # Imputation replaces the hard failure on interior gaps in select_history().
    data <- select_history_base(snapshot, start, end)
    data <- impute_missing(data, imputation$method)$data
  } else {
    data <- select_history(snapshot, start, end)
  }
  m <- periods_per_year(snapshot$metadata$frequency)
  if (nrow(data) - holdout < max(12L, 3L * m)) stop("Keep at least ", max(12L, 3L * m),
    " training observations before the holdout. Widen the history or shorten the holdout.", call. = FALSE)
  list(schema_version = 1L, snapshot = snapshot, history = data,
    holdout = holdout, horizon = horizon, models = unique(c("naive", "snaive", "drift", models)),
    seasonal = isTRUE(seasonal), seed = as.integer(seed),
    requested_start = as.Date(start), requested_end = as.Date(end),
    imputation = imputation,
    protocol = paste("Single fixed origin; no updates during holdout;", snapshot$metadata$vintage_policy))
}

interval_score <- function(y, lower, upper, alpha) {
  (upper - lower) + 2 / alpha * (lower - y) * (y < lower) +
    2 / alpha * (y - upper) * (y > upper)
}

score_predictions <- function(predictions, actual, training, frequency) {
  if (!identical(as.numeric(predictions$date), as.numeric(actual$date))) {
    stop("Forecast dates and holdout dates do not match.", call. = FALSE)
  }
  y <- actual$value
  err <- predictions$mean - y
  m <- periods_per_year(frequency)
  scale <- mean(abs(diff(training$value, lag = m)))
  wis <- (0.5 * abs(y - predictions$median) +
    0.1 * interval_score(y, predictions$lo80, predictions$hi80, 0.2) +
    0.025 * interval_score(y, predictions$lo95, predictions$hi95, 0.05)) / 2.5
  data.frame(model = predictions$model[[1]], MAE = mean(abs(err)),
    RMSE = sqrt(mean(err^2)), MASE = if (is.finite(scale) && scale > 0) mean(abs(err)) / scale else NA_real_,
    WIS = mean(wis), coverage80 = mean(y >= predictions$lo80 & y <= predictions$hi80),
    coverage95 = mean(y >= predictions$lo95 & y <= predictions$hi95),
    width80 = mean(predictions$hi80 - predictions$lo80),
    width95 = mean(predictions$hi95 - predictions$lo95), n_test = length(y))
}

evaluate_experiment <- function(spec, storage_dir = experiment_dir()) {
  n <- nrow(spec$history)
  train <- spec$history[seq_len(n - spec$holdout), , drop = FALSE]
  test <- spec$history[seq.int(n - spec$holdout + 1L, n), , drop = FALSE]
  fits <- list(); predictions <- list(); scores <- list(); failures <- list()
  for (id in spec$models) {
    result <- tryCatch({
      fit <- fit_model(id, train, spec$snapshot$metadata$frequency, spec$holdout,
        spec$seasonal, spec$seed)
      pred <- predict_model(fit)
      score <- score_predictions(pred, test, train, spec$snapshot$metadata$frequency)
      score$fit_seconds <- fit$fit_seconds
      list(fit = fit, predictions = pred, score = score)
    }, error = function(e) list(error = conditionMessage(e)))
    if (!is.null(result$error)) failures[[id]] <- result$error else {
      fits[[id]] <- result$fit; predictions[[id]] <- result$predictions; scores[[id]] <- result$score
    }
  }
  if (!length(fits)) stop("All models failed: ", paste(unlist(failures), collapse = "; "), call. = FALSE)
  scores <- do.call(rbind, scores); rownames(scores) <- NULL
  base <- scores$MAE[scores$model == "naive"]
  scores$skill_vs_naive <- if (length(base) == 1L && base > 0) 1 - scores$MAE / base else NA_real_
  scores <- scores[order(scores$MAE), , drop = FALSE]
  run <- list(id = new_experiment_id(), created_at = format(Sys.time(), tz = "UTC", usetz = TRUE),
    spec = spec, training = train, holdout = test, fits = fits,
    predictions = do.call(rbind, predictions), scores = scores, failures = failures,
    session_info = utils::sessionInfo(), final_forecasts = list())
  save_experiment(run, storage_dir)
  run
}

refit_experiment <- function(run, model_id, storage_dir = experiment_dir()) {
  if (!model_id %in% names(run$fits)) stop("Select a successfully evaluated model.", call. = FALSE)
  fit <- fit_model(model_id, run$spec$history, run$spec$snapshot$metadata$frequency,
    run$spec$horizon, run$spec$seasonal, run$spec$seed)
  final <- list(fit = fit, predictions = predict_model(fit),
    created_at = format(Sys.time(), tz = "UTC", usetz = TRUE))
  # Final artifacts are append-only. Preserve prior choices and evaluation fits.
  final$id <- paste0("forecast-", gsub("[^A-Za-z0-9]", "", basename(tempfile())))
  save_final_forecast(run$id, final, storage_dir)
  run$final_forecasts[[final$id]] <- final
  run
}
