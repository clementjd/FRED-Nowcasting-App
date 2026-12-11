# Nowl: layout, visual style, and interface copy

**Draft 1 — for discussion before implementation**

The agreed direction is **A's research notebook with C's numbered setup sections**.
The detailed layout and wording below are proposals. Building starts after we
have reviewed and agreed on this brief. The app has not been redesigned yet.

References: [A — research notebook](a-research-notebook.png),
[C — field guide](c-field-guide.png), and [palette](palette.json).

## 1. Product identity and voice

**Proposed name:** Nowl / FRED lab

**Browser title:** Nowl — FRED forecasting lab

**Purpose:** A welcoming research workbench for exploring an economic series,
comparing forecasting methods, and keeping the evidence behind a forecast.

Nowl is a curious Welsh owl who helps people investigate. His red scarf and dragon
pin carry his Welsh identity. His voice is warm, thoughtful, and lightly playful.
Labels and explanations use plain English; humor belongs mainly in welcome,
loading, and recoverable error states. Statistical claims stay precise.

Use “series,” “observations,” “historical window,” “evaluation,” and “forecast”
consistently. A forecast origin is the last training period; a horizon is the
number of periods ahead. Introduce those meanings in help text. Use actual month
or quarter units wherever the loaded series makes them known.

## 2. Overall layout

Desktop reading order:

1. Cream navigation bar: a small Nowl mark, wordmark, and five tabs.
2. Persistent settings sidebar on the left, approximately 312 pixels wide.
3. Main workspace: page heading, relevant data or experiment context, summary
   metrics, primary chart or task, and supporting detail.
4. Quiet footer: “Nowl / FRED lab” and “Curiosity, with evidence.”

Use comfortable spacing and a main workspace that grows with the viewport. At
very wide sizes, cap prose width while letting plots use the available space.
The navigation remains visually steady between tabs. A selected tab has a Welsh
red underline and a clear text treatment.

Each sidebar section can collapse independently. All three start open on desktop;
their numbers identify sections rather than claiming a completed step. On narrow
screens, settings use the existing collapsible sidebar, metric cards stack, and
tables scroll within their cards. Controls remain usable without horizontal page
scrolling. The sidebar toggle is labeled “Experiment settings.”

The five proposed tabs, in order:

| Tab | Role |
| --- | --- |
| Series & setup | Load observations and define an evaluation. |
| Compare models | Inspect saved validation results and their limitations. |
| Forecast | Generate and inspect a forecast from an evaluated method. |
| Ask Nowl | Ask questions about a frozen series/window and matching results. |
| Saved experiments | Reopen previous evaluations and final forecasts. |

“Ask Nowl” is a proposed rename of the current “Ask the series” tab, for review.

## 3. Visual language

Use A's warm paper, editorial headings, and quiet cards. Borrow C's numbered
sidebar sections and occasional small illustrated note. Give plots clean,
nearly-white surfaces and precise labels. Put watercolor texture in selected
header accents and the mascot, with light treatment around the workspace.

| Color | Hex | Role |
| --- | --- | --- |
| Paper | `#F7F0E4` | Main background. |
| Surface | `#FFFCF6` | Cards and inputs. |
| Ink | `#3D342E` | Main text and observed history on forecast/comparison charts. |
| Muted ink | `#796D62` | Supporting text. |
| Welsh red | `#A33F32` | Primary actions, selected navigation, error accents. |
| Ochre | `#C58B45` | Small decorative details and secondary plot accents. |
| Steel blue | `#4F7892` | Primary plot line and forecast interval color. |
| Deep steel blue | `#355B72` | Blue emphasis text and focus treatments where appropriate. |
| Blue wash | `#DDEAF5` | Evaluation shading and quiet context backgrounds. |

Use Georgia for page and section headings, with a system sans-serif for controls,
body text, tables, and plot labels. This is the proposed initial font pairing.
Reserve serif type for headings rather than dense labels. Use tabular numerals
for comparable values. Cards have thin warm rules, modest rounded corners, and
minimal shadows. Aim for 16-pixel body copy and comfortably readable help text.

Primary buttons use Welsh red with a legible light label. Secondary buttons use
an outline. Focus indicators and state labels must remain clear on paper and
white backgrounds. Check contrast during implementation, including disabled
states and small text.

## 4. Mascot placement and motion

| Asset | Placement and purpose |
| --- | --- |
| Hex sticker | Project identity and documentation; use a simplified crop or small mark only where legible. |
| Ready Nowl | Welcome and empty states; one modest illustration beside the setup heading. |
| Running Nowl | Background-job status, with task-specific text. |
| Ruffled Nowl | Recoverable job errors, alongside a clear explanation and next step. |

Keep illustrations out of plotting areas and give analytical content the most
space. Desktop heading art should be about 110–150 pixels tall, subject to layout
review. Reduce decorative art on small screens. The app should feel companionable
through spacing, color, and copy as well as illustration.

The running GIF loops only while its associated task is running. Show the static
running PNG when reduced motion is preferred. Status text remains visible and
announced to assistive technology; duplicated decorative images have empty alt
text. Never show invented progress percentages or time estimates.

## 5. Sidebar: 01 / Find your series

| Element | Proposed copy |
| --- | --- |
| Section title | Find your series |
| Intro | Start with an economic series, or try the offline demo. |
| Source choices | FRED API / Offline demo |
| Series selector | Find an economic series |
| Search placeholder | Search by title, series ID, or category… |
| Request date range | Observation dates to request |
| Vintage control | Data vintage |
| Vintage choices | Latest available / As of a date |
| Vintage date input | Vintage date |
| Load action | Load series |

FRED help: “Observation dates choose the periods to download. Vintage chooses the
version of those observations. Load the series again after changing these settings.”

Ready status: “FRED connection configured.”

Unavailable status: “FRED is not configured here. You can explore the offline demo.”

Demo card: **AirPassengers · 1949–1960**

“A built-in monthly dataset. No API key needed. This is not FRED data.”

Keep observation request dates and the historical window as separately labeled
controls. The loaded data banner always identifies the actual source and vintage.
Configuration details can live in a secondary help disclosure; credentials never
appear in the interface.

## 6. Sidebar: 02 / Set your window

| Element | Proposed copy |
| --- | --- |
| Section title | Set your window |
| Historical dates | Historical window |
| Date help | Choose the observations available to this experiment. |
| Validation label | Validation approach |
| Validation choices | Expanding windows / Single origin |
| Initial length | Initial training periods |
| Holdout length | Evaluation horizon (periods ahead) |
| Advance | Advance origin by (periods) |
| Missing-value selector | Imputation method |
| Missing-value action | Apply imputation |

Expanding-window help: “Training starts at the beginning of your window. At each
origin, the model forecasts the full evaluation horizon. The training window then
expands by the origin step.”

Single-origin help: “Train on the earlier observations and evaluate on the final
holdout periods.”

Keep the current initial-training requirements, horizon limits, and workload
limits. Show the workload preview close to these controls: planned origins,
methods, fit/request count, first and last origins, horizon, and trailing periods
outside validation. Keep the distinction between planned work and completed work.

Missing-value notice: “{n} observations are missing in this window. Choose and
apply an imputation method before evaluating.” Retain method descriptions and the
record of affected periods. In expanding-window mode, label the visual result
“Imputation preview” and explain: “Evaluation recomputes imputation within each
training slice. Missing holdout targets remain missing and are excluded from
scores.” Single-origin wording must match the engine's actual behavior.

## 7. Sidebar: 03 / Choose your methods

| Element | Proposed copy |
| --- | --- |
| Section title | Choose your methods |
| Choices | Auto-ARIMA · tidyverts; Laplace · Peter Cotton; Chronos-Bolt · Modal |
| Benchmarks note | Always compared with naive, seasonal naive, and drift benchmarks. |
| ARIMA option | Allow seasonal terms in ARIMA |
| Laplace help | Laplace uses its built-in adaptive candidate set. |
| Main action | Evaluate models |

Shared help: “Forecasts stay in the series’ original units.”

Chronos ready status: “Chronos service configured.”

Unavailable status: “Chronos is unavailable until its service is configured.”

Chronos help: “Uses remote pretrained inference and supplies an 80% interval.
Evaluation may make a request for each validation slice. The first request after
idle can take longer.” Keep service setup details in secondary help. The optional
remote service remains opt-in. Retired methods appear only in archived results.

## 8. Series & setup

**Eyebrow:** THE FORECASTING WORKBENCH

**Headline:** A little curiosity. A clearer forecast.

**Intro:** Explore a series. Compare the evidence. See what comes next.

Main content, in this order:

1. Loaded series banner: title, ID, source, seasonal adjustment, and vintage/date.
   Demo badge: “Offline demo · not FRED.”
2. Three metric cards: “Latest observation,” “Reference period,” and “Frequency.”
   The first includes units; the second says “Observation period, not release
   date”; the third includes the available observation count. These describe the
   loaded snapshot. The plot describes the selected historical window.
3. Chart: **Explore the historical window.** Caption: “Shading marks periods used
   for evaluation. Each forecast uses only observations before its origin.” The
   shaded region adapts to single-origin or expanding-window validation.
4. Table: **Validation slice plan.** Retain actual origin dates, training counts,
   holdout dates, and observed-target counts. Show a single holdout plan when that
   approach is selected.
5. Compact note: **A note from Nowl.** “Every model gets the same history. Let the
   benchmarks set the bar.”
6. Disclosure: **What this experiment can tell you.** Explain that a selected FRED
   vintage does not recreate the information available at each historical origin;
   Chronos pretrained weights can also limit historical backtest interpretation.
7. Disclosure: **Inspect the observations.** Preserve the raw observation table.

No data yet: **Ready when you are.** “Choose a FRED series and select Load series,
or start with the offline demo.” Use ready Nowl and point to the source controls.

Do not replace the real metric cards or slice plans with the illustrative values
drawn in the sketches. A missing latest observation displays an unavailable value,
without silently substituting an earlier observation.

## 9. Compare models

**Eyebrow:** HOLDOUT EVALUATION

**Headline:** Let the benchmarks set the bar.

**Intro:** Compare errors, inspect uncertainty, and see which methods earn their complexity.

Order and copy:

1. Experiment context: series, experiment ID, evaluation time, and vintage policy.
   Changed-settings message: “Settings have changed. These results belong to the
   saved experiment. Evaluate again to use the new settings.”
2. Metrics: “Best complete method” for expanding windows, “Lowest holdout MAE” for
   single origin, “Skill vs naive,” and “Evaluation sample.” Preserve the existing
   conditional values, completeness rules, and undefined states.
3. **Inspect a validation slice.** Caption: “Charcoal shows observations. Colored
   lines show forecasts issued at the selected origin.” Controls: “Forecast
   origin” and visible method choices.
4. **Model scorecard.** Action: “Export scores.” Retain all existing score columns,
   point-statistic labels, interval conventions, fit/request times, completeness,
   and matched-sample information. Keep the scoring explanation adjacent.
5. Expanding-window diagnostics: **Accuracy by forecast horizon**, **Accuracy over
   forecast origins**, and **Where do errors concentrate?** Explain respectively
   lead-time MAE, origin-specific errors, and the origin/lead heatmap. Gray heatmap
   cells mean failed forecasts or missing observed targets.
6. Supporting disclosures and exports: **Slice scores and forecasts**, **Scores by
   horizon**, and **Slice failures**. Retain existing downloads.
7. **Holdout forecast errors** and **Fit details & warnings**. Error caption:
   “Observed minus predicted. These are out-of-sample errors.” Retain diagnostic
   method selection, training counts, timing, provenance, imputation, and warnings.

New-run scoring note: “Point errors use medians. WIS uses the shared 80% interval.
Unavailable 95% intervals remain unavailable.” Preserve the full explanations of
pooled origin/lead pairs, overlapping holdouts, training-only MASE scales, matched
naive comparisons, and incomplete-method ranking. Archived runs display their
original scoring conventions rather than adopting the new-run wording.

Keep a visible methodological note: “These evaluations support model selection;
they are not an untouched final test. Overlapping holdouts contain dependent
errors. A selected FRED vintage does not recreate historical release-time data.”

Empty state: **A fair comparison starts here.** “Load a series, choose your window
and methods, then select Evaluate models.” Ready Nowl appears beside this copy.
Partial failures retain their actual details and do not erase successful results.

## 10. Forecast

**Eyebrow:** REFIT & FORECAST

**Headline:** What might come next?

**Intro:** Use an evaluated method to look beyond your historical window. Keep uncertainty in view.

Order and copy:

1. Saved-evaluation context: actual series and training dates. Explain that history
   and model settings come from the saved evaluation, while the horizon is chosen
   here. R models are refitted; Chronos receives the full history as context.
2. Controls: “Forecasting method,” “Future periods,” and “Generate final forecast.”
   Help: “Choose 1–60 months or quarters, depending on your series. You can change
   the horizon without repeating the evaluation.”
3. Metrics: “Selected method,” “Forecast horizon,” and “First forecast.” Keep its
   reference period and the saved point statistic explicit.
4. Chart: **Your forecast.** Caption names the actual mean or median and available
   intervals. For Chronos, say “Median forecast with the native 80% interval.”
   Where supplied, distinguish darker 80% and lighter 95% shading.
5. Table: **Forecast values.** Action: “Export forecast.” Retain reference periods,
   horizons, point-statistic labels, and available interval bounds.

Display the evaluated horizon and an explicit note when the requested final
horizon goes beyond it. Archived methods retain saved forecasts and scores; only
supported methods are offered for new forecasts. Imputation/provenance notes stay
available beside the saved context.

No evaluation: **First, put the methods to the test.** “Evaluate models and inspect
their holdout performance before choosing a method to forecast.”

Evaluation exists, no final forecast: **Ready for the next chapter.** “Choose a
method and future horizon, then select Generate final forecast.”

## 11. Ask Nowl

**Eyebrow:** QUESTIONS & EVIDENCE

**Headline:** What are the numbers telling us?

**Intro:** Ask about this series, its changes, and the evidence in matching saved results.

Keep this a dedicated tab with a large conversation area. Place a compact context
card above it rather than adding a permanent chat panel to every plot.

| Element | Proposed copy |
| --- | --- |
| Context card | This conversation’s data |
| Capture/reset action | Use current series & window |
| Initial empty heading | A good question is a good start. |
| Initial instruction | Load a series, choose its historical window, then use it to start a conversation. |
| Greeting | What would you like to understand about this series? |
| Composer placeholder | Ask about the series or its saved results… |

Suggested questions, shown as examples before a conversation starts:

- What is the latest value, and how much data is missing?
- What were the largest year-over-year changes?
- Which evaluated methods beat the naive benchmark?
- What does the latest saved forecast say?

The context card identifies the frozen series, dates, and matching-result status.
Stale-context notice: “Your settings or saved results have changed. This
conversation still uses the data shown above. Use current series & window to
start fresh.”

Disclosure: “OpenAI receives your questions and the selected observations or
results used to answer them. Chat history lasts for this session.”

Usage line: “{n} questions left this session · Up to {rate} per minute · {limit}
characters per question.” Values come from the existing controls. Keep admission,
cost, rate, tool-loop, and context-limit errors accurate and visible. Starting a
fresh conversation does not reset session allowances.

Unavailable copy: “Chat is unavailable here. You can still explore the series,
compare methods, and generate forecasts.” Keep configuration help separate from
the main flow. Paused copy: “Demo chat is paused. Forecasting remains available.”

Nowl's friendly interface copy does not replace the analytical instructions or
expand the agent's data access and tools. The assistant only discusses matching
series, vintage/hash, historical window, and saved results.

## 12. Saved experiments

**Eyebrow:** YOUR RESEARCH NOTEBOOK

**Headline:** Keep the result. Keep the reasoning.

**Intro:** Reopen an experiment with its original observations, scores, and saved forecasts.

Main card: **Experiment library.** Controls: “Saved experiment,” “Open experiment,”
and “Refresh.” Retain the searchable/browsable experiment records available today.
Opening an experiment returns to Compare models with its saved settings restored.

Supporting note: **What your notebook keeps.** “Each experiment keeps its data
snapshot, settings, scores, forecasts, warnings, and reproducibility details.
Evaluations save automatically. Final forecasts are retained with the experiment.”
Keep the fuller technical provenance in an expandable detail section.

Storage note: “Experiments are stored in this app’s configured workspace. Shared
or cloud hosting needs appropriate storage and access controls.” Avoid implying
that a hosted app saves files to the visitor's computer.

Empty state: **Your notebook is waiting.** “Run an evaluation to save your first
experiment here.”

Archived label: “Archived method.” Help: “Saved scores and forecasts are retained.
This method is unavailable for new evaluations and refits.”

## 13. Loading, success, warning, and error copy

Use a compact persistent job-status area near the relevant action and an
accessible status announcement. Allow existing results to remain readable while
a background task runs. Reflect the actual task rather than adding new work.

| Situation | Proposed copy |
| --- | --- |
| Loading data | Fetching your data… |
| Evaluation running | Putting the methods to the test… |
| Final R fit/forecast running | Preparing your forecast… |
| Chronos forecast running | Requesting your forecast… |
| Busy helper | You can keep exploring existing results while this runs. |
| Another action attempted while busy | Please wait for the current job to finish. |
| Data loaded | Series loaded. Set your window and compare methods. |
| Evaluation saved | Evaluation saved. Compare the results, then choose a method to forecast. |
| Forecast saved | Forecast saved with your experiment. |
| Recoverable job error heading | Something ruffled the feathers. |
| Fetch failure body | The series could not be loaded. Check the details below and try again. |
| Evaluation failure body | The evaluation could not finish. Check the details below before trying again. |
| Forecast failure body | The forecast could not finish. Check the details below before trying again. |
| Worker failure body | The background worker stopped unexpectedly. Your existing results are unchanged; you can retry the job. |
| Missing window | Choose a valid historical window inside the loaded series. |
| Saved experiment load failure | This experiment could not be restored. Check its files and package versions. |

Show the actual safe diagnostic detail with errors; the mascot heading does not
replace it. Keep errors persistent until dismissed or resolved. Use plain warnings
for invalid inputs, missing configuration, unavailable intervals, and chat limits.
Use a small positive status treatment for success; returning a successful result
should not require dismissing a dialog. No automatic retries are introduced.

## 14. Plot and table conventions

- History-only plots use steel blue. Forecast plots use ink for observations and
  steel blue for the forecast, with matching translucent interval bands.
- In multi-method comparisons, keep a stable per-method palette across charts and
  legends. Proposed assignments: Auto-ARIMA steel blue; Laplace muted teal;
  Chronos Welsh red; naive warm gray; seasonal naive ochre; drift muted plum.
  Check the final shades together during implementation. Use line patterns and
  text labels as additional identifiers. Archived series retain explicit labels.
- Reserve dark-to-light steel blue for error heatmaps. Missing or failed values
  remain a separate neutral color, with a visible explanation.
- Keep units, reference periods, forecast origins, point statistics, and interval
  levels legible. Show gaps as gaps and unavailable values consistently as “—”
  with enough context to distinguish missing data from undefined calculations.
- Dense tables keep their real columns and export contents. Use strong headings,
  restrained rules, aligned numbers, and contained horizontal scrolling.

## 15. Build plan after agreement

1. Apply the agreed colors, typography, spacing, navigation, and numbered sidebar.
2. Integrate optimized mascot assets and accessible loading/error states.
3. Apply the agreed tab layouts and copy while preserving input/output bindings.
4. Update plot styling and legends consistently, keeping calculations and saved
   experiment conventions intact.
5. Review desktop and narrow-screen layouts, keyboard focus, text contrast,
   reduced motion, empty states, gaps, failures, archived experiments, stale chat
   context, and long tables. Validate with offline data and mocked external paths.
6. Add/update focused regressions. Run the project R tests and relevant local
   smoke checks. Regenerate/review the deployment manifest and run metadata-only
   and full deployment checks in the appropriate restored library. Report any
   check that cannot run. Live API calls and deployments require authorization.

The existing forecasting engine, scoring conventions, storage compatibility,
training-only imputation, chat boundaries, and usage accounting remain constraints
on the redesign. Any functional change beyond presentation needs explicit scope.

## 16. Walkthrough and agreement

Review this draft in five passes, updating the brief as decisions are made:

| Pass | Decisions to review | Current status |
| --- | --- | --- |
| 1. Identity and voice | Nowl / FRED lab; Ask Nowl tab name; five page headlines; amount of humor. | Proposed |
| 2. Layout | Persistent sidebar; three numbered sections; content order on each tab; narrow-screen behavior. | Proposed |
| 3. Copy | Control labels, helper text, methodological explanations, loading/error/empty states. | Proposed |
| 4. Visual details | Exact palette, Georgia/system font pairing, mascot sizes, watercolor density, plot styles. | Proposed |
| 5. Final read-through | Incorporate edits, resolve remaining choices, and explicitly agree to build this version. | Pending |

The overall A + C visual direction is agreed. Agreement on that direction is not
approval of every proposed sentence or an instruction to start implementation.
