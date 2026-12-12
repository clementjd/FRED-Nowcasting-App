# Developer-only animation helpers. Coordinates use the unit canvas, bottom up.
nowl_feather_positions <- function(frame) {
  stopifnot(length(frame) == 1L, is.finite(frame), frame == as.integer(frame),
    frame >= 1L, frame <= 32L)
  phase <- (frame - 1L) %/% 16L
  age <- (frame - 1L) %% 16L - c(0L, 3L)
  flight_frames <- 8L
  progress <- pmin(1, pmax(0, age / flight_frames))
  right <- phase == 0L
  data.frame(
    side = if (right) "right" else "left", feather = 1:2,
    x = if (right) 0.64 + 0.49 * progress else 0.28 - 0.40 * progress,
    y = 0.78 + (if (right) 0.22 else 0.18) * progress + 0.02 * sin(pi * progress),
    size = c(0.085, 0.070),
    angle = if (right) -25 + 110 * progress else 20 - 100 * progress,
    opacity = ifelse(age < 0 | age >= flight_frames, 0, pmin(1, (1 - progress) / 0.3)))
}

nowl_render_feathers <- function(base, feather, frame, path) {
  height <- dim(base)[1L]; width <- dim(base)[2L]
  bitmap_type <- if (capabilities("aqua")) "quartz" else "cairo-png"
  grDevices::png(path, width = width, height = height, bg = "transparent", type = bitmap_type)
  on.exit(grDevices::dev.off(), add = TRUE)
  grid::grid.raster(grDevices::as.raster(base), width = 1, height = 1, interpolate = FALSE)
  particles <- nowl_feather_positions(frame)
  for (i in seq_len(nrow(particles))) {
    p <- particles[i, ]
    if (p$opacity <= 0) next
    image <- feather
    image[, , 4L] <- image[, , 4L] * p$opacity
    grid::pushViewport(grid::viewport(x = p$x, y = p$y,
      width = p$size * dim(feather)[2L] / dim(feather)[1L],
      height = p$size, angle = p$angle))
    grid::grid.raster(grDevices::as.raster(image), interpolate = TRUE)
    grid::popViewport()
  }
}
