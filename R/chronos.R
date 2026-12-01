# Only this adapter touches credentials. Fits store the JSON result, never an
# httr2 request/response object, environment variables, or authentication headers.
chronos_model_id <- "amazon/chronos-bolt-small"
chronos_model_revision <- "772f3d25d38aec6d914c8949dab4462e2d46f5d8"

chronos_configuration <- function() {
  url <- sub("/+$", "", trimws(Sys.getenv("CHRONOS_SERVICE_URL", unset = "")))
  key <- trimws(Sys.getenv("MODAL_KEY", unset = ""))
  secret <- trimws(Sys.getenv("MODAL_SECRET", unset = ""))
  if (!nzchar(url) || !nzchar(key) || !nzchar(secret) ||
      grepl("your-modal|your_proxy|^<", paste(url, key, secret))) {
    stop("Configure CHRONOS_SERVICE_URL, MODAL_KEY, and MODAL_SECRET in .Renviron, then restart Shiny.", call. = FALSE)
  }
  if (!grepl("^https://[A-Za-z0-9][A-Za-z0-9.-]*\\.modal\\.run$", url)) {
    stop("CHRONOS_SERVICE_URL must be the HTTPS Modal base URL ending in .modal.run, without a path, query, or credentials.", call. = FALSE)
  }
  list(url = url, key = key, secret = secret)
}

chronos_configured <- function() {
  tryCatch({ chronos_configuration(); TRUE }, error = function(e) FALSE)
}

validate_chronos_input <- function(data, horizon) {
  if (nrow(data) < 12L || nrow(data) > 2048L) {
    stop("Chronos-Bolt requires 12–2,048 observations. Shorten the historical window; no data will be silently truncated.", call. = FALSE)
  }
  if (length(horizon) != 1L || !is.numeric(horizon) || is.na(horizon) ||
      !is.finite(horizon) || horizon != floor(horizon) || horizon < 1L || horizon > 64L) {
    stop("Chronos-Bolt supports integer horizons from 1 to 64 periods.", call. = FALSE)
  }
  if (!is.numeric(data$value) || any(!is.finite(data$value)) || any(abs(data$value) > 1e15)) {
    stop("Chronos-Bolt requires finite numeric observations with absolute value at most 1e15.", call. = FALSE)
  }
  invisible(TRUE)
}

chronos_request <- function(data, horizon) {
  validate_chronos_input(data, horizon)
  config <- chronos_configuration()
  payload <- list(series = list(list(id = "target", values = unname(data$value))), horizon = as.integer(horizon))
  req <- httr2::request(paste0(config$url, "/forecast"))
  req <- httr2::req_headers(req, `Modal-Key` = config$key, `Modal-Secret` = config$secret,
    .redact = c("Modal-Key", "Modal-Secret"))
  # Preserve all observation precision. Do not redirect credentials to another host.
  req <- httr2::req_body_json(req, payload, auto_unbox = TRUE, digits = NA)
  req <- httr2::req_options(req, followlocation = FALSE)
  req <- httr2::req_timeout(req, 180)
  req <- httr2::req_error(req, is_error = function(resp) FALSE)
  # One request per fit. Automatic POST retries can duplicate inference charges.
  response <- tryCatch(httr2::req_perform(req), error = function(e) NULL)
  if (is.null(response)) stop("Chronos could not be reached within the connection/startup timeout. Your other models can still run.", call. = FALSE)
  code <- httr2::resp_status(response)
  if (code != 200L) stop(switch(as.character(code),
    `401` = "Chronos authentication failed. Check the Modal Proxy Token ID and secret.",
    `403` = "Chronos access was denied. Check the Proxy Token's environment and permissions.",
    `404` = "Chronos endpoint was not found. Check its deployed base URL.",
    `413` = "Chronos rejected the request size.",
    `422` = "Chronos rejected the input. Check its context and horizon limits.",
    `429` = "Chronos is busy. Wait briefly and evaluate again.",
    paste0("Chronos returned HTTP ", code, ". Try again after checking the deployment.")), call. = FALSE)
  body <- tryCatch(httr2::resp_body_json(response, simplifyVector = FALSE), error = function(e) NULL)
  validate_chronos_response(body, horizon, nrow(data))
  body
}

validate_chronos_response <- function(body, horizon, n_context) {
  fail <- function() stop("Chronos returned a response that does not match the pinned forecasting contract.", call. = FALSE)
  if (!is.list(body) || !identical(body$schema_version, 1L) ||
      !identical(body$model_id, chronos_model_id) || !identical(body$model_revision, chronos_model_revision) ||
      !identical(body$horizon, as.integer(horizon)) ||
      !is.character(body$request_id) || length(body$request_id) != 1L || !nzchar(body$request_id) ||
      !is.character(body$input_sha256) || !grepl("^[a-f0-9]{64}$", body$input_sha256) ||
      length(body$results) != 1L || !isTRUE(all.equal(unlist(body$quantile_levels),
        seq(0.1, 0.9, 0.1), tolerance = 1e-12, check.attributes = FALSE)) ||
      !identical(unlist(body$supported_interval_levels), 80L)) fail()
  x <- body$results[[1]]
  vector_ok <- function(v, n) {
    y <- unlist(v, use.names = FALSE)
    is.numeric(y) && length(y) == n && all(is.finite(y))
  }
  if (!is.list(x) || !identical(x$id, "target") || !identical(x$context_length, as.integer(n_context)) ||
      !identical(x$point_statistic, "median") || !identical(unlist(x$steps), seq_len(horizon)) ||
      !vector_ok(x$point, horizon) || !is.list(x$quantiles) ||
      !setequal(names(x$quantiles), sprintf("%.1f", seq(0.1, 0.9, 0.1))) ||
      !all(vapply(x$quantiles, vector_ok, logical(1), n = horizon)) ||
      !identical(names(x$intervals), "80") ||
      !vector_ok(x$intervals[["80"]]$lower, horizon) || !vector_ok(x$intervals[["80"]]$upper, horizon)) fail()
  qs <- matrix(unlist(x$quantiles[sprintf("%.1f", seq(0.1, 0.9, 0.1))], use.names = FALSE), nrow = horizon)
  if (any(apply(qs, 1L, diff) < 0) ||
      !isTRUE(all.equal(unlist(x$point), unlist(x$quantiles[["0.5"]]), check.attributes = FALSE)) ||
      !isTRUE(all.equal(unlist(x$intervals[["80"]]$lower), unlist(x$quantiles[["0.1"]]), check.attributes = FALSE)) ||
      !isTRUE(all.equal(unlist(x$intervals[["80"]]$upper), unlist(x$quantiles[["0.9"]]), check.attributes = FALSE))) fail()
  invisible(TRUE)
}

chronos_prediction_table <- function(body, origin, frequency, horizon) {
  x <- body$results[[1]]
  median <- as.numeric(unlist(x$point))
  data.frame(model = "chronos", origin = as.Date(origin), date = future_dates(origin, horizon, frequency),
    step = seq_len(horizon), mean = NA_real_, median = median,
    point = median, point_statistic = "median", lo80 = as.numeric(unlist(x$intervals[["80"]]$lower)),
    hi80 = as.numeric(unlist(x$intervals[["80"]]$upper)), lo95 = NA_real_, hi95 = NA_real_)
}
