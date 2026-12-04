# Restore only evals/DESCRIPTION's pinned dependency closure, never the app's
# manifest/Stan stack. Run from the repository root.
local({
  dir.create(".library", showWarnings = FALSE)
  .libPaths(c(normalizePath(".library"), .libPaths()))
  if (!requireNamespace("renv", quietly = TRUE)) {
    install.packages("renv", repos = "https://cloud.r-project.org", lib = ".library")
  }
  lock <- "evals/renv.lock"
  if (!file.exists(lock)) stop("The evaluation dependency lockfile is missing.")
  renv::restore(project = "evals", lockfile = normalizePath(lock),
    library = normalizePath(".library"), prompt = FALSE)
})
