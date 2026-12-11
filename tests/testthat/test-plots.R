test_that("plot styling retains missing observations and prediction conventions", {
  x <- demo_snapshot()
  x$data$value[10] <- NA_real_
  built <- ggplot2::ggplot_build(history_plot(x))
  expect_equal(built$data[[1L]]$y, x$data$value)
  expect_true(is.na(built$data[[1L]]$y[10]))

  x <- demo_snapshot()
  fit <- fit_model("naive", x$data, "Monthly", 3L)
  pred <- predict_model(fit)
  run <- list(spec = list(history = x$data))
  final <- list(fit = fit, training = x$data, predictions = pred)
  built <- ggplot2::ggplot_build(forecast_plot(run, final))
  expect_equal(built$data[[1L]]$ymin, pred$lo95)
  expect_equal(built$data[[2L]]$ymax, pred$hi80)
  expect_equal(built$data[[4L]]$y, pred$point)
  expect_identical(final$predictions, pred)

  # Chronos-like interval availability and archived mean forecasts stay distinct.
  final$predictions$lo95 <- final$predictions$hi95 <- NA_real_
  final$predictions$point <- final$predictions$mean
  final$predictions$point_statistic <- "mean"
  built <- ggplot2::ggplot_build(forecast_plot(run, final))
  expect_length(built$data, 4L)
  expect_equal(built$data[[1L]]$ymin, pred$lo80)
  expect_equal(built$data[[3L]]$y, pred$mean)
})

test_that("method identities remain distinct and plotly can render line patterns", {
  ids <- c(names(model_labels), "prophet")
  expect_false(anyNA(model_colour(ids)))
  expect_false(anyNA(model_linetype(ids)))
  expect_length(unique(model_colour(names(model_labels))), length(model_labels))
  expect_length(unique(model_linetype(names(model_labels))), length(model_labels))
  expect_match(model_label("prophet"), "archived", fixed = TRUE)

  x <- demo_snapshot()
  training <- utils::head(x$data, 48L)
  pred <- predict_model(fit_model("naive", training, "Monthly", 3L))
  second <- pred; second$model <- "arima"
  run <- list(spec = list(history = x$data, holdout = 3L), training = training,
    predictions = rbind(pred, second))
  plotted <- evaluation_plot(run, c("naive", "arima"))
  built <- ggplot2::ggplot_build(plotted)
  expect_equal(sort(built$data[[3L]]$y), sort(run$predictions$point))
  expect_length(unique(built$data[[3L]]$linetype), 2L)
  expect_s3_class(plotly::ggplotly(plotted), "plotly")
})
