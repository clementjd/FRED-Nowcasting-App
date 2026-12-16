workbench_test_app <- local({
  env <- new.env(parent = globalenv())
  previous <- future::plan()
  tryCatch(withr::with_dir(root, sys.source("app.R", envir = env)),
    finally = future::plan(previous))
  env
})

test_that("the redesigned layout preserves controls and functional navigation", {
  html <- htmltools::renderTags(workbench_test_app$ui)$html
  ids <- c("source", "series", "fetch_range", "vintage_mode", "vintage_date",
    "load_data", "history", "validation", "holdout", "initial", "slice_step",
    "methods", "seasonal", "run_models", "inspect_slice", "visible_models",
    "diagnostic_model", "forecast_model", "horizon", "refit", "saved_run",
    "open_saved", "refresh_saved", "analysis-start")
  for (id in ids) {
    expect_equal(lengths(regmatches(html, gregexpr(paste0('id="', id, '"'), html, fixed = TRUE))),
      1L, info = id)
  }
  for (tab in c("setup", "compare", "forecast", "analysis", "saved")) {
    expect_match(html, paste0('data-value="', tab, '"'), fixed = TRUE)
  }
  expect_match(html, "FRED Nowcasting Lab", fixed = TRUE)
  brand <- regmatches(html, regexpr('<div class="brand">[^<]*</div>', html))
  expect_match(brand, "FRED Nowcasting Lab", fixed = TRUE)
  expect_false(grepl("<img", brand, fixed = TRUE))
  headings <- regmatches(html, gregexpr("<h1[^>]*>[^<]*</h1>", html))[[1]]
  expect_length(headings, 5L)
  expect_false(any(grepl("Nowl", headings, fixed = TRUE)))
  expect_equal(lengths(regmatches(html, gregexpr('class="settings-section"', html, fixed = TRUE))), 3L)
  expect_false(grepl("welcome-panel", html, fixed = TRUE))
  expect_false(grepl("Get started", html, fixed = TRUE))
})

test_that("every page has one decorative Nowl heading pose without idle animation", {
  headings <- htmltools::tagQuery(workbench_test_app$ui)$find(".page-heading")$selectedTags()
  expect_length(headings, 5L)
  poses <- c("ready", "crunching", "flying", "chatting", "ready")
  for (i in seq_along(headings)) {
    images <- htmltools::tagQuery(headings[[i]])$find("img")$selectedTags()
    expect_length(images, 1L)
    expect_identical(images[[1L]]$attribs$src, paste0("branding/nowl-", poses[i], ".png"))
    expect_identical(images[[1L]]$attribs$alt, "")
    expect_false(grepl(".gif", as.character(headings[[i]]), fixed = TRUE))
    expect_true(file.exists(file.path(root, "www", images[[1L]]$attribs$src)))
  }
})

test_that("the opening state avoids duplicate artwork and error dismissal preserves data", {
  withr::local_envvar(c(FRED_API_KEY = "", OPENAI_API_KEY = "",
    CHRONOS_SERVICE_URL = "", MODAL_KEY = "", MODAL_SECRET = "",
    NOWCAST_STORAGE_DIR = withr::local_tempdir()))
  shiny::testServer(workbench_test_app$server, {
    session$setInputs(source = "demo", history = as.Date(c("1949-01-01", "1960-12-01")),
      validation = "single", holdout = 12, methods = character(), seasonal = FALSE)
    snapshot(NULL)
    session$flushReact()
    expect_false(grepl("<img", output$data_banner$html, fixed = TRUE))
    snapshot(demo_snapshot())
    before <- snapshot()
    report_job_error("fetch", "<script>unsafe markup</script>")
    session$flushReact()
    expect_match(output$job_status$html, "&lt;script&gt;", fixed = TRUE)
    session$setInputs(dismiss_job_error = 1)
    expect_identical(snapshot(), before)
    expect_null(run())
    expect_null(final())
    for (html in list(output$comparison_state$html, output$forecast_state$html,
        output$saved_empty$html)) {
      expect_false(grepl("<img", html, fixed = TRUE))
    }
    expect_null(job_error())
    expect_equal(c(load_task$status(), evaluate_task$status(), refit_task$status()),
      rep("initial", 3L))
  })
})

test_that("job presentation follows actual task states and supports reduced motion", {
  expect_null(workbench_job_state("initial", "success", "error"))
  expect_equal(workbench_job_state("running", "initial", "initial")$label, "Fetching your data…")
  expect_equal(workbench_job_state("success", "running", "initial")$action, "evaluate")
  expect_equal(workbench_job_state("success", "success", "running", "chronos")$label,
    "Requesting your forecast…")
  expect_equal(workbench_job_state("success", "success", "running", "arima")$label,
    "Preparing your forecast…")
  error <- list(action = "fetch", detail = "Request failed")
  html <- as.character(job_status_ui(error = error))
  expect_match(html, 'role="alert"', fixed = TRUE)
  expect_match(html, "nowl-error.png", fixed = TRUE)
  running <- as.character(job_status_ui(workbench_job_state("running", "success", "success"), error))
  expect_match(running, 'role="status"', fixed = TRUE)
  expect_false(grepl("Request failed", running, fixed = TRUE))
  expect_match(running, 'media="(prefers-reduced-motion: no-preference)"', fixed = TRUE)
  expect_match(running, 'src="branding/nowl-running.png"', fixed = TRUE)
  expect_match(running, 'srcset="branding/nowl-running.gif"', fixed = TRUE)
  expect_false(grepl("nowl-crunching", running, fixed = TRUE))
  for (state in list(
    workbench_job_state("success", "running", "initial"),
    workbench_job_state("success", "success", "running", "arima"),
    workbench_job_state("success", "success", "running", "chronos"))) {
    html <- as.character(job_status_ui(state))
    expect_match(html, 'srcset="branding/nowl-crunching.gif"', fixed = TRUE)
    expect_match(html, 'src="branding/nowl-crunching.png"', fixed = TRUE)
    expect_match(html, 'media="(prefers-reduced-motion: no-preference)"', fixed = TRUE)
    expect_false(grepl("nowl-running", html, fixed = TRUE))
  }
  expect_null(job_status_ui())
  for (asset in c("nowl-ready.png", "nowl-error.png", "nowl-running.png", "nowl-running.gif",
    "nowl-crunching.png", "nowl-crunching.gif")) {
    expect_true(file.exists(file.path(root, "www", "branding", asset)))
  }
})

test_that("each submitted job has its own progress file and session cleanup", {
  directory <- NULL
  shiny::testServer(workbench_test_app$server, {
    first <- begin_progress("evaluate", 5L, "models")
    directory <<- dirname(first)
    expect_equal(read_job_progress(first)$completed, 0L)
    second <- begin_progress("refit", 1L, "model fits")
    expect_false(file.exists(first))
    expect_false(identical(first, second))
    expect_equal(active_progress()$action, "refit")
    expect_equal(read_job_progress(second)$total, 1L)
  })
  expect_false(dir.exists(directory))
})
