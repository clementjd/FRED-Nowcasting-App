# Compact plans retain date/row boundaries rather than duplicating the time series.
expanding_slice_plan <- function(data, initial, horizon, step, frequency) {
  integer_ok <- function(x) length(x) == 1L && is.numeric(x) && !is.na(x) &&
    is.finite(x) && x == floor(x) && x > 0
  minimum <- max(12L, 3L * frequency)
  if (!integer_ok(initial) || initial < minimum) stop("Initial training length must be an integer of at least ", minimum, " periods.", call. = FALSE)
  if (!integer_ok(step) || step > .Machine$integer.max) stop("Step size must be a positive integer of at most 2,147,483,647.", call. = FALSE)
  if (initial + horizon > nrow(data)) stop("The initial training window plus evaluation horizon must fit in the selected history.", call. = FALSE)
  count <- floor((nrow(data) - horizon - initial) / step) + 1
  if (count > 100L) stop("This plan exceeds 100 slices. Increase the step size or initial training length.", call. = FALSE)
  ends <- as.integer(initial + (seq_len(count) - 1L) * step)
  data.frame(slice_id = sprintf("slice-%03d", seq_along(ends)), train_start = data$date[1L],
    train_end = data$date[ends], origin = data$date[ends], n_train = ends,
    test_start = data$date[ends + 1L], test_end = data$date[ends + horizon], n_test = horizon,
    observed_targets = vapply(ends, function(i) sum(is.finite(data$value[seq.int(i + 1L, i + horizon)])), integer(1)))
}

prepare_slice_training <- function(data, imputation) {
  if (any(!is.finite(data$value))) {
    if (is.null(imputation)) stop("Training contains missing values. Select an imputation method.", call. = FALSE)
    if (sum(is.finite(data$value)) < 2L) stop("Training needs at least two observed values before imputation.", call. = FALSE)
    out <- impute_missing(data, imputation$method)
    if (any(!is.finite(out$data$value))) stop("Training imputation produced non-finite values.", call. = FALSE)
    return(list(data = out$data, log = out$log))
  }
  list(data = data, log = NULL)
}

# All losses remain attached to (model, origin, step). Missing targets are never imputed.
slice_prediction_losses <- function(pred, actual, training, frequency, slice_id) {
  stopifnot(identical(as.numeric(pred$date), as.numeric(actual$date)))
  pred$slice_id <- slice_id
  pred$actual <- actual$value
  pred$error <- pred$actual - pred$point
  pred$abs_error <- abs(pred$error)
  pred$sq_error <- pred$error^2
  scale <- mean(abs(diff(training$value, lag = periods_per_year(frequency))))
  pred$scaled_error <- if (is.finite(scale) && scale > 0) pred$abs_error / scale else NA_real_
  pred$wis_loss <- (0.5 * abs(pred$actual - pred$median) +
    0.1 * interval_score(pred$actual, pred$lo80, pred$hi80, 0.2)) / 1.5
  pred
}

finite_mean <- function(x) if (any(is.finite(x))) mean(x[is.finite(x)]) else NA_real_

summarize_slice_predictions <- function(predictions, models, planned, failures, fits, lead = NULL) {
  rows <- lapply(models, function(id) {
    p <- predictions[predictions$model == id & is.finite(predictions$actual), , drop = FALSE]
    naive <- predictions[predictions$model == "naive" & is.finite(predictions$actual),
      c("slice_id", "step", "abs_error"), drop = FALSE]
    paired <- merge(p[c("slice_id", "step", "abs_error")], naive,
      by = c("slice_id", "step"), suffixes = c("", "_naive"))
    base <- finite_mean(paired$abs_error_naive)
    success <- sum(vapply(fits, function(x) id %in% names(x), logical(1)))
    n_fail <- if (nrow(failures)) sum(failures$model == id) else 0L
    has95 <- nrow(p) > 0 && all(is.finite(c(p$lo95, p$hi95)))
    data.frame(model = id, point_statistic = "median", WIS_intervals = "80%",
      MAE = finite_mean(p$abs_error), RMSE = sqrt(finite_mean(p$sq_error)),
      MASE = finite_mean(p$scaled_error), WIS = finite_mean(p$wis_loss),
      coverage80 = finite_mean(as.numeric(p$actual >= p$lo80 & p$actual <= p$hi80)),
      coverage95 = if (has95) mean(p$actual >= p$lo95 & p$actual <= p$hi95) else NA_real_,
      width80 = finite_mean(p$hi80 - p$lo80), width95 = if (has95) mean(p$hi95 - p$lo95) else NA_real_,
      n_test = nrow(p), fit_seconds = sum(vapply(fits, function(x) if (is.null(x[[id]])) 0 else x[[id]]$fit_seconds, numeric(1))),
      skill_vs_naive = if (is.finite(base) && base > 0) 1 - mean(paired$abs_error) / base else NA_real_,
      successful_slices = success, planned_slices = planned, failed_slices = n_fail,
      paired_n = nrow(paired), scored_slices = length(unique(p$slice_id)),
      complete = success == planned && length(unique(p$slice_id)) == planned && nrow(paired) == nrow(p))
  })
  out <- do.call(rbind, rows)
  if (!is.null(lead)) out$step <- lead
  out[order(!out$complete, out$MAE, na.last = TRUE), , drop = FALSE]
}

evaluate_slices <- function(spec, storage_dir, progress = NULL) {
  plan <- spec$slice_plan
  report <- new_fit_progress(length(spec$models) * nrow(plan), progress,
    unit = "model fits", origins = nrow(plan))
  slices <- list(); representative <- list(); all_predictions <- list(); failures <- list(); slice_scores <- list()
  for (i in seq_len(nrow(plan))) {
    row <- plan[i, ]; sid <- row$slice_id
    raw_training <- spec$history[seq_len(row$n_train), , drop = FALSE]
    actual <- spec$history[seq.int(row$n_train + 1L, row$n_train + spec$holdout), , drop = FALSE]
    prepared <- tryCatch(prepare_slice_training(raw_training, spec$imputation), error = function(e) list(error = conditionMessage(e)))
    fitted <- list(); preds <- list(); failed <- list()
    for (id in spec$models) {
      report("fitting", id, origin = i)
      result <- tryCatch({
        if (!is.null(prepared$error)) stop(prepared$error, call. = FALSE)
        if (!any(is.finite(actual$value))) stop("No observed targets in this holdout.", call. = FALSE)
        fit <- fit_model(id, prepared$data, spec$snapshot$metadata$frequency,
          spec$holdout, spec$seasonal, spec$seed)
        pred <- slice_prediction_losses(predict_model(fit), actual, prepared$data,
          spec$snapshot$metadata$frequency, sid)
        list(fit = fit, pred = pred)
      }, error = function(e) list(error = conditionMessage(e)))
      if (!is.null(result$error)) {
        failed[[id]] <- result$error
        failures[[length(failures) + 1L]] <- data.frame(slice_id = sid, origin = row$origin, model = id, error = result$error)
      } else {
        fitted[[id]] <- result$fit; representative[[id]] <- result$fit
        preds[[id]] <- result$pred; all_predictions[[length(all_predictions) + 1L]] <- result$pred
      }
      report("finished", id, origin = i, failed = !is.null(result$error))
    }
    combined <- do.call(rbind, preds)
    slices[[sid]] <- list(training = if (is.null(prepared$error)) prepared$data else raw_training,
      holdout = actual, fits = fitted, predictions = combined, failures = failed, imputation = prepared$log)
  }
  if (!length(representative)) stop("All slice fits failed: ", paste(unique(vapply(failures, `[[`, character(1), "error")), collapse = "; "), call. = FALSE)
  report("scoring")
  predictions <- do.call(rbind, all_predictions); rownames(predictions) <- NULL
  failure_table <- if (length(failures)) do.call(rbind, failures) else
    data.frame(slice_id = character(), origin = as.Date(character()), model = character(), error = character())
  fits <- lapply(slices, `[[`, "fits")
  scores <- summarize_slice_predictions(predictions, spec$models, nrow(plan), failure_table, fits)
  for (sid in names(slices)) {
    rows <- predictions[predictions$slice_id == sid, , drop = FALSE]
    one <- summarize_slice_predictions(rows, spec$models, 1L, failure_table[failure_table$slice_id == sid, ], fits[sid])
    one$slice_id <- sid; one$origin <- plan$origin[match(sid, plan$slice_id)]
    slice_scores[[sid]] <- one
  }
  horizon_scores <- do.call(rbind, lapply(seq_len(spec$holdout), function(h)
    summarize_slice_predictions(predictions[predictions$step == h, ], spec$models, nrow(plan), failure_table, fits, h)))
  latest <- slices[[length(slices)]]
  run <- list(id = new_experiment_id(), created_at = format(Sys.time(), tz = "UTC", usetz = TRUE),
    spec = spec, training = latest$training, holdout = latest$holdout,
    fits = representative, slices = slices, predictions = predictions, scores = scores,
    slice_scores = do.call(rbind, slice_scores), horizon_scores = horizon_scores,
    slice_failures = failure_table,
    failures = if (nrow(failure_table)) as.list(stats::setNames(paste(failure_table$slice_id, failure_table$error),
      paste(failure_table$model, failure_table$slice_id, sep = "/"))) else list(),
    session_info = utils::sessionInfo(), final_forecasts = list())
  report("saving")
  save_experiment(run, storage_dir)
  run
}

# Legacy runs remain inspectable through the same views.
evaluation_signature <- function(spec) {
  expanding <- identical(spec$validation, "expanding")
  list(snapshot_hash = spec$snapshot$hash, start = as.character(spec$requested_start),
    end = as.character(spec$requested_end), holdout = spec$holdout, models = spec$models,
    seasonal = spec$seasonal, imputation = spec$imputation$method,
    validation = if (expanding) "expanding" else "single",
    initial = if (expanding) spec$initial else NULL, step = if (expanding) spec$step else NULL)
}

evaluation_slice <- function(run, slice_id = NULL) {
  if (is.null(run$slices)) return(run)
  if (is.null(slice_id) || !slice_id %in% names(run$slices)) slice_id <- names(run$slices)[length(run$slices)]
  slice <- run$slices[[slice_id]]
  out <- run
  for (field in c("training", "holdout", "fits", "predictions", "failures")) out[[field]] <- slice[[field]]
  if (is.null(out$predictions)) out$predictions <- run$predictions[FALSE, , drop = FALSE]
  out$spec$history <- rbind(slice$training, slice$holdout)
  out$slice_imputation <- slice$imputation
  out
}
