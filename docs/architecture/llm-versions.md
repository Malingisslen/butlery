# LLM Version Pin Runbook (BUT-785)

This runbook covers the Vertex AI Gemini model pin and the cadence for bumping
to a newer version. A single source of truth lives in
`functions/src/llm/gemini-client.ts`:

```ts
export const TEXT_MODEL = "gemini-2.5-flash-lite";
export const MODEL_ID = TEXT_MODEL;
export const VISION_MODEL = "gemini-3.1-flash-lite";
```

Text calls use `TEXT_PROFILE` (`VERTEX_LOCATION`); the recipe-photo call
(`ocrRecipeImage`) and the page-line questions (`structureRecipe` in the modes
`pageLines` and `skippedLines`) use `VISION_PROFILE` (`VISION_LOCATION`). Each falls back
to the other profile, once, only when Vertex answers NOT_FOUND. The fallbacks
log `structure_recipe.text_model_not_found`,
`structure_recipe.page_lines_model_not_found` and
`ocr_recipe_image.vision_model_not_found`.

## Shutdown dates

`functions/src/llm/model-shutdown-dates.ts` holds the date Google may close
each model. `.github/workflows/llm-model-shutdown.yml` reads it every Monday
and opens an issue for Malin from 90 days before. A new model needs a row
there; a test compares it with the price table. The same workflow reads the
production log for the fallback warnings, so a closed model opens the issue too. A date that is already known
while a replacement is being chosen can be snoozed, with a reason.

`MODEL_ID` is exported separately so analytics events stamp the actual model
used per call rather than a derived name.

## Why pin the version

Google reserves the right to update the moving alias `gemini-2.0-flash` at
any time. An alias rotation can shift:

- **Quality** — prompt regressions appear without code changes.
- **Cost** — pricing-tier bumps land silently.
- **Latency** — p95 / p99 distribution moves.
- **Schema fidelity** — newer snapshots may interpret JSON-schema responses
  differently.

Pinning to `-001` (or whichever stable snapshot is current) means the model
behind the call doesn't change underneath the golden-test suite or the cost
dashboards.

## Bump cadence

**Quarterly review.** Once per quarter, evaluate whether to bump to a newer
snapshot. The decision criteria:

1. **Golden tests pass.** Run the LLM golden corpus (BUT-784 — pending) on
   the candidate model. ≥95% pass rate is the bar.
2. **Cost delta ≤ 20%** vs the current pinned model on a representative
   sample of recent prompts (sample 50–100 calls from the past month).
3. **No regression on the prompt-changelog gate** (HIGH-AI8) — the candidate
   model must respect the schema-enforced JSON output without tightening.
4. **Vertex AI region still EU-resident** (`VERTEX_LOCATION` and `VISION_LOCATION` in `gemini-client.ts`).
   Model×region availability is project-allowlist dependent and changes often —
   verify the candidate model is actually served on the configured region for
   THIS project before pinning.

If all four pass, bump in a single PR that:

- Changes `TEXT_MODEL` in `gemini-client.ts`.
- Updates this doc with the new version + the date of the bump.
- Notes the golden-test pass rate and cost delta in the commit message.

## How to verify the pin in production

After deploy, every Vertex-fronted call writes `modelId` into the structured
log:

```
{ "event": "structure_recipe.complete", ..., "modelId": "<TEXT_MODEL>" }
```

Cloud Logging filter to confirm rollout:

```
resource.type="cloud_function"
jsonPayload.event="structure_recipe.complete"
jsonPayload.modelId="<TEXT_MODEL>"
```

A non-zero count for the new `modelId` within ~5 min of deploy confirms the
pin took effect.

The `modelId` is also threaded into the callable response so on-device
analytics events (`recipe_parse_completed`, `ocr_completed`) can correlate
quality / cost regressions to the version the call ran under.

## Cost telemetry

`calculateGeminiCost(usage)` lives next to `TEXT_MODEL` in
`gemini-client.ts`. Per-1M-token pricing is co-located with the model
constant so a version bump that changes pricing is a single-file change.

Pricing source: Vertex AI, non-global (EU) rates —
[Vertex AI pricing](https://cloud.google.com/vertex-ai/generative-ai/pricing).
Re-verify on every bump.

## Bump history

| Date       | Pinned model              | Notes                                    |
| ---------- | ------------------------- | ---------------------------------------- |
| 2026-05-06 | `gemini-2.0-flash-001`    | Initial pin (BUT-785). Was the moving `gemini-2.0-flash` alias. |
| 2026-06-03 | `gemini-2.5-flash-lite` + region `europe-west1`→`eu` | BUT-1187: forced migration — Google retired `gemini-2.0-flash-001` on 2026-06-01 (Vertex returned 404, all imports failing). `gemini-2.5-flash-lite` is the GA cost-parity replacement for the 2.0-flash tier; natively multimodal, drop-in. Region moved europe-west1→`eu` multi-region (still EU-resident) because 2.5-series models aren't reliably served in europe-west1 single-region. Not a quarterly golden-test bump (incident response). **Needs deploy-time live verification + residency ratification (BUT-1187).** |
| 2026-10-22 | `gemini-2.5-flash-lite` + region `europe-west1`→`europe-west4` | BUT-2431: `butlery-prod` gets NOT_FOUND for both `gemini-2.5-flash-lite` and `gemini-2.5-flash` in `europe-west1`; both answer in `europe-west4` for `butlery-prod` and `butlery-app-staging` (probed 2026-10-22). Still EU-resident. |
| 2026-11-11 | Photo call (`ocrRecipeImage`) → `gemini-3.1-flash-lite`, location `eu` via `apiEndpoint` `aiplatform.eu.rep.googleapis.com` | Malin's decision 2026-11-11 ("Byt till 3.1 Flash-Lite"), after a measurement on cookbook pages. Text calls stay on `gemini-2.5-flash-lite` in `europe-west4`. The cost delta (about 3x per photo, list price $0.275/$1.65 per 1M in/out read 2026-11-11) deliberately exceeds the 20 % gate above, by her decision. `thinkingLevel: MINIMAL`. A NOT_FOUND falls back to the text profile once. Google lists shutdown of `gemini-3.1-flash-lite` on 2027-05-07. |
| 2026-12-22 | No bump. Text calls got a NOT_FOUND fallback to `gemini-3.1-flash-lite` in `eu` | BUT-2596: `gemini-2.5-flash-lite` passed its listed shutdown (2026-10-20) but answered in both projects on 2026-12-21. Claude Haiku read the same recipes about as well at a higher price, so Malin keeps the model until Google closes it. The comparison is run with `.github/workflows/model-compare.yml`; its results are in the ticket. |
| 2026-12-27 | No bump. New page-line questions on `gemini-3.1-flash-lite` in `eu`, NOT_FOUND falls back to `gemini-2.5-flash-lite` in `europe-west4` | BUT-2609, Malin 2026-12-27: the AI points out the recipe lines on pages without recipe data. 3.1 read more of the measured pages right than 2.5. Temperature 0 and no response schema, as measured; the instructions are in `functions/src/llm/page-lines.ts` and carry their own version. |
| 2026-12-27 | No bump. The second page-line question (rows left over) has a new instruction, `lines-1.1.0` | BUT-2609: it called tips, variations, comments and other recipes on the page ingredients. It now has a kind for each, read as "not of this recipe". An unknown or missing verdict still counts as an ingredient. |
