gappy_snapshot <- function() {
  x <- demo_snapshot()
  x$data$value[c(30, 50, 51)] <- NA_real_
  x
}

testthat::test_that("find_gaps is scoped to the selected window", {
  x <- gappy_snapshot()
  start <- min(x$data$date); end <- max(x$data$date)
  testthat::expect_equal(nrow(find_gaps(x$data, start, end)), 3L)
  # A window that starts after the gaps sees none.
  late <- x$data$date[60]
  testthat::expect_equal(nrow(find_gaps(x$data, late, end)), 0L)
  testthat::expect_error(find_gaps(x$data, end, start), "date range")
})

testthat::test_that("every method fills all gaps and leaves observations untouched", {
  x <- gappy_snapshot()
  window <- select_history_base(x, min(x$data$date), max(x$data$date))
  for (method in names(imputation_methods())) {
    result <- impute_missing(window, method)
    testthat::expect_true(all(is.finite(result$data$value)), label = method)
    observed <- is.finite(window$value)
    testthat::expect_equal(result$data$value[observed], window$value[observed], label = method)
    testthat::expect_equal(nrow(result$imputed), 3L, label = method)
    testthat::expect_equal(result$log$n, 3L, label = method)
    testthat::expect_identical(result$log$dates, window$date[!observed], label = method)
  }
})

testthat::test_that("locf carries the previous observation forward", {
  x <- gappy_snapshot()
  window <- select_history_base(x, min(x$data$date), max(x$data$date))
  result <- impute_missing(window, "locf")
  testthat::expect_equal(result$data$value[50], window$value[49])
  testthat::expect_equal(result$data$value[51], window$value[49])
})

testthat::test_that("linear interpolation matches approx()", {
  x <- gappy_snapshot()
  window <- select_history_base(x, min(x$data$date), max(x$data$date))
  result <- impute_missing(window, "linear")
  observed <- which(is.finite(window$value))
  expected <- stats::approx(observed, window$value[observed], xout = c(30, 50, 51), rule = 2L)$y
  testthat::expect_equal(result$data$value[c(30, 50, 51)], expected)
  # A single gap one step in is the average of its two neighbours.
  testthat::expect_equal(result$data$value[30], mean(window$value[c(29, 31)]))
})

testthat::test_that("structural smoothing fills seasonal demo data", {
  x <- gappy_snapshot()
  window <- select_history_base(x, min(x$data$date), max(x$data$date))
  result <- impute_missing(window, "structural")
  testthat::expect_true(all(is.finite(result$data$value)))
  # Model-based fill should sit in a plausible range for this series.
  testthat::expect_true(all(result$imputed$value > 0))
  testthat::expect_true(all(result$imputed$value < max(window$value, na.rm = TRUE) * 2))
})

testthat::test_that("leading and trailing gaps are extended with nearest values", {
  x <- demo_snapshot()
  x$data$value[c(1, 2, 144)] <- NA_real_
  window <- select_history_base(x, min(x$data$date), max(x$data$date))
  locf <- impute_missing(window, "locf")
  testthat::expect_equal(locf$data$value[1:2], rep(window$value[3], 2))
  testthat::expect_equal(locf$data$value[144], window$value[143])
  linear <- impute_missing(window, "linear")
  testthat::expect_equal(linear$data$value[144], window$value[143])
})

testthat::test_that("imputation refuses unknown methods and complete data", {
  x <- gappy_snapshot()
  window <- select_history_base(x, min(x$data$date), max(x$data$date))
  testthat::expect_error(impute_missing(window, "magic"), "Unknown imputation method")
  complete <- select_history_base(demo_snapshot(), min(demo_snapshot()$data$date), max(demo_snapshot()$data$date))
  testthat::expect_error(impute_missing(complete, "locf"), "No missing values")
})

testthat::test_that("new_run_spec records the imputation and still rejects unknown methods", {
  x <- gappy_snapshot()
  start <- min(x$data$date); end <- max(x$data$date)
  window <- select_history_base(x, start, end)
  log <- impute_missing(window, "linear")$log
  spec <- new_run_spec(x, start, end, imputation = list(method = "linear", log = log))
  testthat::expect_identical(spec$imputation$method, "linear")
  testthat::expect_true(all(is.finite(spec$history$value)))
  testthat::expect_error(new_run_spec(x, start, end, imputation = list(method = "magic")),
    "Unknown imputation method")
  # Without imputation, gaps still hard-error.
  testthat::expect_error(new_run_spec(x, start, end), "missing values")
})

testthat::test_that("the saved manifest records how imputation was done", {
  x <- gappy_snapshot()
  start <- min(x$data$date); end <- max(x$data$date)
  window <- select_history_base(x, start, end)
  log <- impute_missing(window, "locf")$log
  spec <- new_run_spec(x, start, end, holdout = 12L, horizon = 12L,
    models = "naive", imputation = list(method = "locf", log = log))
  storage <- withr::local_tempdir()
  run <- evaluate_experiment(spec, storage)
  manifest <- jsonlite::read_json(file.path(storage, run$id, "manifest.json"), simplifyVector = TRUE)
  testthat::expect_identical(manifest$imputation$method, "locf")
  testthat::expect_equal(manifest$imputation$n, 3L)
  testthat::expect_equal(length(manifest$imputation$dates), 3L)
  imputation_csv <- utils::read.csv(file.path(storage, run$id, "imputation.csv"))
  testthat::expect_equal(nrow(imputation_csv), 3L)
  testthat::expect_true(all(imputation_csv$method == "locf"))
})
