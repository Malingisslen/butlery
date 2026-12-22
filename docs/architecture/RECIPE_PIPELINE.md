# The Recipe Pipeline — End-to-End Map

> The USP chain: **any source → import → extraction → parsing → tagging → personalization**,
> plus the learning loop that is supposed to improve it over time.
> Produced by the 2026-07-01 deep audit (24-agent sweep, every claim code-verified).
> Raw subsystem maps: `tasks/scans/pipeline-audit-2026-07-01/` (disposable working copies).
> Prioritized fixes: `PIPELINE_IMPROVEMENT_ROADMAP.md` (sibling file).
> Deeper stage docs: `docs/parser/PARSER_ARCHITECTURE.md`, `docs/tagging/tagging_system.md`,
> skills `tagging-domain-knowledge`, `butlery-architecture`.
> Human-facing visual (Swedish, for Malin/onboarding): `docs/onboarding/pipeline-map.html` —
> keep its status lamps in sync when roadmap items are fixed.

## The chain at a glance

```
  URL │ photo │ pasted text │ file │ Instagram │ TikTok │ YouTube │ OS share sheet
        │
        ▼
┌── IMPORT (lib/services/import/) ─────────────────────────────────────────────┐
│ ImportManager.autoImport = THE entry point: rate-limit → platform pipelines  │
│ (YouTube/TikTok/Instagram) → strategy loop                                   │
│ (Archive, Url, Text, File, Photo). Parse-only; save happens after user review│
└──────────────────────────────────────────────────────────────────────────────┘
        │  UrlImportStrategy = 7-tier waterfall (its Tier 1+3 call ↓)
        ▼
┌── PARSING ML CORE (lib/services/parsing/) ───────────────────────────────────┐
│ RecipeParserService: SchemaOrg → SiteConfig → RuleBased → LlmTier, stops at  │
│ quality ≥0.65 (+0.15 for reliable domains). Ingredient lines: CRF (Viterbi)  │
│ → BERT NER (ONNX) → selective LLM enhance (~500 tokens) → full LlmTier.      │
│ Models: bundled assets + Firebase Storage OTA, SHA-256 fail-closed registry. │
│ Output: ParsedRecipe with per-field confidence.                              │
└──────────────────────────────────────────────────────────────────────────────┘
        │  (photo = on-device ML Kit → TextImportStrategy regex parser, NOT this
        │   service; ocrRecipeImage only after the user says yes to AI,
        │   offered when the phone read fails, finds nothing, or the page seems
        │   to hold more recipes than found, and on request after a good read)
        ▼
┌── CLOUD LLM (functions/src/llm/) ────────────────────────────────────────────┐
│ structureRecipe → Gemini 2.5 Flash Lite (Vertex, europe-west4), on 404 → 3.1;│
│ ocrRecipeImage → Gemini 3.1 Flash Lite (Vertex, EU multi-region `eu`).       │
│ ocrRecipeImage returns every recipe on the page (`recipes[]`, flagged with   │
│ `continuesFromPreviousPage`; `recipe` stays as the first for old apps) and   │
│ rescues complete recipes when the answer is cut at the token cap; the app    │
│ joins continuations across pages (photo_recipe_merge.dart). A titled recipe  │
│ that came back without ingredients gets one more photo call for just those   │
│ recipes (ocr-ingredient-retry.ts).                                           │
│ PII scrub both sides (shared fixture), kill switches, prompt                 │
│ A/B infra (built, no experiment live), per-call sample capture (write-only,  │
│ 30d TTL).                                                                    │
└──────────────────────────────────────────────────────────────────────────────┘
        │  saved Recipe
        ▼
┌── TAGGING (lib/services/tagging/) ───────────────────────────────────────────┐
│ 100% deterministic, zero LLM. Phase 0 ingredient lookup (global ingredients  │
│ DB + aliases + fuzzy) → Phase 1 allergen/dietary/nutrition/method (TriState, │
│ coverage<1.0 ⇒ UNKNOWN) → 2 derived → 3 complex → 4 mood → 5 cuisine.        │
│ Live orchestrator = TaggingPipelineRunner (per-phase timeout budgets, floors)│
│ ⚠ TagGenerator.generate() is a dead duplicate orchestrator (see truth table) │
└──────────────────────────────────────────────────────────────────────────────┘
        │  TagResult (tags + allergen/dietary TriState maps + decisions)
        ▼
┌── PERSONALIZATION (lib/services/menu*, lib/viewmodels/menu/) ────────────────┐
│ MenuGenerator → MenuService: hard filter (allergen/dietary) → multiplicative │
│ weights (recency × season 1.5 × rating ≤1.4 × pantry ≤1.3 × cuisine 1.25 ×   │
│ skill) → weighted random draw → cuisine-diversity cap (2/cuisine).           │
│ Prompt parsing is a deterministic lexicon (MenuConstraintParser), not LLM.   │
│ ⚠ Generation uses the sync single-user pool; household/present-diner        │
│   filtering and user tag overrides are NOT applied (see truth table).        │
└──────────────────────────────────────────────────────────────────────────────┘
```

**YouTube** (BUT-2609): the app sends the video id to `fetchYoutubeVideo`, which returns the
title and the text under the video from YouTube's own API; subtitles are not read.
`YouTubeImportStrategy` then tries rules → the recipe page the text links to → AI (with consent) →
a screenshot from the user. Every answer is final: a YouTube address never reaches
`UrlImportStrategy` or the headless browser. The text is stored nowhere, so a recipe read from it has
no correction snapshot, page text or AI sample. The linked page goes through `UrlImportStrategy` over
plain HTTP only (`plainHttpOnlyOption`) and without AI, since a stranger chose the address; its recipe
is kept like any web import, with the page as source. Foods the video's text only mentions ("Innehåller
jordnötter") are not added to the ingredients (Malin 2026-12-22). Off switch:
`system/config.youtubeFetchEnabled` (`docs/ops/llm-kill-switch-runbook.md`).

**Redirects on web imports** (BUT-2609): `HttpContentFetcher` follows them itself, at most five, and
every address passes the same scheme, host and DNS checks before it is asked. A refused address is
not handed to the headless browser. What a page does inside that browser once opened is not
checked.

## Stage guide (key files)

| Stage | Orchestrator | The one file to read first |
|---|---|---|
| Import | `ImportManager` (`lib/services/import/import_manager.dart`) | `url_import_strategy.dart` (the 7-tier waterfall) |
| Extraction (legacy path) | `ExtractionManager` (`lib/services/extraction/`) | `web_scraper.dart` |
| Parsing ML | `RecipeParserService` (`lib/services/parsing/recipe_parser_service.dart`) | `tiers/parsing_context.dart` (cross-tier state) |
| Cloud LLM | `structure-recipe.ts` (`functions/src/llm/`) | `gemini-client.ts` (schema, cost, salvage parser) |
| Tagging | `TaggingService` → `TaggingPipelineRunner` | `tagging_pipeline_runner.dart` (budgets + floors) |
| Personalization | `MenuGenerator` → `MenuService` | `menu_service.dart` `_recipeWeight` + `menu_scoring.dart` |
| Learning loop | no single owner — see table below | `functions/src/analytics/analyze-corrections.ts` |

## Wired vs dormant vs dead (the truth table)

The docs and the code describe more system than actually runs. This table is the
audit's core finding — check it before trusting any description of the pipeline.

| Piece | Status | Reality (verified 2026-07-01) |
|---|---|---|
| 5-tier parse waterfall + ingredient cascade | **LIVE** | Works as documented; short-circuit at 0.65 quality; selective LLM enhance before full LLM. |
| Site-config success counters → routing | **LIVE, closed loop** | `logParseEvent` increments per-domain counters; `computedQualityScore` flips to live data at ≥5 samples; `isReliable` raises the LLM-avoidance threshold. The one fully automatic flywheel. |
| Alias learning (corrections → `learnedAliasesSv`) | **LIVE but dormant** | Auto-writes production ingredient master data at 3 distinct users; unreachable pre-launch; **no review/revert path** (roadmap P1). |
| CRF retrain pipeline | **HALF-BUILT** | Corrections→CoNLL→retrain script works; but the hash registry forces an app release anyway. |
| `parse_corrections_v2` (per-field, scrubbed) | **READ BY CRF EXPORT** | Built by BUT-595 to be queryable. |
| `llm_response_samples` capture | **WRITE-ONLY** | Every paid Gemini call captured "for mining"; no reader exists; 30-day TTL deletes before use. |
| Prompt A/B infrastructure | **BUILT, unused** | Bucketing + per-bucket logging fully threaded; no experiment configured. |
| Correction capture (flywheel intake) | **~1 of 8 paths** | Only Tier-1 URL imports write the ParsedRecipeCache snapshot the diff needs. Photo/OCR, text-paste, Instagram/TikTok/YouTube, and URL tiers 2–7 produce **zero** training data. |
| Parse telemetry (`parse_events`) | **Every channel** | One event per import, written by `ImportManager` (BUT-2238). |
| Household/present-diner allergen filtering | **DEAD CODE** | `getAvailableRecipesAsync()` has zero production callers; all menu generation uses the sync single-user getter. Its tests call the dead method directly and stay green. **CRITICAL, roadmap P0.** |
| Menu generation vs user tag overrides | **GAP** | Recipe-list filtering honors overrides + coverage + needsRetagging guards; menu generation reads raw `tagResult` with none of them. A user's manual "this DOES contain gluten" correction is ignored by menus. |
| `TagGenerator.generate()` | **DEAD** | ~175-line duplicate orchestrator, zero production callers; live path is `TaggingPipelineRunner`. Yet `tag_generator_test.dart` (3,300 lines) pins it 142 times, and the "Import → Tagging Integration" test also runs it. |
| Tag-config change → retag | **MISSING LINK** | `needsRetagging` keys only on the code constant `kTagGeneratorVersion`; a remote `tag_configs` change never invalidates existing tags. Conversely, bumping the constant makes every client re-tag everything (no server-side batch path). |
| Tagging correction loop | **MISSING** | User tag/allergen overrides are display-only. |
| Menu engagement signals | **MISSING** | Swaps/regenerations/rejections not logged at all — menu quality (the monetization linchpin) is unmeasurable. |
| Corpus eval harnesses (`tools/corpus/`, tag scorecard) | **Partly gated** | The tag scorecard (`test/evaluation/`) and the import gate (`test/import_gate/`) run in `test.yml`. (CRF golden set IS CI-gated at ≥85%; tagging golden runs in the golden suite.) |

## The learning loop, honestly

| Signal | Captured where | Fed back into | Automatic? |
|---|---|---|---|
| Parse success/tier/cost | `parse_events` (Firestore, 30d TTL) | `site_configs` domain counters → routing | ✅ yes |
| Field corrections (aggregate) | `parsing_corrections` (client-written, 365d TTL) | alias learning + CRF retrain export | alias: ✅ / CRF: manual, deploy link broken |
| Field corrections (per-field, scrubbed) | `parse_corrections_v2` (365d TTL) | CRF retrain export (`functions/src/admin/export-corrections.ts`) | manual |
| LLM call samples | `llm_response_samples` (30d TTL) | nothing | ❌ no consumer |
| Tagging health | Firebase Analytics events | dashboards only | observability, not learning |
| Tag/allergen overrides | per-recipe `TagOverrides`; allergen overrides also in `tag_overrides_log` (365d TTL) | display merge only | ❌ never analyzed |
| Menu behavior | — | — | ❌ not captured |
| Ratings (family/public) | rating subsystem | `_ratingMultiplier` next generation | ✅ (lagging signal) |

**Net:** two loops genuinely close (site-config routing, alias learning-at-scale). Everything
else is either intake-starved (corrections from 1 of 8 paths), write-only (LLM samples),
or missing (tagging corrections, menu engagement). The retrain half is built but the
deploy+measure links are broken. Most fixes are *connections between existing pieces*,
not new systems — see the roadmap.

## Cross-cutting facts worth knowing

- **Allergen safety spine:** global `ingredients` collection (client-write-denied) → `IngredientLookupService` → Phase 1 TriState. Two writers mutate that collection: `sync-ingredients.ts` (Sheet CSV; the duplicate `tools/sync_ingredients.dart` was deleted 2026-07-03, BUT-1467) and alias learning. Since BUT-1467 the sync fails closed on malformed CSV, preserves `learnedAliasesSv`, repairs TTL lifecycle state, and writes a per-run diff report (`docs/tagging/data/sync-reports/`) + `system_events` row highlighting allergen-property removals — the validation gate between a Google-Sheet cell edit and production allergen verdicts.
- **Cost design is real:** deterministic-first everywhere, selective LLM enhance, 4 layers of spend controls, gemini-2.5-flash-lite. Big leak: full `ingredients` collection fetched per session + hourly (dominant read cost, roadmap P1).
- **Rate-limit asymmetry:** the $0.50/day / $10/month LLM ceilings are client-side only; the server allows ~4,300 structureRecipe calls/user/day via per-minute buckets alone.
- **`ParsingContext` side channels:** `SchemaOrgTier` writes `jsonLdData` that `LlmTier` reads — tier reordering breaks silently.
- **`ingredient_categorizer.dart` is NOT tagging** — it's shopping-list bucketing; relocated to `lib/services/shopping/` (BUT-1487, previously mis-homed under `tagging/` by historical accident).
- **Version keys:** `parserVersion` 2.0.0 (parse cache), `kTagGeneratorVersion` 2.1.0 (retag trigger), `PROMPT_VERSION` 2.1.0 (changelog-guarded), CRF `bundledWeightVersion`, TagResult schema V2 (read-time-only migration, never written back).

## What is genuinely good (preserve these patterns)

- Per-phase timeout budgets with safety floors in tagging (lookup floor, Phase-1 floor, Phase-5-from-Phase-1) — graceful degradation, never silent corruption; tested via an injectable phase-callables seam.
- CI-gated CRF golden set (433 entries, ≥85% all-fields-exact floor) and boundary-pinning parser tests (0.65 stops / 0.649 continues).
- Fail-closed SHA-256 registry on all remote ML artifacts.
- PII defense-in-depth on the LLM boundary (mirrored Dart/TS scrubbers synced via shared fixture vectors).
- The site-config flywheel (capture → measure → behavior change, no human in the loop) — the pattern to replicate for the other loops.
- `menu_personalization_test.dart`'s statistical diversity test and cross-cutting ceiling invariant.
