chronos_fixture <- function(values = seq_len(48), horizon = 3L) {
  quantiles <- stats::setNames(lapply(seq(0.1, 0.9, 0.1), function(q)
    as.list(rep(utils::tail(values, 1) + (q - 0.5) * 10, horizon))), sprintf("%.1f", seq(0.1, 0.9, 0.1)))
  body <- list(schema_version = 1L, service_version = "test-fixture", request_id = "fixture-request",
    input_sha256 = paste(rep("a", 64), collapse = ""), model_id = chronos_model_id,
    model_revision = chronos_model_revision, horizon = as.integer(horizon),
    quantile_levels = as.list(seq(0.1, 0.9, 0.1)), supported_interval_levels = list(80L),
    inference_seconds = 0.1, runtime = list(device = "cpu"),
    results = list(list(id = "target", context_length = as.integer(length(values)),
      steps = as.list(seq_len(horizon)), point = quantiles[["0.5"]], point_statistic = "median",
      quantiles = quantiles, intervals = list(`80` = list(lower = quantiles[["0.1"]], upper = quantiles[["0.9"]])),
      rearranged_steps = 0L)))
  jsonlite::fromJSON(jsonlite::toJSON(body, auto_unbox = TRUE, digits = NA), simplifyVector = FALSE)
}

mock_chronos <- function(env = parent.frame()) {
  withr::local_envvar(c(CHRONOS_SERVICE_URL = "https://fixture.modal.run",
    MODAL_KEY = "dummy-token", MODAL_SECRET = "dummy-secret"), .local_envir = env)
  httr2::local_mocked_responses(function(req) {
    input <- req$body$data
    values <- unlist(input$series[[1]]$values)
    body <- chronos_fixture(values, input$horizon)
    httr2::response(status_code = 200L, headers = list(`content-type` = "application/json"),
      body = charToRaw(jsonlite::toJSON(body, auto_unbox = TRUE, digits = NA)))
  }, env = env)
}

testthat::test_that("Chronos preserves the service's native uncertainty and median", {
  mock_chronos()
  data <- utils::head(demo_snapshot()$data, 48L)
  fit <- fit_model("chronos", data, "Monthly", 3L)
  pred <- predict_model(fit)
  testthat::expect_true(all(is.na(pred$mean)))
  testthat::expect_true(all(is.na(pred$lo95) & is.na(pred$hi95)))
  testthat::expect_equal(pred$point, rep(utils::tail(data$value, 1), 3))
  testthat::expect_equal(pred$median, pred$point)
  testthat::expect_equal(pred$lo80, pred$point - 4)
  testthat::expect_equal(pred$hi80, pred$point + 4)
  testthat::expect_equal(pred$date, future_dates(max(data$date), 3L, "Monthly"))
  testthat::expect_equal(fit$engine$response$model_revision, chronos_model_revision)
  testthat::expect_error(predict_model(fit, 4L), "new request")
})

testthat::test_that("a one-period response and quarterly calendar work", {
  mock_chronos()
  data <- data.frame(date = seq(as.Date("2000-01-01"), by = "3 months", length.out = 16), value = seq_len(16))
  pred <- predict_model(fit_model("chronos", data, "Quarterly", 1L))
  testthat::expect_equal(nrow(pred), 1L)
  testthat::expect_equal(pred$date, as.Date("2004-01-01"))
})

testthat::test_that("invalid and mismatched service responses are rejected", {
  body <- chronos_fixture()
  testthat::expect_silent(validate_chronos_response(body, 3L, 48L))
  variants <- list()
  x <- body; x$model_revision <- "different"; variants[[1]] <- x
  x <- body; x$results[[1]]$point <- list(1); variants[[2]] <- x
  x <- body; x$results[[1]]$context_length <- 47L; variants[[3]] <- x
  x <- body; x$results[[1]]$quantiles[["0.1"]] <- as.list(rep(1000, 3)); variants[[4]] <- x
  x <- body; x$results[[1]]$point_statistic <- "mean"; variants[[5]] <- x
  x <- body; x$results[[1]]$intervals[["95"]] <- x$results[[1]]$intervals[["80"]]; variants[[6]] <- x
  for (item in variants) testthat::expect_error(validate_chronos_response(item, 3L, 48L), "pinned forecasting contract")
})

testthat::test_that("context and credentials fail before any network call", {
  withr::local_envvar(c(CHRONOS_SERVICE_URL = "https://fixture.modal.run", MODAL_KEY = "", MODAL_SECRET = ""))
  data <- demo_snapshot()$data
  testthat::expect_false(chronos_configured())
  testthat::expect_error(fit_model("chronos", data, "Monthly", 3L), "Configure CHRONOS")
  testthat::expect_error(validate_chronos_input(data[rep(1, 2049), ], 3L), "2,048")
  testthat::expect_error(validate_chronos_input(data, 65L), "64 periods")
  withr::local_envvar(c(CHRONOS_SERVICE_URL = "http://other.example/forecast", MODAL_KEY = "dummy", MODAL_SECRET = "dummy"))
  testthat::expect_error(chronos_configuration(), "HTTPS Modal base URL")
})

testthat::test_that("transport errors and HTTP errors never reveal credentials", {
  withr::local_envvar(c(CHRONOS_SERVICE_URL = "https://fixture.modal.run", MODAL_KEY = "dummy-token", MODAL_SECRET = "dummy-secret"))
  data <- demo_snapshot()$data
  for (code in c(302L, 401L, 403L, 429L, 500L)) {
    httr2::local_mocked_responses(list(httr2::response(status_code = code,
      body = charToRaw("dummy-secret echoed by a bad proxy"))))
    message <- tryCatch(chronos_request(data, 3L), error = function(e) conditionMessage(e))
    testthat::expect_false(grepl("dummy-secret|dummy-token", message))
    testthat::expect_true(is.character(message))
  }
})

testthat::test_that("requests redact authentication, forbid redirects, and retain numeric precision", {
  withr::local_envvar(c(CHRONOS_SERVICE_URL = "https://fixture.modal.run", MODAL_KEY = "dummy-token", MODAL_SECRET = "dummy-secret"))
  data <- utils::head(demo_snapshot()$data, 48L); data$value[1] <- 0.1234567891234567
  captured <- NULL
  httr2::local_mocked_responses(function(req) {
    captured <<- req
    body <- chronos_fixture(data$value, 3L)
    httr2::response(headers = list(`content-type` = "application/json"),
      body = charToRaw(jsonlite::toJSON(body, auto_unbox = TRUE, digits = NA)))
  })
  chronos_request(data, 3L)
  sent <- captured$body$data
  testthat::expect_equal(unlist(sent$series[[1]]$values), data$value, tolerance = 1e-15)
  testthat::expect_false(captured$options$followlocation)
  printed <- paste(capture.output(print(captured)), collapse = "\n")
  testthat::expect_false(grepl("dummy-secret|dummy-token", printed))
})

testthat::test_that("all new comparisons share median forecasts and the same WIS intervals", {
  mock_chronos()
  x <- demo_snapshot(); root <- tempfile(); on.exit(unlink(root, recursive = TRUE))
  spec <- new_run_spec(x, min(x$data$date), max(x$data$date), holdout = 3L,
    horizon = 4L, models = c("arima", "chronos"))
  run <- evaluate_experiment(spec, root)
  testthat::expect_length(run$failures, 0L)
  testthat::expect_true(all(run$scores$point_statistic == "median"))
  testthat::expect_true(all(run$scores$WIS_intervals == "80%"))
  testthat::expect_true(is.na(run$scores$coverage95[run$scores$model == "chronos"]))
  testthat::expect_true(is.finite(run$scores$WIS[run$scores$model == "chronos"]))
  before <- run$predictions
  run <- refit_experiment(run, "chronos", root, horizon = 5L)
  older <- run$final_forecasts[[1]]
  older$id <- "forecast-zzzz"
  older$created_at <- "2020-01-01 00:00:00 UTC"
  older$fit <- run$fits$naive
  save_final_forecast(run$id, older, root)
  restored <- load_experiment(run$id, root)
  testthat::expect_equal(restored$predictions, before)
  testthat::expect_equal(restored$final_forecasts[[length(restored$final_forecasts)]]$fit$n_train, nrow(spec$history))
  testthat::expect_equal(restored$final_forecasts[[length(restored$final_forecasts)]]$fit$id, "chronos")
  testthat::expect_equal(nrow(restored$final_forecasts[[length(restored$final_forecasts)]]$predictions), 5L)
  testthat::expect_equal(restored$spec$horizon, 4L)
  withr::local_envvar(c(CHRONOS_SERVICE_URL = "", MODAL_KEY = "", MODAL_SECRET = ""))
  testthat::expect_equal(predict_model(restored$fits$chronos), predict_model(run$fits$chronos))
  serialized <- rawToChar(serialize(restored$fits$chronos, NULL, ascii = TRUE))
  testthat::expect_false(grepl("dummy-token|dummy-secret|fixture.modal.run", serialized))
  manifest <- jsonlite::read_json(file.path(root, run$id, "manifest.json"))
  testthat::expect_equal(manifest$chronos$model_revision, chronos_model_revision)
})

testthat::test_that("the shared 80% WIS agrees with a hand calculation", {
  pred <- data.frame(model = "chronos", date = as.Date(c("2026-01-01", "2026-02-01")),
    point = c(2, 2), point_statistic = "median", mean = NA_real_, median = c(2, 2),
    lo80 = c(1, 1), hi80 = c(3, 3), lo95 = NA_real_, hi95 = NA_real_)
  actual <- data.frame(date = pred$date, value = c(1, 3))
  score <- score_predictions(pred, actual, data.frame(value = 1:48), "Monthly", interval_levels = 80L)
  testthat::expect_equal(score$WIS, 0.7 / 1.5)
  testthat::expect_equal(score$MAE, 1)
  testthat::expect_true(is.na(score$coverage95))
  testthat::expect_error(score_predictions(pred, actual, data.frame(value = 1:48), "Monthly"), "unavailable")
})

testthat::test_that("legacy predictions and scores retain their mean convention", {
  old <- data.frame(model = "prophet", date = as.Date(c("2026-01-01", "2026-02-01")),
    mean = c(3, 3), median = c(2, 2), lo80 = c(1, 1), hi80 = c(4, 4), lo95 = c(0, 0), hi95 = c(5, 5))
  score <- score_predictions(old, data.frame(date = old$date, value = c(1, 3)), data.frame(value = 1:48), "Monthly")
  testthat::expect_equal(score$RMSE, sqrt(2))
  testthat::expect_equal(score$point_statistic, "mean")
  testthat::expect_equal(score$WIS_intervals, "80%+95%")
  testthat::expect_equal(normalize_predictions(old)$point, old$mean)
})

testthat::test_that("rolling Chronos preserves each origin's response and refreshes on full history", {
  mock_chronos()
  x <- demo_snapshot(); root <- withr::local_tempdir()
  s <- new_run_spec(x, min(x$data$date), max(x$data$date), models = 'chronos', holdout = 6L,
    validation = 'expanding', initial = 60L, step = 60L)
  r <- evaluate_experiment(s, root)
  testthat::expect_length(r$failures, 0L)
  testthat::expect_equal(vapply(r$slices, function(x) x$fits$chronos$n_train, integer(1)), c('slice-001'=60L,'slice-002'=120L))
  restored <- load_experiment(r$id, root)
  withr::local_envvar(c(CHRONOS_SERVICE_URL='', MODAL_KEY='', MODAL_SECRET=''))
  for (sid in names(r$slices)) testthat::expect_equal(predict_model(restored$slices[[sid]]$fits$chronos), predict_model(r$slices[[sid]]$fits$chronos))
  testthat::expect_true(all(is.na(r$predictions$lo95[r$predictions$model == 'chronos'])))
})
