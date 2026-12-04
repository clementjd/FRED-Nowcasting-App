test_that("analysis summaries and changes use exact periods and original values", {
  x <- demo_snapshot()
  context <- analysis_context(x, "1960-01-01", "1960-12-01")
  summary <- analysis_summary(context)
  expect_equal(summary$periods, 12L)
  expect_equal(summary$latest_observed_value, 432)
  changes <- analysis_changes(context, 1L)
  expect_equal(changes$latest_period$change, 42)
  expect_equal(changes$latest_period$percent_change, 100 * 42 / 390)
  expect_error(analysis_changes(context, 12L), "Lag must")
  expect_error(analysis_changes(context, 1.5), "Lag must")
  expect_error(analysis_summary(context, "1959-01-01"), "inside")
  expect_error(analysis_summary(context, "1960-02-30"), "valid date")
  expect_error(analysis_summary(context, "1960-10-01", "1960-01-01"), "ascending")

  x$data$value[144] <- NA_real_
  x$data$value[143] <- 0
  context <- analysis_context(x, "1960-01-01", "1960-12-01")
  expect_equal(analysis_summary(context)$missing, 1L)
  expect_equal(analysis_summary(context)$latest_observed_date, as.Date("1960-11-01"))
  expect_true(is.na(analysis_changes(context)$latest_period$change))
  expect_true(is.na(analysis_changes(context)$latest_period$percent_change))
  expect_equal(sum(is.na(context$observations$value)), 1L)
})

test_that("year over year comparisons respect monthly and quarterly calendars", {
  x <- demo_snapshot()
  context <- analysis_context(x, min(x$data$date), max(x$data$date))
  expect_equal(analysis_changes(context, 12)$latest_period$change, 27)
  q <- make_snapshot(data.frame(date = seq(as.Date("2020-01-01"), by = "3 months", length.out = 8),
    value = c(0, 2, NA, 4, 5, 6, 7, 8)), list(id = "Q", frequency = "Quarterly"))
  qc <- analysis_context(q, "2020-01-01", "2021-10-01")
  changes <- analysis_changes(qc, 4)
  expect_equal(changes$latest_period$change, 4)
  expect_true(is.na(changes$recent_changes$percent_change[1]))
  expect_true(is.na(changes$recent_changes$change[3]))
  expect_equal(changes$valid_pairs, 3L)
  expect_null(changes$largest_decrease)
  one <- analysis_context(q, "2021-10-01", "2021-10-01")
  expect_equal(analysis_summary(one)$periods, 1L)
  expect_error(analysis_changes(one), "at least two")
})

analysis_test_run <- function(x) {
  list(id = "test-run", spec = list(snapshot = x, history = x$data, protocol = "Test protocol"),
    scores = data.frame(model = c("naive", "arima"), MAE = c(3, 2), skill_vs_naive = c(0, 1/3)),
    fits = list(secret = "DO-NOT-EXPOSE"), session_info = "DO-NOT-EXPOSE",
    final_forecasts = list(), failures = list())
}

test_that("only matching saved results and explicit data enter the context", {
  x <- demo_snapshot(); run <- analysis_test_run(x)
  context <- analysis_context(x, min(x$data$date), max(x$data$date), run)
  expect_equal(analysis_model_results(context)$scores$MAE, c(3, 2))
  expect_equal(analysis_model_results(context)$point_statistic, "mean")
  expect_equal(analysis_model_results(context)$score_intervals, c(80L, 95L))
  expect_false(analysis_forecast_results(context)$available)
  fit <- fit_model("naive", x$data, "Monthly", 3L)
  run$final_forecasts <- list(list(fit = fit, created_at = "2026-12-04", predictions = predict_model(fit)))
  forecast <- analysis_forecast_results(analysis_context(x, min(x$data$date), max(x$data$date), run))
  expect_true(forecast$available)
  expect_equal(nrow(forecast$predictions), 3L)
  expect_equal(forecast$predictions$date[1L], as.Date("1961-01-01"))
  expect_false(grepl("DO-NOT-EXPOSE", jsonlite::toJSON(context, auto_unbox = TRUE)))
  run$spec$point_statistic <- "median"; run$spec$score_intervals <- 80L
  expect_equal(analysis_model_results(analysis_context(x, min(x$data$date), max(x$data$date), run))$point_statistic, "median")
  expect_false(analysis_model_results(analysis_context(x, "1950-01-01", max(x$data$date), run))$available)
  run$spec$snapshot$hash <- "another-vintage"
  expect_false(analysis_model_results(analysis_context(x, min(x$data$date), max(x$data$date), run))$available)
})

test_that("commons trusted measures run offline and agent has no code or write tools", {
  x <- demo_snapshot(); context <- analysis_context(x, min(x$data$date), max(x$data$date))
  c <- build_analysis_commons(context)
  result <- c$measure("series_summary", list(start_date = "", end_date = ""))
  expect_equal(result$latest_observed_value, 432)
  rows <- c$measure("series_observations", list(start_date = "", end_date = "", limit = 10L))
  expect_equal(rows$total_rows, 144L)
  expect_equal(nrow(rows$observations), 10L)
  expect_error(c$measure("series_observations", list(start_date = "", end_date = "", limit = 10000L)), "Row limit")
  expect_s3_class(c$measure("plot_series", list(start_date = "", end_date = "")), "ggplot")
  client <- ellmer::chat_openai(credentials = function() "test-not-a-real-key", model = "gpt-6.1-terra")
  agent <- build_analysis_agent(context, client)
  expect_true("call_measure" %in% names(agent$get_tools()))
  expect_false(any(c("run_r", "run_sql", "edit_artifact") %in% names(agent$get_tools())))
  expect_length(agent$get_turns(), 0L)
})

test_that("chat sessions freeze data and reset rather than carrying stale history", {
  x <- demo_snapshot()
  factory <- function(context, controls) build_analysis_agent(context,
    ellmer::chat_openai(credentials = function() "test-not-a-real-key", model = "gpt-6.1-terra"), controls)
  snap <- shiny::reactiveVal(x)
  range <- shiny::reactiveVal(as.Date(c("1949-01-01", "1960-12-01")))
  shiny::testServer(analysis_chat_server, args = list(snapshot = snap, history = range,
    run = shiny::reactiveVal(NULL), agent_factory = factory, configured = function() TRUE), {
    expect_false(ready())
    session$setInputs(start = 1)
    expect_true(ready())
    expect_equal(nrow(context()$observations), 144L)
    first <- session$returned$controller()$client
    range(as.Date(c("1960-01-01", "1960-12-01")))
    session$flushReact()
    expect_equal(nrow(context()$observations), 144L)
    expect_match(output$context$html, "have changed", fixed = TRUE)
    session$setInputs(start = 2)
    expect_equal(nrow(context()$observations), 12L)
    expect_false(identical(first, session$returned$controller()$client))
    expect_length(session$returned$controller()$client$get_turns(), 0L)
  })
})
