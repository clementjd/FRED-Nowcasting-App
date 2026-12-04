# Offline only: this directory has no engine helper and tests mock HTTP.
source("R/bootstrap-chat.R")
if (!requireNamespace("vitals", quietly = TRUE) || !requireNamespace("testthat", quietly = TRUE)) {
  stop("Run Rscript scripts/setup-chat-evals.R first.")
}
# R startup can read a developer's ~/.Renviron before this script runs. Clear
# keys and deny all unmocked HTTP so an offline test can never spend API quota.
withr::local_envvar(c(OPENAI_API_KEY = "", FRED_API_KEY = "", MODAL_KEY = "", MODAL_SECRET = ""))
httr2::local_mocked_responses(function(req) stop("Unmocked HTTP is forbidden in offline chat evaluation tests.", call. = FALSE))
source("evals/fixtures.R")
source("evals/cases.R")
source("evals/scorers.R")
source("evals/runner.R")
chat_eval_root <- getwd()
testthat::test_dir("evals/tests", reporter = "summary", stop_on_failure = TRUE)
