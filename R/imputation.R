# Deliberate handling of interior missing values.
# Nothing here runs silently: every imputation returns a structured log that is
# stored with the experiment so a saved run records exactly how its data was repaired.

imputation_methods <- function() {
  list(
    locf = list(
      label = "Last observation carried forward (LOCF)",
      description = paste(
        "Each missing value is filled with the most recent observed value.",
        "Simple and transparent, but it understates variation and can create",
        "flat segments. Reasonable when a value is believed to persist until",
        "it is next measured. Trailing gaps extend the last observation;",
        "leading gaps use the first observation."
      )
    ),
    linear = list(
      label = "Linear interpolation",
      description = paste(
        "Missing values are placed on the straight line between the nearest",
        "observed values on either side. Smooth and unbiased for slowly moving",
        "series, but it ignores seasonality and any curvature between the",
        "endpoints. Leading and trailing gaps are extended with the nearest",
        "observed value, since a line needs two points."
      )
    ),
    structural = list(
      label = "Structural time-series (Kalman smoothing)",
      description = paste(
        "A local-level plus seasonal state-space model is fitted to the observed",
        "data and missing values are replaced by their model-based smoothed",
        "estimates (via StructTS and KalmanSmooth). Respects trend and seasonality,",
        "but assumes the fitted model is a reasonable description of the series;",
        "long gaps are filled mostly by the model's seasonal pattern. Leading and",
        "trailing gaps follow the model's smoothed estimate."
      )
    )
  )
}

# Dates of missing observations inside the selected window only.
find_gaps <- function(data, start, end) {
  start <- as.Date(start); end <- as.Date(end)
  if (length(start) != 1L || length(end) != 1L || is.na(start) || is.na(end) || start > end) {
    stop("Choose a valid historical date range.", call. = FALSE)
  }
  window <- data[data$date >= start & data$date <= end, , drop = FALSE]
  data.frame(date = window$date[!is.finite(window$value)])
}

# Fill interior NAs. Returns the completed data, the imputed values, and a log.
impute_missing <- function(data, method) {
  methods <- imputation_methods()
  if (!method %in% names(methods)) stop("Unknown imputation method.", call. = FALSE)
  missing_idx <- which(!is.finite(data$value))
  if (!length(missing_idx)) stop("No missing values to impute.", call. = FALSE)

  value <- data$value
  n <- length(value)
  observed <- which(is.finite(value))

  filled <- switch(method,
    locf = {
      # Nearest previous observation; leading gaps take the first observation.
      out <- value
      last <- NA_real_
      for (i in seq_len(n)) {
        if (is.finite(value[[i]])) last <- value[[i]] else if (is.finite(last)) out[[i]] <- last
      }
      if (any(!is.finite(out))) out[!is.finite(out)] <- value[observed[1L]]
      out
    },
    linear = {
      out <- value
      out[missing_idx] <- stats::approx(observed, value[observed],
        xout = missing_idx, rule = 2L)$y
      out
    },
    structural = {
      frequency <- if (inherits(data$date, "Date")) {
        d <- as.numeric(diff(data$date))
        if (stats::median(d) < 40) 12 else 4
      } else 1
      ts_values <- stats::ts(value, frequency = frequency)
      fit <- tryCatch(stats::StructTS(ts_values), error = function(e)
        stop("The structural model could not be fitted to this series: ",
          conditionMessage(e), call. = FALSE))
      sm <- stats::KalmanSmooth(ts_values, fit$model)$smooth
      # State order in a BSM is level, slope (if fitted), then seasonal; the
      # smoothed signal is their sum. Dimnames are not always present, so
      # match against the model's state names, falling back to column order.
      states <- colnames(sm)
      if (is.null(states)) states <- c("level", "trend", "sea")[seq_len(ncol(sm))]
      keep <- states %in% c("level", "sea")
      as.numeric(sm[, keep, drop = FALSE] %*% rep(1, sum(keep)))
    }
  )

  data$value <- filled
  imputed <- data.frame(date = data$date[missing_idx], value = filled[missing_idx])
  log <- list(
    method = method,
    method_label = methods[[method]]$label,
    description = methods[[method]]$description,
    n = length(missing_idx),
    dates = imputed$date,
    values = imputed$value,
    applied_at = format(Sys.time(), tz = "UTC", usetz = TRUE)
  )
  list(data = data, imputed = imputed, log = log)
}

imputation_log_lines <- function(log) {
  c(paste0("Method: ", log$method_label),
    paste0("Imputed ", log$n, " value(s) at ", log$applied_at, ":"),
    paste0("  ", format(log$dates), " -> ", formatC(log$values, format = "f", digits = 4)))
}
