# Source from the project directory, including in isolated background workers.
local_library <- file.path(getwd(), ".library")
if (dir.exists(local_library)) .libPaths(c(local_library, .libPaths()))
required_packages <- c("shiny", "bslib", "httr2", "jsonlite", "digest", "dplyr",
  "tibble", "tsibble", "fable", "fabletools", "feasts", "urca", "distributional", "prophet",
  "skaters", "ggplot2", "plotly", "DT", "future", "promises", "htmltools")
missing_packages <- required_packages[!vapply(required_packages, requireNamespace,
  logical(1), quietly = TRUE)]
if (length(missing_packages)) stop("Missing packages: ", paste(missing_packages,
  collapse = ", "), ". Run Rscript scripts/setup.R first.", call. = FALSE)
for (file in c("catalog.R", "data.R", "imputation.R", "chronos.R", "models.R", "rolling.R", "evaluation.R", "storage.R", "plots.R")) {
  source(file.path("R", file), local = FALSE)
}
