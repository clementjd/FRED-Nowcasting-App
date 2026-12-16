# Presentation helpers shared by the workbench and the analysis module.
nowl_image <- function(state = c("ready", "running", "crunching", "error", "flying", "chatting"),
    class = "", animate = TRUE) {
  state <- match.arg(state)
  path <- paste0("branding/nowl-", state)
  image <- shiny::tags$img(src = paste0(path, ".png"), alt = "",
    class = paste("nowl-image", class), width = 128, height = 144)
  if (!animate || !state %in% c("running", "crunching")) return(image)
  # Static by default: browsers select the GIF only when motion is preferred.
  shiny::tags$picture(
    shiny::tags$source(media = "(prefers-reduced-motion: no-preference)",
      srcset = paste0(path, ".gif")), image)
}

page_heading <- function(label, title, text, illustration = "ready") {
  shiny::div(class = "page-heading",
    shiny::div(class = "heading-copy", shiny::div(class = "eyebrow", label),
      shiny::h1(title), shiny::p(text)),
    if (!identical(illustration, FALSE)) nowl_image(illustration,
      paste("heading-owl", paste0("heading-owl-", illustration)), animate = FALSE))
}

settings_section <- function(number, title, ...) {
  shiny::tags$details(class = "settings-section", open = NA,
    shiny::tags$summary(shiny::span(class = "section-number", number),
      shiny::span(title)), shiny::div(class = "settings-body", ...))
}

empty_state <- function(title, text, illustration = TRUE) {
  shiny::div(class = "empty-state", if (illustration) nowl_image("ready"),
    shiny::div(shiny::h3(title), shiny::p(text)))
}

workbench_job_state <- function(fetch, evaluate, refit, model = NULL) {
  statuses <- c(fetch = fetch, evaluate = evaluate, refit = refit)
  active <- names(statuses)[statuses == "running"]
  if (!length(active)) return(NULL)
  action <- active[[1L]]
  label <- switch(action, fetch = "Fetching your data…",
    evaluate = "Nowl is crunching the numbers on the requested models.",
    refit = if (identical(model, "chronos")) "Requesting your forecast…" else "Preparing your forecast…")
  list(action = action, label = label,
    illustration = if (action == "fetch") "running" else "crunching")
}

job_progress_ui <- function(progress) {
  if (is.null(progress)) return(NULL)
  unit <- if (progress$total == 1L) sub("s$", "", progress$unit) else progress$unit
  counts <- paste0(progress$completed, " of ", progress$total, " ", unit,
    " finished. ", progress$total - progress$completed, " remaining.",
    if (progress$failed > 0L) paste0(" ", progress$failed, " failed.") else "")
  detail <- switch(progress$stage,
    starting = "Waiting for the worker…",
    fitting = paste0("Fitting ", model_label(progress$model),
      if (progress$origins > 1L) paste0(" (origin ", progress$origin, " of ", progress$origins, ")") else "", "."),
    scoring = "Calculating scores…", saving = "Saving results…", NULL)
  shiny::tagList(shiny::p(class = "job-progress-count", counts),
    shiny::tags$progress(class = "job-progress", value = progress$completed,
      max = progress$total, `aria-label` = counts),
    if (!is.null(detail)) shiny::p(class = "job-progress-detail", detail))
}

job_status_ui <- function(state = NULL, error = NULL) {
  if (!is.null(state)) return(shiny::div(class = "job-state", role = "status",
    `aria-live` = "polite", `aria-atomic` = "true", nowl_image(state$illustration),
    shiny::div(shiny::strong(state$label),
      job_progress_ui(state$progress),
      shiny::p("You can keep exploring existing results while this runs."))))
  if (is.null(error)) return(NULL)
  explanation <- switch(error$action,
    fetch = "The series could not be loaded. Check the details below and try again.",
    evaluate = "The evaluation could not finish. Check the details below before trying again.",
    refit = "The forecast could not finish. Check the details below before trying again.",
    "The background worker stopped unexpectedly. Your existing results are unchanged; you can retry the job.")
  shiny::div(class = "job-state job-error", role = "alert",
    nowl_image("error"), shiny::div(
      shiny::h3("We couldn’t finish that request."), shiny::p(explanation),
      shiny::p(class = "job-error-detail", error$detail),
      shiny::actionButton("dismiss_job_error", "Dismiss error", class = "btn-sm btn-outline-secondary")))
}

configuration_help <- function(title, text) {
  shiny::tags$details(class = "configuration-help",
    shiny::tags$summary(title), shiny::p(text))
}
