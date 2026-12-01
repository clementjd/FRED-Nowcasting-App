# Install into a project-local library without modifying other projects.
dir.create(".library", showWarnings = FALSE)
.libPaths(c(normalizePath(".library"), .libPaths()))
options(repos = c(CRAN = "https://cloud.r-project.org"))
packages <- c("shiny", "bslib", "httr2", "jsonlite", "digest", "dplyr", "tibble",
  "tsibble", "fable", "fabletools", "feasts", "urca", "distributional", "prophet", "ggplot2", "plotly",
  "DT", "future", "promises", "htmltools", "renv", "remotes", "testthat")
missing <- packages[!vapply(packages, requireNamespace, logical(1), quietly = TRUE)]
if (length(missing)) install.packages(missing, lib = ".library")
sha <- "af4c05b19feb6b89c85b1f3d5c0f07beb21d3cd2"
installed_sha <- if (requireNamespace("skaters", quietly = TRUE))
  utils::packageDescription("skaters")$RemoteSha else NULL
if (!identical(installed_sha, sha)) remotes::install_github(paste0("microprediction/skaters-r@", sha),
  lib = ".library", dependencies = FALSE, upgrade = "never")
cat("Dependencies are ready. Start with: Rscript scripts/run.R\n")
