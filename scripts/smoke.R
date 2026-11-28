# Exercise all engines and native serialization without a FRED key or network.
local({
source("R/bootstrap.R")
snapshot <- demo_snapshot()
spec <- new_run_spec(snapshot, min(snapshot$data$date), max(snapshot$data$date))
root <- tempfile("nowcast-smoke-")
on.exit(unlink(root, recursive = TRUE))
run <- evaluate_experiment(spec, root)
if (length(run$failures)) stop(paste(names(run$failures), run$failures, collapse = "; "))
restored <- load_experiment(run$id, root)
for (id in names(restored$fits)) {
  stopifnot(isTRUE(all.equal(predict_model(run$fits[[id]]), predict_model(restored$fits[[id]]))))
}
run <- refit_experiment(restored, "arima", root)
stopifnot(length(load_experiment(run$id, root)$final_forecasts) == 1L)
print(run$scores)
cat("All models evaluated, restored, and predicted successfully. Final refit saved.\n")
})
