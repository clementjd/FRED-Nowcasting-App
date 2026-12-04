chat_test_fixture <- function(limits = analysis_chat_limits()) {
  now <- new.env(parent = emptyenv())
  now$value <- as.POSIXct("2026-12-04 12:00:00", tz = "America/Chicago")
  clock <- function() now$value
  path <- withr::local_tempdir(.local_envir = parent.frame())
  store <- analysis_usage_store(path, limits, clock)
  controls <- analysis_chat_controls(limits, store, clock)
  agent <- ellmer::chat_openai(credentials = function() "test-not-a-real-key", model = "gpt-6.1-terra",
    service_tier = "default", params = ellmer::params(max_tokens = limits$output_tokens))
  hooks <- controls$bind(agent)
  list(now = now, store = store, controls = controls, agent = agent, hooks = hooks,
    user = list(ellmer::UserTurn("What is the latest value?")),
    final = ellmer::AssistantTurn("432", tokens = c(100, 20, 0)))
}

chat_mock_response <- function(output) {
  body <- list(id = "resp_fixture", object = "response", status = "completed", model = "gpt-6.1-terra",
    service_tier = "default", output = output,
    usage = list(input_tokens = 100L, output_tokens = 20L,
      input_tokens_details = list(cached_tokens = 0L), output_tokens_details = list(reasoning_tokens = 0L)))
  httr2::response(status_code = 200L, headers = list(`content-type` = "application/json"),
    body = charToRaw(jsonlite::toJSON(body, auto_unbox = TRUE, null = "null")))
}

# Test-only bridge for ellmer's non-streaming async path. No live requests.
chat_test_await <- function(promise) {
  done <- FALSE; value <- NULL; error <- NULL
  promises::then(promise, function(x) { value <<- x; done <<- TRUE },
    function(e) { error <<- e; done <<- TRUE })
  deadline <- Sys.time() + 10
  while (!done && Sys.time() < deadline) later::run_now(0.01)
  if (!done) stop("Mocked chat did not complete.")
  if (!is.null(error)) stop(error)
  value
}

test_that("oversized, non-text, disabled and over-budget requests never reach OpenAI", {
  withr::local_envvar(c(NOWCAST_CHAT_ENABLED = "true"))
  f <- chat_test_fixture()
  requests <- 0L
  httr2::local_mocked_responses(function(req) { requests <<- requests + 1L; stop("Unexpected HTTP request") })
  expect_error(f$agent$chat(strrep("a", 2001)), "2000 characters")
  expect_error(f$agent$chat("   "), "2000 characters")
  expect_error(f$hooks$start(list(ellmer::UserTurn(list(ellmer::ContentImageRemote("https://example.com/image.png"))))), "fresh conversation")
  withr::local_envvar(c(NOWCAST_CHAT_ENABLED = "false"))
  expect_error(f$agent$chat("Hello"), "paused")
  withr::local_envvar(c(NOWCAST_CHAT_ENABLED = "true"))
  limits <- analysis_chat_limits(); limits$daily_usd <- 0.000001
  exhausted <- chat_test_fixture(limits)
  expect_error(exhausted$agent$chat("Hello"), "daily chat allowance")
  expect_identical(requests, 0L)
  expect_identical(f$controls$state$questions, 0L)
  expect_identical(exhausted$controls$state$questions, 0L)
})

test_that("session rate and lifetime limits survive a fresh conversation", {
  f <- chat_test_fixture()
  f$hooks$start(f$user); f$hooks$end(f$final)
  expect_error(f$hooks$start(f$user), "wait a moment")
  for (i in 2:4) {
    f$now$value <- f$now$value + 6
    f$hooks$start(f$user); f$hooks$end(f$final)
  }
  f$now$value <- f$now$value + 6
  expect_error(f$hooks$start(f$user), "four per minute")
  expect_equal(f$controls$state$questions, 4L)
  # Starting a new client/series does not create a new session allowance.
  limits <- analysis_chat_limits(); limits$session_questions <- 1L
  g <- chat_test_fixture(limits)
  g$hooks$start(g$user); g$hooks$end(g$final)
  fresh <- g$controls$bind(g$agent$clone())
  g$now$value <- g$now$value + 61
  expect_error(fresh$start(g$user), "session's demo chat allowance", fixed = TRUE)
  expect_equal(g$controls$state$questions, 1L)
})

test_that("conversation, context, output and model bounds fail closed", {
  limits <- analysis_chat_limits(); limits$conversation_questions <- 1L
  f <- chat_test_fixture(limits)
  f$hooks$start(f$user); f$hooks$end(f$final)
  f$now$value <- f$now$value + 61
  expect_error(f$hooks$start(f$user), "conversation has reached")
  limits <- analysis_chat_limits(); limits$input_bytes <- 10L
  large <- chat_test_fixture(limits)
  expect_error(large$hooks$start(large$user), "conversation is too large")
  expect_false(file.exists(file.path(large$store$path, "usage.rds")))
  unknown <- chat_test_fixture()
  unknown$agent$set_model("unpriced-expensive-model")
  expect_error(unknown$hooks$start(unknown$user), "model is not enabled")
  uncapped <- ellmer::chat_openai(credentials = function() "test-not-a-real-key", model = "gpt-6.1-terra")
  hooks <- unknown$controls$bind(uncapped)
  expect_error(hooks$start(unknown$user), "not configured correctly")
})

test_that("every round of a real ellmer tool loop is bounded before the next HTTP request", {
  limits <- analysis_chat_limits(); limits$requests_per_question <- 2L
  f <- chat_test_fixture(limits)
  calls <- 0L; tools <- 0L
  f$agent$register_tool(ellmer::tool(function() { tools <<- tools + 1L; "done" },
    name = "repeat_tool", description = "Fixture tool"))
  httr2::local_mocked_responses(function(req) {
    calls <<- calls + 1L
    expect_equal(req$body$data$max_output_tokens, 1500L)
    expect_equal(req$body$data$service_tier, "default")
    chat_mock_response(list(list(type = "function_call", id = paste0("fc_", calls),
      call_id = paste0("call_", calls), name = "repeat_tool", arguments = "{}")))
  })
  expect_error(chat_test_await(f$agent$chat_async("Run the fixture tool")), "analysis limit")
  expect_equal(calls, 2L)
  expect_equal(tools, 2L)
  expect_equal(f$controls$state$questions, 1L)
  expect_equal(readRDS(file.path(f$store$path, "usage.rds"))$days[["2026-12-04"]]$requests, 2L)
})

test_that("oversized tool batches stop before tools execute and the next model call", {
  limits <- analysis_chat_limits(); limits$tools_per_question <- 1L
  f <- chat_test_fixture(limits)
  calls <- 0L; tools <- 0L
  f$agent$register_tool(ellmer::tool(function() { tools <<- tools + 1L; "done" },
    name = "fixture", description = "Fixture tool"))
  httr2::local_mocked_responses(function(req) {
    calls <<- calls + 1L
    chat_mock_response(lapply(1:2, function(i) list(type = "function_call", id = paste0("f", i),
      call_id = paste0("c", i), name = "fixture", arguments = "{}")))
  })
  expect_error(chat_test_await(f$agent$chat_async("Run two tools")), "tool limit")
  expect_equal(calls, 1L)
  expect_equal(tools, 0L)
})

test_that("successful async replies release the session and settle actual token usage", {
  f <- chat_test_fixture()
  httr2::local_mocked_responses(function(req) chat_mock_response(list(list(type = "message",
    content = list(list(type = "output_text", text = "The answer is 432."))))))
  answer <- chat_test_await(f$agent$chat_async("What is the value?"))
  expect_match(answer, "432")
  expect_false(f$controls$state$active)
  first <- readRDS(file.path(f$store$path, "usage.rds"))$days[["2026-12-04"]]
  expect_equal(first$usd, (100 * 2.5 + 20 * 5) / 1e6)
  expect_equal(first$questions, 1L)
  f$now$value <- f$now$value + 6
  answer <- chat_test_await(f$agent$chat_async("And again?"))
  expect_match(answer, "432")
  expect_equal(f$controls$state$questions, 2L)
})

test_that("the shared ledger reserves in-flight work, settles known usage and survives reloads", {
  limits <- analysis_chat_limits(); limits$daily_usd <- 0.10
  f <- chat_test_fixture(limits)
  first <- f$store$reserve(0.08, TRUE)
  another <- analysis_usage_store(f$store$path, limits, function() f$now$value)
  expect_error(another$reserve(0.03, TRUE), "daily chat allowance")
  another$settle(first, 0.01)
  expect_silent(another$reserve(0.09, TRUE))
  expect_error(f$store$reserve(0.001, TRUE), "daily chat allowance")
  state <- readRDS(file.path(f$store$path, "usage.rds"))
  expect_equal(state$days[["2026-12-04"]]$usd, 0.10)
  expect_equal(state$days[["2026-12-04"]]$questions, 2L)
  expect_named(state, c("version", "days", "questions", "requests"))
  # A new budget day starts at midnight Central, with the old reservations kept.
  f$now$value <- as.POSIXct("2026-12-05 00:00:01", tz = "America/Chicago")
  expect_silent(another$reserve(0.05, TRUE))
  state <- readRDS(file.path(f$store$path, "usage.rds"))
  expect_equal(state$days[["2026-12-04"]]$usd, 0.10)
  expect_equal(state$days[["2026-12-05"]]$usd, 0.05)
})

test_that("failed or cancelled work keeps its reservation and corrupt counters stop admission", {
  f <- chat_test_fixture()
  f$hooks$start(f$user)
  path <- file.path(f$store$path, "usage.rds")
  reserved <- readRDS(path)$days[["2026-12-04"]]$usd
  f$controls$finish()
  expect_false(f$controls$state$active)
  expect_equal(readRDS(path)$days[["2026-12-04"]]$usd, reserved)
  saveRDS("invalid counter", path)
  expect_error(f$store$reserve(0.01), "temporarily unavailable")
  expect_identical(readRDS(path), "invalid counter")
})

test_that("independent R workers cannot overspend the same reservation pool", {
  skip_if_not_installed("callr")
  limits <- analysis_chat_limits(); limits$daily_usd <- 0.10
  path <- withr::local_tempdir()
  source_file <- file.path(root, "R", "chat-controls.R")
  work <- function(path, limits, source_file, libs) {
    .libPaths(libs)
    source(source_file)
    tryCatch({ analysis_usage_store(path, limits)$reserve(0.08, TRUE); TRUE }, error = function(e) FALSE)
  }
  workers <- lapply(1:2, function(i) callr::r_bg(work,
    args = list(path = path, limits = limits, source_file = source_file, libs = .libPaths())))
  on.exit(lapply(workers, function(w) if (w$is_alive()) w$kill()), add = TRUE)
  results <- vapply(workers, function(w) { w$wait(timeout = 15000); w$get_result() }, logical(1))
  expect_equal(sum(results), 1L)
  expect_equal(sum(vapply(readRDS(file.path(path, "usage.rds"))$days, `[[`, numeric(1), "usd")), 0.08)
})
