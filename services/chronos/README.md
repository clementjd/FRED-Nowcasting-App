# Chronos-Bolt on Modal

This is a standalone CPU forecasting API for the FRED lab. The R Shiny app can use it through its optional **Chronos-Bolt · Modal** method and the `R/chronos.R` adapter. Modal runs our Python application; no entry in Modal's managed model catalog is needed.

The service uses `amazon/chronos-bolt-small` at revision `772f3d25d38aec6d914c8949dab4462e2d46f5d8`. Config and weight files are checked against their pinned SHA-256 hashes before loading. It does not fetch FRED data, need a FRED key, train/fine-tune, or run an LLM.

## Walkthrough on this machine

The Python 3.12 environment and dependencies have already been installed locally in the ignored `.venv/` directory. Start here:

```sh
cd "/Users/jdc/Documents/Research/FRED Nowcasting App/services/chronos"
source .venv/bin/activate
```

### 1. Sign in to Modal

Create a Modal account if needed, then run:

```sh
modal setup
```

Complete Modal's browser sign-in flow. This sets up the **client credentials** used by the deployment CLI. These are separate from the HTTP Proxy Token created in step 5. Keep both out of Git and chat.

### 2. Build the image and stage the weights

```sh
modal run modal_app.py::download_model
```

The first invocation builds the Linux Python 3.12 container, installs the locked CPU dependencies, creates the `fred-chronos-bolt-weights` Modal Volume, and downloads approximately 191 MB of pinned model weights into it. It verifies the config and weight hashes before committing the Volume.

This step uses Modal compute and storage. Re-running it reuses the download cache and verifies the same revision. Expect the image build/download to take longer than a forecast.

Expected completion result: `verified: true`, with the exact model ID and revision above. Inference does not download weights at startup; it loads the verified snapshot from the Volume.

### 3. Run the actual model on Modal before publishing the API

```sh
modal run modal_app.py
```

This calls the `smoke` entrypoint. It starts the CPU worker, loads the staged weights, forecasts a batch of two example series twice, and verifies repeatability and output structure.

Look for:

```json
{
  "status": "passed",
  "batch_size": 2,
  "horizon": 12,
  "repeatable": true
}
```

The full output also reports the model revision, package versions, inference timings, and quantile rearrangement counts. This step needs the CLI login but does **not** need an HTTP Proxy Token yet. It verifies the real Linux runtime, which local tests on a Mac cannot establish.

### 4. Deploy the authenticated web service

```sh
modal deploy modal_app.py
```

The application is named `fred-chronos-bolt`. Modal prints a web-function URL for `Forecaster.web`. Copy that **base URL**; append `/health` or `/forecast` when calling a route. Do not substitute a dashboard page URL.

The entire ASGI application requires Modal Proxy Token authentication through `@modal.asgi_app(requires_proxy_auth=True)`. Both `/health` and `/forecast` are protected.

For development with automatic reload instead of a persistent deployment, use `modal serve modal_app.py`. Its URL is temporary and stops working after Ctrl-C. It also requires proxy authentication.

### 5. Create an HTTP Proxy Token and test the deployed endpoint

In the Modal dashboard, open **Settings → Proxy Tokens** and create a token for this application's environment. Copy the Token ID and Token Secret somewhere private. This is the token the eventual Shiny client will use; it is not the CLI's client token.

From the activated environment above:

```sh
python -m chronos_service.check_endpoint
```

The checker prompts for the base URL, token ID, and secret; credential input is hidden and never written to a file. Alternatively, it reads `CHRONOS_SERVICE_URL`, `MODAL_KEY`, and `MODAL_SECRET` if already set in this shell. It does **not** automatically read `.env` or the R app's `.Renviron`.

It first checks that an unauthenticated request is rejected with HTTP 401/403, then submits an authenticated example batch. It refuses redirects and prints a summary containing no credentials or input observations. A successful result has `status: passed`.

The eventual R client will send `Modal-Key` and `Modal-Secret` headers from server-side environment variables. These HTTP credentials belong in Posit Connect Cloud secrets when deployed, never in a browser or repository.

### 6. Configure resource use for demonstrations

The checked-in defaults are:

| Setting | Default |
| --- | --- |
| Hardware | CPU, 2 cores requested, 4 GiB memory |
| Minimum / maximum inference containers | 0 / 1 |
| Idle scale-down window | 60 seconds |
| Function timeout | 120 seconds |
| Parallel inference inside a worker | One request at a time |

Idle containers can consume billable resources until they scale down; these settings bound concurrency, not total spending. The Modal dashboard's budget settings control account spending. Weights remain in the Volume when compute scales down, and Volume storage may have a cost.

For an interview or class, send one authenticated `/health` request or run the endpoint checker shortly beforehand to warm the model. Warming loads the model and uses compute. Keep the default minimum at zero initially. Increasing it trades ongoing compute cost for lower cold-start latency.

To stop the persistent deployment, use `modal app list`, identify `fred-chronos-bolt`, then `modal app stop <app-id>` (or stop it in the dashboard). Stopping the app does not delete the weight Volume. Redeploying with `modal deploy modal_app.py` recreates the serving application.

## API contract

`GET /health` reports readiness, the pinned model revision, native quantiles, and request limits. Readiness means the worker has loaded its weights.

`POST /forecast` accepts a batch with a common horizon:

```json
{
  "series": [
    {
      "id": "UNRATE-origin-1",
      "values": [4.0, 4.0, 4.1, 4.0, 4.1, 4.2, 4.1, 4.1, 4.0, 4.1, 4.2, 4.1]
    }
  ],
  "horizon": 6
}
```

- Between 1 and 16 series per request, with unique IDs.
- Between 12 and 2,048 observations per series, in chronological order.
- Horizon between 1 and 64 periods. No recursive extrapolation beyond the native horizon.
- Strict numeric finite observations, with absolute value at most `1e15`. No missing values, text, Boolean values, or strings containing numbers.
- At most 1 MiB of JSON. Unknown fields, including arbitrary model IDs/paths, are rejected.
- All inputs reach the model without silently truncating context. Series may have different lengths; the Chronos pipeline pads them internally.
- The R application owns frequency, dates, transformations, vintage selection, and the train/holdout split. Supply only values available at the forecast origin. The API returns step numbers rather than inventing calendar dates.

Each result includes `id`, `context_length`, `values_sha256`, `steps`, `point`, `point_statistic`, nine `quantiles`, `intervals`, and `rearranged_steps`. The response envelope contains a unique request ID, a canonical input hash, the pinned model revision, package versions, and timing.

**The point forecast is the median, not a mean.** Chronos-Bolt's native quantile grid is 0.1–0.9. The service returns the native 80% interval and does **not** claim a 95% interval. It does not clamp out-of-range quantile requests or extrapolate tails. When native quantiles cross, they are sorted within each forecast step; the number of altered steps is reported.

The R adapter keeps `mean`, `lo95`, and `hi95` unavailable for Chronos. New Shiny experiments compare medians and WIS using the shared 80% interval across all models; existing saved mean-based experiments retain their original conventions. Do not map `point` to `mean` or label the 80% interval as a 95% interval.

| Status | Meaning |
| --- | --- |
| 200 | Successful health check / forecast |
| 401 / 403 | Missing or invalid Modal Proxy Token (from Modal's proxy) |
| 413 | Request exceeds the body limit |
| 422 | Invalid request; nothing was passed to inference |
| 429 | Worker is busy; retry after the supplied delay |
| 500 | Inference failed; no partial predictions returned |

Modal may queue requests before they reach the single worker. Client timeouts should account for both queueing and cold starts. Avoid blind unlimited retries.

## Local checks

From this service directory, with `.venv` activated:

```sh
python -m pytest -q
python -m chronos_service.smoke --download
```

Tests use a known-answer fake backend to exercise the HTTP/validation contract without cloud calls. The smoke command uses the **actual** pinned checkpoint, verifies hashes, makes repeated CPU predictions, and checks the output schema. It caches the model under ignored `.model-cache/`; no Modal account or FRED key is needed for this local check.

No observation values or credentials are logged by the service. Validation errors omit the input values, and unexpected inference failures report only the exception type in logs.

Local verification on December 1, 2026: 32 contract tests passed, actual checkpoint inference was repeatable, and a real HTTP request at the maximum size (16 series × 2,048 observations → 64 forecast periods) succeeded. That maximum request took about 0.15 seconds of warm inference and the process peaked at about 688 MiB RSS on this ARM64 Mac. These measurements exclude image build/download/startup and do not establish Modal's Linux performance; step 3 verifies the actual cloud runtime after sign-in.

## Setup on a fresh checkout

Python dependencies are independent of R/renv. From `services/chronos`:

```sh
python3 -m venv .venv-bootstrap
.venv-bootstrap/bin/python -m pip install uv==0.13.10
.venv-bootstrap/bin/uv sync --frozen --python 3.12
source .venv/bin/activate
```

`uv` downloads Python 3.12 if necessary. The universal lock supports this project's macOS ARM64 development environment and Linux x86-64 deployment. Linux uses the CPU-only PyTorch wheel. The checked-in `requirements-modal.lock` pins transitive dependencies and hashes and is the input to the Modal container build.

If dependencies intentionally change, regenerate both locks and repeat checks:

```sh
.venv-bootstrap/bin/uv lock --python 3.12
.venv-bootstrap/bin/uv sync --frozen
.venv/bin/python scripts/export_modal_lock.py
```

The export helper keeps the Linux CPU torch wheel as a direct, hash-pinned URL rather than globally changing the package index. It never exports a local environment or credentials.

## Troubleshooting

- **No Modal token/client login:** activate this service's `.venv` and run `modal setup`.
- **Model snapshot is missing:** run `modal run modal_app.py::download_model` before smoke testing/deploying.
- **Hash mismatch:** keep the configured revision fixed, restage its weights, and investigate the cache; do not disable verification.
- **HTTP 401:** use a *Proxy Token* in `Modal-Key` / `Modal-Secret`; CLI client credentials are a different token type.
- **HTTP 404:** use the web-function base URL plus `/forecast`, not a dashboard URL or a duplicated `/forecast/forecast` path.
- **HTTP 422:** inspect the error locations and check the numeric, context, batch, and horizon limits.
- **Image dependency error:** verify `requirements-modal.lock` was generated from the checked-in `uv.lock`. Don't install GPU torch packages into the CPU image.
- **Slow first request:** measure cold start separately from warm inference; reuse cached responses for identical backtests in the eventual R adapter.
- **An example contains a macOS distributed-output note from PyTorch:** that informational note is not an inference failure; look at the final smoke result.

## References

- [Modal web functions and deployment](https://modal.com/docs/guide/webhooks)
- [Modal container lifecycle hooks](https://modal.com/docs/guide/lifecycle-functions)
- [Modal persistent model weights](https://modal.com/docs/guide/model-weights)
- [Modal Proxy Token authentication](https://modal.com/docs/guide/webhook-proxy-auth)
- [Chronos-Bolt Small model card](https://huggingface.co/amazon/chronos-bolt-small)
