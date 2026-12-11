series_catalog <- function() {
  data.frame(
    id = c("UNRATE", "PAYEMS", "CPIAUCSL", "PCEPI", "INDPRO", "RSAFS",
      "HOUST", "FEDFUNDS", "UMCSENT", "M2SL", "GDPC1", "GDP"),
    title = c("Unemployment rate", "Total nonfarm payrolls", "Consumer price index",
      "PCE price index", "Industrial production", "Retail and food services sales",
      "Housing starts", "Effective federal funds rate", "Consumer sentiment",
      "M2 money stock", "Real gross domestic product", "Gross domestic product"),
    frequency = c(rep("Monthly", 10), "Quarterly", "Quarterly"),
    category = c("Labor", "Labor", "Prices", "Prices", "Activity", "Consumption",
      "Housing", "Interest rates", "Sentiment", "Money", "Output", "Output"),
    stringsAsFactors = FALSE
  )
}

model_labels <- c(naive = "Naive / random walk", snaive = "Seasonal naive",
  drift = "Random walk with drift", arima = "Auto-ARIMA",
  laplace = "Laplace", chronos = "Chronos-Bolt · Modal")

lab_colors <- c(paper = "#F7F0E4", surface = "#FFFCF6", ink = "#3D342E",
  muted = "#796D62", red = "#A33F32", ochre = "#C58B45", blue = "#4F7892",
  blue_dark = "#355B72", blue_wash = "#DDEAF5", line = "#E3D7C8")

model_colors <- c(naive = "#79716B", snaive = "#AF762F", drift = "#856281",
  arima = "#4F7892", laplace = "#477C70", chronos = "#A33F32")

model_linetype <- function(ids) {
  types <- c(naive = "dashed", snaive = "dotdash", drift = "longdash",
    arima = "solid", laplace = "twodash", chronos = "dotted")
  result <- unname(types[ids])
  result[is.na(result)] <- "dashed"
  result
}

# Display archived results without making retired methods selectable for new fits.
model_label <- function(ids) {
  labels <- unname(model_labels[ids])
  labels[is.na(labels)] <- paste0(ids[is.na(labels)], " (archived)")
  labels[ids %in% "prophet"] <- "Prophet (archived)"
  labels
}

model_colour <- function(ids) {
  colours <- unname(model_colors[ids])
  colours[is.na(colours)] <- "#66546F"
  colours
}

validate_model_id <- function(id) {
  if (identical(id, "prophet")) {
    stop("Prophet has been retired. Saved predictions and scores can be viewed, but new fits and refits require a supported method.", call. = FALSE)
  }
  if (length(id) != 1L || is.na(id) || !id %in% names(model_labels)) stop("Unknown forecasting method.", call. = FALSE)
  invisible(TRUE)
}

periods_per_year <- function(frequency) {
  switch(frequency, Monthly = 12L, Quarterly = 4L,
    stop("Only monthly and quarterly series are supported.", call. = FALSE))
}

period_labels <- function(dates, frequency) {
  if (frequency == "Quarterly") {
    paste0(format(dates, "%Y"), " Q", (as.integer(format(dates, "%m")) - 1L) %/% 3L + 1L)
  } else format(dates, "%b %Y")
}

future_dates <- function(last_date, h, frequency) {
  seq(as.Date(last_date), by = if (frequency == "Monthly") "month" else "3 months",
    length.out = h + 1L)[-1L]
}
