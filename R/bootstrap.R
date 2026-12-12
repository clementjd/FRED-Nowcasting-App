# Source from the project directory, including in isolated background workers.
local_library <- file.path(getwd(), ".library")
if (dir.exists(local_library)) .libPaths(c(local_library, .libPaths()))
required_packages <- c("shiny", "bslib", "httr2", "jsonlite", "digest", "dplyr",
  "tibble", "tsibble", "fable", "fabletools", "feasts", "urca", "distributional",
  "skaters", "ggplot2", "plotly", "DT", "future", "promises", "htmltools", "commons", "shinychat", "ellmer", "filelock", "S7")
minimum_packages <- c(bslib = "0.12.0", commons = "0.2.0", shinychat = "0.5.0", ellmer = "0.5.2")
missing_packages <- required_packages[!vapply(required_packages, function(p) {
  requireNamespace(p, quietly = TRUE) && (!p %in% names(minimum_packages) || utils::packageVersion(p) >= minimum_packages[[p]])
}, logical(1))]
if (length(missing_packages)) stop("Missing or outdated packages: ", paste(missing_packages,
  collapse = ", "), ". Run Rscript scripts/setup.R, then restart R.", call. = FALSE)
for (file in c("catalog.R", "data.R", "imputation.R", "chronos.R", "models.R", "progress.R", "rolling.R", "evaluation.R", "storage.R", "plots.R", "ui.R", "chat-controls.R", "analysis.R", "chat-module.R")) {
  source(file.path("R", file), local = FALSE)
}
