rolling_spec <- function(x = demo_snapshot(), ...) {
  new_run_spec(x, min(x$data$date), max(x$data$date), models = character(),
    holdout = 6L, validation = "expanding", initial = 60L, step = 60L, ...)
}

testthat::test_that("expanding plans advance by X and keep exactly Y target dates", {
  x <- demo_snapshot()
  p <- expanding_slice_plan(x$data, 60, 12, 5, 12)
  testthat::expect_equal(p$n_train, seq(60L, 130L, 5L))
  testthat::expect_true(all(p$train_start == min(x$data$date)))
  testthat::expect_true(all(p$test_start > p$origin))
  testthat::expect_equal(utils::tail(p$test_end, 1), x$data$date[142])
  testthat::expect_true(all(p$n_test == 12))
  q <- data.frame(date = seq(as.Date('2000-01-01'), by = '3 months', length.out = 48), value = 1:48)
  qp <- expanding_slice_plan(q, 12, 4, 3, 4)
  testthat::expect_equal(qp$n_train, seq(12L, 42L, 3L))
  testthat::expect_error(expanding_slice_plan(x$data, 35, 12, 3, 12), 'at least 36')
  testthat::expect_error(expanding_slice_plan(x$data, 140, 12, 3, 12), 'must fit')
  testthat::expect_error(expanding_slice_plan(x$data, 60, 12, 0, 12), 'positive integer')
  testthat::expect_error(expanding_slice_plan(x$data, 36, 1, 1, 12), '100 slices')
})

testthat::test_that("imputation and predictions at an origin never see later observations", {
  x <- demo_snapshot(); x$data$value[60] <- NA_real_
  s <- rolling_spec(x, imputation = list(method = 'linear'))
  testthat::expect_true(is.na(s$history$value[60]))
  altered <- s; altered$history$value[61:144] <- altered$history$value[61:144] * 100
  root <- withr::local_tempdir()
  a <- evaluate_experiment(s, root); b <- evaluate_experiment(altered, root)
  fields <- c('model', 'date', 'point', 'lo80', 'hi80')
  testthat::expect_equal(a$slices[[1]]$predictions[fields], b$slices[[1]]$predictions[fields])
  testthat::expect_equal(a$slices[[1]]$training$value[60], x$data$value[59])
  testthat::expect_equal(a$slices[[1]]$imputation$values, b$slices[[1]]$imputation$values)
  testthat::expect_gt(b$slice_scores$MAE[1], a$slice_scores$MAE[1])
  testthat::expect_equal(max(a$slices[[1]]$training$date), a$spec$slice_plan$origin[1])
})

testthat::test_that("missing holdout observations are not used as synthetic truth", {
  x <- demo_snapshot(); x$data$value[62] <- NA_real_
  s <- rolling_spec(x, imputation = list(method = 'locf'))
  root <- withr::local_tempdir(); r <- evaluate_experiment(s, root)
  p <- r$predictions[r$predictions$model == 'naive', ]
  testthat::expect_equal(nrow(p), 12L)
  testthat::expect_equal(sum(is.na(p$actual)), 1L)
  testthat::expect_equal(r$scores$n_test[r$scores$model == 'naive'], 11L)
  testthat::expect_equal(r$horizon_scores$n_test[r$horizon_scores$model == 'naive' & r$horizon_scores$step == 2], 1L)
  r <- refit_experiment(r, 'naive', root, horizon = 3L)
  f <- r$final_forecasts[[1]]
  testthat::expect_true(all(is.finite(f$training$value)))
  testthat::expect_equal(f$imputation$dates, x$data$date[62])
})

testthat::test_that("pooled RMSE, WIS, and paired skill agree with known answers", {
  d <- data.frame(date = as.Date(c('2000-01-01','2000-02-01')), value = c(0,0))
  predictions <- lapply(c('naive','arima'), function(id) do.call(rbind, lapply(1:2, function(i) {
    errors <- if (id == 'naive') c(3,3) else rep(if (i == 1) 1 else 4, 2)
    p <- data.frame(model=id, origin=as.Date('1999-12-01'), date=d$date, step=1:2,
      mean=errors, median=errors, point=errors, point_statistic='median',
      lo80=errors-1, hi80=errors+1, lo95=errors-2, hi95=errors+2)
    slice_prediction_losses(p, d, data.frame(value=1:48), 'Monthly', paste0('s',i))
  })))
  predictions <- do.call(rbind, predictions)
  fits <- rep(list(list(naive=list(fit_seconds=1), arima=list(fit_seconds=1))), 2)
  scores <- summarize_slice_predictions(predictions, c('naive','arima'), 2L, data.frame(), fits)
  a <- scores[scores$model == 'arima', ]
  testthat::expect_equal(a$MAE, 2.5)
  testthat::expect_equal(a$RMSE, sqrt(8.5))
  testthat::expect_equal(a$WIS, 2.5 - 8/15)
  testthat::expect_equal(a$skill_vs_naive, 1 - 2.5/3)
  testthat::expect_equal(a$paired_n, 4L)
})

testthat::test_that("failures stay visible and partial methods cannot win a complete leaderboard", {
  original <- fit_model
  target <- environment(evaluate_slices)
  withr::defer(assign('fit_model', original, envir = target))
  assign('fit_model', function(model_id, data, ...) {
    if (model_id == 'arima') {
      if (nrow(data) > 60) stop('deliberate fit failure')
      fit <- original('naive', data, ...); fit$id <- 'arima'; return(fit)
    }
    original(model_id, data, ...)
  }, envir = target)
  s <- rolling_spec(); s$models <- c(s$models, 'arima')
  events <- list()
  root <- withr::local_tempdir(); r <- evaluate_experiment(s, root,
    progress = function(value) events[[length(events) + 1L]] <<- value)
  finished <- Filter(function(e) e$stage == "finished", events)
  testthat::expect_equal(vapply(finished, `[[`, integer(1), "completed"), 1:8)
  testthat::expect_equal(vapply(finished, `[[`, integer(1), "origin"), rep(1:2, each = 4L))
  testthat::expect_true(all(vapply(events, function(e) e$total == 8L && e$unit == "model fits", logical(1))))
  testthat::expect_equal(tail(events, 1)[[1]]$failed, 1L)
  a <- r$scores[r$scores$model == 'arima', ]
  testthat::expect_false(a$complete)
  testthat::expect_equal(a$successful_slices, 1L)
  testthat::expect_equal(a$failed_slices, 1L)
  testthat::expect_equal(r$slice_failures$error, 'deliberate fit failure')
  testthat::expect_equal(utils::tail(r$scores$model, 1), 'arima')
  restored <- load_experiment(r$id, root)
  testthat::expect_equal(predict_model(restored$slices[[1]]$fits$arima), predict_model(r$slices[[1]]$fits$arima))
  testthat::expect_equal(restored$slice_scores, r$slice_scores)
  testthat::expect_equal(evaluation_slice(restored, 'slice-002')$failures$arima, 'deliberate fit failure')
  for (file in c('slice_plan.csv','slice_scores.csv','horizon_scores.csv','slice_failures.csv'))
    testthat::expect_true(file.exists(file.path(root,r$id,file)))
})
