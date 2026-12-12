source(file.path(root, "scripts", "nowl-feather-motion.R"), local = TRUE)

test_that("feathers travel up and out to the right before the left burst", {
  right <- lapply(1:16, nowl_feather_positions)
  left <- lapply(17:32, nowl_feather_positions)
  expect_true(all(vapply(right, function(p) all(p$side == "right"), logical(1))))
  expect_true(all(vapply(left, function(p) all(p$side == "left"), logical(1))))
  for (particle in 1:2) {
    x <- vapply(right, function(p) p$x[particle], numeric(1))
    y <- vapply(right, function(p) p$y[particle], numeric(1))
    expect_true(all(diff(x) >= 0))
    expect_true(all(diff(y) >= 0))
    x <- vapply(left, function(p) p$x[particle], numeric(1))
    y <- vapply(left, function(p) p$y[particle], numeric(1))
    expect_true(all(diff(x) <= 0))
    expect_true(all(diff(y) >= 0))
  }
  # Both bursts end clear of the image, so each side disappears before restarting.
  expect_true(all(nowl_feather_positions(16)$x > 1))
  expect_true(all(nowl_feather_positions(32)$x < 0))
  expect_true(all(nowl_feather_positions(16)$opacity == 0))
  expect_true(all(nowl_feather_positions(32)$opacity == 0))
  expect_equal(nowl_feather_positions(1)$opacity, c(1, 0))
  expect_equal(nowl_feather_positions(17)$opacity, c(1, 0))
})

test_that("faster feather exits leave quiet frames before each next burst", {
  quiet <- c(12:16, 28:32)
  expect_true(all(vapply(quiet, function(frame)
    all(nowl_feather_positions(frame)$opacity == 0), logical(1))))
  expect_true(all(nowl_feather_positions(12)$x > 1))
  expect_true(all(nowl_feather_positions(28)$x < 0))
  expect_gt(nowl_feather_positions(4)$opacity[1], 0)
  expect_gt(nowl_feather_positions(20)$opacity[1], 0)
})
