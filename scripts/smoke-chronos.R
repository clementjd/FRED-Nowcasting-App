# Optional live integration check: uses the authenticated deployed Modal service.
# Reads credentials from the launching environment/.Renviron, never from args.
local({
source("R/bootstrap.R")
chronos_configuration()
snapshot <- demo_snapshot()
spec <- new_run_spec(snapshot, min(snapshot$data$date), max(snapshot$data$date),
  models = c("arima", "prophet", "laplace", "chronos"))
root <- tempfile("chronos-integration-"); on.exit(unlink(root, recursive = TRUE))
run <- evaluate_experiment(spec, root)
if (length(run$failures)) stop(paste(names(run$failures), run$failures, collapse = "; "))
stopifnot(length(run$fits) == 7L, all(run$scores$point_statistic == "median"),
  all(run$scores$WIS_intervals == "80%"))
saved <- load_experiment(run$id, root)
stopifnot(isTRUE(all.equal(predict_model(run$fits$chronos), predict_model(saved$fits$chronos))))
run <- refit_experiment(saved, "chronos", root)
final <- run$final_forecasts[[1]]
stopifnot(final$fit$n_train == nrow(spec$history), all(is.na(final$predictions$mean)),
  all(is.na(final$predictions$lo95)), all(final$predictions$date > max(spec$history$date)))
print(run$scores[c("model", "point_statistic", "MAE", "WIS", "WIS_intervals")])
cat("Live Chronos evaluation, full-history refresh, and saved-model replay passed.\n")
})
