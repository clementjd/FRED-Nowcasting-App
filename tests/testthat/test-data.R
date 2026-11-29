testthat::test_that("missing FRED credentials fail without exposing request details", {
  old <- Sys.getenv("FRED_API_KEY", unset = NA_character_)
  on.exit(if (is.na(old)) Sys.unsetenv("FRED_API_KEY") else Sys.setenv(FRED_API_KEY = old))
  Sys.unsetenv("FRED_API_KEY")
  testthat::expect_false(fred_key_available())
  testthat::expect_error(fetch_fred("UNRATE"), "Set FRED_API_KEY")
  testthat::expect_error(fetch_fred("https://example.com"), "curated catalog")
})

testthat::test_that("windows reject interior gaps rather than silently imputing", {
  x <- demo_snapshot()
  x$data$value[50] <- NA_real_
  testthat::expect_error(select_history(x, min(x$data$date), max(x$data$date)), "missing values")
  testthat::expect_equal(nrow(select_history(x, x$data$date[60], max(x$data$date))), 85L)
  x <- demo_snapshot(); x$data <- x$data[-50, ]
  testthat::expect_error(select_history(x, min(x$data$date), max(x$data$date)), "missing periods")
})

testthat::test_that("quarterly dates advance by reference quarter", {
  testthat::expect_equal(future_dates(as.Date("2025-10-01"), 4L, "Quarterly"),
    as.Date(c("2026-01-01", "2026-04-01", "2026-07-01", "2026-10-01")))
  testthat::expect_equal(period_labels(as.Date("2026-10-01"), "Quarterly"), "2026 Q4")
})

testthat::test_that("invalid experiment settings are rejected", {
  x <- demo_snapshot(); start <- min(x$data$date); end <- max(x$data$date)
  testthat::expect_error(new_run_spec(x, start, end, holdout = 1.5), "integer")
  testthat::expect_error(new_run_spec(x, start, end, horizon = 0), "integer")
  testthat::expect_error(new_run_spec(x, end - 30, end), "training observations")
  testthat::expect_error(new_run_spec(x, start, end, models = "unknown"), "Unknown")
})

testthat::test_that("FRED ingestion freezes one vintage and retains raw missing source rows", {
  original <- fred_request
  on.exit(assign("fred_request", original, envir = .GlobalEnv), add = TRUE)
  captured <- list()
  assign("fred_request", function(endpoint, params = list()) {
    captured[[endpoint]] <<- params
    if (endpoint == "series") return(list(realtime_start = if (is.null(params$realtime_start)) "2026-01-02" else params$realtime_start,
      realtime_end = if (is.null(params$realtime_end)) "2026-01-02" else params$realtime_end,
      seriess = data.frame(frequency = "Monthly",
      title = "Test series", units = "Index", seasonal_adjustment = "Not Seasonally Adjusted",
      last_updated = "2026-01-01")))
    list(count = 4L, observations = data.frame(date = c("2025-01-01", "2025-02-01", "2025-03-01", "2025-04-01"),
      value = c(".", "10", "11", ".")))
  }, envir = .GlobalEnv)
  x <- fetch_fred("UNRATE")
  testthat::expect_equal(nrow(x$raw), 4L)
  testthat::expect_equal(nrow(x$data), 2L)
  testthat::expect_equal(x$metadata$trimmed_missing, 2L)
  testthat::expect_identical(captured[["series/observations"]]$realtime_start,
    captured[["series/observations"]]$realtime_end)
  testthat::expect_null(captured[["series"]]$realtime_start)
  testthat::expect_equal(captured[["series/observations"]]$realtime_start, "2026-01-02")
  testthat::expect_equal(x$metadata$as_of, "2026-01-02")
  testthat::expect_equal(x$metadata$vintage_mode, "latest")
  x <- fetch_fred("UNRATE", "2020-01-01", "2025-12-31", "2024-06-01")
  testthat::expect_equal(captured[["series"]]$realtime_start, "2024-06-01")
  testthat::expect_equal(captured[["series/observations"]]$realtime_end, "2024-06-01")
  testthat::expect_equal(captured[["series/observations"]]$observation_start, "2020-01-01")
  testthat::expect_equal(captured[["series/observations"]]$observation_end, "2025-12-31")
  testthat::expect_equal(x$metadata$requested_vintage, "2024-06-01")
  testthat::expect_equal(x$metadata$vintage_mode, "specific")
  testthat::expect_error(fetch_fred("UNRATE", "2025-01-01", "2020-01-01"), "must not be after")
  testthat::expect_error(fetch_fred("UNRATE", vintage_date = "invalid"), "valid date")
  testthat::expect_equal(nchar(x$hash), 64L)
  testthat::expect_false(any(grepl("api_key", names(x$metadata))))
})

testthat::test_that("FRED ingestion rejects mismatched vintages and incomplete responses", {
  original <- fred_request
  on.exit(assign("fred_request", original, envir = .GlobalEnv), add = TRUE)
  assign("fred_request", function(endpoint, params = list()) {
    list(realtime_start = "2025-01-01", realtime_end = "2025-01-02")
  }, envir = .GlobalEnv)
  testthat::expect_error(fetch_fred("UNRATE"), "unexpected vintage")
  assign("fred_request", function(endpoint, params = list()) {
    if (endpoint == "series") return(list(realtime_start = "2025-01-01", realtime_end = "2025-01-01",
      seriess = data.frame(frequency = "Monthly", title = "Test", units = "Index",
        seasonal_adjustment = "Seasonally Adjusted", last_updated = "2025-01-01")))
    list(count = 2L, observations = data.frame(date = "2024-01-01", value = "10"))
  }, envir = .GlobalEnv)
  testthat::expect_error(fetch_fred("UNRATE"), "incomplete")
})

testthat::test_that("transport failures cannot disclose a FRED credential in an error", {
  old <- Sys.getenv("FRED_API_KEY", unset = NA_character_)
  on.exit(if (is.na(old)) Sys.unsetenv("FRED_API_KEY") else Sys.setenv(FRED_API_KEY = old))
  Sys.setenv(FRED_API_KEY = "dummy-test-secret")
  testthat::local_mocked_bindings(req_perform = function(req) {
    stop("Request failed: https://api.stlouisfed.org/fred/series?api_key=dummy-test-secret")
  }, .package = "httr2")
  message <- tryCatch(fred_request("series", list(series_id = "UNRATE")),
    error = function(e) conditionMessage(e))
  testthat::expect_match(message, "could not be reached")
  testthat::expect_false(grepl("dummy-test-secret|api_key|https://", message))
})

testthat::test_that("HTTP diagnostics report safe worker details without credentials", {
  old <- Sys.getenv("FRED_API_KEY", unset = NA_character_)
  on.exit(if (is.na(old)) Sys.unsetenv("FRED_API_KEY") else Sys.setenv(FRED_API_KEY = old))
  Sys.setenv(FRED_API_KEY = "dummy-test-secret")
  testthat::local_mocked_bindings(
    req_perform = function(req) list(),
    resp_status = function(resp) 400L,
    .package = "httr2"
  )
  message <- tryCatch(fred_request("series/observations"), error = function(e) conditionMessage(e))
  testthat::expect_match(message, "endpoint=series/observations; HTTP=400")
  testthat::expect_match(message, "worker key matches 32 lowercase letters/digits=no")
  testthat::expect_match(message, paste0("worker date=", Sys.Date()))
  testthat::expect_false(grepl("dummy-test-secret|api_key|https://", message))
  Sys.setenv(FRED_API_KEY = paste(rep("a", 32), collapse = ""))
  message <- tryCatch(fred_request("series"), error = function(e) conditionMessage(e))
  testthat::expect_match(message, "endpoint=series; HTTP=400")
  testthat::expect_match(message, "worker key matches 32 lowercase letters/digits=yes")
  testthat::expect_false(grepl(paste(rep("a", 32), collapse = ""), message, fixed = TRUE))
  testthat::expect_match(fred_failure_diagnostic("untrusted-secret", 400L), "endpoint=other")
})
