new_run_spec <- function(snapshot, start, end, holdout = 12L, horizon = 12L,
    models = c("arima", "laplace"), seasonal = TRUE, seed = 2026L,
    imputation = NULL, validation = "single", initial = NULL, step = 1L) {
  integer_input <- function(x, name, upper) {
    if (length(x) != 1L || !is.numeric(x) || is.na(x) || !is.finite(x) ||
      x != floor(x) || x < 1 || x > upper) stop(name, " must be an integer between 1 and ", upper, ".", call. = FALSE)
    as.integer(x)
  }
  holdout <- integer_input(holdout, "Holdout length", 60L)
  horizon <- integer_input(horizon, "Forecast horizon", 60L)
  if (length(validation) != 1L || !validation %in% c("single", "expanding")) stop("Unknown validation policy.", call. = FALSE)
  if (any(!models %in% names(model_labels))) stop("Unknown forecasting method.", call. = FALSE)
  if (!is.null(imputation)) {
    if (!is.list(imputation) || !imputation$method %in% names(imputation_methods())) {
      stop("Unknown imputation method.", call. = FALSE)
    }
    # Imputation replaces the hard failure on interior gaps in select_history().
    data <- select_history_base(snapshot, start, end)
    if (validation == "single") data <- impute_missing(data, imputation$method)$data
  } else {
    data <- select_history(snapshot, start, end)
  }
  m <- periods_per_year(snapshot$metadata$frequency)
  if (nrow(data) - holdout < max(12L, 3L * m)) stop("Keep at least ", max(12L, 3L * m),
    " training observations before the holdout. Widen the history or shorten the holdout.", call. = FALSE)
  if ("chronos" %in% models) {
    check <- data
    if (validation == "expanding") check$value[!is.finite(check$value)] <- 0
    validate_chronos_input(check, max(holdout, horizon))
  }
  plan <- if (validation == "expanding") expanding_slice_plan(data, initial, holdout, step, m) else NULL
  list(schema_version = if (validation == "expanding") 3L else 2L, snapshot = snapshot, history = data,
    holdout = holdout, horizon = horizon, models = unique(c("naive", "snaive", "drift", models)),
    seasonal = isTRUE(seasonal), seed = as.integer(seed),
    requested_start = as.Date(start), requested_end = as.Date(end),
    imputation = imputation,
    validation = validation, initial = if (!is.null(plan)) as.integer(initial) else NULL,
    step = if (!is.null(plan)) as.integer(step) else NULL, slice_plan = plan,
    point_statistic = "median", score_intervals = 80L,
    protocol = paste(if (validation == "expanding") "Expanding training window; advancing forecast origins; training-only imputation; observed holdout targets only;" else
      "Single fixed origin;", "no updates during holdout;", snapshot$metadata$vintage_policy))
}

interval_score <- function(y, lower, upper, alpha) {
  (upper - lower) + 2 / alpha * (lower - y) * (y < lower) +
    2 / alpha * (y - upper) * (y > upper)
}

score_predictions <- function(predictions, actual, training, frequency, interval_levels = c(80L, 95L)) {
  predictions <- normalize_predictions(predictions)
  if (!identical(as.numeric(predictions$date), as.numeric(actual$date))) {
    stop("Forecast dates and holdout dates do not match.", call. = FALSE)
  }
  y <- actual$value
  err <- predictions$point - y
  m <- periods_per_year(frequency)
  scale <- mean(abs(diff(training$value, lag = m)))
  if (!length(interval_levels) || any(!interval_levels %in% c(80L, 95L)) || anyDuplicated(interval_levels)) {
    stop("Choose a shared set of 80% and/or 95% intervals for scoring.", call. = FALSE)
  }
  wis <- 0.5 * abs(y - predictions$median)
  for (level in interval_levels) {
    alpha <- 1 - level / 100
    lower <- predictions[[paste0("lo", level)]]; upper <- predictions[[paste0("hi", level)]]
    if (any(!is.finite(c(lower, upper)))) stop("A requested scoring interval is unavailable for this model.", call. = FALSE)
    wis <- wis + alpha / 2 * interval_score(y, lower, upper, alpha)
  }
  wis <- wis / (length(interval_levels) + 0.5)
  has95 <- all(is.finite(c(predictions$lo95, predictions$hi95)))
  data.frame(model = predictions$model[[1]], point_statistic = predictions$point_statistic[[1]],
    WIS_intervals = paste0(interval_levels, "%", collapse = "+"), MAE = mean(abs(err)),
    RMSE = sqrt(mean(err^2)), MASE = if (is.finite(scale) && scale > 0) mean(abs(err)) / scale else NA_real_,
    WIS = mean(wis), coverage80 = mean(y >= predictions$lo80 & y <= predictions$hi80),
    coverage95 = if (has95) mean(y >= predictions$lo95 & y <= predictions$hi95) else NA_real_,
    width80 = mean(predictions$hi80 - predictions$lo80),
    width95 = if (has95) mean(predictions$hi95 - predictions$lo95) else NA_real_, n_test = length(y))
}

evaluate_experiment <- function(spec, storage_dir = experiment_dir(), progress = NULL) {
  if (identical(spec$validation, "expanding")) return(evaluate_slices(spec, storage_dir, progress))
  report <- new_fit_progress(length(spec$models), progress)
  n <- nrow(spec$history)
  train <- spec$history[seq_len(n - spec$holdout), , drop = FALSE]
  test <- spec$history[seq.int(n - spec$holdout + 1L, n), , drop = FALSE]
  fits <- list(); predictions <- list(); scores <- list(); failures <- list()
  for (id in spec$models) {
    report("fitting", id)
    result <- tryCatch({
      fit <- fit_model(id, train, spec$snapshot$metadata$frequency, spec$holdout,
        spec$seasonal, spec$seed)
      pred <- predict_model(fit)
      # Re-evaluating an older spec retains its original mean-based convention.
      if (is.null(spec$point_statistic)) {
        pred$point <- pred$mean; pred$point_statistic <- "mean"
      }
      levels <- if (is.null(spec$score_intervals)) c(80L, 95L) else spec$score_intervals
      score <- score_predictions(pred, test, train, spec$snapshot$metadata$frequency, levels)
      score$fit_seconds <- fit$fit_seconds
      list(fit = fit, predictions = pred, score = score)
    }, error = function(e) list(error = conditionMessage(e)))
    if (!is.null(result$error)) failures[[id]] <- result$error else {
      fits[[id]] <- result$fit; predictions[[id]] <- result$predictions; scores[[id]] <- result$score
    }
    report("finished", id, failed = !is.null(result$error))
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
  report("saving")
  save_experiment(run, storage_dir)
  run
}

refit_experiment <- function(run, model_id, storage_dir = experiment_dir(), horizon = run$spec$horizon, progress = NULL) {
  validate_model_id(model_id)
  if (!model_id %in% names(run$fits)) stop("Select a successfully evaluated model.", call. = FALSE)
  if (length(horizon) != 1L || !is.numeric(horizon) || is.na(horizon) ||
      !is.finite(horizon) || horizon != floor(horizon) || horizon < 1L || horizon > 60L) {
    stop("Forecast horizon must be an integer between 1 and 60.", call. = FALSE)
  }
  prepared <- if (identical(run$spec$validation, "expanding")) prepare_slice_training(run$spec$history, run$spec$imputation) else
    list(data = run$spec$history, log = NULL)
  report <- new_fit_progress(1L, progress, unit = "model fits")
  report("fitting", model_id)
  fit <- fit_model(model_id, prepared$data, run$spec$snapshot$metadata$frequency,
    as.integer(horizon), run$spec$seasonal, run$spec$seed)
  final <- list(fit = fit, predictions = predict_model(fit), training = prepared$data, imputation = prepared$log,
    created_at = format(Sys.time(), tz = "UTC", usetz = TRUE))
  report("finished", model_id)
  if (is.null(run$spec$point_statistic)) {
    final$predictions$point <- final$predictions$mean
    final$predictions$point_statistic <- "mean"
  }
  # Final artifacts are append-only. Preserve prior choices and evaluation fits.
  final$id <- paste0("forecast-", gsub("[^A-Za-z0-9]", "", basename(tempfile())))
  report("saving")
  save_final_forecast(run$id, final, storage_dir)
  run$final_forecasts[[final$id]] <- final
  run
}
