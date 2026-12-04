# Chat/evaluation entry point. Sourcing engine function definitions does not load
# or fit any forecasting package; the full app still uses R/bootstrap.R.
local_library <- file.path(getwd(), ".library")
if (dir.exists(local_library)) .libPaths(c(local_library, .libPaths()))
chat_required_packages <- c("commons", "ellmer", "shiny", "shinychat", "ggplot2",
  "digest", "httr2", "jsonlite", "filelock", "S7", "tibble")
chat_minimum_packages <- c(commons = "0.2.0", ellmer = "0.5.2", shinychat = "0.5.0")
missing <- chat_required_packages[!vapply(chat_required_packages, function(p) {
  requireNamespace(p, quietly = TRUE) && (!p %in% names(chat_minimum_packages) ||
    utils::packageVersion(p) >= chat_minimum_packages[[p]])
}, logical(1))]
if (length(missing)) stop("Missing chat packages: ", paste(missing, collapse = ", "),
  ". Run Rscript scripts/setup-chat-evals.R.", call. = FALSE)
for (file in c("catalog.R", "data.R", "models.R", "chat-controls.R", "analysis.R")) {
  source(file.path("R", file), local = FALSE)
}
