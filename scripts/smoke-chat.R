# One live agent conversation; never print credentials, requests, or headers.
source("R/bootstrap.R")
if (!analysis_configured()) stop("Chat smoke needs a configured OPENAI_API_KEY.", call. = FALSE)
x <- demo_snapshot()
context <- analysis_context(x, "1960-01-01", "1960-12-01")
agent <- build_analysis_agent(context)
answer <- tryCatch(agent$chat("What is the latest observed value and its date? State the source and units. Use the series summary tool."),
  error = function(e) stop("The live chat request failed. Check the OpenAI project's API access, quota and model configuration.", call. = FALSE))
cat(answer, "\n")
calls <- unlist(lapply(agent$get_turns(), function(turn) lapply(turn@contents, function(content) {
  if (inherits(content, "ellmer::ContentToolRequest")) content@name else NULL
})))
cat("Tools:", paste(calls, collapse = ", "), "\n")
stopifnot("call_measure" %in% calls, grepl("432", answer, fixed = TRUE))
