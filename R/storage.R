experiment_dir <- function() {
  normalizePath(Sys.getenv("NOWCAST_STORAGE_DIR", unset = file.path(getwd(), "storage")),
    mustWork = FALSE)
}

new_experiment_id <- function() {
  paste0("run-", format(Sys.time(), "%Y%m%dT%H%M%S", tz = "UTC"), "-",
    substr(digest::digest(paste(Sys.getpid(), tempfile(), Sys.time()), algo = "sha256"), 1L, 12L))
}

safe_artifact_path <- function(root, id) {
  if (length(id) != 1L || is.na(id) || !grepl("^[A-Za-z0-9-]+$", id)) stop("Invalid experiment identifier.", call. = FALSE)
  file.path(root, id)
}

atomic_rds <- function(value, path) {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  tmp <- tempfile(".writing-", tmpdir = dirname(path))
  on.exit(unlink(tmp), add = TRUE)
  saveRDS(value, tmp, version = 3L)
  if (!file.rename(tmp, path)) stop("Could not save the experiment artifact.", call. = FALSE)
  invisible(path)
}

save_experiment <- function(run, root = experiment_dir()) {
  path <- safe_artifact_path(root, run$id)
  if (dir.exists(path)) stop("Experiment already exists.", call. = FALSE)
  dir.create(root, recursive = TRUE, showWarnings = FALSE)
  stage <- tempfile(".writing-", tmpdir = root)
  dir.create(stage)
  on.exit(unlink(stage, recursive = TRUE), add = TRUE)
  atomic_rds(run, file.path(stage, "experiment.rds"))
  # The RDS bundle is canonical; CSVs make the outputs easy to inspect elsewhere.
  utils::write.csv(run$predictions, file.path(stage, "holdout_predictions.csv"), row.names = FALSE)
  utils::write.csv(run$scores, file.path(stage, "scores.csv"), row.names = FALSE)
  if (!is.null(run$slices)) {
    for (name in c("slice_plan", "slice_scores", "horizon_scores", "slice_failures")) {
      value <- if (name == "slice_plan") run$spec$slice_plan else run[[name]]
      utils::write.csv(value, file.path(stage, paste0(name, ".csv")), row.names = FALSE)
    }
    logs <- lapply(names(run$slices), function(sid) {
      log <- run$slices[[sid]]$imputation
      if (is.null(log)) return(NULL)
      data.frame(slice_id = sid, date = log$dates, value = log$values, method = log$method)
    })
    logs <- do.call(rbind, logs)
    if (!is.null(logs)) utils::write.csv(logs, file.path(stage, "slice_imputation.csv"), row.names = FALSE)
  }
  utils::write.csv(run$spec$snapshot$raw, file.path(stage, "snapshot.csv"), row.names = FALSE)
  imputation <- run$spec$imputation
  if (!is.null(imputation) && !is.null(imputation$log)) {
    utils::write.csv(data.frame(date = imputation$log$dates, value = imputation$log$values,
      method = imputation$method), file.path(stage, if (is.null(run$slices)) "imputation.csv" else "imputation_preview.csv"), row.names = FALSE)
  }
  metadata <- list(schema_version = run$spec$schema_version, id = run$id, created_at = run$created_at,
    series = run$spec$snapshot$metadata, snapshot_hash = run$spec$snapshot$hash,
    training_start = as.character(min(run$training$date)), training_end = as.character(max(run$training$date)),
    holdout_start = as.character(min(run$holdout$date)), holdout_end = as.character(max(run$holdout$date)),
    horizon = run$spec$horizon, models = names(run$fits), failures = run$failures,
    protocol = run$spec$protocol, seasonal = run$spec$seasonal, seed = run$spec$seed,
    validation = list(mode = if (is.null(run$spec$validation)) "single" else run$spec$validation,
      initial = run$spec$initial, step = run$spec$step, evaluation_horizon = run$spec$holdout,
      slices = if (is.null(run$slices)) 1L else length(run$slices),
      aggregation = if (!is.null(run$slices)) "Pooled observed origin/lead pairs; RMSE from pooled squared errors; skill on matched naive pairs; complete methods ranked first" else NULL,
      imputation_scope = if (!is.null(run$slices)) "Recomputed separately on each training prefix; root log is a full-window preview only; holdout targets are not imputed" else NULL),
    chronos_slices = if (!is.null(run$slices)) lapply(run$slices, function(s) {
      if (is.null(s$fits$chronos)) return(NULL)
      s$fits$chronos$engine$response[c("model_id", "model_revision", "service_version", "request_id", "input_sha256", "inference_seconds", "runtime")]
    }) else NULL,
    point_statistic = if (is.null(run$spec$point_statistic)) "mean" else run$spec$point_statistic,
    score_intervals = if (is.null(run$spec$score_intervals)) c(80L, 95L) else run$spec$score_intervals,
    chronos = if (!is.null(run$fits$chronos)) {
      response <- run$fits$chronos$engine$response
      response[c("model_id", "model_revision", "service_version", "request_id", "input_sha256", "inference_seconds", "runtime")]
    } else NULL,
    imputation = if (!is.null(imputation)) list(method = imputation$method,
      method_label = imputation$log$method_label, n = imputation$log$n,
      dates = as.character(imputation$log$dates), values = imputation$log$values,
      applied_at = imputation$log$applied_at, description = imputation$log$description) else NULL)
  jsonlite::write_json(metadata, file.path(stage, "manifest.json"), auto_unbox = TRUE, pretty = TRUE, null = "null")
  if (!file.rename(stage, path)) stop("Could not commit the experiment bundle.", call. = FALSE)
  invisible(path)
}

save_final_forecast <- function(run_id, final, root = experiment_dir()) {
  path <- safe_artifact_path(root, run_id)
  if (!file.exists(file.path(path, "experiment.rds"))) stop("Saved evaluation could not be found.", call. = FALSE)
  file <- file.path(path, "forecasts", paste0(final$id, ".rds"))
  atomic_rds(final, file)
  utils::write.csv(final$predictions, sub("\\.rds$", ".csv", file), row.names = FALSE)
  if (!is.null(final$imputation)) utils::write.csv(data.frame(date = final$imputation$dates,
    value = final$imputation$values, method = final$imputation$method),
    sub("\\.rds$", "-imputation.csv", file), row.names = FALSE)
  invisible(file)
}

load_experiment <- function(id, root = experiment_dir()) {
  path <- safe_artifact_path(root, id)
  # Read only our own local artifacts. This is not an upload/import interface.
  run <- readRDS(file.path(path, "experiment.rds"))
  files <- sort(list.files(file.path(path, "forecasts"), pattern = "\\.rds$", full.names = TRUE))
  for (f in files) {
    final <- readRDS(f)
    run$final_forecasts[[final$id]] <- final
  }
  # Artifact IDs include worker-specific randomness; lexical file order is not
  # creation order. Keep the latest selected method stable after reopening.
  if (length(run$final_forecasts)) {
    created <- vapply(run$final_forecasts, function(x)
      if (is.null(x$created_at)) "" else x$created_at, character(1))
    run$final_forecasts <- run$final_forecasts[order(created)]
  }
  run
}

list_experiments <- function(root = experiment_dir()) {
  dirs <- list.dirs(root, recursive = FALSE, full.names = TRUE)
  runs <- lapply(dirs, function(path) tryCatch({
    manifest <- jsonlite::read_json(file.path(path, "manifest.json"), simplifyVector = TRUE)
    data.frame(id = manifest$id, series = manifest$series$id, title = manifest$series$title,
      created_at = manifest$created_at, source = manifest$series$source, stringsAsFactors = FALSE)
  }, error = function(e) NULL))
  out <- do.call(rbind, runs)
  if (is.null(out)) return(data.frame(id = character(), series = character(), title = character(),
    created_at = character(), source = character()))
  out[order(out$created_at, decreasing = TRUE), , drop = FALSE]
}
