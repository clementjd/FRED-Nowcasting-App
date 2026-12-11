# FRED Nowcasting Lab

A local R Shiny workbench for comparing univariate forecasts of curated FRED series. It includes tidyverts Auto-ARIMA, Peter Cotton's Laplace (`skaters-r`), naive/seasonal-naive/drift benchmarks, an optional Chronos-Bolt foundation model served by Modal, and natural language analysis through shinychat and Posit's commons harness.

## Run locally

From this project directory:

```sh
Rscript scripts/setup.R
Rscript scripts/run.R
```

Open <http://127.0.0.1:3838>. The installer reuses available R packages and installs missing ones into the ignored project-local `.library/` directory. R 4.5.1 was used during development.

Set your FRED key as `FRED_API_KEY` in the environment **before starting the app**. Alternatively, copy `.Renviron.example` to `.Renviron`, set the value locally, and restart R/the app. Both `scripts/run.R` and a fresh R session read the project environment file. Do not commit `.Renviron` or put a key in application code. API keys are never stored in experiment artifacts or sent to the browser.

If no key is configured, the app opens the **AirPassengers offline demo**, a built-in R dataset clearly labeled as non-FRED data. You can test all models and the complete save/refit flow with this dataset.

To enable **Chronos-Bolt · Modal**, add `CHRONOS_SERVICE_URL`, `MODAL_KEY`, and `MODAL_SECRET` to the same ignored `.Renviron` file (placeholders are in `.Renviron.example`), then restart Shiny. Use the deployed web-function **base URL** ending in `.modal.run` and a Modal **Proxy Token**, not CLI client credentials. In Connect Cloud, configure the three names as secret environment variables and restart the app. R calls the service directly; no Python or model weights are needed in the Shiny deployment. The checkbox is optional and existing local models still work without these variables.

## Experiment flow

1. Choose FRED or the offline demo and load the series. For FRED, select the observation date range and either the latest available vintage or a specific vintage date. Reload the series after changing these controls.
2. Choose a historical window and validation policy. **Expanding windows** is the default: choose the initial training length, evaluation horizon **Y**, and origin step **X**. The training start stays fixed while its end advances X periods. Each origin issues all Y predictions without updates. At least three years of initial training are required (36 monthly or 12 quarterly observations). **Single origin** retains the earlier last-holdout workflow.
3. Choose the candidate methods. The three benchmarks are always included. The seasonal switch controls seasonal terms in ARIMA; Laplace retains its native adaptive candidate set. Chronos uses pretrained inference and receives only observations before the holdout. Series are modeled in their original units. Chronos requires 12–2,048 observations and at most 64 forecast steps; the app rejects an oversized full historical window before evaluation so the final refresh can also use the complete window.
4. Inspect the validation slice plan and workload before evaluating. Only full Y-period holdouts are scheduled; trailing periods that cannot complete a scheduled holdout are reported and still available for final forecasting. Plans are limited to 100 origins; increase X or the initial training length for larger histories. Each method is fitted separately at each origin. Failures remain visible by method and slice.
5. Inspect the aggregate scorecard, accuracy by horizon and origin, and origin/lead error heatmap. Select an origin to inspect its forecast paths, errors, and fit warnings. Export aggregate, slice, horizon, or individual prediction records. Then select a successfully evaluated model and the future forecast horizon **H** under **Forecast**, and generate the final forecast. The horizon can be changed from 1–60 periods without repeating evaluation; it is saved separately with each final forecast. R models are refitted on the full selected history. Chronos receives that full history as a new context, without training new weights. History and model settings come from the saved evaluation, even if the sidebar has since changed; the horizon comes from the Forecast pane.
6. Reload results under **Saved experiments**. Every origin’s model objects (or exact Chronos responses), training inputs, raw holdout observations, imputation logs, forecasts, scores, failures, and the slice plan are retained. Reopening results does not refit or call Modal.

Changing controls never overwrites an existing evaluation. Each new evaluation gets its own ID. Aggregate validation may make many Modal requests when Chronos is selected—one per successful slice request, plus any final refresh. Frozen pretrained weights may have seen periods in the evaluation range; this is not a training-cutoff-controlled foundation-model backtest. Refits are append-only artifacts, and the original holdout fits remain intact.

## Ask the series

Set `OPENAI_API_KEY` in the ignored `.Renviron` file and restart the app. On Connect Cloud, add it as a secret environment variable. `NOWCAST_CHAT_MODEL` selects `gpt-6.1-terra` (default) or `gpt-6-luna`; other models are rejected until their budget accounting is reviewed. Standard service tier is requested explicitly. Without a key, forecasting still works and the chat tab explains that it is unavailable.

Load a series and select a historical window, open **Ask the series**, and click **Use current series & window**. This captures the original observations and any matching saved evaluation and latest final forecast. Each session gets its own commons agent and conversation. Changing the series, window, evaluation, or forecast displays a notice; click the button again to capture the new context and clear the old conversation. Saved evaluations attach only when the snapshot hash (including vintage) and historical dates match.

Try questions such as:

- What is the latest observed value, and how much data is missing?
- What were the largest year-over-year increases and decreases?
- Plot the series from 1955 through 1960. (For the offline demo.)
- Which evaluated models beat the naive benchmark, and were all slices completed?
- What does the latest saved final forecast say?

`R/analysis.R` defines the commons semantic layer. Its tools compute descriptive statistics, exact-period changes, observation excerpts, and plots, or read existing model scores and forecasts. Missing values are never silently filled; zero denominators produce unavailable percentage changes. Scores retain each experiment's original median/mean and interval conventions. The agent uses commons' **trusted only** mode: it has no arbitrary R/SQL execution, file access, external fetching, model-fitting, or write tools. Analyses requiring another calculation are outside this first module's tool set. Model interpretation remains probabilistic and should be checked against displayed tool results.

OpenAI receives the questions and the observations/results returned by the selected tools. Keys, model objects and R session environments are excluded from the context. Chat histories are not written to disk or added to saved experiments; they last only for the current Shiny session. commons trajectory logging and shinychat's shared filesystem history are disabled. No embedding service or context-index download is needed for these trusted measures.

### Anonymous demo usage controls

The controls run on the server before every model request, including tool-loop follow-ups. The browser cannot choose a more expensive model, lift token limits, or reset the shared budget. The defaults are:

| Control | Default |
| --- | --- |
| Shared daily chat budget | $2 in conservative usage accounting, resetting at midnight America/Chicago |
| Questions per session | 20, retained when starting a fresh conversation |
| Questions per conversation | 10; start fresh to clear accumulated context |
| Session rate | 4 questions in a rolling minute, at least 5 seconds apart |
| Shared question rate | 40/hour and 100/day |
| Shared model-request rate | 30/minute and 400/day |
| Message length | 2,000 characters; text only |
| Output tokens | 1,500 per model request, including reasoning |
| Model/tool loop | At most 5 model requests and 8 tool calls per question |
| Context size | 120,000 serialized bytes, including system prompt, schemas, history and tool results |
| Request timeout/retries | 30 seconds per request; automatic retries disabled |

After 60 seconds, a question cannot begin another model step; an already-running request remains subject to its own 30-second timeout. Limit messages explain when to wait, simplify a question, or start a new conversation. The tab shows the remaining session allowance. These controls apply to chat; forecasting and the optional Modal service have their existing controls.

The locked `.chat-usage/usage.rds` ledger contains only aggregate counts, timestamps and conservative cost charges. It is shared by R workers using the same directory and survives their restarts while that filesystem persists. Each model request reserves its maximum estimated cost **before** being sent. Completed responses with known token usage return the unused reservation; errors, cancellations, missing usage, and crashes keep it charged. Corrupt or unavailable counters stop chat requests rather than resetting the allowance. Pricing is checked against the supported models' published standard rates on 2026-12-04; the accounting charges all input at the higher cache-write rate and counts UTF-8 bytes conservatively when reserving input. It is an app-side cutoff, not an OpenAI billing or account-wide spending guarantee.

Set `NOWCAST_CHAT_DAILY_USD` to change the daily allowance; zero pauses chat. `NOWCAST_CHAT_ENABLED=false` is an emergency kill switch. `NOWCAST_CHAT_USAGE_DIR` can select an absolute **shared, durable** directory for the ledger. Anonymous session limits are friction, not identity: reopening the app can create another session, but it cannot reset a shared ledger. Independent replicas with separate filesystems each get their own allowance. Connect Cloud's ephemeral filesystem can reset the ledger on redeploy/recreation, so a ceiling across those events needs durable shared storage or separately enforced provider-side spend controls. Never commit or bundle the usage directory.

## What the results mean

- Monthly and quarterly data only. No covariates, frequency aggregation, or user-selected transformations in this release. Interior missing values/gaps in the chosen window must be handled deliberately: the app marks them on the plot, offers LOCF, linear interpolation, or structural (Kalman) imputation, and applies one only when you choose it. In expanding validation, the chosen imputation method is recomputed using each training prefix only. Missing holdout values remain missing and are excluded from scores. The full-window preview never supplies training values or synthetic targets to this engine; actual imputation values are saved per slice. Final forecasts recompute imputation on the full selected history. Earlier single-origin behavior and artifacts remain readable. Leading/trailing missing source rows are retained in the raw snapshot and excluded from usable history.
- FRED queries freeze a single vintage: either FRED's latest available date or a selected historical date. This is not a rolling real-time backtest; revisions can change conclusions about past predictability. Requested observation bounds and the resolved vintage are saved with the snapshot.
- The horizon is measured in observation periods after the last included observation. Reference dates are period labels, not release dates. An unpublished current period may be a nowcast; subsequent periods are forecasts.
- **New experiments use medians for every model's point forecast, MAE, RMSE, MASE, and skill score.** Means remain available as separate fields for the R models. Chronos's mean is unavailable and stays `NA`; its median is never relabeled as a mean. Existing saved experiments retain their original mean-based point forecasts and scores, and the dashboard identifies that convention when they are reopened.
- R models supply 80%/95% prediction intervals. Chronos supplies its native 80% interval only; its 95% limits and associated scores remain `NA`. The plot, table, and subtitle show only available intervals. Laplace's state is replayed over training only; its multi-step distribution is issued after the final training observation.
- MAE and RMSE are reported in the series' units. Within each slice, MASE divides MAE by the seasonal naive error computed within training; it is undefined when that scale is zero. Skill versus naive is `1 - model MAE / naive MAE` on the same holdout and is undefined when naive MAE is zero.
- **New experiments compute WIS using the median and the same 80% interval for every model.** Specifically, WIS is `(0.5 * abs(actual - median) + 0.1 * IS80) / 1.5`. This makes the comparison meaningful when Chronos lacks a 95% interval. Old experiments retain their original 80%+95% WIS; the scorecard/export identifies the interval set. Lower WIS is better. Coverage reports the observed fraction inside each available interval; short holdouts provide little evidence about calibration.
- Expanding-window scores pool observed `(origin, lead)` forecasts, including overlaps. RMSE is the square root of pooled squared error, not an average of slice RMSEs. MASE averages absolute errors divided by their own slice’s training-only seasonal scale; undefined scales are excluded. Skill uses naive errors from matching origins and leads only. Successful/planned/failed/scored slice counts and matched forecast counts are exported. Complete methods rank first, then MAE; incomplete methods are explicitly labeled and their MAEs can cover different slices. A model selected on these slices has used them for selection: they are not an untouched final test. Overlapping errors are dependent; no independence-based confidence intervals or significance claims are made. Failure to beat a random walk is not proof that the data-generating process is a random walk.

## Saved artifacts

By default, experiments live in ignored `storage/run-.../` directories. Override with an absolute `NOWCAST_STORAGE_DIR` environment variable.

```text
storage/run-.../
  experiment.rds             # canonical experiment, snapshot, all fits, session info
  manifest.json              # configuration, dates, source, hash, failures, imputation record
  snapshot.csv               # raw observations, including missing source values
  imputation.csv             # imputed dates/values/method, when imputation was applied
  holdout_predictions.csv     # all origin/lead forecasts and actuals for expanding runs
  scores.csv                 # pooled scores and completion counts
  slice_plan.csv             # expanding runs only
  slice_scores.csv
  horizon_scores.csv
  slice_failures.csv
  slice_imputation.csv       # actual training repairs, when needed
  imputation_preview.csv     # full-window preview only, when available
  forecasts/
    forecast-....rds          # full-history fit and predictions
    forecast-....csv
```

RDS model files require compatible package versions; the deployment versions are recorded in `manifest.json`. Restore only app-created trusted artifacts, not downloaded or user-uploaded RDS files. Saved experiments in this local app are workspace-wide, not user-isolated.

The modeling code is independent of Shiny. `R/data.R` handles data snapshots and validation; `R/models.R` implements model adapters; `R/evaluation.R` computes runs and scores; `R/rolling.R` plans and evaluates expanding windows; `R/storage.R` saves/loads bundles. `R/analysis.R` exposes the selected data and matching results through commons; `R/chat-module.R` connects that agent to shinychat.

`R/chronos.R` handles the authenticated Modal request and validates the response against the pinned model revision and expected context/horizon. The saved Chronos fit contains the exact JSON response and data hash, including the service request ID and runtime versions. Replaying or reopening a saved forecast makes no network call and needs no credentials. Generating a new final forecast makes a new request. Requests/headers/tokens are never stored in fit artifacts. Redirects are disabled, transport errors are sanitized, and POSTs are not automatically retried, to avoid duplicate inference charges. Request timing includes network/startup; the separate service inference timing is shown in fit details.

## Development and agent guidance

The shared [AGENTS.md](AGENTS.md) gives coding agents the project map, safety
boundaries, and a check-selection guide. It also applies when developing without
an agent. Installed libraries, local artifacts, and credentials are kept outside
version control; do not rely on machine-local agent configuration. The tracked
Posit Publisher configuration under `.posit/publish/` selects deployment files;
other `.posit/` state is ignored and should not be force-added without review.

The commands below run from the project root. Choose checks for the code changed;
the [R CI workflow](.github/workflows/test.yml), [chat evaluation guide](evals/README.md),
and [Chronos service guide](services/chronos/README.md) describe their respective
environments and checks. Local model and chat tests use fixtures or mocked HTTP;
live FRED, OpenAI, and Modal operations require credentials and may incur costs.
The real Chronos CPU smoke downloads a model checkpoint even when run locally.

## Reproducibility and checks

`manifest.json` captures the deployment packages, including the exact `skaters-r` GitHub commit. To restore those versions into the project-local library, install `renv` and `jsonlite`, configure an appropriate CRAN repository for your platform, and run:

```r
source("scripts/restore-manifest.R")
```

The project deliberately uses `.library/` directly rather than auto-activating renv in every R session. Launch scripts add it to `.libPaths()`. `scripts/setup.R` is a convenience installer and does not restore exact versions.

```sh
# After changing runtime files or installed dependencies, regenerate with rsconnect installed:
Rscript scripts/write-manifest.R
# Static checks when the local engine binary versions differ from deployment:
Rscript scripts/check-deployment.R --metadata-only
# Full check in a library restored to the manifest's versions:
Rscript scripts/check-deployment.R
Rscript scripts/test.R
Rscript scripts/smoke.R
Rscript scripts/smoke-rolling.R
# Optional: uses the live authenticated Modal service and makes two requests.
Rscript scripts/smoke-chronos.R
```

Checks include known-answer pooled metrics, training-imputation leakage, missing holdout targets, partial-fit failures, per-origin restoration, and monthly/quarterly slice boundaries. They also exercise missing credentials, invalid windows, monthly/quarterly calendars, holdout leakage, model serialization and restoration, final refits, undefined metrics, the Chronos HTTP contract, redacted authentication, shared scoring, unavailable intervals, and offline response replay. `scripts/smoke.R` exercises the local R models without network access. Chronos unit tests use a known-answer HTTP fixture. The rolling smoke evaluates all local R models across multiple overlapping origins and restores their fits before a final forecast. Chronos rolling tests use mocked HTTP responses. The optional live smoke exercises all six models and a full-history Chronos refresh. A live FRED request requires your key and is separate from offline verification.

Chat tests run without live API requests. They check known-answer monthly/quarterly changes, missingness and zero denominators, bounds, saved-result matching, context isolation, actual commons measure calls, the absence of code-execution tools, and conversation resets. Usage-control tests exercise real ellmer async tool loops with mocked HTTP responses, blocked requests before HTTP, session limits across resets, tool-batch rejection, budget reservation/settlement, midnight rollover, corrupt counters and concurrent reservations from independent R processes. To run one live chat smoke conversation with the configured key and these limits, run `Rscript scripts/smoke-chat.R`; it may make multiple model calls and prints only the answer and tool names.

## Deployment boundary

Connect Cloud uses `manifest.json` to determine the runtime files and package versions. Prophet has been removed from the app, along with its Stan dependency stack. The manifest must exclude `prophet`, `rstan`, `rstantools`, `StanHeaders`, `RcppParallel`, and `cmdstanr`. This removes the former TBB binary mismatch from the app's dependency closure. `scripts/check-deployment.R` verifies file checksums, installed package versions and dependency closure, then loads a temporary copy of only the bundled app files and runs all five local forecast methods in a background R process. GitHub CI runs this check and the model tests on Ubuntu 22.04 with R 4.5.1.

`scripts/write-manifest.R` discovers the current runtime dependency closure and drops packages no longer needed by the app. It refreshes the chat dependencies together and preserves prior records for other packages still required by the app; use `--refresh-engine` to refresh those records from the installed library too. The script refuses a bundle that reintroduces the retired Prophet/Stan stack. A Connect Cloud build must still verify binary availability and memory use for the remaining compiled dependencies, including DuckDB.

Archived Prophet scores and already-generated prediction tables keep their original IDs and scoring conventions and display as **Prophet (archived)**. Prophet cannot be selected for new evaluations or final refits, and attempting to execute an old fit produces a clear retirement error. Reproducing an old Prophet fit requires its original compatible environment. Some old RDS bundles may themselves require the legacy packages during deserialization; their CSV exports remain independent of those packages.

Before publishing this branch, validate Linux dependency restoration, resource limits, and the process pool; replace local storage with durable external storage and add access controls for shared use. Connect Cloud runtime files are not durable. No Python or foundation-model checkpoint is required in the R application. OpenAI credentials are required only for chat. The optional Chronos method calls the separately deployed Modal inference service.

Next iterations: sliding training windows, historical ALFRED information sets, and broader commons tools with golden/adversarial evaluations.

## Standalone Chronos service

A separate [Chronos-Bolt service and Modal deployment walkthrough](services/chronos/README.md) lives in `services/chronos/`. It has its own Python environment, pinned model checkpoint, and tests. Shiny connects to it through `R/chronos.R` using the shared median/80%-interval comparison described above.
