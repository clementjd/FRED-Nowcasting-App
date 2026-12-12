# Progress contains counts and method IDs only, never series data or model objects.
new_fit_progress <- function(total, progress = NULL, unit = "models", origins = 1L) {
  completed <- 0L; failures <- 0L
  function(stage, model = NULL, origin = NULL, failed = FALSE) {
    if (stage == "finished") {
      completed <<- completed + 1L
      failures <<- failures + as.integer(failed)
    }
    if (!is.null(progress)) progress(list(total = total, completed = completed,
      failed = failures, unit = unit, stage = stage, model = model,
      origin = origin, origins = origins))
    invisible(NULL)
  }
}

# Each job gets a separate file in a private session directory. Atomic replacement
# lets the Shiny process read while the worker writes, without partial JSON.
write_job_progress <- function(path, value) {
  if (is.null(path) || !dir.exists(dirname(path))) return(invisible(FALSE))
  temporary <- tempfile("progress-", tmpdir = dirname(path))
  on.exit(unlink(temporary), add = TRUE)
  tryCatch({
    jsonlite::write_json(value, temporary, auto_unbox = TRUE, null = "null")
    invisible(file.rename(temporary, path))
  }, error = function(e) invisible(FALSE))
}

read_job_progress <- function(path) {
  if (is.null(path) || !file.exists(path)) return(NULL)
  tryCatch({
    value <- jsonlite::read_json(path, simplifyVector = TRUE)
    counts <- unlist(value[c("total", "completed", "failed")], use.names = FALSE)
    if (length(counts) != 3L || !is.numeric(counts) || any(!is.finite(counts)) ||
        any(counts != floor(counts)) || value$total < 1 || value$completed < 0 ||
        value$completed > value$total || value$failed < 0 || value$failed > value$completed ||
        !value$unit %in% c("models", "model fits") ||
        !value$stage %in% c("starting", "fitting", "finished", "scoring", "saving")) return(NULL)
    value
  }, error = function(e) NULL)
}
