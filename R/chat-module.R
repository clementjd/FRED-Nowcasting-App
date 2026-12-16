analysis_chat_ui <- function(id) {
  ns <- shiny::NS(id)
  shiny::tagList(
    page_heading("NATURAL LANGUAGE ANALYSIS", "What would you like to understand about this series?",
      "Ask about the observations, changes over time, or results from a matching saved experiment.", illustration = "chatting"),
    bslib::card(
      shiny::div(class = "card-title-row", shiny::h3("This conversation’s data"),
        shiny::actionButton(ns("start"), "Use current series & window", class = "btn-primary")),
      shiny::uiOutput(ns("context")),
      shiny::p(class = "field-help", "OpenAI receives your questions and the selected observations or results used to answer them. Chat history lasts for this session.")),
    shiny::uiOutput(ns("usage")),
    shiny::uiOutput(ns("chat_container")))
}

analysis_chat_server <- function(id, snapshot, history, run, agent_factory = build_analysis_agent,
    configured = analysis_configured, controls = analysis_chat_controls()) {
  shiny::moduleServer(id, function(input, output, session) {
    context <- shiny::reactiveVal(NULL)
    ready <- shiny::reactiveVal(FALSE)
    controller <- NULL
    output$usage <- shiny::renderUI({
      controls$state$revision()
      if (!analysis_chat_enabled() || controls$limits$daily_usd == 0) {
        return(shiny::p(class = "validation-note", "Demo chat is paused. Forecasting remains available."))
      }
      shiny::p(class = "field-help", paste0(
        max(0L, controls$limits$session_questions - controls$state$questions), " questions left this session · Up to ",
        controls$limits$questions_per_minute, " per minute · ", controls$limits$message_chars, " characters per question."))
    })
    shiny::observe({
      shiny::req(ready())
      # Errors and cancellation can finish without a final complete model turn.
      # Keep their cost reservations, but release the session's busy flag.
      if (controller$status() == "idle") controls$finish()
    })
    current_context <- shiny::reactive({
      h <- history()
      if (is.null(snapshot()) || length(h) != 2L) return(NULL)
      analysis_context(snapshot(), h[[1]], h[[2]], run())
    })
    output$context <- shiny::renderUI({
      if (!configured()) return(shiny::tagList(
        shiny::p(class = "key-missing", "Chat is unavailable here. You can still explore the series, compare methods, and generate forecasts."),
        configuration_help("Chat setup", "Configure OPENAI_API_KEY on the server, or in the ignored local .Renviron file, and restart the app.")))
      x <- context()
      if (is.null(x)) return(shiny::p(class = "muted", "Load a series, choose its historical window, then start a conversation."))
      now <- tryCatch(current_context(), error = function(e) NULL)
      stale <- is.null(now) || !identical(analysis_context_id(x), analysis_context_id(now))
      shiny::tagList(
        shiny::p(shiny::strong(paste(x$metadata$title, "·", x$metadata$id)), shiny::br(),
          paste(min(x$observations$date), "to", max(x$observations$date), "·", x$metadata$frequency, "·", x$metadata$units)),
        shiny::p(class = "field-help", x$results_note),
        if (stale) shiny::div(class = "validation-note",
          "Your settings or saved results have changed. This conversation still uses the data shown above. Use current series & window to start fresh."))
    })
    output$chat_container <- shiny::renderUI({
      if (!ready()) return(shiny::tagList(
        empty_state("Start with a question about the data.",
          "Load a series, choose its historical window, then use it to start a conversation.", illustration = FALSE),
        shiny::tags$ul(class = "chat-examples",
          shiny::tags$li("What is the latest value, and how much data is missing?"),
          shiny::tags$li("What were the largest year-over-year changes?"),
          shiny::tags$li("Which evaluated methods beat the naive benchmark?"),
          shiny::tags$li("What does the latest saved forecast say?"))))
      bslib::card(class = "analysis-chat-card",
        shinychat::chat_ui(session$ns("chat"), height = "650px", width = "100%",
          greeting = "What would you like to understand about this series?",
          placeholder = "Ask about the series or its saved results…",
          show_history = FALSE, drawer = FALSE, allow_attachments = FALSE))
    })
    shiny::observeEvent(input$start, {
      if (!analysis_chat_enabled() || controls$limits$daily_usd == 0) {
        return(shiny::showNotification("Demo chat is paused. Forecasting remains available.", type = "message"))
      }
      if (!configured()) return(shiny::showNotification("Chat needs a server-side OPENAI_API_KEY.", type = "error"))
      if (!is.null(controller) && controller$status() != "idle") {
        return(shiny::showNotification("Wait for the reply to finish, or stop it, before starting fresh.", type = "message"))
      }
      x <- tryCatch(current_context(), error = function(e) {
        shiny::showNotification(conditionMessage(e), type = "error"); NULL
      })
      if (is.null(x)) return(shiny::showNotification("Load a series and select a valid historical window first.", type = "error"))
      agent <- tryCatch(agent_factory(x, controls = controls), error = function(e) {
        shiny::showNotification("The analysis assistant could not start. Check the server's chat configuration.", type = "error"); NULL
      })
      if (is.null(agent)) return(invisible(NULL))
      if (is.null(controller)) {
        controller <<- commons::commons_server("chat", agent, history = FALSE)
      } else {
        controller$clear()
        controller$set_client(agent, sync = FALSE)
      }
      context(x)
      ready(TRUE)
    })
    list(context = context, ready = ready, controls = controls, controller = function() controller)
  })
}
