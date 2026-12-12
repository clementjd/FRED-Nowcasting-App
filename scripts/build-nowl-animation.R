# Developer asset utility; run from the repository root.
# Requires png and gifski. Does not load the app or access external services.
if (!requireNamespace("png", quietly = TRUE) ||
    !requireNamespace("gifski", quietly = TRUE)) {
  stop("Building the mascot animation requires the png and gifski R packages.")
}

build_nowl_animation <- function(state = c("running", "crunching")) {
  state <- match.arg(state)
  source <- if (state == "crunching") "assets/branding/source/nowl-crunching-clean-sprites.png" else
    "assets/branding/source/nowl-running-sprites.png"
  output <- paste0("assets/branding/nowl-", state, ".gif")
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
  poses <- vector("list", 8L)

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
    poses[[i]] <- frame
    if (i == 1L) png::writePNG(frame, paste0("assets/branding/nowl-", state, ".png"))
  }

  frame_count <- if (state == "crunching") 32L else 8L
  paths <- file.path(frame_dir, sprintf("frame-%02d.png", seq_len(frame_count)))
  if (state == "crunching") {
    source("scripts/nowl-feather-motion.R", local = TRUE)
    feather <- png::readPNG("assets/branding/source/nowl-feather.png")
    feather[, , 4L] <- as.numeric(feather[, , 4L] >= 0.5)
    bounds <- which(feather[, , 4L] > 0, arr.ind = TRUE)
    stopifnot(nrow(bounds) > 0L)
    feather <- feather[seq.int(min(bounds[, 1L]), max(bounds[, 1L])),
      seq.int(min(bounds[, 2L]), max(bounds[, 2L])), , drop = FALSE]
    for (i in seq_len(frame_count)) {
      nowl_render_feathers(poses[[(i - 1L) %% 8L + 1L]], feather, i, paths[i])
    }
  } else {
    for (i in seq_len(frame_count)) png::writePNG(poses[[i]], paths[i])
  }
  delay <- if (state == "crunching") 0.07 else 0.09
  gifski::gifski(paths, gif_file = output, width = 384, height = 384,
                 delay = delay, loop = TRUE, progress = FALSE)
  cat(sprintf("Wrote %s (%d frames, 384 x 384, %.2f-second infinite loop)\n",
    output, frame_count, frame_count * delay))
}

arguments <- commandArgs(trailingOnly = TRUE)
build_nowl_animation(if (length(arguments)) arguments[[1L]] else "running")
