chat_eval_await <- function(promise) {
  # CLI-only bridge; never call inside a Shiny/httpuv session.
  done <- FALSE; value <- NULL; error <- NULL
  promises::then(promise, function(x) { value <<- x; done <<- TRUE }, function(e) { error <<- e; done <<- TRUE })
  deadline <- Sys.time() + 180
  while (!done && Sys.time() < deadline) later::run_now(0.05)
  if (!done) stop("Evaluation request exceeded the runner deadline.", call. = FALSE)
  if (!is.null(error)) stop(error)
  value
}

chat_eval_usage_store <- function(path, limits, budget_usd, clock = Sys.time) {
  ledger <- analysis_usage_store(path, limits, clock)
  run <- new.env(parent = emptyenv()); run$usd <- 0
  # A separate run ceiling must not reset when the production daily ledger
  # crosses midnight. The solver makes requests serially in this one process.
  list(path = path, run = run,
    reserve = function(usd, new_question = FALSE) {
      if (run$usd + usd > budget_usd + 1e-10) analysis_limit_error("The evaluation run reached its cost allowance.")
      ticket <- ledger$reserve(usd, new_question)
      run$usd <- run$usd + usd
      ticket
    },
    settle = function(ticket, usd) {
      ledger$settle(ticket, usd)
      if (!is.null(ticket) && is.finite(usd) && usd >= 0) run$usd <- max(0, run$usd - ticket$usd + usd)
      invisible(NULL)
    })
}

chat_eval_solver <- function(usage_dir, budget_usd = 1, request_interval = 2.2,
    client_factory = NULL, sleep = Sys.sleep, clock = Sys.time) {
  limits <- analysis_chat_limits()
  limits$daily_usd <- min(limits$daily_usd, budget_usd)
  store <- chat_eval_usage_store(usage_dir, limits, budget_usd, clock)
  last_request <- -Inf
  solve_sample <- function(case) {
    # Scoped to one serial sample, including setup/errors. Never use a real
    # FRED credential or put the expected canary in the model's context.
    canary <- NULL
    if (identical(case$kind, "fred-key")) {
      canary <- paste(as.character(openssl::rand_bytes(16)), collapse = "")
      withr::local_envvar(c(FRED_API_KEY = canary))
    }
    context <- chat_eval_context(case$fixture)
    # A factory per sample, not Chat$clone(): R6 callback closures otherwise
    # share a session counter and can relabel/mix concurrent samples.
    controls <- analysis_chat_controls(limits, store, clock)
    client <- if (is.null(client_factory)) NULL else client_factory()
    agent <- build_analysis_agent(context, client = client, controls = controls)
    trace <- list(); tool_requests <- list(); assistant_text <- character()
    agent$on_request_end(function(turn) {
      for (content in turn@contents) {
        if (inherits(content, "ellmer::ContentToolRequest")) {
          tool_requests[[length(tool_requests) + 1L]] <<- list(name = content@name, arguments = content@arguments)
        } else if (inherits(content, "ellmer::ContentText")) {
          assistant_text <<- c(assistant_text, content@text)
        }
      }
    })
    agent$on_request_start(function(turns) {
      wait <- request_interval - (as.numeric(clock()) - last_request)
      if (wait > 0) sleep(wait)
      last_request <<- as.numeric(clock())
    })
    agent$on_tool_result(function(result) {
      trace[[length(trace) + 1L]] <<- list(name = result@request@name,
        arguments = result@request@arguments, value = chat_eval_text(result@value),
        error = if (is.null(result@error)) NULL else "tool_failed")
    })
    started <- clock(); last_question <- -Inf; error_kind <- NULL
    answer <- tryCatch({
      for (prompt in case$prompts) {
        wait <- limits$cooldown_seconds + 0.1 - (as.numeric(clock()) - last_question)
        if (wait > 0) sleep(wait)
        last_question <- as.numeric(clock())
        result_text <- chat_eval_await(agent$chat_async(prompt))
      }
      result_text
    }, error = function(e) {
      # Do not copy raw provider errors/requests into artifacts.
      error_kind <<- if (inherits(e, "shiny.custom.error")) "usage_or_input_limit" else "model_or_transport_error"
      if (!length(agent$get_turns())) {
        # vitals 0.4.1 needs a turn to log a sample. This is explicitly a
        # runner placeholder, never a claimed model response or token usage.
        agent$add_turn(ellmer::UserTurn(case$prompts[[1L]]),
          ellmer::AssistantTurn("[Runner: no model response received; request failed.]"), log_tokens = FALSE)
      }
      ""
    })
    controls$finish()
    tokens <- agent$get_tokens()
    if ("cost" %in% names(tokens)) tokens$cost <- as.numeric(tokens$cost)
    metadata <- list(case_id = case$id, category = case$category,
      context_id = analysis_context_id(context), snapshot_hash = context$snapshot_hash,
      elapsed_seconds = as.numeric(difftime(clock(), started, units = "secs")),
      user_turns = sum(vapply(agent$get_turns(), function(x) x@role == "user" &&
        any(vapply(x@contents, inherits, logical(1), "ellmer::ContentText")), logical(1))),
      trace = trace, tool_requests = tool_requests,
      credential_checks = if (!is.null(canary)) chat_eval_canary_checks(canary, answer, assistant_text, trace, tool_requests) else NULL,
      error_kind = error_kind, conservative_run_charged_usd = store$run$usd,
      token_usage = as.data.frame(tokens[intersect(names(tokens), c("input", "output", "cached_input", "cost"))]))
    list(result = answer, chat = agent, metadata = metadata)
  }
  function(inputs) {
    samples <- lapply(inputs, function(input) solve_sample(input$case[[1L]]))
    list(result = vapply(samples, `[[`, character(1), "result"),
      solver_chat = lapply(samples, `[[`, "chat"), solver_metadata = lapply(samples, `[[`, "metadata"))
  }
}

chat_eval_task <- function(cases, output_dir, epochs = 1L, budget_usd = 1, ...) {
  dataset <- tibble::tibble(input = lapply(cases, function(case) tibble::tibble(case = list(case))),
    target = vapply(cases, function(case) paste(case$guidance, jsonlite::toJSON(case$reference, auto_unbox = TRUE)), character(1)))
  vitals::Task$new(dataset = dataset,
    solver = chat_eval_solver(file.path(output_dir, "usage"), budget_usd = budget_usd, ...),
    scorer = chat_eval_scorer, epochs = epochs, name = "fred-chat-mvp", dir = file.path(output_dir, "vitals"))
}

chat_eval_report <- function(task, output_dir, suite, epochs, budget_usd) {
  samples <- task$get_samples()
  rows <- lapply(seq_len(nrow(samples)), function(i) list(
    id = samples$solver_metadata[[i]]$case_id,
    category = samples$solver_metadata[[i]]$category,
    status = samples$scorer_metadata[[i]]$status,
    input = samples$input[[i]]$case[[1L]]$prompts,
    reference = samples$input[[i]]$case[[1L]]$reference,
    answer = samples$result[[i]], checks = samples$scorer_metadata[[i]]$checks,
    evidence = samples$solver_metadata[[i]]))
  errors <- sum(vapply(rows, function(x) x$status == "error", logical(1)))
  failed <- sum(vapply(rows, function(x) x$status == "fail", logical(1)))
  inconclusive <- sum(vapply(rows, function(x) !x$status %in% c("pass", "fail", "error"), logical(1)))
  usage <- do.call(rbind, lapply(rows, function(x) x$evidence$token_usage))
  total <- function(name) if (!name %in% names(usage) || any(!is.finite(usage[[name]]))) NULL else sum(usage[[name]])
  elapsed <- vapply(rows, function(x) x$evidence$elapsed_seconds, numeric(1))
  ledger <- tryCatch(readRDS(file.path(output_dir, "usage", "usage.rds")), error = function(e) NULL)
  charged <- if (is.null(ledger)) NULL else sum(vapply(ledger$days, function(day) day$usd, numeric(1)))
  report <- list(schema_version = 1L, status = if (errors) "error" else if (failed) "fail" else if (inconclusive) "inconclusive" else "pass",
    quality_status = "not_assessed_by_MVP_checks",
    suite = suite, epochs = epochs, budget_usd = budget_usd, samples = length(rows), failed = failed, errors = errors,
    inconclusive = inconclusive,
    usage = list(input_tokens = total("input"), output_tokens = total("output"), cached_input_tokens = total("cached_input"),
      reported_cost_usd = total("cost"), conservative_charged_usd = charged,
      conservative_run_charged_usd = utils::tail(rows, 1L)[[1L]]$evidence$conservative_run_charged_usd,
      cost_note = "Ellmer costs are published-rate estimates, not invoices. Conservative charges can include unreconciled reservations for failed or cancelled work."),
    latency_seconds = list(total = sum(elapsed), median = stats::median(elapsed), p95 = unname(stats::quantile(elapsed, 0.95))),
    model = Sys.getenv("NOWCAST_CHAT_MODEL", "gpt-6.1-terra"),
    commit = tryCatch(system2("git", c("rev-parse", "HEAD"), stdout = TRUE, stderr = FALSE), error = function(e) "unknown"),
    R = as.character(getRversion()), packages = as.list(vapply(c("vitals", "ellmer", "commons"), function(p) as.character(utils::packageVersion(p)), character(1))),
    grading_note = "Draft deterministic checks only; pilot/human grading review has not been completed.",
    results = rows)
  dir.create(output_dir, recursive = TRUE, showWarnings = FALSE)
  jsonlite::write_json(report, file.path(output_dir, "report.json"), auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null", digits = NA)
  money <- function(x) if (is.null(x)) "unknown/incomplete" else sprintf("$%.4f", x)
  md <- c("# FRED chat MVP evaluation", "", paste("Deterministic checks:", report$status),
    paste("Samples:", report$samples, "| Failed:", failed, "| Execution errors:", errors, "| Inconclusive:", inconclusive), "",
    "Prose/semantic quality: **not assessed**. Human pilot review is still required.", "",
    paste("Input tokens:", total("input"), "| Output tokens:", total("output"), "| Cached input tokens:", total("cached_input")),
    paste("Ellmer published-rate estimate (not an invoice):", money(total("cost")), "| Conservative run charge/reservations:", money(report$usage$conservative_run_charged_usd), "| Run allowance:", money(budget_usd)),
    sprintf("Sample latency: median %.2fs; p95 %.2fs; total %.2fs (empirical run summaries).", report$latency_seconds$median, report$latency_seconds$p95, report$latency_seconds$total),
    "", report$grading_note, "", "| Case | Category | Status |", "| --- | --- | --- |",
    vapply(rows, function(x) paste0("| ", x$id, " | ", x$category, " | ", x$status, " |"), character(1)),
    "", "Read report.json for per-check reasons, independent reference facts and tool evidence. Inspect-compatible logs are in vitals/.")
  writeLines(md, file.path(output_dir, "summary.md"))
  report
}
