# FRED Nowcasting Lab implementation plan

**Status: implemented and verified on `look-and-feel`.**

This plan implements the [layout and copy brief](brief.md) on `look-and-feel`.
The agreed direction combines A's research notebook with C's numbered sidebar.
The app name is FRED Nowcasting Lab. Nowl appears in introductions and app states;
page headlines and navigation labels describe the app's functions.

## 1. Confirm the remaining design decisions

Review the brief's page headlines, sidebar organization, helper copy, typography,
and proposed welcome panel. Record changes in the brief and mark the reviewed
items as agreed. The existing sketches establish the visual direction; their
illustrative values, old branding, and simplified controls are not specifications
for runtime data or behavior.

Before implementation, create a short inventory of the existing UI inputs,
outputs, actions, and conditional controls. Use it to check that every current
function remains reachable after the layout changes.

**Completion condition:** the brief contains the agreed copy and layout, with any
remaining choices explicitly resolved.

## 2. Apply the identity and visual foundation

**Main files:** `app.R`, `www/app.css`, and `README.md`.

- Set navigation, browser title, footer, and README product title to
  **FRED Nowcasting Lab**. Preserve internal IDs, artifact classes, storage paths,
  environment variable names, and setup commands.
- Use the brief's cream paper and surface colors, warm ink, Welsh red actions,
  ochre accents, and steel blue plot emphasis. Define reusable CSS colors and
  spacing so cards, forms, status messages, and tables stay consistent.
- Use Georgia headings and system sans-serif body/control text. Keep the actual
  Shiny widgets and make their focus and disabled states readable.
- Replace the current dark navigation with a cream header. Align the app name
  and five tabs, with mascot illustrations reserved for the workspace and states.
- Retain responsive navigation and the collapsible settings sidebar. At narrow
  widths, stack cards and controls and contain scrolling inside wide tables.

Use the current packages and local fonts for this foundation. Any runtime
dependency change should have an explicit reason.

**Completion condition:** the app shell renders with the new identity and theme
on desktop and narrow screens, with readable text and visible keyboard focus.

## 3. Reorganize the sidebar

**Main file:** `app.R`; shared styling in `www/app.css`.

Group existing controls into three independently collapsible sections. Preserve
input names, task-button bindings, values, limits, and conditional visibility.

| Section | Existing controls and information |
| --- | --- |
| 01 / Find your series | Data source, series search, FRED configuration status, observation request dates, vintage mode/date, demo information, Load series action. |
| 02 / Set your window | Historical dates, gap/imputation controls, validation approach, initial training length, evaluation horizon, origin step, workload preview. |
| 03 / Choose your methods | Model choices, Chronos status/help, automatic benchmark explanation, ARIMA seasonal option, Evaluate models action, job status. |

Start all sections open on desktop. Collapsing a section must retain its values
and must not submit a task. Keep full labels available when controls wrap onto
multiple lines. Apply the brief's copy to static controls and dynamically rendered
imputation and workload content.

**Completion condition:** all current settings are accessible, both validation
approaches work, and source/vintage/window controls retain their distinct roles.

## 4. Update the five workspace tabs

**Main files:** `app.R` and `R/chat-module.R`.

| Tab | Implementation work |
| --- | --- |
| Series & setup | Apply the agreed heading and intro; retain loaded-source/vintage banner and snapshot metrics; prioritize the history chart and actual validation plan; group methodological explanations and raw observations below. |
| Compare models | Keep saved-experiment context and changed-settings notices prominent; retain rankings, full scorecard, slice selection, rolling diagnostics, failures, provenance, and exports. Apply the agreed labels and explanations. |
| Forecast | Place method/horizon controls above the chart; retain saved-evaluation context, evaluated-horizon warning, dynamic point-statistic/interval captions, values table, and export. |
| Ask the series | Preserve this navigation label. Apply the agreed functional headline and introductory copy; keep context capture, disclosure, usage line, stale-context notice, and conversation area together. |
| Saved experiments | Retain refresh, selection, open action, and experiment table; explain automatic saving and configured workspace storage; make empty and archived states clear. |

Preserve the existing navigation values (`setup`, `compare`, `forecast`,
`analysis`, `saved`) and the namespaced chat bindings. Moving a card or changing
copy must not attach different data to its output. Keep current automatic
navigation after evaluation and after opening a saved experiment.

**Completion condition:** each tab follows the brief, and all current actions,
downloads, disclosures, and result-context notices remain available.

## 5. Integrate the mascot and application states

**Main files:** `app.R`, `R/chat-module.R`, `www/app.css`, and new files under
`www/branding/`. Keep the approved originals in `assets/branding/`.

- Prepare appropriately sized transparent assets for the workspace and app
  states. Keep the original sticker and concept art intact. The navigation
  header contains the app name and tabs without a mascot image.
- If agreed, add the welcome panel with “Welcome to FRED Nowcasting Lab,” the
  greeting “Hi! I'm Nowl!,” the brief's body copy, and a Get started action.
  Dismissal is session-local. The panel does not start requests or reset data,
  experiments, conversations, or usage counters.
- Use ready Nowl for relevant welcome/empty states, running Nowl while an actual
  background job runs, and ruffled Nowl beside recoverable job errors.
- Derive loading copy from the real fetch/evaluation/refit task state. Keep
  previous results readable and preserve the existing busy guard.
- End animation when the task completes or fails. For reduced motion, deliver
  the static running image without activating the GIF. Keep visible status text
  and accessible announcements in both cases.
- Keep the actual safe error detail and task-specific next action alongside the
  illustration. Do not add automatic retries, additional provider calls, or
  invented progress estimates.

**Completion condition:** success, failure, and reduced-motion transitions are
correct, and the welcome panel behaves independently of analysis state.

## 6. Restyle plots and tables

**Main files:** `R/plots.R`, the color definitions in `R/catalog.R`,
`www/app.css`, and presentation code in `app.R`.

- Use steel blue for history-only plots and single-model forecast emphasis.
  Keep observed history in warm ink on forecast and comparison charts.
- Give comparison methods stable colors and complementary line patterns. Keep
  legends, controls, hover text, and cross-chart identities consistent. A single
  model forecast still identifies its selected method explicitly.
- Use matching translucent bands for the intervals actually supplied, preserving
  the saved mean/median distinction and the 80%/95% availability rules.
- Apply a steel-blue heatmap scale with separate neutral missing/failed cells.
  Preserve gaps and distinguish imputed previews from raw observations.
- Keep backgrounds clean, grid lines light, labels legible, and units visible.
  Retain table columns, numeric formats, export schemas, and contained scrolling.

**Completion condition:** styling changes do not alter prediction, score,
interval, or export values, and every compared method remains identifiable.

## 7. Verify behavior and presentation

Add focused regressions under `tests/testthat/` for the behavior affected by the
redesign. Use offline fixtures and injected/mocked services. Important cases:

- Sidebar reorganization preserves all controls, conditional settings, task
  actions, and the observation-date/vintage/history distinction.
- Welcome dismissal leaves snapshot, evaluation, forecast, and chat state intact
  and does not trigger a request.
- Job states show the correct copy and recover after success and failure;
  starting another task while busy remains blocked.
- Existing saved-result warnings and archived-method restrictions remain visible.
- Chat context capture and stale-context behavior remain correct. Preserve
  session counters across resets and exercise existing usage-control regressions.
- Styled plots retain their observations, predictions, intervals, and missing
  values. Color mappings cover active and archived display cases.

Review the running app at representative wide desktop, tablet, and phone widths.
Check the long app name, navigation collapse, focus order, collapsed sections,
form labels, legends, long tables, contrast, status announcements, and reduced
motion. Verify the UI with AirPassengers and existing synthetic test fixtures.
Use mocked FRED and Chronos failures where necessary.

Run from the repository root:

```sh
Rscript scripts/test.R
Rscript scripts/smoke.R
Rscript scripts/smoke-rolling.R
```

The chat evaluation harness has a separate lockfile and can change the shared
library. Use it only if the implementation changes the evaluation harness or
requires an additional check beyond the existing mocked chat tests. The live
chat smoke, paid evaluations, live FRED/Chronos/OpenAI calls, cloud operations,
and deployments require separate authorization under `AGENTS.md`.

**Completion condition:** relevant regressions and offline smoke checks pass,
visual review is complete, and any blocked checks are reported explicitly.

## 8. Verify the deployment bundle and hand over

Changes to `app.R`, `R/`, or `www/` require a refreshed manifest, including the new
web assets. Run:

```sh
Rscript scripts/write-manifest.R
Rscript scripts/check-deployment.R --metadata-only
```

Review the manifest diff for the intended files, dependency records, checksums,
and exclusion of credentials, saved experiments, and private data. Full asset
masters, design sketches, and development-only image tools stay outside the
runtime bundle. Preserve the exclusion of Prophet and its Stan dependencies.

In a disposable checkout of the completed commit, run:

```sh
Rscript scripts/restore-manifest.R
Rscript scripts/check-deployment.R
```

The disposable checkout gets its own `.library/`, preserving the shared
development library. Do not copy credentials or saved experiments into it. The
full check verifies installed versions, bundled startup, asset inclusion, and
local background forecasts. A metadata-only pass does not replace it.

Finish with screenshots, a summary of changes, verification results, and any
remaining limitations. Commit focused stages on `look-and-feel` so the changes
are reviewable. Publishing or deployment remains a separate action.

## Implementation boundaries

Preserve training-only imputation, missing holdout targets, median/80% WIS
conventions for new runs, archived scoring conventions, saved-artifact
compatibility, and retired-method restrictions. Chat access remains limited to
the frozen series/window and matching results. Keep reservation-based cost
accounting and all request-path admission checks intact.

The user approved implementation and later requested a text-only navigation
header. The implementation incorporates that amendment. Approved source artwork
remains in `assets/branding/`; optimized runtime assets are in `www/branding/`.

## Verification record

This section records the original A + C implementation. The `ui-edits`
follow-up and its verification are recorded below.

| Check | Result |
| --- | --- |
| `Rscript scripts/test.R` | Passed, including UI state, plots, archived forecasts, deployment restore, and existing engine/chat regressions. |
| `Rscript scripts/smoke.R` | Passed: local models, serialization, and final refit. |
| `Rscript scripts/smoke-rolling.R` | Passed: overlapping origins, restoration, and independent final horizon. |
| `Rscript scripts/check-deployment.R --metadata-only` | Passed with the regenerated manifest. |
| Manifest restore and full deployment check | Passed in a disposable directory with its own restored library. |
| Dependency records | Unchanged; new presentation helpers and four web assets added to the bundle. |
| Browser workflow review | Single-origin and expanding-window evaluation, final forecast, saved-experiment reopening, welcome dismissal, chat-unavailable state, and credential-free fetch failure checked. |
| Responsive review | Phone at 390 pixels, tablet at 820 pixels, and desktop at 1280/1440 pixels; no horizontal page overflow observed. |
| Job feedback | Running GIF selected by the browser; persistent error illustration, escaping, dismissal, and sticky status placement checked. Static reduced-motion fallback covered by markup regression. |
| Palette contrast | Body 10.72:1; help text 4.91:1; primary button 6.34:1; primary plot line 4.62:1 against their specified backgrounds. |

Screenshots: [desktop](screenshots/desktop.jpg) and [mobile](screenshots/mobile.jpg).

Verification exposed a pre-existing `renv` incompatibility when passing a raw
manifest-derived lockfile list to restore. The helper now serializes that lockfile
before restoring, with a regression that checks normalization and cleanup. This
fix is committed separately from the visual changes.

Live FRED, Chronos, and OpenAI calls and deployment were outside this verification
run. Tests used built-in or synthetic data and mocked service paths. The chat
evaluation harness and Python service were unchanged; their separate suites were
not run. The checks emitted package build-version warnings without failing.

## UI-edits follow-up

The opening workspace now starts without a welcome bar or Get started action.
Its header contains the single ready owl. The no-data message uses text alone
to avoid repeating that illustration. The unused welcome module, bindings,
styles, and dismissal tests have been removed.

Job artwork now follows the task:

| Task | Artwork |
| --- | --- |
| Fetch data | Existing running owl GIF, unchanged. |
| Evaluate models | New typing owl GIF with laptop and flying feathers. |
| Refit or request a forecast | New typing owl GIF. |
| Recoverable failure | Existing ruffled owl. |

Each animated state has its own static PNG for reduced motion. Both animations
retain visible task text and use the existing job state and busy guards.

The typing animation was generated with built-in imagegen. Its
[generation prompt](../../assets/branding/prompts/nowl-crunching.txt) and
[background-removal prompt](../../assets/branding/prompts/nowl-crunching-background.txt)
are saved with the sources. The shared developer utility rebuilds it with
`Rscript scripts/build-nowl-animation.R crunching`.

Follow-up verification:

- R tests, both local smoke checks, metadata-only deployment validation, and the
  full deployment check in a manifest-restored isolated library passed.
- GIF structure checked: eight transparent frames, 384 x 384 pixels, 70 ms per
  frame, infinite loop, disposal between frames, and clear sprite margins.
- The existing running GIF matches the version on main byte for byte.
- Browser checks confirmed that fetch jobs select `nowl-running.gif` and model
  jobs select `nowl-crunching.gif`. Regressions also cover both forecast paths and
  matching reduced-motion image selection.
- The desktop opening screen has one visible owl and no welcome bar. The
  390-pixel mobile view has no horizontal page overflow.
- Runtime dependency records are unchanged. No live API calls were used.

Screenshots: [opening screen](screenshots/ui-edits-opening.jpg),
[models running](screenshots/ui-edits-models.jpg), and
[mobile](screenshots/ui-edits-mobile.jpg).

### Feather motion revision

The typing animation now has a 32-frame, 2.24-second loop. Its eight typing poses
repeat while two loose feathers rise and exit at the upper right, followed by
another pair exiting on the left. Both bursts disappear before restarting.
Each feather now travels its path in eight frames, leaving frames 12-16 and
28-32 feather-free. The typing poses, 70 ms frame delay, and 2.24-second loop
length are unchanged.

The revised artwork uses a
[clean typing sheet](../../assets/branding/prompts/nowl-crunching-clean.txt),
a [separate feather](../../assets/branding/prompts/nowl-feather.txt), and its
[background extraction](../../assets/branding/prompts/nowl-feather-background.txt),
all made with built-in imagegen. The deterministic paths are in
`scripts/nowl-feather-motion.R`. The static reduced-motion image uses a clean
typing pose, and the data-loading animation is unchanged.

The focused animation regressions passed, including upward/outward motion,
right-before-left ordering, staggered release, and disappearance at both exits.
The GIF's 32 transparent frames, duration, disposal, and infinite loop were
checked. Metadata-only and full deployment checks passed in the isolated,
manifest-restored library. Runtime dependency records remain unchanged.
