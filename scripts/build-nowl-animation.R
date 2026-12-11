# Developer asset utility; run from the repository root.
# Requires png and gifski. Does not load the app or access external services.
if (!requireNamespace("png", quietly = TRUE) ||
    !requireNamespace("gifski", quietly = TRUE)) {
  stop("Building the mascot animation requires the png and gifski R packages.")
}

build_nowl_animation <- function() {
  source <- "assets/branding/source/nowl-running-sprites.png"
  output <- "assets/branding/nowl-running.gif"
  sprite <- png::readPNG(source)
  stopifnot(length(dim(sprite)) == 3L, dim(sprite)[3L] == 4L)

  # Eight poses, read left to right across a four-column, two-row sheet.
  # Round shared boundaries because the generated sheet has odd dimensions.
  x <- round(seq(0, dim(sprite)[2L], length.out = 5L))
  y <- round(seq(0, dim(sprite)[1L], length.out = 3L))
  side <- max(diff(x), diff(y))
  padding <- 18L
  frame_side <- side + 2L * padding
  frame_dir <- tempfile("nowl-frames-")
  dir.create(frame_dir)
  on.exit(unlink(frame_dir, recursive = TRUE), add = TRUE)
  paths <- file.path(frame_dir, sprintf("frame-%02d.png", seq_len(8L)))

  for (i in seq_len(8L)) {
    col <- (i - 1L) %% 4L + 1L
    row <- (i - 1L) %/% 4L + 1L
    pose <- sprite[seq.int(y[row] + 1L, y[row + 1L]),
                   seq.int(x[col] + 1L, x[col + 1L]), , drop = FALSE]
    # GIF supports binary transparency. Suppress nearly transparent residue
    # when adapting the watercolor PNG, avoiding flickering background pixels.
    pose[, , 4L] <- as.numeric(pose[, , 4L] >= 0.5)
    frame <- array(0, c(frame_side, frame_side, 4L))
    frame[seq_len(dim(pose)[1L]) + padding,
          seq_len(dim(pose)[2L]) + padding, ] <- pose
    png::writePNG(frame, paths[i])
    if (i == 1L) png::writePNG(frame, "assets/branding/nowl-running.png")
  }

  gifski::gifski(paths, gif_file = output, width = 384, height = 384,
                 delay = 0.09, loop = TRUE, progress = FALSE)
  cat("Wrote", output, "(8 frames, 384 x 384, 0.72-second infinite loop)\n")
}

build_nowl_animation()
