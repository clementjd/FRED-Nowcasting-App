# Multiple overlapping origins, all local engines, no credentials/network needed.
local({
  source('R/bootstrap.R')
  x <- demo_snapshot()
  spec <- new_run_spec(x, min(x$data$date), max(x$data$date), holdout = 12L,
    validation = 'expanding', initial = 120L, step = 6L)
  root <- tempfile('rolling-smoke-'); on.exit(unlink(root, recursive = TRUE))
  r <- evaluate_experiment(spec, root)
  stopifnot(!length(r$failures), all(r$scores$complete), length(r$slices) == 3L)
  restored <- load_experiment(r$id, root)
  for (sid in names(r$slices)) for (id in names(r$slices[[sid]]$fits))
    stopifnot(isTRUE(all.equal(predict_model(restored$slices[[sid]]$fits[[id]]), predict_model(r$slices[[sid]]$fits[[id]]))))
  original <- restored$predictions
  final <- refit_experiment(restored, 'arima', root, horizon = 6L)
  again <- load_experiment(r$id, root)
  stopifnot(identical(again$predictions, original), nrow(again$final_forecasts[[1]]$predictions) == 6L)
  print(r$scores[c('model','MAE','RMSE','WIS','successful_slices','failed_slices')])
  cat('Rolling evaluation, per-origin restoration, and independent final forecast passed.\n')
})
