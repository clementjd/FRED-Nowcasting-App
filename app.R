source("R/bootstrap.R")
options(shiny.sanitize.errors = TRUE)

# A small, bounded pool. Each job sources the engine in its own R process.
future::plan(future::multisession, workers = 2L)
project_root <- normalizePath(getwd())

background_job <- function(action, payload, root, storage, progress_file = NULL) {
  promises::future_promise({
    setwd(root)
    source("R/bootstrap.R")
    progress <- function(value) write_job_progress(progress_file, value)
    tryCatch({
      value <- switch(action,
        fetch = if (payload$source == "demo") demo_snapshot() else fetch_fred(payload$id,
          payload$observation_start, payload$observation_end, payload$vintage_date),
        evaluate = evaluate_experiment(payload, storage, progress = progress),
        refit = refit_experiment(payload$run, payload$model, storage, horizon = payload$horizon, progress = progress),
        stop("Unknown background job."))
      list(ok = TRUE, value = value)
    }, error = function(e) list(ok = FALSE, error = conditionMessage(e)))
  }, seed = TRUE, globals = list(action = action, payload = payload, root = root,
    storage = storage, progress_file = progress_file))
}

eyebrow <- function(text) shiny::div(class = "eyebrow", text)
metric <- function(label, value, detail = NULL) shiny::div(class = "metric",
  shiny::div(class = "metric-label", label), shiny::div(class = "metric-value", value),
  shiny::div(class = "metric-detail", detail))
chart_card <- function(title, subtitle, output) bslib::card(
  bslib::card_header(shiny::div(class = "chart-heading", shiny::h3(title), shiny::p(subtitle))), output)
fmt <- function(x, digits = 2L) ifelse(is.finite(x), formatC(x, format = "f", digits = digits, big.mark = ","), "—")

catalog <- series_catalog()
choices <- stats::setNames(catalog$id, paste(catalog$title, "·", catalog$id, "·", catalog$category))
theme <- commons::commons_theme(primary = lab_colors[["red"]], secondary = lab_colors[["blue_dark"]],
  bg = lab_colors[["paper"]], fg = lab_colors[["ink"]], base_font = "system-ui", border_radius = "0.75rem",
  "color-contrast-dark" = "#000000", "color-contrast-light" = "#ffffff")

ui <- bslib::page_navbar(
  title = shiny::div(class = "brand", "FRED Nowcasting Lab"),
  id = "workspace", selected = "setup", theme = theme, window_title = "FRED Nowcasting Lab",
  navbar_options = bslib::navbar_options(bg = lab_colors[["surface"]], theme = "light", collapsible = TRUE),
  fillable = FALSE, padding = c(24, 30, 32, 30),
  header = shiny::tags$head(shiny::tags$link(rel = "stylesheet", href = "app.css")),
  sidebar = bslib::sidebar(width = 312, bg = lab_colors[["surface"]], open = "desktop", title = "Experiment settings",
    shiny::div(class = "sidebar-intro", "Choose your data, evaluation window, and forecasting methods."),
    shiny::uiOutput("job_status"),
    settings_section("01", "Find your series",
      shiny::radioButtons("source", "Data source", choices = c("FRED API" = "fred", "Offline demo" = "demo"),
        selected = if (fred_key_available()) "fred" else "demo", inline = TRUE),
      shiny::conditionalPanel("input.source == 'fred'",
        shiny::selectizeInput("series", "Find an economic series", choices = choices, selected = "UNRATE",
          options = list(placeholder = "Search by title, series ID, or category…")),
        shiny::uiOutput("key_status"),
        shiny::dateRangeInput("fetch_range", "Observation dates to request", start = "1900-01-01",
          end = Sys.Date(), format = "yyyy-mm-dd", separator = "to"),
        shiny::radioButtons("vintage_mode", "Data vintage", choices = c("Latest available" = "latest",
          "As of a date" = "specific"), selected = "latest"),
        shiny::conditionalPanel("input.vintage_mode == 'specific'",
          shiny::dateInput("vintage_date", "Vintage date", value = Sys.Date(), format = "yyyy-mm-dd")),
        shiny::div(class = "field-help", "Observation dates choose the periods to download. Vintage chooses the version of those observations. Load the series again after changing these settings.")),
      shiny::conditionalPanel("input.source == 'demo'",
        shiny::div(class = "source-note", shiny::strong("AirPassengers · 1949–1960"),
          shiny::p("A built-in monthly dataset. No API key needed. This is not FRED data."))),
      bslib::input_task_button("load_data", "Load series", class = "btn-outline-primary w-100")),
    settings_section("02", "Set your window",
      shiny::dateRangeInput("history", "Historical window", start = "1950-01-01",
        end = "1960-12-01", format = "yyyy-mm-dd", separator = "to"),
      shiny::div(class = "field-help", "Choose the observations available to this experiment."),
      shiny::uiOutput("imputation_ui"),
      shiny::radioButtons("validation", "Validation approach", choices = c("Expanding windows" = "expanding", "Single origin" = "single"), selected = "expanding"),
      shiny::conditionalPanel("input.validation == 'expanding'",
        shiny::p(class = "field-help", "Training starts at the beginning of your window. Each origin forecasts the full horizon, then training expands by the origin step.")),
      shiny::conditionalPanel("input.validation == 'single'",
        shiny::p(class = "field-help", "Train on the earlier observations and evaluate on the final holdout periods.")),
      shiny::numericInput("holdout", "Evaluation horizon (periods ahead)", 12, min = 1, max = 60, step = 1),
      shiny::conditionalPanel("input.validation == 'expanding'",
        shiny::numericInput("initial", "Initial training periods", 60, min = 12, step = 1),
        shiny::numericInput("slice_step", "Advance origin by (periods)", 3, min = 1, step = 1)),
      shiny::uiOutput("split_preview")),
    settings_section("03", "Choose your methods",
      shiny::checkboxGroupInput("methods", "Forecasting methods",
        choices = c("Auto-ARIMA · tidyverts" = "arima", "Laplace · Peter Cotton" = "laplace",
          "Chronos-Bolt · Modal" = "chronos"), selected = c("arima", "laplace")),
      shiny::uiOutput("chronos_status"),
      shiny::p(class = "field-help", "Chronos uses remote pretrained inference and supplies an 80% interval. Evaluation may make a request for each validation slice. The first request after idle can take longer."),
      shiny::div(class = "baseline-note", "Always compared with naive, seasonal naive, and drift benchmarks."),
      shiny::checkboxInput("seasonal", "Allow seasonal terms in ARIMA", TRUE),
      shiny::p(class = "field-help", "Laplace uses its built-in adaptive candidate set. Forecasts stay in the series’ original units."),
      bslib::input_task_button("run_models", "Evaluate models", class = "btn-primary w-100")),
    shiny::div(class = "sidebar-foot", "Monthly and quarterly series", shiny::br(),
      "Validation results and forecasts save automatically.")),

  bslib::nav_panel("Series & setup", value = "setup",
    page_heading("SERIES & SETUP", "Explore the data and set up your evaluation.",
      "Load a series, choose a historical window, and decide how to evaluate the forecasting methods."),
    shiny::uiOutput("data_banner"), shiny::uiOutput("series_metrics"),
    chart_card("Explore the historical window", "Shading marks periods used for evaluation. Each forecast uses only observations before its origin.",
      plotly::plotlyOutput("history_plot", height = "350px")),
    bslib::card(bslib::card_header("Validation slice plan"), DT::DTOutput("slice_preview")),
    shiny::div(class = "field-note", shiny::h3("About this comparison"),
      shiny::p("Each method gets the same training history and is compared with naive, seasonal naive, and drift forecasts.")),
    bslib::accordion(
      bslib::accordion_panel("What this experiment can tell you",
        shiny::p("At each origin, every method issues a complete forecast without holdout updates. Expanding windows keep the training start fixed as the origin advances."),
        shiny::p("A selected FRED vintage does not recreate the information available at each historical origin. Pretrained Chronos weights may also have seen periods in an evaluation window."),
        shiny::p("Monthly and quarterly univariate series are supported. Imputation is chosen explicitly and recorded with the experiment; it is recomputed within each expanding-window training slice.")),
      bslib::accordion_panel("Inspect the observations", DT::DTOutput("observations")), open = FALSE)),

  bslib::nav_panel("Compare models", value = "compare",
    page_heading("HOLDOUT EVALUATION", "Compare methods against the benchmarks.",
      "Compare holdout errors and prediction intervals to assess whether a method improves on the simple benchmarks.", illustration = "crunching"),
    shiny::uiOutput("comparison_state"), shiny::uiOutput("evaluation_metrics"),
    chart_card("Inspect a validation slice", "Charcoal shows observations. Colored lines show forecasts issued at the selected origin.",
      shiny::tagList(shiny::selectInput("inspect_slice", "Forecast origin", choices = NULL),
        shiny::checkboxGroupInput("visible_models", NULL, choices = NULL, inline = TRUE),
        plotly::plotlyOutput("evaluation_plot", height = "350px"))),
    bslib::card(bslib::card_header(shiny::div(class = "card-title-row", shiny::h3("Model scorecard"),
      shiny::downloadButton("download_scores", "Export scores", class = "btn-sm btn-outline-secondary"))),
      DT::DTOutput("scores"), shiny::p(class = "table-footnote", shiny::textOutput("scoring_note", inline = TRUE))),
    shiny::uiOutput("rolling_views"),
    bslib::layout_columns(
      chart_card("Holdout forecast errors", "Observed minus predicted. These are out-of-sample errors.",
        shiny::tagList(shiny::selectInput("diagnostic_model", "Inspect a model", choices = NULL),
          plotly::plotlyOutput("error_plot", height = "250px"))),
      bslib::card(bslib::card_header("Fit details & warnings"), shiny::uiOutput("fit_details"))),
    shiny::div(class = "section-note", "These evaluations are used for model selection, so their scores do not provide an independent final test. Overlapping holdouts contain dependent errors. A selected FRED vintage does not recreate historical release-time data.")),

  bslib::nav_panel("Forecast", value = "forecast",
    page_heading("REFIT & FORECAST", "Generate a forecast from your selected model.",
      "Choose an evaluated method and a forecast horizon to generate predictions with the available uncertainty intervals.", illustration = "flying"),
    shiny::uiOutput("forecast_state"),
    bslib::card(shiny::div(class = "forecast-controls",
      shiny::selectInput("forecast_model", "Forecasting method", choices = NULL),
      shiny::div(class = "forecast-horizon",
        shiny::numericInput("horizon", "Future periods", 12, min = 1, max = 60, step = 1)),
      bslib::input_task_button("refit", "Generate final forecast", class = "btn-primary")),
      shiny::p(class = "field-help", "Choose 1–60 future periods: months for monthly series or quarters for quarterly series. You can change this without repeating the holdout evaluation.")),
    shiny::uiOutput("forecast_metrics"),
    shiny::uiOutput("forecast_preview_state"),
    chart_card("Your forecast", shiny::textOutput("interval_note", inline = TRUE),
      plotly::plotlyOutput("forecast_plot", height = "380px")),
    bslib::card(bslib::card_header(shiny::div(class = "card-title-row", shiny::h3("Forecast values"),
      shiny::downloadButton("download_forecast", "Export forecast", class = "btn-sm btn-outline-secondary"))),
      DT::DTOutput("forecast_values"))),

  bslib::nav_panel("Ask the series", value = "analysis", analysis_chat_ui("analysis")),

  bslib::nav_panel("Saved experiments", value = "saved",
    page_heading("SAVED EXPERIMENTS", "Return to a saved experiment.",
      "Reopen an experiment with its original observations, scores, and saved forecasts."),
    shiny::uiOutput("saved_empty"),
    bslib::card(bslib::card_header(shiny::div(class = "card-title-row", shiny::h3("Experiment library"),
      shiny::actionButton("refresh_saved", "Refresh", class = "btn-sm btn-outline-secondary"))),
      shiny::selectInput("saved_run", "Saved experiment", choices = NULL),
      shiny::actionButton("open_saved", "Open experiment", class = "btn-primary"),
      DT::DTOutput("saved_table")),
    bslib::card(bslib::card_header("What is saved"),
      shiny::p("Each experiment keeps its data snapshot, settings, scores, forecasts, warnings, and reproducibility details. Evaluations save automatically. Final forecasts are retained with the experiment."),
      shiny::tags$details(shiny::tags$summary("Reproducibility details"),
        shiny::p("Saved artifacts include the data hash, training and holdout rows, fitted model objects or Chronos responses, imputation logs, and R session information. Final refits are separate artifacts.")),
      shiny::p(class = "muted", "Experiments are stored in this app’s configured workspace. Shared or cloud hosting needs appropriate storage and access controls.")),
    shiny::div(class = "section-note", "Chronos responses retain model revision and request provenance. Open an experiment, then use Ask the series to discuss its results.")),
  footer = shiny::div(class = "app-footer", shiny::span("FRED Nowcasting Lab"),
    shiny::span("A research workbench for time-series forecasting."))
)

server <- function(input, output, session) {
  job_error <- shiny::reactiveVal(NULL)
  refit_method <- shiny::reactiveVal(NULL)
  report_job_error <- function(action, detail) job_error(list(action = action, detail = detail))
  shiny::observeEvent(input$dismiss_job_error, job_error(NULL), ignoreInit = TRUE)
  snapshot <- shiny::reactiveVal(NULL)
  run <- shiny::reactiveVal(NULL)
  final <- shiny::reactiveVal(NULL)
  revision <- shiny::reactiveVal(0L)
  imputation_applied <- shiny::reactiveVal(NULL)
  imputation_window <- shiny::reactiveVal(NULL)
  root <- project_root; storage <- experiment_dir()
  progress_dir <- tempfile("nowl-progress-")
  dir.create(progress_dir, mode = "0700")
  session$onSessionEnded(function() unlink(progress_dir, recursive = TRUE))
  active_progress <- shiny::reactiveVal(NULL)
  begin_progress <- function(action, total, unit, origins = 1L) {
    previous <- shiny::isolate(active_progress())
    if (!is.null(previous)) unlink(previous$path)
    path <- tempfile("job-", tmpdir = progress_dir, fileext = ".json")
    write_job_progress(path, list(total = total, completed = 0L, failed = 0L,
      unit = unit, stage = "starting", model = NULL, origin = NULL, origins = origins))
    active_progress(list(action = action, path = path))
    path
  }
  analysis_chat_server("analysis", snapshot, shiny::reactive(input$history), run)

  load_task <- shiny::ExtendedTask$new(function(payload) background_job("fetch", payload, root, storage)) |>
    bslib::bind_task_button("load_data")
  evaluate_task <- shiny::ExtendedTask$new(function(spec, progress_file) background_job("evaluate", spec, root, storage, progress_file)) |>
    bslib::bind_task_button("run_models")
  refit_task <- shiny::ExtendedTask$new(function(payload, progress_file) background_job("refit", payload, root, storage, progress_file)) |>
    bslib::bind_task_button("refit")
  busy <- shiny::reactive(any(c(load_task$status(), evaluate_task$status(), refit_task$status()) == "running"))

  apply_snapshot <- function(x) {
    snapshot(x)
    imputation_applied(NULL)
    imputation_window(NULL)
    last <- max(x$data$date)
    start <- max(min(x$data$date), seq(last, by = "-10 years", length.out = 2L)[2L])
    shiny::updateDateRangeInput(session, "history", start = start, end = last,
      min = min(x$data$date), max = last)
    h <- if (x$metadata$frequency == "Monthly") 12L else 4L
    shiny::updateNumericInput(session, "holdout", value = h)
    shiny::updateNumericInput(session, "horizon", value = h)
    shiny::updateNumericInput(session, "initial", value = 5L * h, min = max(12L, 3L * h))
    shiny::updateNumericInput(session, "slice_step", value = if (h == 12L) 3L else 1L)
    shiny::updateCheckboxInput(session, "seasonal", value = grepl("Not seasonally|NSA", x$metadata$seasonal_adjustment, ignore.case = TRUE))
  }
  session$onFlushed(function() {
    # Always show an honest, inspectable first screen without requiring a secret.
    if (!fred_key_available()) apply_snapshot(demo_snapshot())
  }, once = TRUE)

  shiny::observeEvent(input$load_data, {
    if (busy()) return(shiny::showNotification("Please wait for the current job to finish.", type = "message"))
    payload <- list(source = input$source, id = input$series)
    if (identical(input$source, "fred")) {
      if (length(input$fetch_range) != 2L || anyNA(input$fetch_range) ||
          input$fetch_range[[1]] > input$fetch_range[[2]] ||
          (identical(input$vintage_mode, "specific") && (is.null(input$vintage_date) || is.na(input$vintage_date)))) {
        return(shiny::showNotification("Choose valid observation dates and a valid vintage date.", type = "error"))
      }
      payload$observation_start <- input$fetch_range[[1]]
      payload$observation_end <- input$fetch_range[[2]]
      payload$vintage_date <- if (identical(input$vintage_mode, "specific")) input$vintage_date else NULL
    }
    job_error(NULL)
    load_task$invoke(payload)
  })
  shiny::observeEvent(load_task$result(), {
    result <- load_task$result()
    if (!result$ok) return(report_job_error("fetch", result$error))
    apply_snapshot(result$value)
    shiny::showNotification("The series is loaded. Choose a historical window and evaluate the methods.", type = "message")
  })

  # Missing values in the currently selected window only. Gaps outside the
  # window are not the analyst's problem to solve for this experiment.
  window_gaps <- shiny::reactive({
    shiny::req(snapshot(), input$history)
    tryCatch(find_gaps(snapshot()$data, input$history[[1]], input$history[[2]]),
      error = function(e) data.frame(date = as.Date(character())))
  })
  shiny::observeEvent(input$history, {
    if (!identical(as.character(input$history), imputation_window())) imputation_applied(NULL)
  }, ignoreInit = TRUE)

  output$imputation_ui <- shiny::renderUI({
    gaps <- window_gaps()
    if (!nrow(gaps)) return(NULL)
    applied <- imputation_applied()
    methods <- imputation_methods()
    tooltip_text <- paste(vapply(names(methods), function(id)
      paste0(methods[[id]]$label, ": ", methods[[id]]$description), character(1)),
      collapse = "\n\n")
    shiny::div(
      if (is.null(applied)) shiny::div(class = "validation-note",
        shiny::strong(paste(nrow(gaps), "observation(s) are missing in this window.")),
        shiny::br(), "Choose and apply an imputation method before evaluating. Red markers show the missing periods."),
      shiny::div(class = "imputation-controls",
        shiny::selectInput("imputation_method",
          label = shiny::tagList("Imputation method",
            bslib::tooltip(shiny::icon("circle-question"), tooltip_text, placement = "right")),
          choices = c("Choose a method…" = "",
            stats::setNames(names(methods), vapply(methods, `[[`, character(1), "label"))),
          selected = if (!is.null(applied)) applied$method else ""),
        shiny::actionButton("apply_imputation", "Apply imputation", class = "btn-outline-primary")),
      if (!is.null(applied)) shiny::div(class = "imputation-log",
        shiny::strong(paste(if (identical(input$validation, "expanding")) "Imputation preview:" else "Applied:", applied$method_label)),
        if (identical(input$validation, "expanding")) shiny::p(class = "field-help",
          "Evaluation recomputes imputation inside each training slice. Missing holdout targets are excluded from scores; they are never imputed."),
        shiny::tags$pre(paste(imputation_log_lines(applied), collapse = "\n")))
    )
  })

  shiny::observeEvent(input$apply_imputation, {
    shiny::req(snapshot(), input$imputation_method)
    gaps <- window_gaps()
    if (!nrow(gaps)) return(NULL)
    result <- tryCatch({
      window <- select_history_base(snapshot(), input$history[[1]], input$history[[2]])
      impute_missing(window, input$imputation_method)
    }, error = function(e) {
      shiny::showNotification(conditionMessage(e), type = "error", duration = NULL); NULL
    })
    if (!is.null(result)) {
      imputation_applied(result$log)
      imputation_window(as.character(input$history))
      shiny::showNotification(paste("Imputed", result$log$n, "value(s) with",
        result$log$method_label), type = "message")
    }
  })

  current_spec <- shiny::reactive({
    shiny::req(snapshot(), input$history)
    imp <- imputation_applied()
    imputation <- if (!is.null(imp) && nrow(window_gaps())) list(method = imp$method, log = imp) else NULL
    new_run_spec(snapshot(), input$history[[1]], input$history[[2]], input$holdout,
      horizon = periods_per_year(snapshot()$metadata$frequency), models = input$methods,
      seasonal = input$seasonal, imputation = imputation, validation = input$validation,
      initial = input$initial, step = input$slice_step)
  })
  shiny::observeEvent(input$run_models, {
    if (busy()) return(shiny::showNotification("Please wait for the current job to finish.", type = "message"))
    if (is.null(snapshot())) return(shiny::showNotification("Load a series first.", type = "error"))
    if (nrow(window_gaps()) && is.null(imputation_applied())) {
      return(shiny::showNotification(paste("This window has", nrow(window_gaps()),
        "missing observation(s). Choose an imputation method and apply it before evaluating."),
        type = "error", duration = NULL))
    }
    spec <- tryCatch(current_spec(), error = function(e) {
      shiny::showNotification(conditionMessage(e), type = "error", duration = NULL); NULL
    })
    if (!is.null(spec)) {
      job_error(NULL)
      rolling <- identical(spec$validation, "expanding")
      origins <- if (rolling) nrow(spec$slice_plan) else 1L
      progress_file <- begin_progress("evaluate", length(spec$models) * origins,
        if (rolling) "model fits" else "models", origins)
      evaluate_task$invoke(spec, progress_file)
    }
  })
  set_run <- function(x) {
    run(x)
    finals <- x$final_forecasts
    latest <- if (length(finals)) finals[[length(finals)]] else NULL
    available <- stats::setNames(names(x$fits), model_label(names(x$fits)))
    shiny::updateCheckboxGroupInput(session, "visible_models", choices = available, selected = names(x$fits))
    shiny::updateSelectInput(session, "diagnostic_model", choices = stats::setNames(x$spec$models, model_label(x$spec$models)), selected = names(x$fits)[[1]])
    shiny::updateSelectInput(session, "heatmap_model", choices = stats::setNames(x$spec$models, model_label(x$spec$models)), selected = names(x$fits)[[1]])
    plan <- x$spec$slice_plan
    slice_choices <- if (is.null(plan)) c("Original holdout" = "single") else
      stats::setNames(plan$slice_id, paste(plan$origin, "·", plan$n_train, "training ·", plan$test_start, "to", plan$test_end))
    shiny::updateSelectInput(session, "inspect_slice", choices = slice_choices, selected = utils::tail(unname(slice_choices), 1L))
    refittable <- intersect(names(x$fits), names(model_labels))
    ranked <- x$scores$model[x$scores$model %in% refittable]
    selected <- if (!is.null(latest) && latest$fit$id %in% refittable) latest$fit$id else
      if (length(ranked)) ranked[[1L]] else if (length(refittable)) refittable[[1L]] else character()
    shiny::updateSelectInput(session, "forecast_model",
      choices = stats::setNames(refittable, model_label(refittable)), selected = selected)
    shiny::updateNumericInput(session, "horizon",
      value = if (is.null(latest)) x$spec$horizon else latest$fit$horizon)
    final(latest)
    revision(revision() + 1L)
  }
  shiny::observeEvent(evaluate_task$result(), {
    result <- evaluate_task$result()
    if (!result$ok) return(report_job_error("evaluate", result$error))
    set_run(result$value)
    bslib::nav_select("workspace", "compare", session = session)
    shiny::showNotification("Your evaluation is saved. Compare the results before choosing a method to forecast.", type = "message")
  })
  shiny::observeEvent(input$refit, {
    if (busy()) return(shiny::showNotification("Please wait for the current job to finish.", type = "message"))
    if (is.null(run())) return(shiny::showNotification("Evaluate models first.", type = "error"))
    shiny::req(input$forecast_model)
    job_error(NULL)
    refit_method(input$forecast_model)
    progress_file <- begin_progress("refit", 1L, "model fits")
    refit_task$invoke(list(run = run(), model = input$forecast_model, horizon = input$horizon), progress_file)
  })
  shiny::observeEvent(refit_task$result(), {
    result <- refit_task$result()
    if (!result$ok) return(report_job_error("refit", result$error))
    set_run(result$value)
    shiny::showNotification("Forecast saved with your experiment.", type = "message")
  })
  # Unexpected future/worker failures should be visible without dropping old results.
  for (task in list(load_task, evaluate_task, refit_task)) local({
    t <- task
    shiny::observe({
      if (t$status() == "error") tryCatch(t$result(), error = function(e)
        report_job_error("worker", "The background worker failed. Retry the job when you are ready."))
    })
  })

  output$key_status <- shiny::renderUI(shiny::tagList(
    shiny::div(class = if (fred_key_available()) "key-ready" else "key-missing",
      if (fred_key_available()) "FRED connection configured." else "FRED is not configured here. You can explore the offline demo."),
    if (!fred_key_available()) configuration_help("FRED setup", "Configure FRED_API_KEY on the server, or in the ignored local .Renviron file, and restart the app.")))
  output$chronos_status <- shiny::renderUI(shiny::tagList(
    shiny::div(class = if (chronos_configured()) "key-ready" else "key-missing",
      if (chronos_configured()) "Chronos service configured." else "Chronos is unavailable until its service is configured."),
    if (!chronos_configured()) configuration_help("Chronos setup", "Configure CHRONOS_SERVICE_URL, MODAL_KEY, and MODAL_SECRET on the server, or in the ignored local .Renviron file.")))
  output$job_status <- shiny::renderUI({
    state <- workbench_job_state(load_task$status(), evaluate_task$status(), refit_task$status(), refit_method())
    active <- active_progress()
    if (!is.null(state) && !is.null(active) && identical(state$action, active$action)) {
      shiny::invalidateLater(300, session)
      state$progress <- read_job_progress(active$path)
    }
    job_status_ui(state, job_error())
  })
  # The empty status region is hidden between jobs, but must still receive updates.
  shiny::outputOptions(output, "job_status", suspendWhenHidden = FALSE)
  output$split_preview <- shiny::renderUI({
    if (is.null(snapshot())) return(shiny::div(class = "field-help", "Load a series to preview dates."))
    tryCatch({
      spec <- current_spec(); n <- nrow(spec$history); cut <- n - spec$holdout
      if (!is.null(spec$slice_plan)) {
        plan <- spec$slice_plan
        return(shiny::div(class = "split-preview",
          shiny::div(shiny::span("WORKLOAD"), paste(nrow(plan), "origins ×", length(spec$models), "methods =", nrow(plan) * length(spec$models), "fits")),
          shiny::tags$small(paste("First origin", min(plan$origin), "· Last origin", max(plan$origin))),
          shiny::div(shiny::span("HOLDOUT"), paste(spec$holdout, "periods per origin")),
          shiny::tags$small(paste("Step", spec$step, "·", n - utils::tail(plan$n_train, 1) - spec$holdout, "trailing periods outside validation"))))
      }
      shiny::div(class = "split-preview",
        shiny::div(shiny::span("TRAIN"), paste(cut, "observations")),
        shiny::tags$small(paste(period_labels(spec$history$date[[1]], spec$snapshot$metadata$frequency), "–",
          period_labels(spec$history$date[[cut]], spec$snapshot$metadata$frequency))),
        shiny::div(shiny::span("HOLDOUT"), paste(spec$holdout, "observations")),
        shiny::tags$small(paste(period_labels(spec$history$date[[cut + 1L]], spec$snapshot$metadata$frequency), "–",
          period_labels(spec$history$date[[n]], spec$snapshot$metadata$frequency))))
    }, error = function(e) shiny::div(class = "validation-note", conditionMessage(e)))
  })
  output$slice_preview <- DT::renderDT({
    shiny::req(snapshot())
    spec <- tryCatch(current_spec(), error = function(e) { shiny::validate(shiny::need(FALSE, conditionMessage(e))) })
    p <- spec$slice_plan
    if (is.null(p)) {
      p <- data.frame(Origin = spec$history$date[nrow(spec$history) - spec$holdout],
        `Training periods` = nrow(spec$history) - spec$holdout, `Evaluation periods` = spec$holdout, check.names = FALSE)
    } else {
      p <- p[c("slice_id", "train_start", "origin", "n_train", "test_start", "test_end", "observed_targets")]
      names(p) <- c("Slice", "Training start", "Forecast origin", "Training periods", "Holdout start", "Holdout end", "Observed targets")
    }
    DT::datatable(p, rownames = FALSE, options = list(dom = "tip", pageLength = 5, scrollX = TRUE))
  })
  inspected_run <- shiny::reactive({ shiny::req(run()); evaluation_slice(run(), input$inspect_slice) })
  output$data_banner <- shiny::renderUI({
    x <- snapshot()
    if (is.null(x)) return(empty_state("Load a series to get started.", "Choose a FRED series and select Load series, or start with the offline demo.", illustration = FALSE))
    shiny::div(class = "data-banner", shiny::div(shiny::span(class = "source-badge", x$metadata$id),
      shiny::strong(x$metadata$title), shiny::p(paste(x$metadata$source, "·", x$metadata$seasonal_adjustment))),
      shiny::span(class = "vintage-note", if (x$metadata$id == "AIRPASSENGERS") "OFFLINE DEMO · NOT FRED" else
        paste(if (identical(x$metadata$vintage_mode, "specific")) "SELECTED VINTAGE ·" else "LATEST VINTAGE ·", x$metadata$as_of)))
  })
  output$series_metrics <- shiny::renderUI({
    shiny::req(snapshot()); x <- snapshot(); d <- x$data
    shiny::div(class = "metrics-grid", metric("LATEST OBSERVATION", fmt(utils::tail(d$value, 1)), x$metadata$units),
      metric("REFERENCE PERIOD", period_labels(max(d$date), x$metadata$frequency), "Observation period, not release date"),
      metric("FREQUENCY", x$metadata$frequency, paste(nrow(d), "available observations")))
  })
  output$history_plot <- plotly::renderPlotly({
    shiny::req(snapshot())
    d <- tryCatch(select_history_base(snapshot(), input$history[[1]], input$history[[2]]), error = function(e) NULL)
    shiny::validate(shiny::need(!is.null(d), "Choose a complete historical window."))
    applied <- imputation_applied()
    gaps <- window_gaps()
    shaded <- if (identical(input$validation, "expanding") && length(input$initial) == 1L && is.finite(input$initial))
      max(0L, nrow(d) - input$initial) else input$holdout
    # Before imputation: mark the holes. After: mark the repairs instead.
    if (!is.null(applied) && nrow(gaps)) {
      imp_values <- data.frame(date = applied$dates, value = applied$values)
      d$value[match(applied$dates, d$date)] <- applied$values
      plotly::ggplotly(history_plot(snapshot(), d, shaded, imputed = imp_values), tooltip = c("x", "y")) |>
        plotly::config(displayModeBar = FALSE)
    } else {
      plotly::ggplotly(history_plot(snapshot(), d, shaded, gaps = gaps), tooltip = c("x", "y")) |>
        plotly::config(displayModeBar = FALSE)
    }
  })
  output$observations <- DT::renderDT({
    shiny::req(snapshot())
    DT::datatable(snapshot()$data[order(snapshot()$data$date, decreasing = TRUE), ], rownames = FALSE,
      options = list(pageLength = 8, dom = "tip"), colnames = c("Reference date", "Observed value"))
  })

  output$comparison_state <- shiny::renderUI({
    if (is.null(run())) return(empty_state("Evaluate models to see a comparison.", "Load a series, choose your window and methods, then select Evaluate models.", illustration = FALSE))
    x <- run()
    changed <- tryCatch(!identical(evaluation_signature(current_spec()), evaluation_signature(x$spec)), error = function(e) TRUE)
    shiny::div(class = "run-context", shiny::strong(paste(x$spec$snapshot$metadata$id, "·", x$id)),
      shiny::p(paste("Evaluated", x$created_at, "·", x$spec$snapshot$metadata$vintage_policy)),
      if (changed) shiny::div(class = "validation-note", "Settings have changed. These results belong to the saved experiment. Evaluate again to use the new settings."),
      if (length(x$failures)) shiny::div(class = "validation-note", if (is.null(x$slices))
        paste("Some methods failed:", paste(names(x$failures), unlist(x$failures), sep = ": ", collapse = "; ")) else
        paste(nrow(x$slice_failures), "slice/method fits failed. Incomplete methods are ranked after complete methods; inspect failures below.")))
  })
  output$evaluation_metrics <- shiny::renderUI({
    shiny::req(run()); x <- run(); best <- x$scores[1, ]
    valid_best <- is.null(x$slices) || isTRUE(best$complete)
    shiny::div(class = "metrics-grid", metric(if (is.null(x$slices)) "LOWEST HOLDOUT MAE" else "BEST COMPLETE METHOD",
        if (valid_best) model_label(best$model) else "No complete method", if (valid_best) paste("MAE", fmt(best$MAE)) else "Inspect slice failures"),
      metric("SKILL VS NAIVE", if (valid_best && is.finite(best$skill_vs_naive)) paste0(fmt(100 * best$skill_vs_naive, 1), "%") else "Undefined",
        "Positive means lower mean absolute error"),
      metric("EVALUATION SAMPLE", if (is.null(x$slices)) paste(nrow(x$holdout), "periods") else paste(length(x$slices), "origins"),
        if (is.null(x$slices)) paste(nrow(x$training), "training observations") else
          paste(x$spec$holdout, "periods ahead · step", x$spec$step)))
  })
  output$evaluation_plot <- plotly::renderPlotly({
    shiny::req(run(), input$visible_models)
    plotly::ggplotly(evaluation_plot(inspected_run(), input$visible_models), tooltip = c("x", "y", "colour")) |>
      plotly::config(displayModeBar = FALSE)
  })
  output$scores <- DT::renderDT({
    shiny::req(run()); x <- run()$scores
    if (!"point_statistic" %in% names(x)) x$point_statistic <- "mean"
    if (!"WIS_intervals" %in% names(x)) x$WIS_intervals <- "80%+95%"
    x$model <- model_label(x$model)
    if ("complete" %in% names(x)) x$model <- paste0(x$model, ifelse(x$complete, "", " · incomplete"))
    extra <- intersect(c("successful_slices", "planned_slices", "failed_slices", "paired_n", "scored_slices", "complete"), names(x))
    x <- x[c("model", "point_statistic", "MAE", "RMSE", "MASE", "WIS", "WIS_intervals",
      "coverage80", "coverage95", "width80", "width95", "n_test", "fit_seconds", "skill_vs_naive", extra)]
    names(x) <- c("Method", "Point statistic", "MAE", "RMSE", "MASE", "WIS", "WIS intervals",
      "80% coverage", "95% coverage", "80% width", "95% width", "Scored forecasts", "Fit / request seconds", "Skill vs naive",
      if (length(extra)) c("Successful slices", "Planned slices", "Failed slices", "Matched naive forecasts", "Scored slices", "Complete"))
    DT::datatable(x, rownames = FALSE, options = list(dom = "t", scrollX = TRUE, ordering = TRUE, pageLength = 10)) |>
      DT::formatRound(c("MAE", "RMSE", "MASE", "WIS", "80% width", "95% width", "Fit / request seconds"), 3) |>
      DT::formatPercentage(c("80% coverage", "95% coverage", "Skill vs naive"), 1)
  })
  output$scoring_note <- shiny::renderText({
    if (is.null(run())) return("New experiments compare median point forecasts and WIS using the shared 80% interval. Chronos has no 95% interval.")
    old <- is.null(run()$spec$point_statistic)
    paste(if (old) "Saved experiment: original mean forecasts and WIS using 80%+95% intervals." else
      "Point errors use medians for every model. WIS uses the shared 80% interval for every model; unavailable 95% intervals stay blank.",
      if (!is.null(run()$slices)) paste("Scores pool observed origin/lead pairs, including overlaps. RMSE uses pooled squared errors.",
        "Complete methods rank first; MAE among incomplete methods covers different slices. Skill uses matching naive origin/lead pairs.",
        "Missing targets are excluded. Each MASE error uses its own slice's training scale; undefined scales are excluded."),
      "MASE uses a training-only seasonal scale. Skill = 1 − MAE / naive MAE. A short holdout gives uncertain rankings.")
  })
  output$rolling_views <- shiny::renderUI({
    if (is.null(run()) || is.null(run()$slices)) return(NULL)
    shiny::tagList(
      chart_card("Accuracy by forecast horizon", "MAE at each lead time, pooled over observed targets across origins.",
        plotly::plotlyOutput("horizon_plot", height = "300px")),
      chart_card("Accuracy over forecast origins", "Each point summarizes a full Y-period forecast issued at that origin. Failed fits have no score.",
        plotly::plotlyOutput("origin_plot", height = "300px")),
      chart_card("Where do errors concentrate?", "Absolute error by origin and lead time. Gray cells indicate failed forecasts or missing observed targets.",
        shiny::tagList(shiny::selectInput("heatmap_model", "Heatmap method", choices = stats::setNames(run()$spec$models, model_label(run()$spec$models))),
          plotly::plotlyOutput("heatmap_plot", height = "380px"))),
      bslib::accordion(
        bslib::accordion_panel("Slice scores and forecasts",
          shiny::downloadButton("download_slice_scores", "Export slice scores"),
          shiny::downloadButton("download_predictions", "Export all validation forecasts"), DT::DTOutput("slice_scores")),
        bslib::accordion_panel("Scores by horizon", shiny::downloadButton("download_horizon_scores", "Export horizon scores"), DT::DTOutput("horizon_scores")),
        bslib::accordion_panel("Slice failures", DT::DTOutput("slice_failures")), open = FALSE))
  })
  output$horizon_plot <- plotly::renderPlotly({
    shiny::req(run()$slices)
    plotly::ggplotly(validation_horizon_plot(run()), tooltip = c("x", "y", "colour")) |> plotly::config(displayModeBar = FALSE)
  })
  output$origin_plot <- plotly::renderPlotly({
    shiny::req(run()$slices)
    plotly::ggplotly(validation_origin_plot(run()), tooltip = c("x", "y", "colour")) |> plotly::config(displayModeBar = FALSE)
  })
  output$heatmap_plot <- plotly::renderPlotly({
    shiny::req(run()$slices, input$heatmap_model)
    plotly::ggplotly(validation_heatmap(run(), input$heatmap_model), tooltip = c("x", "y", "fill")) |> plotly::config(displayModeBar = FALSE)
  })
  validation_table <- function(x, index) {
    x$model <- model_label(x$model)
    columns <- c("model", index, "MAE", "RMSE", "MASE", "WIS", "n_test", "skill_vs_naive", "failed_slices")
    x <- x[columns]
    names(x) <- c("Method", if (index == "origin") "Forecast origin" else "Periods ahead", "MAE", "RMSE", "MASE", "WIS",
      "Scored forecasts", "Skill vs naive", "Failed slices")
    DT::datatable(x, rownames = FALSE, options = list(dom = "tip", pageLength = 8, scrollX = TRUE)) |>
      DT::formatStyle("Failed slices", color = DT::styleInterval(0, c(lab_colors[["muted"]], lab_colors[["red"]]))) |>
      DT::formatRound(c("MAE", "RMSE", "MASE", "WIS"), 3) |> DT::formatPercentage("Skill vs naive", 1)
  }
  output$slice_scores <- DT::renderDT({ shiny::req(run()$slices); validation_table(run()$slice_scores, "origin") })
  output$horizon_scores <- DT::renderDT({ shiny::req(run()$slices); validation_table(run()$horizon_scores, "step") })
  output$slice_failures <- DT::renderDT({
    shiny::req(run()$slices)
    x <- run()$slice_failures; x$model <- model_label(x$model)
    DT::datatable(x, rownames = FALSE, colnames = c("Slice", "Forecast origin", "Method", "Error"), options = list(dom = "tip", scrollX = TRUE))
  })
  output$error_plot <- plotly::renderPlotly({
    shiny::req(run(), input$diagnostic_model)
    plotly::ggplotly(residual_plot(inspected_run(), input$diagnostic_model), tooltip = c("x", "y")) |>
      plotly::config(displayModeBar = FALSE)
  })
  output$fit_details <- shiny::renderUI({
    shiny::req(run(), input$diagnostic_model)
    view <- inspected_run()
    fit <- view$fits[[input$diagnostic_model]]
    if (is.null(fit)) return(shiny::div(class = "validation-note", paste("This method failed in the selected slice:", view$failures[[input$diagnostic_model]])))
    shiny::tagList(shiny::div(class = "detail-row", shiny::strong("Method"), model_label(fit$id)),
      shiny::div(class = "detail-row", shiny::strong("Training rows"), fit$n_train),
      shiny::div(class = "detail-row", shiny::strong("Fit / request seconds"), fmt(fit$fit_seconds, 3)),
      shiny::div(class = "detail-row", shiny::strong("Package version"), fit$versions$package),
      shiny::div(class = "detail-row", shiny::strong("Seed"), if (fit$id == "chronos") "Pretrained CPU inference" else fit$seed),
      if (fit$id == "chronos") {
        response <- fit$engine$response
        shiny::tagList(shiny::div(class = "detail-row", shiny::strong("Model revision"), shiny::tags$code(substr(response$model_revision, 1, 12))),
          shiny::div(class = "detail-row", shiny::strong("Service inference seconds"), fmt(response$inference_seconds, 3)),
          shiny::p(class = "muted", paste("Point: median. Native interval: 80%. Request", response$request_id)))
      },
      if (!is.null(view$slice_imputation)) shiny::div(class = "detail-row",
        shiny::strong("Training imputation"), view$slice_imputation$method_label,
        paste0(" (", view$slice_imputation$n, " value(s))")),
      if (fit$id == "arima") shiny::tags$pre(paste(capture.output(print(fit$engine)), collapse = "\n")),
      if (length(fit$warnings)) shiny::tags$ul(lapply(fit$warnings, shiny::tags$li)) else shiny::p(class = "muted", "No fit warnings."))
  })

  output$forecast_state <- shiny::renderUI({
    if (is.null(run())) return(empty_state("Evaluate the models before forecasting.", "Evaluate models and inspect their holdout performance before choosing a method to forecast.", illustration = FALSE))
    x <- run()
    shiny::div(class = "run-context", shiny::strong(paste(x$spec$snapshot$metadata$id, "·", x$spec$snapshot$metadata$title)),
      shiny::p(paste(if (identical(input$forecast_model, "chronos")) "Chronos context uses" else "Refit uses",
        nrow(x$spec$history), "observations from", min(x$spec$history$date), "through",
        paste0(max(x$spec$history$date), "."),
        "History and model settings come from the saved evaluation. Choose the forecast horizon below.")),
      if (any(!names(x$fits) %in% names(model_labels))) shiny::p(class = "validation-note",
        "Archived methods retain their saved scores and forecasts. Select a supported method to generate a new forecast."),
      shiny::p(class = "muted", paste("Validation evaluated leads 1–", x$spec$holdout,
        ". Final horizons beyond that range have not been evaluated in this experiment.", sep = "")),
      if (!is.null(x$spec$imputation)) shiny::p(class = "muted",
        paste("Training imputation:", imputation_methods()[[x$spec$imputation$method]]$label,
          if (!is.null(x$slices)) "· applied separately within each training slice and recomputed for the final full-history fit." else
            "· recorded in the saved evaluation.")))
  })
  output$forecast_preview_state <- shiny::renderUI({
    if (!is.null(run()) && is.null(final())) empty_state("Choose a method and forecast horizon.",
      "Choose a method and future horizon, then select Generate final forecast.", illustration = FALSE)
  })
  output$forecast_metrics <- shiny::renderUI({
    shiny::req(run(), final()); f <- final()
    shiny::div(class = "metrics-grid", metric("SELECTED METHOD", model_label(f$fit$id),
        if (f$fit$id == "chronos") "Conditioned on the full selected history" else "Refitted on the full selected history"),
      metric("FORECAST HORIZON", paste(nrow(f$predictions), "periods"), run()$spec$snapshot$metadata$frequency),
      metric("FIRST FORECAST", fmt(normalize_predictions(f$predictions)$point[[1]]),
        paste(period_labels(f$predictions$date[[1]], f$fit$frequency), "·", normalize_predictions(f$predictions)$point_statistic[[1]])))
  })
  output$interval_note <- shiny::renderText({
    if (is.null(final())) return("Forecast lines show the evaluated point statistic. Shading shows available prediction intervals.")
    pred <- normalize_predictions(final()$predictions)
    paste("Line:", pred$point_statistic[[1]], "forecast.", if (all(is.na(pred$lo95)))
      "Shading: native 80% interval. This model does not supply a 95% interval." else
      "Darker shading: 80% interval. Lighter shading: 95% interval.")
  })
  output$forecast_plot <- plotly::renderPlotly({
    shiny::req(run(), final())
    plotly::ggplotly(forecast_plot(run(), final()), tooltip = c("x", "y", "ymin", "ymax")) |>
      plotly::config(displayModeBar = FALSE)
  })
  output$forecast_values <- DT::renderDT({
    shiny::req(final())
    x <- normalize_predictions(final()$predictions)[c("date", "step", "point", "point_statistic", "mean", "median", "lo80", "hi80", "lo95", "hi95")]
    for (name in c("mean", "lo95", "hi95")) if (all(is.na(x[[name]]))) x[[name]] <- NULL
    if (all(x$point_statistic == "median")) x$median <- NULL
    numeric_fields <- intersect(c("point", "mean", "median", "lo80", "hi80", "lo95", "hi95"), names(x))
    labels <- c(date = "Reference period", step = "Horizon", point = "Forecast", point_statistic = "Point statistic",
      mean = "Mean", median = "Median", lo80 = "80% lower", hi80 = "80% upper", lo95 = "95% lower", hi95 = "95% upper")
    names(x) <- unname(labels[names(x)])
    DT::datatable(x, rownames = FALSE, options = list(dom = "tip", pageLength = 12, scrollX = TRUE)) |>
      DT::formatRound(unname(labels[numeric_fields]), 3)
  })

  saved <- shiny::reactive({ revision(); list_experiments(storage) })
  shiny::observe({
    x <- saved()
    choices <- if (nrow(x)) stats::setNames(x$id,
      paste(x$series, "·", x$created_at, "·", x$id)) else character()
    shiny::updateSelectInput(session, "saved_run", choices = choices)
  })
  shiny::observeEvent(input$refresh_saved, revision(revision() + 1L))
  output$saved_empty <- shiny::renderUI({
    if (!nrow(saved())) empty_state("No experiments have been saved yet.",
      "Run an evaluation to save your first experiment here.", illustration = FALSE)
  })
  output$saved_table <- DT::renderDT(DT::datatable(saved(), rownames = FALSE,
    options = list(pageLength = 8, dom = "tip", scrollX = TRUE)))
  shiny::observeEvent(input$open_saved, {
    shiny::req(input$saved_run)
    if (busy()) return(shiny::showNotification("Please wait for the current job to finish.", type = "message"))
    tryCatch({
      x <- load_experiment(input$saved_run, storage)
      apply_snapshot(x$spec$snapshot)
      shiny::updateDateRangeInput(session, "history", start = x$spec$requested_start, end = x$spec$requested_end)
      shiny::updateNumericInput(session, "holdout", value = x$spec$holdout)
      shiny::updateRadioButtons(session, "validation", selected = if (is.null(x$spec$validation)) "single" else x$spec$validation)
      if (!is.null(x$slices)) {
        shiny::updateNumericInput(session, "initial", value = x$spec$initial)
        shiny::updateNumericInput(session, "slice_step", value = x$spec$step)
      }
      shiny::updateCheckboxGroupInput(session, "methods", selected = intersect(x$spec$models, c("arima", "laplace", "chronos")))
      shiny::updateCheckboxInput(session, "seasonal", value = x$spec$seasonal)
      imputation_applied(if (!is.null(x$spec$imputation)) x$spec$imputation$log else NULL)
      imputation_window(as.character(c(x$spec$requested_start, x$spec$requested_end)))
      shiny::updateRadioButtons(session, "source", selected = if (x$spec$snapshot$metadata$id == "AIRPASSENGERS") "demo" else "fred")
      if (x$spec$snapshot$metadata$id != "AIRPASSENGERS") {
        meta <- x$spec$snapshot$metadata
        shiny::updateSelectizeInput(session, "series", selected = meta$id)
        shiny::updateDateRangeInput(session, "fetch_range", start = if (!is.null(meta$observation_start)) meta$observation_start else "1900-01-01",
          end = if (!is.null(meta$observation_end)) meta$observation_end else meta$as_of)
        shiny::updateRadioButtons(session, "vintage_mode", selected = if (identical(meta$vintage_mode, "specific")) "specific" else "latest")
        if (identical(meta$vintage_mode, "specific")) shiny::updateDateInput(session, "vintage_date", value = meta$as_of)
      }
      set_run(x)
      bslib::nav_select("workspace", "compare", session = session)
    }, error = function(e) shiny::showNotification("This experiment could not be restored. Check its files and package versions.", type = "error", duration = NULL))
  })
  output$download_scores <- shiny::downloadHandler(filename = function() paste0(run()$id, "-scores.csv"),
    content = function(file) { shiny::req(run()); utils::write.csv(run()$scores, file, row.names = FALSE) })
  for (name in c("slice_scores", "horizon_scores", "predictions")) local({
    field <- name
    output[[paste0("download_", field)]] <- shiny::downloadHandler(filename = function() paste0(run()$id, "-", field, ".csv"),
      content = function(file) { shiny::req(run()$slices); utils::write.csv(run()[[field]], file, row.names = FALSE) })
  })
  output$download_forecast <- shiny::downloadHandler(filename = function() paste0(run()$id, "-forecast.csv"),
    content = function(file) { shiny::req(final()); utils::write.csv(final()$predictions, file, row.names = FALSE) })
}

shiny::shinyApp(ui, server)
