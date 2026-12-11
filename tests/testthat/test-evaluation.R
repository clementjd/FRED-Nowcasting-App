testthat::test_that("holdout values never affect forecasts issued from the training origin", {
  x <- demo_snapshot(); root <- tempfile(); on.exit(unlink(root, recursive = TRUE))
  a <- new_run_spec(x, min(x$data$date), max(x$data$date), holdout = 6L,
    horizon = 4L, models = c("arima", "laplace"), seasonal = FALSE)
  b <- a
  n <- nrow(b$history)
  b$history$value[seq.int(n - 5L, n)] <- b$history$value[seq.int(n - 5L, n)] * 100
  r1 <- evaluate_experiment(a, root); r2 <- evaluate_experiment(b, root)
  testthat::expect_length(r1$failures, 0L)
  testthat::expect_length(r2$failures, 0L)
  testthat::expect_equal(r1$predictions, r2$predictions)
  testthat::expect_gt(r2$scores$MAE[r2$scores$model == "naive"], r1$scores$MAE[r1$scores$model == "naive"])
  testthat::expect_equal(max(r1$training$date), as.Date("1960-06-01"))
})

testthat::test_that("saved evaluation fits survive refitting and independent restoration", {
  x <- demo_snapshot(); root <- tempfile(); on.exit(unlink(root, recursive = TRUE))
  s <- new_run_spec(x, min(x$data$date), max(x$data$date), holdout = 4L,
    horizon = 3L, models = "arima")
  r <- evaluate_experiment(s, root)
  testthat::expect_length(r$failures, 0L)
  testthat::expect_setequal(names(r$fits), c("naive", "snaive", "drift", "arima"))
  original <- r$predictions
  restored <- load_experiment(r$id, root)
  for (id in names(restored$fits)) testthat::expect_equal(
    predict_model(restored$fits[[id]]), predict_model(r$fits[[id]]))
  final <- refit_experiment(restored, "arima", root, horizon = 8L)
  again <- load_experiment(r$id, root)
  testthat::expect_equal(again$predictions, original)
  testthat::expect_length(again$final_forecasts, 1L)
  f <- again$final_forecasts[[1]]
  testthat::expect_equal(f$fit$n_train, nrow(s$history))
  testthat::expect_equal(nrow(f$predictions), 8L)
  testthat::expect_equal(f$fit$horizon, 8L)
  testthat::expect_equal(again$spec$horizon, 3L)
  testthat::expect_equal(again$scores, r$scores)
  testthat::expect_true(all(f$predictions$date > max(s$history$date)))
  for (h in list(0, 61, 1.5, NA_real_, Inf, NULL)) {
    testthat::expect_error(refit_experiment(restored, "arima", root, horizon = h), "Forecast horizon")
  }
  testthat::expect_equal(nrow(list_experiments(root)), 1L)
  testthat::expect_error(load_experiment("../outside", root), "Invalid")
})

testthat::test_that("quarterly models honor the same forecast calendar", {
  d <- data.frame(date = seq(as.Date("2000-01-01"), by = "3 months", length.out = 48L),
    value = 100 + seq_len(48L) + rep(c(-3, 1, 5, -2), 12L) + sin(seq_len(48L) * 1.7))
  for (id in c("arima", "laplace")) {
    f <- fit_model(id, d, "Quarterly", 4L, seasonal = TRUE)
    p <- predict_model(f)
    testthat::expect_equal(p$date, future_dates(max(d$date), 4L, "Quarterly"))
    testthat::expect_true(all(is.finite(p$mean)))
  }
})

testthat::test_that("undefined scaling and baseline skill remain explicit", {
  x <- demo_snapshot(); x$data$value[] <- 100; x$raw <- x$data
  s <- new_run_spec(x, min(x$data$date), max(x$data$date), models = character())
  root <- tempfile(); on.exit(unlink(root, recursive = TRUE))
  r <- evaluate_experiment(s, root)
  testthat::expect_true(all(is.na(r$scores$MASE)))
  testthat::expect_true(all(is.na(r$scores$skill_vs_naive)))
  testthat::expect_equal(r$scores$MAE, rep(0, 3))
})

testthat::test_that("scores agree with a hand-calculated probabilistic example", {
  dates <- as.Date(c("2026-01-01", "2026-02-01"))
  pred <- data.frame(model = "naive", date = dates, mean = c(2, 2), median = c(2, 2),
    lo80 = c(1, 1), hi80 = c(3, 3), lo95 = c(0, 0), hi95 = c(4, 4))
  actual <- data.frame(date = dates, value = c(1, 3))
  score <- score_predictions(pred, actual, data.frame(value = 1:48), "Monthly")
  testthat::expect_equal(score$MAE, 1)
  testthat::expect_equal(score$RMSE, 1)
  testthat::expect_equal(score$MASE, 1 / 12)
  testthat::expect_equal(score$WIS, 0.32)
  testthat::expect_equal(score$coverage80, 1)
  testthat::expect_equal(score$width95, 4)
})

testthat::test_that("retired Prophet fits cannot enter a new evaluation or silently use another engine", {
  x <- demo_snapshot()
  testthat::expect_false("prophet" %in% names(model_labels))
  testthat::expect_error(new_run_spec(x, min(x$data$date), max(x$data$date), models = "prophet"), "Unknown forecasting method")
  testthat::expect_error(fit_model("prophet", x$data, "Monthly", 2L), "Prophet has been retired")
  old <- structure(list(id = "prophet"), class = "nowcast_fit")
  testthat::expect_error(predict_model(old), "Prophet has been retired")
  testthat::expect_error(refit_experiment(list(fits = list(prophet = old)), "prophet"), "Prophet has been retired")
})

testthat::test_that("archived Prophet tables retain their labels, scores and forecast plots", {
  x <- demo_snapshot(); root <- withr::local_tempdir()
  spec <- new_run_spec(x, min(x$data$date), max(x$data$date), holdout = 4L, models = character())
  run <- evaluate_experiment(spec, root)
  # A numeric-only archived fixture does not require the retired package or an
  # executable fitted engine. Viewing these tables must not invoke predict_model.
  archived <- run$predictions[run$predictions$model == "naive", , drop = FALSE]
  archived$model <- "prophet"
  run$predictions <- rbind(run$predictions, archived)
  old_score <- run$scores[run$scores$model == "naive", , drop = FALSE]
  old_score$model <- "prophet"
  run$scores <- rbind(run$scores, old_score)
  run$fits$prophet <- structure(list(id = "prophet", frequency = "Monthly"), class = "nowcast_fit")
  run$spec$models <- c(run$spec$models, "prophet")
  atomic_rds(run, file.path(root, run$id, "experiment.rds"))
  restored <- load_experiment(run$id, root)
  testthat::expect_equal(restored$scores, run$scores)
  testthat::expect_equal(restored$predictions, run$predictions)
  testthat::expect_identical(model_label("prophet"), "Prophet (archived)")
  chart <- ggplot2::ggplot_build(evaluation_plot(restored))
  testthat::expect_true(model_colour("prophet") %in% chart$data[[3L]]$colour)
  final <- list(fit = restored$fits$prophet, predictions = archived)
  forecast <- ggplot2::ggplot_build(forecast_plot(restored, final))
  testthat::expect_true(any(vapply(forecast$data, function(layer) any(layer$colour %in% lab_colors[["blue"]]), logical(1))))
})
