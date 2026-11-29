# Nowcast / FRED lab

A local R Shiny workbench for comparing univariate forecasts of curated FRED series. The first release includes tidyverts Auto-ARIMA, Prophet, Peter Cotton's Laplace (`skaters-r`), and naive, seasonal naive, and drift benchmarks. It does not include foundation models or an LLM agent yet.

## Run locally

From this project directory:

```sh
Rscript scripts/setup.R
Rscript scripts/run.R
```

Open <http://127.0.0.1:3838>. The installer reuses available R packages and installs missing ones into the ignored project-local `.library/` directory. Prophet uses compiled Stan dependencies; a fresh source installation may need the platform's R build tools. R 4.5.1 was used during development.

Set your FRED key as `FRED_API_KEY` in the environment **before starting the app**. Alternatively, copy `.Renviron.example` to `.Renviron`, set the value locally, and restart R/the app. Both `scripts/run.R` and a fresh R session read the project environment file. Do not commit `.Renviron` or put a key in application code. API keys are never stored in experiment artifacts or sent to the browser.

If no key is configured, the app opens the **AirPassengers offline demo**, a built-in R dataset clearly labeled as non-FRED data. You can test all models and the complete save/refit flow with this dataset.

## Experiment flow

1. Choose FRED or the offline demo and load the series. For FRED, select the observation date range and either the latest available vintage or a specific vintage date. Reload the series after changing these controls.
2. Choose a historical window. Its final **K holdout observations** are excluded from training. The displayed train/holdout dates are authoritative. At least three years of training data are required (36 monthly or 12 quarterly observations).
3. Choose the future forecast horizon **H**, independently of K, and the candidate methods. The three benchmarks are always included. The seasonal switch controls seasonal terms in ARIMA and Prophet; Laplace retains its native adaptive candidate set. Series are modeled in their original units.
4. Evaluate. Every model issues K predictions from one fixed origin, without updating on holdout values. Model failures are reported individually rather than silently replaced by another method.
5. Inspect the holdout paths, scorecard, forecast errors, and fit warnings. Then select a successfully evaluated model under **Forecast** and refit on the full selected history to generate H future predictions. This uses the configuration from the saved evaluation, even if the sidebar has since changed.
6. Reload results under **Saved experiments**, or export scores and forecasts as CSV.

Changing controls never overwrites an existing evaluation. Each new evaluation gets its own ID. Refits are append-only artifacts, and the original holdout fits remain intact.

## What the results mean

- Monthly and quarterly data only. No covariates, frequency aggregation, or user-selected transformations in this release. Interior missing values/gaps in the chosen window must be handled deliberately: the app marks them on the plot, offers LOCF, linear interpolation, or structural (Kalman) imputation, and applies one only when you choose it. The method, imputed dates, and imputed values are recorded in the saved experiment manifest and `imputation.csv`. Leading/trailing missing source rows are retained in the raw snapshot and excluded from usable history.
- FRED queries freeze a single vintage: either FRED's latest available date or a selected historical date. This is not a rolling real-time backtest; revisions can change conclusions about past predictability. Requested observation bounds and the resolved vintage are saved with the snapshot.
- The horizon is measured in observation periods after the last included observation. Reference dates are period labels, not release dates. An unpublished current period may be a nowcast; subsequent periods are forecasts.
- All point errors use forecast means. Quantile forecasts provide 80%/95% prediction intervals and a separate median. Prophet intervals are simulated with a fixed seed and 1,000 uncertainty samples. Laplace's state is replayed over training only; its multi-step distribution is issued after the final training observation.
- MAE and RMSE are reported in the series' units. MASE divides MAE by the seasonal naive error computed within training; it is undefined when that scale is zero. Skill versus naive is `1 - model MAE / naive MAE` on the same holdout and is undefined when naive MAE is zero.
- Weighted interval score (WIS) combines the median absolute error and central interval scores at alpha 0.20 and 0.05. Lower is better. Coverage reports the observed fraction inside each interval; short holdouts provide little evidence about calibration.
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
```

Checks exercise missing credentials, invalid windows, monthly/quarterly calendars, holdout leakage, model serialization and restoration, final refits, and undefined metrics. Smoke testing exercises every model without network access. A live FRED request requires your key and is separate from offline verification.

## Deployment boundary

This iteration is local-only. Before publishing, validate Linux dependency restoration (especially Prophet), resource limits, and the process pool; replace local storage with durable external storage and add access controls. Connect Cloud runtime files are not durable. No Python, foundation-model checkpoint, agent credentials, or inference service is required here.

Next iterations: rolling origin evaluation, historical ALFRED information sets, `commons` exploration and golden/adversarial evaluations, and then a separately tested foundation-model adapter.
