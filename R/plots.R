lab_theme <- function() {
  ggplot2::theme_minimal(base_size = 13) + ggplot2::theme(
    panel.grid.minor = ggplot2::element_blank(),
    panel.grid.major.x = ggplot2::element_blank(),
    panel.grid.major.y = ggplot2::element_line(colour = "#edf0f5"),
    axis.title = ggplot2::element_blank(),
    plot.background = ggplot2::element_rect(fill = "white", colour = NA),
    legend.position = "bottom", legend.title = ggplot2::element_blank(),
    plot.margin = ggplot2::margin(16, 20, 8, 8))
}

history_plot <- function(snapshot, history = snapshot$data, holdout = NULL,
    gaps = NULL, imputed = NULL) {
  p <- ggplot2::ggplot(history, ggplot2::aes(date, value)) +
    ggplot2::geom_line(colour = "#233b62", linewidth = 0.7) + lab_theme()
  if (!is.null(gaps) && nrow(gaps)) {
    # Missing dates have no y of their own; place markers where a straight line
    # between the neighbours would sit, so the gap reads as a hole in the series.
    idx <- match(gaps$date, history$date)
    observed <- which(is.finite(history$value))
    marker_y <- stats::approx(observed, history$value[observed], xout = idx, rule = 2L)$y
    p <- p + ggplot2::geom_point(data = data.frame(date = gaps$date, value = marker_y),
      ggplot2::aes(date, value, colour = "Missing"), size = 2.4)
  }
  if (!is.null(imputed) && nrow(imputed)) {
    p <- p + ggplot2::geom_point(data = imputed,
      ggplot2::aes(date, value, colour = "Imputed"), size = 2.4)
  }
  if ((!is.null(gaps) && nrow(gaps)) || (!is.null(imputed) && nrow(imputed))) {
    p <- p + ggplot2::scale_colour_manual(values = c(Missing = "#c0392b", Imputed = "#d97b29"))
  }
  if (!is.null(holdout) && holdout > 0 && nrow(history) > holdout) {
    cutoff <- history$date[nrow(history) - holdout + 1L]
    p <- p + ggplot2::annotate("rect", xmin = cutoff, xmax = max(history$date), ymin = -Inf,
      ymax = Inf, fill = "#326de6", alpha = 0.07) +
      ggplot2::geom_vline(xintercept = cutoff, linetype = "dashed", colour = "#8c9bb4")
  }
  p
}

evaluation_plot <- function(run, models = names(run$fits)) {
  pred <- normalize_predictions(run$predictions[run$predictions$model %in% models, , drop = FALSE])
  pred$method <- unname(model_labels[pred$model])
  history <- utils::tail(run$spec$history, max(4L * run$spec$holdout, 48L))
  ggplot2::ggplot() +
    ggplot2::geom_line(data = history, ggplot2::aes(date, value), colour = "#26374d", linewidth = 0.7) +
    ggplot2::geom_vline(xintercept = max(run$training$date),
      linetype = "dashed", colour = "#9aa7b8") +
    ggplot2::geom_line(data = pred, ggplot2::aes(date, point, colour = method,
      group = model), linewidth = 0.8) +
    ggplot2::scale_colour_manual(values = stats::setNames(unname(model_colors),
      unname(model_labels[names(model_colors)]))) + lab_theme()
}

forecast_plot <- function(run, final) {
  pred <- normalize_predictions(final$predictions)
  history <- utils::tail(if (is.null(final$training)) run$spec$history else final$training, max(48L, 4L * nrow(pred)))
  colour <- model_colors[[final$fit$id]]
  p <- ggplot2::ggplot()
  if (all(is.finite(c(pred$lo95, pred$hi95)))) p <- p +
    ggplot2::geom_ribbon(data = pred, ggplot2::aes(date, ymin = lo95, ymax = hi95), fill = colour, alpha = 0.10)
  p +
    ggplot2::geom_ribbon(data = pred, ggplot2::aes(date, ymin = lo80, ymax = hi80),
      fill = colour, alpha = 0.20) +
    ggplot2::geom_line(data = history, ggplot2::aes(date, value), colour = "#26374d", linewidth = 0.7) +
    ggplot2::geom_line(data = pred, ggplot2::aes(date, point), colour = colour, linewidth = 0.9) +
    ggplot2::geom_vline(xintercept = max(history$date),
      colour = "#9aa7b8", linetype = "dashed") + lab_theme()
}

residual_plot <- function(run, model) {
  pred <- normalize_predictions(run$predictions[run$predictions$model == model, , drop = FALSE])
  pred$error <- run$holdout$value - pred$point
  ggplot2::ggplot(pred, ggplot2::aes(date, error)) +
    ggplot2::geom_hline(yintercept = 0, colour = "#9aa7b8") +
    ggplot2::geom_col(fill = model_colors[[model]], width = if (run$spec$snapshot$metadata$frequency == "Monthly") 18 else 55) +
    lab_theme()
}

validation_horizon_plot <- function(run) {
  d <- run$horizon_scores
  d$method <- unname(model_labels[d$model])
  ggplot2::ggplot(d, ggplot2::aes(step, MAE, colour = method, group = model)) +
    ggplot2::geom_line(linewidth = 0.8, na.rm = TRUE) + ggplot2::geom_point(size = 1.5, na.rm = TRUE) +
    ggplot2::scale_colour_manual(values = stats::setNames(unname(model_colors), unname(model_labels[names(model_colors)]))) +
    lab_theme() + ggplot2::labs(x = "Periods ahead", y = "MAE") +
    ggplot2::theme(axis.title = ggplot2::element_text())
}

validation_origin_plot <- function(run) {
  d <- run$slice_scores
  d$method <- unname(model_labels[d$model])
  ggplot2::ggplot(d, ggplot2::aes(origin, MAE, colour = method, group = model)) +
    ggplot2::geom_line(linewidth = 0.8, na.rm = TRUE) + ggplot2::geom_point(size = 1.5, na.rm = TRUE) +
    ggplot2::scale_colour_manual(values = stats::setNames(unname(model_colors), unname(model_labels[names(model_colors)]))) + lab_theme()
}

validation_heatmap <- function(run, model) {
  d <- expand.grid(slice_id = run$spec$slice_plan$slice_id, step = seq_len(run$spec$holdout), stringsAsFactors = FALSE)
  d <- merge(d, run$predictions[run$predictions$model == model, c("slice_id", "step", "abs_error")],
    by = c("slice_id", "step"), all.x = TRUE)
  d$origin <- factor(d$slice_id, levels = rev(run$spec$slice_plan$slice_id),
    labels = rev(as.character(run$spec$slice_plan$origin)))
  ggplot2::ggplot(d, ggplot2::aes(step, origin, fill = abs_error)) + ggplot2::geom_tile() +
    ggplot2::scale_fill_gradient(low = "#eaf1fb", high = "#244e98", na.value = "#ddd7ce", name = "Absolute error") +
    lab_theme() + ggplot2::theme(legend.position = "right", axis.title = ggplot2::element_text()) +
    ggplot2::labs(x = "Periods ahead", y = "Forecast origin")
}
