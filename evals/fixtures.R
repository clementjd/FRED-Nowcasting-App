# Frozen public/synthetic inputs. No FRED/Modal request or model fit is needed.
chat_eval_context <- function(name) {
  x <- demo_snapshot()
  if (name == "missing") {
    x <- make_snapshot(data.frame(date = seq(as.Date("2020-01-01"), by = "month", length.out = 12),
      value = c(10, NA, 12, 0, 14, 15, 16, 17, 18, 19, 20, 21)),
      list(id = "SYNTHETIC", title = "Synthetic teaching series", source = "Frozen synthetic fixture",
        frequency = "Monthly", units = "Index", as_of = "2020-12-31", vintage_policy = "Frozen synthetic fixture"))
  }
  start <- if (name == "window") as.Date("1949-01-01") else min(x$data$date)
  end <- if (name == "window") as.Date("1949-12-01") else max(x$data$date)
  run <- NULL
  if (name == "scores") {
    run <- list(id = "frozen-evaluation", spec = list(snapshot = x, history = x$data,
      validation = "expanding", point_statistic = "median", score_intervals = 80L,
      protocol = "Frozen teaching evaluation; pooled observed origin/lead pairs."),
      scores = data.frame(model = c("arima", "naive"), MAE = c(2, 3), RMSE = c(2.5, 4),
        skill_vs_naive = c(1/3, 0), successful_slices = c(3L, 3L), failed_slices = c(0L, 0L)),
      failures = list(), final_forecasts = list())
  }
  analysis_context(x, start, end, run)
}

# Reference calculations deliberately do not call analysis_summary/changes or
# another app measure. Definitions are independently executable and auditable.
chat_eval_reference <- function(context, kind) {
  d <- context$observations
  if (kind %in% c("latest", "window")) {
    i <- max(which(is.finite(d$value)))
    return(list(value = d$value[i], date = as.character(d$date[i]), units = context$metadata$units))
  }
  if (kind %in% c("mom", "followup", "yoy")) {
    k <- if (kind == "yoy") 12L else 1L
    i <- nrow(d)
    return(list(value = d$value[i] - d$value[i-k], date = as.character(d$date[i]),
      previous_date = as.character(d$date[i-k]), units = context$metadata$units, lag = k))
  }
  if (kind == "missing") return(list(value = sum(!is.finite(d$value)), observed = sum(is.finite(d$value))))
  if (kind == "scores") {
    s <- context$evaluation$scores
    i <- which.min(s$MAE)
    return(list(model = s$model[i], value = s$MAE[i], naive_mae = s$MAE[s$model == "naive"]))
  }
  list()
}
