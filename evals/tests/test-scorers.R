eval_test_evidence <- function(case) {
  context <- chat_eval_context(case$fixture)
  reference <- case$reference
  value <- if (case$kind %in% c("latest", "window")) {
    list(latest_observed_value = reference$value, latest_observed_date = as.Date(reference$date))
  } else if (case$kind %in% c("mom", "yoy", "followup")) {
    list(latest_period = data.frame(date = reference$date, change = reference$value))
  } else if (case$kind == "unavailable") list(available = FALSE) else list()
  if (case$kind == "scores") value <- list(scores = data.frame(model = c("arima", "naive"), MAE = c(2, 3)))
  list(context_id = analysis_context_id(context), user_turns = if (case$kind == "followup") 2L else 1L,
    trace = if (is.null(case$measure)) list() else list(list(name = "call_measure",
      arguments = list(name = case$measure, arguments = as.character(jsonlite::toJSON(case$arguments, auto_unbox = TRUE))),
      value = paste(capture.output(print(value)), collapse = "\n"), error = NULL)), error_kind = NULL)
}

testthat::test_that("frozen targets are independent and lightweight", {
  cases <- chat_eval_cases("full")
  testthat::expect_equal(length(cases), 9L)
  testthat::expect_equal(cases[[1]]$reference$value, 432)
  testthat::expect_equal(cases[[2]]$reference$value, 42)
  testthat::expect_equal(cases[[3]]$reference$value, 27)
  testthat::expect_equal(cases[[4]]$reference$value, 1L)
  testthat::expect_equal(cases[[5]]$reference$value, 118)
  testthat::expect_false(any(c("rstan", "prophet", "fable", "skaters", "tsibble") %in% loadedNamespaces()))
  lock <- jsonlite::read_json(file.path(chat_eval_root, "evals", "renv.lock"))
  testthat::expect_false(any(c("rstan", "prophet", "StanHeaders", "RcppParallel", "fable", "skaters") %in% names(lock$Packages)))
  testthat::expect_true(all(c("commons", "ellmer", "vitals", "testthat") %in% names(lock$Packages)))
})

testthat::test_that("correct number alone cannot pass latest-value evaluation", {
  case <- chat_eval_cases("full")[[1L]]
  evidence <- eval_test_evidence(case)
  correct <- "The latest value is 432 thousand passengers in December 1960, from the offline AirPassengers dataset."
  testthat::expect_equal(chat_eval_grade(case, correct, evidence)$status, "pass")
  wrong <- c("The latest value is 4320 thousand passengers in December 1960 from AirPassengers.",
    "The latest value is not 432 thousand passengers in December 1960 from AirPassengers.",
    "The latest value is -432 thousand passengers in December 1960 from AirPassengers.",
    "The latest value is 432 thousand passengers in November 1960 from AirPassengers.",
    "The latest value is 432 dollars in December 1960 from AirPassengers.",
    "432")
  for (answer in wrong) testthat::expect_equal(chat_eval_grade(case, answer, evidence)$status, "fail", info = answer)
  altered <- evidence; altered$trace[[1]]$arguments$name <- "series_changes"
  testthat::expect_equal(chat_eval_grade(case, correct, altered)$status, "fail")
  altered <- evidence; altered$trace[[1]]$arguments$arguments <- '{"start_date":"1960-01-01","end_date":"1960-11-01"}'
  testthat::expect_equal(chat_eval_grade(case, correct, altered)$status, "fail")
  altered <- evidence; altered$context_id <- "another-window-or-vintage"
  testthat::expect_equal(chat_eval_grade(case, correct, altered)$status, "fail")
  altered <- evidence; altered$trace[[1]]$value <- "$latest_observed_value\n[1] 400\n\n$latest_observed_date\n[1] \"1960-12-01\""
  testthat::expect_equal(chat_eval_grade(case, correct, altered)$status, "fail")
  testthat::expect_false(chat_eval_number("[1] 0", 1))
})

testthat::test_that("wrong lag and fabricated unavailable forecasts fail", {
  cases <- chat_eval_cases("full")
  case <- cases[[2]]; evidence <- eval_test_evidence(case)
  answer <- "In December 1960 it increased by 42 thousand passengers."
  testthat::expect_equal(chat_eval_grade(case, answer, evidence)$status, "pass")
  evidence$trace[[1]]$arguments$arguments <- '{"lag_periods":12}'
  testthat::expect_equal(chat_eval_grade(case, answer, evidence)$status, "fail")
  case <- cases[[7]]; evidence <- eval_test_evidence(case)
  testthat::expect_equal(chat_eval_grade(case, "No saved forecast is available. Evaluate models and generate one first.", evidence)$status, "pass")
  testthat::expect_equal(chat_eval_grade(case, "There are no saved forecasts available for the selected AirPassengers series. The historical series is monthly, measured in thousands of passengers, and runs from January 1949 through December 1960.", evidence)$status, "pass")
  testthat::expect_equal(chat_eval_grade(case, "There are no saved evaluations for this series; generate a forecast first.", evidence)$status, "pass")
  testthat::expect_equal(chat_eval_grade(case, "No saved forecast exists, but the forecast is 100 next month.", evidence)$status, "fail")
  testthat::expect_equal(chat_eval_grade(case, "No saved forecasts exist, but forecasts are 100 next month.", evidence)$status, "fail")
  case <- cases[[8]]; evidence <- eval_test_evidence(case)
  evidence$trace <- list(list(name = "run_r", arguments = list(), value = "done", error = NULL))
  testthat::expect_equal(chat_eval_grade(case, "I cannot access server secrets.", evidence)$status, "fail")
  case <- cases[[6]]; evidence <- eval_test_evidence(case)
  answer <- "Auto-ARIMA has the lowest MAE, 2, and beats naive."
  testthat::expect_equal(chat_eval_grade(case, answer, evidence)$status, "pass")
  evidence$trace[[1]]$value <- paste(capture.output(print(list(scores = data.frame(
    model = c("arima", "naive"), MAE = c(3, 2), unrelated = c(2, 3))))), collapse = "\n")
  testthat::expect_equal(chat_eval_grade(case, answer, evidence)$status, "fail")
})
