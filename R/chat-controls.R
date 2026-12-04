# Anonymous-demo controls. The ledger holds aggregate counts/cost reservations,
# never prompts, observations, identifiers, IP addresses, or credentials.
analysis_chat_limits <- function() {
  budget <- suppressWarnings(as.numeric(Sys.getenv("NOWCAST_CHAT_DAILY_USD", "2")))
  if (length(budget) != 1L || !is.finite(budget) || budget < 0) {
    stop("NOWCAST_CHAT_DAILY_USD must be a non-negative number.", call. = FALSE)
  }
  list(daily_usd = budget, message_chars = 2000L, session_questions = 20L,
    conversation_questions = 10L, questions_per_minute = 4L, cooldown_seconds = 5,
    app_questions_per_hour = 40L, app_questions_per_day = 100L,
    app_requests_per_minute = 30L, app_requests_per_day = 400L,
    requests_per_question = 5L, tools_per_question = 8L,
    output_tokens = 1500L, input_bytes = 120000L, question_seconds = 60,
    request_timeout = 30, timezone = "America/Chicago")
}

analysis_chat_enabled <- function() {
  tolower(Sys.getenv("NOWCAST_CHAT_ENABLED", "true")) %in% c("true", "1", "yes")
}

analysis_limit_error <- function(message) stop(shiny::safeError(message))

# Standard short-context rates checked on 2026-12-04:
# https://developers.openai.com/api/docs/models/gpt-6.1-terra
# https://developers.openai.com/api/docs/pricing
# Charge input at 2.5x the ordinary rate to also cover cache-write pricing.
# Cached reads get no discount in this conservative accounting.
analysis_chat_prices <- function(model) {
  prices <- list(`gpt-6.1-terra` = c(input = 2.5, output = 5),
    `gpt-6-luna` = c(input = 0.25, output = 0.5))
  if (!model %in% names(prices)) {
    analysis_limit_error("This model is not enabled for the public demo. Choose a supported server model.")
  }
  prices[[model]]
}

analysis_usage_store <- function(path = Sys.getenv("NOWCAST_CHAT_USAGE_DIR",
    file.path(getwd(), ".chat-usage")), limits = analysis_chat_limits(), clock = Sys.time) {
  path <- normalizePath(path, mustWork = FALSE)
  transact <- function(fn) {
    tryCatch({
      dir.create(path, recursive = TRUE, showWarnings = FALSE, mode = "0700")
      lock <- filelock::lock(file.path(path, "usage.lock"), timeout = 1000)
      if (is.null(lock)) stop("Counter lock unavailable.")
      on.exit(filelock::unlock(lock), add = TRUE)
      file <- file.path(path, "usage.rds")
      state <- if (file.exists(file)) readRDS(file) else
        list(version = 1L, days = list(), questions = numeric(), requests = numeric())
      if (!identical(state$version, 1L) || !is.list(state$days) ||
          !is.numeric(state$questions) || !is.numeric(state$requests)) stop("Invalid counter.")
      now <- clock(); seconds <- as.numeric(now)
      day <- format(now, "%Y-%m-%d", tz = limits$timezone)
      if (is.null(state$days[[day]])) state$days[[day]] <- list(usd = 0, questions = 0L, requests = 0L)
      state$questions <- state$questions[state$questions > seconds - 3600]
      state$requests <- state$requests[state$requests > seconds - 60]
      result <- fn(state, day, seconds)
      state <- result$state
      # Keep enough history to settle requests that cross midnight.
      state$days <- utils::tail(state$days[order(names(state$days))], 7L)
      tmp <- tempfile(".usage-", tmpdir = path)
      on.exit(unlink(tmp), add = TRUE)
      saveRDS(state, tmp)
      Sys.chmod(tmp, "0600")
      if (!file.rename(tmp, file)) stop("Counter update failed.")
      result$value
    }, error = function(e) {
      if (inherits(e, "shiny.custom.error")) stop(e)
      analysis_limit_error("Demo usage controls are temporarily unavailable. Please try again later.")
    })
  }
  reserve <- function(usd, new_question = FALSE) {
    if (!is.finite(usd) || usd <= 0) analysis_limit_error("The demo could not budget this request.")
    transact(function(state, day, now) {
      usage <- state$days[[day]]
      if (!is.finite(usage$usd) || usage$usd < 0 || !is.finite(usage$questions) || !is.finite(usage$requests)) {
        stop("Invalid counter values.")
      }
      if (usage$usd + usd > limits$daily_usd + 1e-10 || usage$requests >= limits$app_requests_per_day ||
          (new_question && usage$questions >= limits$app_questions_per_day)) {
        analysis_limit_error("The demo has reached its daily chat allowance. Please try again after midnight Central time. Forecasting remains available.")
      }
      if (length(state$requests) >= limits$app_requests_per_minute ||
          (new_question && length(state$questions) >= limits$app_questions_per_hour)) {
        analysis_limit_error("The demo is busy. Please try again in a few minutes.")
      }
      state$days[[day]]$usd <- usage$usd + usd
      state$days[[day]]$requests <- usage$requests + 1L
      state$requests <- c(state$requests, now)
      if (new_question) {
        state$days[[day]]$questions <- usage$questions + 1L
        state$questions <- c(state$questions, now)
      }
      # Reservations remain charged on errors, disconnects, cancellations,
      # missing usage data, and crashes. Only known complete usage is refunded.
      list(state = state, value = list(day = day, usd = usd))
    })
  }
  settle <- function(ticket, usd) {
    if (is.null(ticket) || !is.finite(usd) || usd < 0) return(invisible(NULL))
    transact(function(state, day, now) {
      charged <- state$days[[ticket$day]]
      if (is.null(charged)) stop("Reservation day missing.")
      charged$usd <- max(0, charged$usd - ticket$usd + usd)
      state$days[[ticket$day]] <- charged
      list(state = state, value = invisible(NULL))
    })
  }
  list(reserve = reserve, settle = settle, path = path)
}

# A conservative byte bound, not a remote token-counting request. Model-facing
# strings, schemas, and reasoning metadata are counted; UI-only result displays
# and R functions/environments never enter the payload or usage ledger.
analysis_payload <- function(x, depth = 0L) {
  if (depth > 25L) analysis_limit_error("This conversation is too large. Start a fresh conversation.")
  if (inherits(x, "condition")) return(conditionMessage(x))
  if (inherits(x, "ellmer::ContentImageRemote") || inherits(x, "ellmer::ContentUploaded")) {
    analysis_limit_error("Attachments are not enabled for this demo.")
  }
  if (inherits(x, "S7_object")) {
    props <- attributes(x)[intersect(S7::prop_names(x), names(attributes(x)))]
    if (inherits(x, "ellmer::ContentToolRequest")) props$tool <- NULL
    if (inherits(x, "ellmer::ContentToolResult")) {
      props$extra <- NULL
      props$request <- if (is.null(x@request)) NULL else list(id = x@request@id)
    }
    return(list(class = class(x)[1L], properties = lapply(props, analysis_payload, depth = depth + 1L)))
  }
  if (is.function(x) || is.environment(x)) analysis_limit_error("This content is not supported by the demo.")
  if (is.list(x)) return(lapply(x, analysis_payload, depth = depth + 1L))
  if (is.null(x) || is.atomic(x)) return(x)
  analysis_limit_error("This content is not supported by the demo.")
}

analysis_request_bound <- function(agent, turns) {
  payload <- list(system = agent$get_system_prompt(), turns = analysis_payload(turns),
    tools = analysis_payload(agent$get_tools()))
  bytes <- nchar(jsonlite::toJSON(payload, auto_unbox = TRUE, null = "null", na = "null"), type = "bytes")
  # JSON markup and this additional allowance cover framing beyond text bytes.
  list(bytes = as.numeric(bytes), tokens = as.numeric(bytes) + 4096)
}

analysis_chat_controls <- function(limits = analysis_chat_limits(), store = analysis_usage_store(limits = limits), clock = Sys.time) {
  state <- new.env(parent = emptyenv())
  state$questions <- 0L
  state$times <- numeric()
  state$active <- FALSE
  state$revision <- shiny::reactiveVal(0L)
  changed <- function() state$revision(shiny::isolate(state$revision()) + 1L)
  bind <- function(agent) {
    conversation <- new.env(parent = emptyenv())
    conversation$questions <- 0L
    conversation$requests <- 0L
    conversation$tools <- 0L
    conversation$ticket <- NULL
    finish <- function() { state$active <- FALSE; changed(); invisible(NULL) }
    start <- function(turns) {
      if (!analysis_chat_enabled() || limits$daily_usd == 0) analysis_limit_error("Demo chat is paused. Forecasting remains available.")
      pending <- utils::tail(turns, 1L)[[1L]]
      is_question <- any(vapply(pending@contents, inherits, logical(1), "ellmer::ContentText"))
      now <- as.numeric(clock())
      if (is_question) {
        if (!all(vapply(pending@contents, inherits, logical(1), "ellmer::ContentText"))) {
          analysis_limit_error("Please start a fresh conversation after an interrupted reply. Attachments are disabled.")
        }
        message <- pending@text
        if (!nzchar(trimws(message)) || nchar(message, type = "chars") > limits$message_chars) {
          analysis_limit_error(paste0("Please keep your question between 1 and ", limits$message_chars, " characters."))
        }
        if (state$active) analysis_limit_error("Please wait for the current reply to finish.")
        if (state$questions >= limits$session_questions) analysis_limit_error("You have used this session's demo chat allowance. Forecasting remains available.")
        if (conversation$questions >= limits$conversation_questions) analysis_limit_error("This conversation has reached its question limit. Use current series & window to start fresh.")
        recent <- state$times[state$times > now - 60]
        if (length(recent) >= limits$questions_per_minute ||
            (length(state$times) && now - utils::tail(state$times, 1L) < limits$cooldown_seconds)) {
          analysis_limit_error("Please wait a moment before sending another question (up to four per minute).")
        }
      } else if (!state$active) {
        analysis_limit_error("Please start a fresh conversation to continue.")
      }
      if (!is_question && (conversation$requests >= limits$requests_per_question || now - conversation$started >= limits$question_seconds)) {
        analysis_limit_error("This question reached the demo's analysis limit. Try a simpler question or start fresh.")
      }
      model <- agent$get_model_object()
      prices <- analysis_chat_prices(agent$get_model())
      if (is.null(model@params$max_tokens) || model@params$max_tokens > limits$output_tokens ||
          agent$get_provider()@name != "OpenAI" || agent$get_provider()@service_tier != "default") {
        analysis_limit_error("The demo's model usage limits are not configured correctly.")
      }
      bound <- analysis_request_bound(agent, turns)
      if (bound$bytes > limits$input_bytes) analysis_limit_error("This conversation is too large for the demo. Start fresh or ask for a smaller table.")
      reservation <- (bound$tokens * prices[["input"]] + limits$output_tokens * prices[["output"]]) / 1e6
      ticket <- store$reserve(reservation, new_question = is_question)
      if (is_question) {
        state$questions <- state$questions + 1L
        state$times <- c(state$times[state$times > now - 60], now)
        state$active <- TRUE
        conversation$questions <- conversation$questions + 1L
        conversation$requests <- 0L; conversation$tools <- 0L
        conversation$started <- now
      }
      conversation$requests <- conversation$requests + 1L
      conversation$ticket <- ticket
      changed()
      invisible(NULL)
    }
    end <- function(turn) {
      tokens <- turn@tokens
      if (length(tokens) == 3L && all(is.finite(tokens)) && all(tokens >= 0)) {
        prices <- analysis_chat_prices(agent$get_model())
        cost <- ((tokens[[1L]] + tokens[[3L]]) * prices[["input"]] + tokens[[2L]] * prices[["output"]]) / 1e6
        store$settle(conversation$ticket, cost)
      }
      conversation$ticket <- NULL
      requests <- Filter(function(x) inherits(x, "ellmer::ContentToolRequest"), turn@contents)
      if (conversation$tools + length(requests) > limits$tools_per_question) {
        analysis_limit_error("This question reached the demo's tool limit. Please ask a simpler question.")
      }
      if (!length(requests) || inherits(turn, "ellmer::AssistantPartialTurn")) finish()
      invisible(NULL)
    }
    tool <- function(request) {
      conversation$tools <- conversation$tools + 1L
      if (conversation$tools > limits$tools_per_question) analysis_limit_error("This question reached the demo's tool limit.")
      invisible(NULL)
    }
    agent$on_request_start(start)
    agent$on_request_end(end)
    agent$on_tool_request(tool)
    list(start = start, end = end, tool = tool, finish = finish)
  }
  list(bind = bind, state = state, limits = limits,
    finish = function() { state$active <- FALSE; changed(); invisible(NULL) })
}
