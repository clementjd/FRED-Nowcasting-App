# FRED analysis chat

The chat uses Posit's commons 0.2 and shinychat 0.5 APIs. Each Shiny session and
each fresh conversation gets a new agent with a frozen series/window context.
The trusted calculations are in R/analysis.R; model results come from the existing
R/evaluation.R and R/rolling.R engine, with conventions documented in README.md.

Only matching series, vintage/hash, and historical-window results may enter a
conversation. Do not expose whole model objects, session environments, secrets,
filesystem access, arbitrary R/SQL execution, or writes through chat tools.
Missing values remain missing. Preserve saved experiments' scoring conventions.

The provider is OpenAI. Credentials stay in the ignored .Renviron locally and
server secret environment variables on Connect Cloud. Never print credentials.

Keep the usage controls in R/chat-controls.R on every model-request path,
including tool-loop continuations. Session counters survive conversation resets.
The shared ledger reserves cost before sending requests; unknown or failed usage
keeps its reservation. Counter failures must stop admission. Do not add unpriced
models, paid built-in tools, retries, or alternative providers without updating
the accounting and tests. The filesystem ledger covers only workers sharing its
directory; replicas/recreated ephemeral filesystems need an external shared cap.

Prophet is retired. Keep Prophet and its Stan stack out of runtime imports,
deployment dependencies, and choices for new evaluations/refits. Archived score
and prediction tables may retain Prophet IDs and their original conventions;
display them as archived and never silently route a retired fit to another engine.
