# Install into a project-local library without modifying other projects.
dir.create(".library", showWarnings = FALSE)
.libPaths(c(normalizePath(".library"), .libPaths()))
options(repos = c(CRAN = "https://cloud.r-project.org"))
packages <- c("shiny", "bslib", "httr2", "jsonlite", "digest", "dplyr", "tibble",
  "tsibble", "fable", "fabletools", "feasts", "urca", "distributional", "prophet", "ggplot2", "plotly",
  "DT", "future", "promises", "htmltools", "renv", "remotes", "testthat", "commons", "shinychat", "ellmer", "filelock", "S7")
minimum <- c(bslib = "0.12.0", commons = "0.2.0", shinychat = "0.5.0", ellmer = "0.5.2")
missing <- packages[!vapply(packages, function(p) {
  requireNamespace(p, quietly = TRUE) && (!p %in% names(minimum) || utils::packageVersion(p) >= minimum[[p]])
}, logical(1))]
if (length(missing)) install.packages(missing, lib = ".library")
sha <- "af4c05b19feb6b89c85b1f3d5c0f07beb21d3cd2"
installed_sha <- if (requireNamespace("skaters", quietly = TRUE))
  utils::packageDescription("skaters")$RemoteSha else NULL
if (!identical(installed_sha, sha)) remotes::install_github(paste0("microprediction/skaters-r@", sha),
  lib = ".library", dependencies = FALSE, upgrade = "never")
cat("Dependencies are ready. Start with: Rscript scripts/run.R\n")
