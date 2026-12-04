# Live evaluation entry point. This never reads .Renviron explicitly or writes
# credentials. In GitHub, only the dedicated eval secret enters this process.
local({
  args <- commandArgs(trailingOnly = TRUE)
  value <- function(name, default) {
    found <- args[startsWith(args, paste0("--", name, "="))]
    if (length(found) > 1L) stop("Duplicate option: ", name)
    if (length(found)) substring(found, nchar(name) + 4L) else default
  }
  suite <- value("suite", "smoke")
  if (!suite %in% c("smoke", "full")) stop("Suite must be smoke or full.")
  epochs <- suppressWarnings(as.integer(value("epochs", if (suite == "full") "2" else "1")))
  if (is.na(epochs) || epochs < 1L || epochs > 2L) stop("MVP epochs must be 1 or 2.")
  output <- value("output", "evals/artifacts/latest")
  dir.create(output, recursive = TRUE, showWarnings = FALSE)
  if (!"--approved" %in% args) {
    stop("Live evals need reviewed questions/cost approval. Read evals/README.md, then pass --approved.", call. = FALSE)
  }
  source("R/bootstrap-chat.R")
  if (!analysis_configured()) {
    jsonlite::write_json(list(status = "error", reason = "missing_eval_secret"), file.path(output, "report.json"), auto_unbox = TRUE)
    writeLines("# Chat evaluation unavailable\n\nThe dedicated evaluation API key is missing; no model evaluation ran.", file.path(output, "summary.md"))
    stop("The evaluation API key is missing. No live evaluation ran.", call. = FALSE)
  }
  source("evals/fixtures.R"); source("evals/cases.R")
  source("evals/scorers.R"); source("evals/runner.R")
  if (!requireNamespace("vitals", quietly = TRUE)) stop("Restore the evaluation lockfile first.")
  cases <- chat_eval_cases(suite)
  task <- chat_eval_task(cases, output, epochs = epochs, budget_usd = 1)
  report <- tryCatch({
    task$eval(view = FALSE)
    chat_eval_report(task, output, suite, epochs, budget_usd = 1)
  }, error = function(e) {
    jsonlite::write_json(list(status = "error", reason = "evaluation_runner_failed"), file.path(output, "report.json"), auto_unbox = TRUE)
    writeLines("# Chat evaluation failed\n\nThe evaluation runner failed; this is not a passing quality result.", file.path(output, "summary.md"))
    stop("The evaluation runner failed. Review the uploaded artifacts; raw provider errors are suppressed.", call. = FALSE)
  })
  cat("Evaluation status:", report$status, "| samples:", report$samples, "| failures:", report$failed, "| errors:", report$errors, "\n")
  if (report$status != "pass") quit(status = if (report$status == "error") 2L else 1L)
})
