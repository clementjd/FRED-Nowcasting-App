fred_key_available <- function() {
  key <- Sys.getenv("FRED_API_KEY", unset = "")
  nzchar(key) && key != "your_fred_api_key_here"
}

# Temporary diagnostic: report only fixed labels and a key-format check.
fred_failure_diagnostic <- function(endpoint, status) {
  endpoint_label <- switch(endpoint, series = "series",
    `series/observations` = "series/observations", "other")
  key <- Sys.getenv("FRED_API_KEY", unset = "")
  format_ok <- grepl("^[a-z0-9]{32}$", key, perl = TRUE)
  paste0("Diagnostic: endpoint=", endpoint_label, "; HTTP=", status,
    "; worker date=", as.character(Sys.Date()),
    "; worker key matches 32 lowercase letters/digits=", if (format_ok) "yes" else "no", ".")
}

fred_request <- function(endpoint, params = list()) {
  if (!fred_key_available()) stop("Set FRED_API_KEY in your R environment, then restart the app.", call. = FALSE)
  req <- httr2::request(paste0("https://api.stlouisfed.org/fred/", endpoint))
  req <- do.call(httr2::req_url_query, c(list(req), params,
    list(api_key = Sys.getenv("FRED_API_KEY"), file_type = "json")))
  req <- httr2::req_timeout(req, 30)
  req <- httr2::req_retry(req, max_tries = 3, max_seconds = 35)
  req <- httr2::req_error(req, is_error = function(resp) FALSE)
  # Never surface request conditions or URLs: FRED puts its key in the query.
  resp <- tryCatch(httr2::req_perform(req), error = function(e) NULL)
  if (is.null(resp)) stop("FRED could not be reached. Check your connection and try again.", call. = FALSE)
  code <- httr2::resp_status(resp)
  if (code != 200L) stop(paste(switch(as.character(code),
    `400` = "FRED rejected the request. Check your API key and the series ID.",
    `429` = "FRED's request limit was reached. Please try again shortly.",
    paste0("FRED returned HTTP ", code, ". Please try again later.")),
    fred_failure_diagnostic(endpoint, code)), call. = FALSE)
  tryCatch(httr2::resp_body_json(resp, simplifyVector = TRUE),
    error = function(e) stop("FRED returned an unreadable response.", call. = FALSE))
}

fred_date <- function(x, label) {
  if (length(x) != 1L || is.na(x)) stop(label, " must be a valid date.", call. = FALSE)
  value <- as.character(x)
  date <- tryCatch(as.Date(value, format = "%Y-%m-%d"), error = function(e) as.Date(NA))
  if (is.na(date) || format(date, "%Y-%m-%d") != value) {
    stop(label, " must be a valid date in YYYY-MM-DD format.", call. = FALSE)
  }
  value
}

fetch_fred <- function(series_id, observation_start = "1900-01-01",
    observation_end = "9999-12-31", vintage_date = NULL) {
  if (!series_id %in% series_catalog()$id) stop("Choose a series from the curated catalog.", call. = FALSE)
  observation_start <- fred_date(observation_start, "Observation start")
  observation_end <- fred_date(observation_end, "Observation end")
  if (observation_start > observation_end) stop("Observation start must not be after observation end.", call. = FALSE)
  if (!is.null(vintage_date)) vintage_date <- fred_date(vintage_date, "Vintage date")
  meta_params <- list(series_id = series_id)
  if (!is.null(vintage_date)) {
    meta_params$realtime_start <- vintage_date
    meta_params$realtime_end <- vintage_date
  }
  response <- fred_request("series", meta_params)
  as_of <- fred_date(response$realtime_start, "FRED response vintage")
  if (!identical(as_of, fred_date(response$realtime_end, "FRED response vintage")) ||
      (!is.null(vintage_date) && !identical(as_of, vintage_date))) {
    stop("FRED returned an unexpected vintage; no experiment was run.", call. = FALSE)
  }
  meta <- response$seriess
  if (!is.data.frame(meta) || nrow(meta) != 1L) stop("FRED returned invalid series metadata.", call. = FALSE)
  frequency <- as.character(meta$frequency[[1]])
  periods_per_year(frequency)
  payload <- fred_request("series/observations", list(series_id = series_id,
    realtime_start = as_of, realtime_end = as_of, limit = 100000L,
    observation_start = observation_start, observation_end = observation_end))
  obs <- payload$observations
  if (!is.data.frame(obs) || !all(c("date", "value") %in% names(obs))) {
    stop("FRED returned no usable observations.", call. = FALSE)
  }
  raw <- data.frame(date = as.Date(obs$date), value = suppressWarnings(as.numeric(obs$value)))
  if (nrow(raw) != as.integer(payload$count)) stop("FRED response was incomplete; no experiment was run.", call. = FALSE)
  make_snapshot(raw, list(id = series_id, title = as.character(meta$title[[1]]),
    frequency = frequency, units = as.character(meta$units[[1]]),
    seasonal_adjustment = as.character(meta$seasonal_adjustment[[1]]),
    last_updated = as.character(meta$last_updated[[1]]), source = "FRED",
    as_of = as_of, vintage_mode = if (is.null(vintage_date)) "latest" else "specific",
    requested_vintage = vintage_date, observation_start = observation_start, observation_end = observation_end,
    vintage_policy = if (is.null(vintage_date)) "Latest vintage; not a real-time historical backtest" else
      "Selected vintage; not a real-time historical backtest",
    retrieved_at = format(Sys.time(), tz = "UTC", usetz = TRUE)))
}

demo_snapshot <- function() {
  make_snapshot(data.frame(date = seq(as.Date("1949-01-01"), by = "month", length.out = 144),
    value = as.numeric(datasets::AirPassengers)), list(id = "AIRPASSENGERS",
    title = "AirPassengers", frequency = "Monthly", units = "Thousands of passengers",
    seasonal_adjustment = "Not seasonally adjusted", source = "R datasets · offline demo",
    as_of = NA_character_, last_updated = "Frozen teaching dataset: 1949–1960",
    vintage_policy = "Offline demonstration data; not FRED",
    retrieved_at = format(Sys.time(), tz = "UTC", usetz = TRUE)))
}

make_snapshot <- function(raw, metadata) {
  raw <- raw[order(raw$date), , drop = FALSE]
  if (!nrow(raw) || anyNA(raw$date) || anyDuplicated(raw$date)) stop("Data must have unique, valid dates.", call. = FALSE)
  good <- which(is.finite(raw$value))
  if (!length(good)) stop("The series contains no finite observations.", call. = FALSE)
  data <- raw[seq.int(min(good), max(good)), , drop = FALSE]
  metadata$trimmed_missing <- nrow(raw) - nrow(data)
  list(data = data, raw = raw, metadata = metadata,
    hash = digest::digest(list(raw, metadata[c("id", "as_of", "source")]), algo = "sha256"))
}

# Window selection without the missing-value check, so imputation can repair gaps.
select_history_base <- function(snapshot, start, end) {
  data <- snapshot$data
  start <- as.Date(start); end <- as.Date(end)
  if (length(start) != 1L || length(end) != 1L || is.na(start) || is.na(end) || start > end) {
    stop("Choose a valid historical date range.", call. = FALSE)
  }
  data <- data[data$date >= start & data$date <= end, , drop = FALSE]
  if (!nrow(data)) stop("The selected window contains no observations.", call. = FALSE)
  step <- if (snapshot$metadata$frequency == "Monthly") "month" else "3 months"
  expected <- seq(min(data$date), max(data$date), by = step)
  if (!identical(as.numeric(expected), as.numeric(data$date))) stop("The selected history has missing periods or an irregular calendar.", call. = FALSE)
  rownames(data) <- NULL
  data
}

select_history <- function(snapshot, start, end) {
  data <- select_history_base(snapshot, start, end)
  if (any(!is.finite(data$value))) stop("The selected history contains missing values. Apply an imputation method in the app before evaluating.", call. = FALSE)
  data
}
