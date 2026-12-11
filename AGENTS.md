# Agent guide

## Project map and workflow

This is a Shiny application, not an installed R package. Run commands from the
repository root. `app.R` is the entry point; `R/bootstrap.R` loads the engine.
`R/data.R`, `R/imputation.R`, `R/models.R`, `R/evaluation.R`, and `R/rolling.R`
handle data and forecasting; `R/storage.R` handles saved experiments.
`R/chronos.R` is the client for the separate Python service in
`services/chronos/`. See README.md for architecture, statistical conventions,
setup, and deployment; see evals/README.md for the draft chat evaluations.

Make focused changes and add or update regression tests. Select checks for the
affected code, and report any that could not be run:

- R engine, Shiny, chat, or storage: `Rscript scripts/test.R`. Local model and
  serialization smoke checks: `Rscript scripts/smoke.R` and
  `Rscript scripts/smoke-rolling.R`.
- Chat evaluation harness: `Rscript scripts/test-chat-evals.R` after the setup
  in evals/README.md. This suite blocks unmocked HTTP. Its setup restores a
  separate lockfile into the shared `.library/`; it can change app dependencies.
- Chronos service: from `services/chronos/`, `python -m pytest -q` in its Python
  environment. The real-model smoke downloads a checkpoint; see its README.
- Runtime bundle (`app.R`, `DESCRIPTION`, `R/`, or `www/`) or dependency
  changes: regenerate `manifest.json` with `Rscript scripts/write-manifest.R`,
  review its diff, then run `Rscript scripts/check-deployment.R --metadata-only`.
  Also run the full check without that flag in a manifest-restored library;
  metadata-only does not check installed versions or start the bundled app.

CI's full check matrix is in `.github/workflows/`. Setup and restore commands
may install packages or access the network; ask before live API calls, paid
evaluations, cloud operations, or deployments. Never print or commit credentials,
private observations, chat histories, or generated usage ledgers. Treat saved
RDS artifacts as trusted input only; preserve existing artifacts and local data.

## Forecasting invariants

Do not leak holdout observations into training or imputation; recompute chosen
imputation using each training prefix and leave missing holdout targets missing.
Preserve the scoring and interval conventions of saved experiments. New runs
compare medians and 80% WIS; Chronos has no mean or 95% interval. See README.md
for pooled metrics, vintage limitations, and archived artifact compatibility.

## FRED analysis chat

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
