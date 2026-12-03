# Nowcast / FRED lab

A local R Shiny workbench for comparing univariate forecasts of curated FRED series. It includes tidyverts Auto-ARIMA, Prophet, Peter Cotton's Laplace (`skaters-r`), naive/seasonal-naive/drift benchmarks, and an optional Chronos-Bolt foundation model served by Modal. The agent tab is planned for a later iteration.

## Run locally

From this project directory:

```sh
Rscript scripts/setup.R
Rscript scripts/run.R
```

Open <http://127.0.0.1:3838>. The installer reuses available R packages and installs missing ones into the ignored project-local `.library/` directory. Prophet uses compiled Stan dependencies; a fresh source installation may need the platform's R build tools. R 4.5.1 was used during development.

Set your FRED key as `FRED_API_KEY` in the environment **before starting the app**. Alternatively, copy `.Renviron.example` to `.Renviron`, set the value locally, and restart R/the app. Both `scripts/run.R` and a fresh R session read the project environment file. Do not commit `.Renviron` or put a key in application code. API keys are never stored in experiment artifacts or sent to the browser.

If no key is configured, the app opens the **AirPassengers offline demo**, a built-in R dataset clearly labeled as non-FRED data. You can test all models and the complete save/refit flow with this dataset.

To enable **Chronos-Bolt · Modal**, add `CHRONOS_SERVICE_URL`, `MODAL_KEY`, and `MODAL_SECRET` to the same ignored `.Renviron` file (placeholders are in `.Renviron.example`), then restart Shiny. Use the deployed web-function **base URL** ending in `.modal.run` and a Modal **Proxy Token**, not CLI client credentials. In Connect Cloud, configure the three names as secret environment variables and restart the app. R calls the service directly; no Python or model weights are needed in the Shiny deployment. The checkbox is optional and existing local models still work without these variables.

## Experiment flow

1. Choose FRED or the offline demo and load the series. For FRED, select the observation date range and either the latest available vintage or a specific vintage date. Reload the series after changing these controls.
2. Choose a historical window. Its final **K holdout observations** are excluded from training. The displayed train/holdout dates are authoritative. At least three years of training data are required (36 monthly or 12 quarterly observations).
3. Choose the candidate methods. The three benchmarks are always included. The seasonal switch controls seasonal terms in ARIMA and Prophet; Laplace retains its native adaptive candidate set. Chronos uses pretrained inference and receives only observations before the holdout. Series are modeled in their original units. Chronos requires 12–2,048 observations and at most 64 forecast steps; the app rejects an oversized full historical window before evaluation so the final refresh can also use the complete window.
4. Evaluate. Every model issues K predictions from one fixed origin, without updating on holdout values. Model failures are reported individually rather than silently replaced by another method.
5. Inspect the holdout paths, scorecard, forecast errors, and fit warnings. Then select a successfully evaluated model and the future forecast horizon **H** under **Forecast**, and generate the final forecast. The horizon can be changed from 1–60 periods without repeating evaluation; it is saved separately with each final forecast. R models are refitted on the full selected history. Chronos receives that full history as a new context, without training new weights. History and model settings come from the saved evaluation, even if the sidebar has since changed; the horizon comes from the Forecast pane.
6. Reload results under **Saved experiments**, or export scores and forecasts as CSV.

Changing controls never overwrites an existing evaluation. Each new evaluation gets its own ID. Refits are append-only artifacts, and the original holdout fits remain intact.

## What the results mean

- Monthly and quarterly data only. No covariates, frequency aggregation, or user-selected transformations in this release. Interior missing values/gaps in the chosen window must be handled deliberately: the app marks them on the plot, offers LOCF, linear interpolation, or structural (Kalman) imputation, and applies one only when you choose it. The method, imputed dates, and imputed values are recorded in the saved experiment manifest and `imputation.csv`. Leading/trailing missing source rows are retained in the raw snapshot and excluded from usable history.
- FRED queries freeze a single vintage: either FRED's latest available date or a selected historical date. This is not a rolling real-time backtest; revisions can change conclusions about past predictability. Requested observation bounds and the resolved vintage are saved with the snapshot.
- The horizon is measured in observation periods after the last included observation. Reference dates are period labels, not release dates. An unpublished current period may be a nowcast; subsequent periods are forecasts.
- **New experiments use medians for every model's point forecast, MAE, RMSE, MASE, and skill score.** Means remain available as separate fields for the R models. Chronos's mean is unavailable and stays `NA`; its median is never relabeled as a mean. Existing saved experiments retain their original mean-based point forecasts and scores, and the dashboard identifies that convention when they are reopened.
- R models supply 80%/95% prediction intervals. Chronos supplies its native 80% interval only; its 95% limits and associated scores remain `NA`. The plot, table, and subtitle show only available intervals. Prophet intervals are simulated with a fixed seed and 1,000 uncertainty samples. Laplace's state is replayed over training only; its multi-step distribution is issued after the final training observation.
- MAE and RMSE are reported in the series' units. MASE divides MAE by the seasonal naive error computed within training; it is undefined when that scale is zero. Skill versus naive is `1 - model MAE / naive MAE` on the same holdout and is undefined when naive MAE is zero.
- **New experiments compute WIS using the median and the same 80% interval for every model.** Specifically, WIS is `(0.5 * abs(actual - median) + 0.1 * IS80) / 1.5`. This makes the comparison meaningful when Chronos lacks a 95% interval. Old experiments retain their original 80%+95% WIS; the scorecard/export identifies the interval set. Lower WIS is better. Coverage reports the observed fraction inside each available interval; short holdouts provide little evidence about calibration.
- The leaderboard orders by MAE. A model selected on this holdout has used it for selection: it is not an untouched final test. Failure to beat a random walk is not proof that the data-generating process is a random walk.

## Saved artifacts

By default, experiments live in ignored `storage/run-.../` directories. Override with an absolute `NOWCAST_STORAGE_DIR` environment variable.

```text
storage/run-.../
  experiment.rds             # canonical experiment, snapshot, all fits, session info
  manifest.json              # configuration, dates, source, hash, failures, imputation record
  snapshot.csv               # raw observations, including missing source values
  imputation.csv             # imputed dates/values/method, when imputation was applied
  holdout_predictions.csv
  scores.csv
  forecasts/
    forecast-....rds          # full-history fit and predictions
    forecast-....csv
```

RDS model files require compatible package versions; use the supplied `renv.lock`. Restore only app-created trusted artifacts, not downloaded or user-uploaded RDS files. Saved experiments in this local app are workspace-wide, not user-isolated.

The modeling code is independent of Shiny. `R/data.R` handles data snapshots and validation; `R/models.R` implements model adapters; `R/evaluation.R` computes runs and scores; `R/storage.R` saves/loads bundles. These functions and normalized outputs are the foundation for the later `commons` integration.

`R/chronos.R` handles the authenticated Modal request and validates the response against the pinned model revision and expected context/horizon. The saved Chronos fit contains the exact JSON response and data hash, including the service request ID and runtime versions. Replaying or reopening a saved forecast makes no network call and needs no credentials. Generating a new final forecast makes a new request. Requests/headers/tokens are never stored in fit artifacts. Redirects are disabled, transport errors are sanitized, and POSTs are not automatically retried, to avoid duplicate inference charges. Request timing includes network/startup; the separate service inference timing is shown in fit details.

## Reproducibility and checks

`renv.lock` captures the development environment, including the exact `skaters-r` GitHub commit. For an isolated installation matching that lockfile, after installing `renv` run:

```r
dir.create(".library", showWarnings = FALSE)
renv::restore(project = getwd(), library = ".library", prompt = FALSE)
```

The project deliberately uses `.library/` directly rather than auto-activating renv in every R session. Launch scripts add it to `.libPaths()`. `scripts/setup.R` is a convenience installer; the lockfile restore is the exact-version path.

```sh
Rscript scripts/test.R
Rscript scripts/smoke.R
# Optional: uses the live authenticated Modal service and makes two requests.
Rscript scripts/smoke-chronos.R
```

Checks exercise missing credentials, invalid windows, monthly/quarterly calendars, holdout leakage, model serialization and restoration, final refits, undefined metrics, the Chronos HTTP contract, redacted authentication, shared scoring, unavailable intervals, and offline response replay. `scripts/smoke.R` exercises the local R models without network access. Chronos unit tests use a known-answer HTTP fixture. The optional live smoke exercises all seven models and a full-history Chronos refresh. A live FRED request requires your key and is separate from offline verification.

## Deployment boundary

This iteration is local-only. Before publishing, validate Linux dependency restoration (especially Prophet), resource limits, and the process pool; replace local storage with durable external storage and add access controls. Connect Cloud runtime files are not durable. No Python, foundation-model checkpoint, or agent credentials are required in the R application. The optional Chronos method calls the separately deployed Modal inference service.

Next iterations: rolling origin evaluation, historical ALFRED information sets, and `commons` exploration with golden/adversarial evaluations.

## Standalone Chronos service

A separate [Chronos-Bolt service and Modal deployment walkthrough](services/chronos/README.md) lives in `services/chronos/`. It has its own Python environment, pinned model checkpoint, and tests. Shiny connects to it through `R/chronos.R` using the shared median/80%-interval comparison described above.
