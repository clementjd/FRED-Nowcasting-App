test_that("single-origin progress counts failed attempts and stays out of saved artifacts", {
  original <- fit_model
  target <- environment(evaluate_experiment)
  withr::defer(assign("fit_model", original, envir = target))
  assign("fit_model", function(model_id, ...) {
    if (model_id == "drift") stop("deliberate failure")
    original(model_id, ...)
  }, envir = target)
  x <- demo_snapshot()
  spec <- new_run_spec(x, min(x$data$date), max(x$data$date), models = character())
  events <- list()
  record <- function(value) events[[length(events) + 1L]] <<- value
  storage <- withr::local_tempdir()
  run <- evaluate_experiment(spec, storage, progress = record)
  finished <- Filter(function(e) e$stage == "finished", events)
  expect_equal(vapply(finished, `[[`, integer(1), "completed"), 1:3)
  expect_equal(vapply(finished, `[[`, integer(1), "failed"), c(0L, 0L, 1L))
  expect_true(all(vapply(events, function(e) e$total == 3L && e$unit == "models", logical(1))))
  expect_equal(tail(events, 1)[[1]]$stage, "saving")
  expect_equal(names(run$failures), "drift")
  expect_identical(run$spec, spec)
  expect_false("progress" %in% names(load_experiment(run$id, storage)))

  events <- list()
  refit_experiment(run, "naive", storage, horizon = 2L, progress = record)
  expect_equal(vapply(events, `[[`, character(1), "stage"), c("fitting", "finished", "saving"))
  expect_equal(vapply(events, `[[`, integer(1), "completed"), c(0L, 1L, 1L))
})

test_that("all-failed evaluation reports every attempt before returning its error", {
  original <- fit_model
  target <- environment(evaluate_experiment)
  withr::defer(assign("fit_model", original, envir = target))
  assign("fit_model", function(...) stop("deliberate failure"), envir = target)
  x <- demo_snapshot()
  spec <- new_run_spec(x, min(x$data$date), max(x$data$date), models = character())
  last <- NULL
  expect_error(evaluate_experiment(spec, withr::local_tempdir(),
    progress = function(value) last <<- value), "All models failed")
  expect_equal(last$completed, 3L)
  expect_equal(last$failed, 3L)
})

test_that("progress files fail closed and do not recreate closed sessions", {
  folder <- withr::local_tempdir()
  path <- file.path(folder, "job.json")
  value <- list(total = 4L, completed = 2L, failed = 1L, unit = "models",
    stage = "finished", model = "arima", origins = 1L, origin = NULL)
  expect_true(write_job_progress(path, value))
  expect_equal(read_job_progress(path), value)
  invalid <- value; invalid$completed <- 5L
  write_job_progress(path, invalid)
  expect_null(read_job_progress(path))
  writeLines("incomplete JSON", path)
  expect_null(read_job_progress(path))
  expect_null(read_job_progress(NULL))
  unlink(folder, recursive = TRUE)
  expect_false(write_job_progress(path, value))
  expect_false(dir.exists(folder))
})

test_that("progress presentation distinguishes origins, failures, and saving", {
  state <- workbench_job_state("success", "running", "initial")
  state$progress <- list(total = 8L, completed = 5L, failed = 1L, unit = "model fits",
    stage = "fitting", model = "arima", origins = 2L, origin = 2L)
  html <- as.character(job_status_ui(state))
  expect_match(html, "Nowl is crunching the numbers on the requested models.", fixed = TRUE)
  expect_match(html, "5 of 8 model fits finished. 3 remaining. 1 failed.", fixed = TRUE)
  expect_match(html, "origin 2 of 2", fixed = TRUE)
  expect_match(html, 'max="8"', fixed = TRUE)
  state$progress$stage <- "saving"
  expect_match(as.character(job_status_ui(state)), "Saving results…", fixed = TRUE)
  state$progress <- NULL
  expect_false(grepl("remaining", as.character(job_status_ui(state)), fixed = TRUE))
})
