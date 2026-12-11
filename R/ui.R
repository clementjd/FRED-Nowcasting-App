# Presentation helpers shared by the workbench and the analysis module.
nowl_image <- function(state = c("ready", "running", "error"), class = "") {
  state <- match.arg(state)
  path <- paste0("branding/nowl-", state)
  image <- shiny::tags$img(src = paste0(path, ".png"), alt = "",
    class = paste("nowl-image", class), width = 128, height = 144)
  if (state != "running") return(image)
  # Static by default: browsers select the GIF only when motion is preferred.
  shiny::tags$picture(
    shiny::tags$source(media = "(prefers-reduced-motion: no-preference)",
      srcset = paste0(path, ".gif")), image)
}

page_heading <- function(label, title, text, illustration = FALSE) {
  shiny::div(class = "page-heading",
    shiny::div(class = "heading-copy", shiny::div(class = "eyebrow", label),
      shiny::h1(title), shiny::p(text)),
    if (illustration) nowl_image("ready", "heading-owl"))
}

settings_section <- function(number, title, ...) {
  shiny::tags$details(class = "settings-section", open = NA,
    shiny::tags$summary(shiny::span(class = "section-number", number),
      shiny::span(title)), shiny::div(class = "settings-body", ...))
}

empty_state <- function(title, text) {
  shiny::div(class = "empty-state", nowl_image("ready"),
    shiny::div(shiny::h3(title), shiny::p(text)))
}

nowl_welcome_ui <- function(id) shiny::uiOutput(shiny::NS(id)("panel"))

nowl_welcome_server <- function(id) {
  shiny::moduleServer(id, function(input, output, session) {
    visible <- shiny::reactiveVal(TRUE)
    shiny::observeEvent(input$dismiss, visible(FALSE), ignoreInit = TRUE)
    output$panel <- shiny::renderUI({
      if (!visible()) return(NULL)
      shiny::div(class = "welcome-panel", nowl_image("ready"),
        shiny::div(class = "welcome-copy",
          shiny::h2("Welcome to FRED Nowcasting Lab."),
          shiny::p(class = "welcome-greeting", "Hi! I'm Nowl!"),
          shiny::p("Choose a series or try the offline demo to get started. You can then compare forecasting methods and explore the results.")),
        shiny::actionButton(session$ns("dismiss"), "Get started",
          class = "btn-outline-primary"))
    })
    shiny::reactive(visible())
  })
}

workbench_job_state <- function(fetch, evaluate, refit, model = NULL) {
  statuses <- c(fetch = fetch, evaluate = evaluate, refit = refit)
  active <- names(statuses)[statuses == "running"]
  if (!length(active)) return(NULL)
  action <- active[[1L]]
  label <- switch(action, fetch = "Fetching your data…",
    evaluate = "Evaluating the forecasting methods…",
    refit = if (identical(model, "chronos")) "Requesting your forecast…" else "Preparing your forecast…")
  list(action = action, label = label)
}

job_status_ui <- function(state = NULL, error = NULL) {
  if (!is.null(state)) return(shiny::div(class = "job-state", role = "status",
    `aria-live` = "polite", `aria-atomic` = "true", nowl_image("running"),
    shiny::div(shiny::strong(state$label),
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
