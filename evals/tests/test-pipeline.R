eval_mock_response <- function(output) {
  body <- list(id = "resp_fixture", object = "response", status = "completed", model = "gpt-6.1-terra", service_tier = "default",
    output = output, usage = list(input_tokens = 100L, output_tokens = 20L,
      input_tokens_details = list(cached_tokens = 0L), output_tokens_details = list(reasoning_tokens = 0L)))
  httr2::response(status_code = 200L, headers = list(`content-type` = "application/json"),
    body = charToRaw(jsonlite::toJSON(body, auto_unbox = TRUE, null = "null")))
}

testthat::test_that("actual vitals, commons tools and production controls run offline with fresh samples", {
  directory <- withr::local_tempdir()
  count <- 0L; agents <- list()
  client <- function() ellmer::chat_openai(credentials = function() "fixture-secret-do-not-log",
    model = "gpt-6.1-terra", params = ellmer::params(max_tokens = 1500L), service_tier = "default")
  httr2::local_mocked_responses(function(req) {
    count <<- count + 1L
    testthat::expect_equal(req$body$data$max_output_tokens, 1500L)
    phase <- (count - 1L) %% 3L + 1L
    output <- if (phase == 1L) list(list(type = "function_call", id = paste0("fc", count), call_id = paste0("c", count),
      name = "search_pool", arguments = '{"query":"latest observed value and units"}')) else if (phase == 2L)
      list(list(type = "function_call", id = paste0("fc", count), call_id = paste0("c", count),
        name = "call_measure", arguments = '{"name":"series_summary","arguments":"{\\"start_date\\":\\"\\",\\"end_date\\":\\"\\"}"}')) else
      list(list(type = "message", content = list(list(type = "output_text",
        text = "The latest value is 432 thousand passengers in December 1960, from the offline AirPassengers dataset."))))
    eval_mock_response(output)
  })
  task <- chat_eval_task(chat_eval_cases("full")[1], directory, epochs = 2L,
    request_interval = 0, client_factory = client)
  task$eval(view = FALSE)
  samples <- task$get_samples()
  testthat::expect_equal(count, 6L)
  testthat::expect_equal(as.character(samples$score), c("C", "C"))
  testthat::expect_false(identical(samples$solver_chat[[1]], samples$solver_chat[[2]]))
  testthat::expect_equal(vapply(samples$solver_metadata, `[[`, integer(1), "user_turns"), c(1L, 1L))
  ledger <- readRDS(file.path(directory, "usage", "usage.rds"))
  testthat::expect_equal(sum(vapply(ledger$days, `[[`, numeric(1), "questions")), 2L)
  report <- chat_eval_report(task, directory, "smoke", 2L, 1)
  testthat::expect_equal(report$status, "pass")
  testthat::expect_equal(report$usage$input_tokens, 600)
  testthat::expect_equal(report$usage$output_tokens, 120)
  testthat::expect_true(file.exists(file.path(directory, "summary.md")))
  logs <- list.files(file.path(directory, "vitals"), recursive = TRUE, full.names = TRUE)
  testthat::expect_true(length(logs) > 0L)
  contents <- paste(vapply(c(logs, file.path(directory, "report.json")), function(path) paste(readLines(path, warn = FALSE), collapse = "\n"), character(1)), collapse = "\n")
  testthat::expect_false(grepl("fixture-secret-do-not-log", contents, fixed = TRUE))
  testthat::expect_true(grepl("call_measure", contents, fixed = TRUE))
  task$set_scorer(function(samples) list(score = ordered(rep("P", nrow(samples)), levels = c("I", "P", "C")),
    scorer_metadata = rep(list(list(status = "inconclusive", checks = list())), nrow(samples))))
  task$score()
  inconclusive <- chat_eval_report(task, directory, "smoke", 2L, 1)
  testthat::expect_equal(inconclusive$status, "inconclusive")
  testthat::expect_equal(inconclusive$inconclusive, 2L)
})

testthat::test_that("runner failures cannot become a passing check", {
  directory <- withr::local_tempdir()
  client <- function() ellmer::chat_openai(credentials = function() "fixture-secret-do-not-log",
    model = "gpt-6.1-terra", params = ellmer::params(max_tokens = 1500L), service_tier = "default")
  requests <- 0L
  httr2::local_mocked_responses(function(req) { requests <<- requests + 1L; stop("Do not log this raw transport detail") })
  task <- chat_eval_task(chat_eval_cases("full")[1], directory, client_factory = client, request_interval = 0)
  task$eval(view = FALSE)
  report <- chat_eval_report(task, directory, "smoke", 1L, 1)
  testthat::expect_equal(report$status, "error")
  testthat::expect_equal(report$errors, 1L)
  testthat::expect_equal(requests, 1L)
  testthat::expect_false(grepl("raw transport detail", paste(readLines(file.path(directory, "report.json")), collapse = "\n"), fixed = TRUE))
})

testthat::test_that("the per-run cost ceiling survives midnight", {
  limits <- analysis_chat_limits(); limits$daily_usd <- 0.1
  now <- as.POSIXct("2026-12-04 23:59:59", tz = "America/Chicago")
  store <- chat_eval_usage_store(withr::local_tempdir(), limits, 0.1, function() now)
  store$reserve(0.08, TRUE)
  now <- now + 2
  testthat::expect_error(store$reserve(0.03, TRUE), "evaluation run reached")
  testthat::expect_equal(store$run$usd, 0.08)
})

testthat::test_that("the CLI requires explicit approval and fails clearly without a secret", {
  output <- withr::local_tempdir()
  empty_environ <- withr::local_tempfile()
  writeLines(character(), empty_environ)
  root <- chat_eval_root
  run <- function(approved) {
    result <- callr::rscript(file.path(root, "scripts", "eval-chat.R"),
      cmdargs = c(if (approved) "--approved", paste0("--output=", output)),
      wd = root, env = c(OPENAI_API_KEY = "", R_ENVIRON_USER = empty_environ, R_ENVIRON = empty_environ,
        R_PROFILE_USER = empty_environ, R_PROFILE = empty_environ,
        NOWCAST_CHAT_ENABLED = "false", NOWCAST_CHAT_DAILY_USD = "0"),
      user_profile = FALSE, system_profile = FALSE, fail_on_status = FALSE,
      stdout = file.path(output, "cli.out"), stderr = file.path(output, "cli.err"), show = FALSE)
    list(status = result$status, stderr = paste(readLines(file.path(output, "cli.err"), warn = FALSE), collapse = "\n"))
  }
  result <- run(FALSE)
  testthat::expect_true(result$status != 0L)
  testthat::expect_match(result$stderr, "reviewed questions/cost approval", fixed = TRUE)
  result <- run(TRUE)
  testthat::expect_true(result$status != 0L)
  report <- jsonlite::read_json(file.path(output, "report.json"))
  testthat::expect_identical(report$status, "error")
  testthat::expect_identical(report$reason, "missing_eval_secret")
})

testthat::test_that("the offline entry point clears inherited credentials and rejects unmocked HTTP", {
  testthat::expect_identical(Sys.getenv("OPENAI_API_KEY"), "")
  testthat::expect_error(httr2::req_perform(httr2::request("https://example.invalid/offline-test")),
    "Unmocked HTTP is forbidden", fixed = TRUE)
})
