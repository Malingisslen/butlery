# LLM Prompt Changelog

Append-only log of changes to the LLM system prompts that drive recipe extraction. Bump `PROMPT_VERSION` in [`gemini-client.ts`](./gemini-client.ts) and add an entry here in the same commit.

## Why this exists

When parse quality moves (recall, precision, ingredient-count drift, OCR error rate), we need to correlate the change to a specific prompt edit. The version constant alone doesn't tell us **what changed** or **why** — git blame is slower and noisier than this single file.

This log serves three downstream consumers:
1. **Quality measurement** — when activation/import-success metrics shift, look up which prompt version was live during the regression window.
2. **A/B testing** ([BUT-626](https://linear.app/butlery/issue/BUT-626)) — variant labels need stable, ordered version strings.
3. **Remote Config prompts** ([BUT-621](https://linear.app/butlery/issue/BUT-621)) — when a Remote Config override is rolled out, its baseline must be a logged version.

## Format

Each entry leads with the version + ship date, then four sections:

```
## v<MAJOR>.<MINOR>.<PATCH> — YYYY-MM-DD

**What changed:** one-line summary of the prompt diff.

**Why:** the constraint, bug, metric, or ticket that motivated the change.

**Expected impact:** the directional move we predict in metrics — recall up, false-positive ingredient count down, OCR retry rate down, etc.

**Linked metrics / tickets:** BUT-XXX, dashboard URL, parse-quality-loop run.
```

**Versioning rule of thumb:**
- **PATCH** — typo fix, whitespace, single-word swap, no behavioural change expected.
- **MINOR** — new instruction added, output format clarified, examples adjusted; behaviour change expected but backward-compatible parser.
- **MAJOR** — output schema change (parser must update), tone/role pivot, model swap.

**Append-only.** Never edit a published entry. If a prompt was reverted, log the revert as a new entry referencing the original.

---

## v4.7.0 — 2026-12-30 (BUT-2797)

**What changed:** Ask all recipe readers to retain parenthesized choices, weights and foods after a purpose phrase. PageLines lines-1.2.0 accepts a preceding line number as the heading of each step. The previous answer format remains valid.

**Why:** An ingredient alternative can carry an allergen. Losing a section heading also makes it hard to tell which part of a dish a step belongs to.

**Expected impact:** More complete ingredient lines and step groups. No new call. A few extra tokens for grouped instructions. The server validates heading references against the original page.

**Linked metrics / tickets:** BUT-2797. Covered by the page-lines and recipe extraction tests. No paid model measurement in this change.

## v4.6.0 — 2026-12-26 (current)

**What changed:** Photo calls only. `section` is required (and may be null) on every ingredient and comes first in the answer, and both image prompts say how to fill it in, with a short example. The text schema is unchanged. The parser reads the word "null", "none" or "ingen" in the field as no group.

**Why:** In staging with v4.5.0, two of three invented photos came back without their headings ("Deg", "Fyllning", "Smet"), the first one twice.

**Expected impact:** Photo recipes carry their groups. A few more answer tokens per ingredient row. MINOR bump: no field is new. A `system/prompts` doc below 4.6.0 is no longer served.

**Linked metrics / tickets:** docs/loften/formularet.md FO-76.

---

## v4.5.0 — 2026-12-26

**What changed:** The shared ingredient-group rule (text, photo, handwritten, spoken) now also goes to the prompt that completes a partly read recipe. It says that a group heading may stand without a colon or inline ("Fyllning", "Till servering"), and that a food with no amount on a line of its own ("Smör", "Salt") is an ingredient, never a group.

**Why:** Malin 2026-12-25 (card, "Ja, behåll rubrikerna"): a photographed recipe with the headings "Deg" and "Fyllning" without colons came back without them, so butter stood twice in one list.

**Expected impact:** More rows with `section`. MINOR bump: schema unchanged. The app puts a one-word food that came back only as a heading back among the rows. A `system/prompts` doc below 4.5.0 is no longer served.

**Linked metrics / tickets:** docs/loften/formularet.md.

---

## v4.4.0 — 2026-12-25

**What changed:** The recipe schema has a new nullable field `yieldText`, and `portions` is described as people served. Both image prompts (printed and handwritten) and the rules for the OCR retry say that "20 bullar", "26 st" or "5 dl" goes in `yieldText` as written with `portions` null, and that neither is worked out from the other. The prompts for texts and links are unchanged, since the app reads the yield out of a text itself; in `post` mode the answer's `yieldText` is dropped.

**Why:** Malin 2026-12-24 (card, "Även 'Ger 20 bullar'"): a photographed recipe for 20 buns was saved as 20 portions.

**Expected impact:** Fewer photo recipes with a piece count as portions. MINOR bump: optional field, older apps ignore it and show no portions there. A `system/prompts` doc below 4.4.0 is no longer served.

**Linked metrics / tickets:** docs/loften/formularet.md FO-74.

---

## v4.3.0 — 2026-12-23

**What changed:** `POST_TEXT_SYSTEM_PROMPT_RULES` (mode `post` only) says to keep units as written, to put what stands in parentheses and whole ranges in `preparation`, to leave `description` null, and never to add up times from the steps. The answer is also checked in code (`post-answer-guard.ts`): steps, times and portions the text does not state are removed.

**Why:** BUT-2609, phone trial 2026-12-23: two posts with ingredients only came back with five invented steps each, and times, portions and a description the texts did not hold.

**Expected impact:** `droppedStepCount` on `structure_recipe.complete` shows how often the model still invents steps. MINOR bump: added instruction, same schema.

**Linked metrics / tickets:** BUT-2609.

---

## v4.2.0 — 2026-12-22

**What changed:** New compiled-in block `POST_TEXT_SYSTEM_PROMPT_RULES`, appended after the extraction prompt in the new `post` mode only: ingredients without steps are a recipe, steps are never invented, headings, blog text, questions, links and copyright lines are left out, and the title carries no emojis. Every other mode's prompt is unchanged.

**Why:** BUT-2609, phone trial 2026-12-22: a video whose text listed the ingredients without steps was refused, and blog text came in among the steps.

**Expected impact:** Fewer `not_a_recipe` answers for posts and videos. MINOR bump: added instruction, same schema. A `system/prompts` doc below 4.2.0 is no longer served.

**Linked metrics / tickets:** BUT-2609. Watch `not_a_recipe` per `mode` on `structure_recipe.complete`.

---

## v4.1.0 — 2026-11-22

**What changed:** New compiled-in user prompt `INGREDIENT_RETRY_USER_PROMPT` (`ocr-ingredient-retry.ts`), sent with the same photo, system prompt (printed or handwritten) and model as the first photo call, only when that call's answer held titled recipes without ingredients. It asks for just those recipes, with their ingredient lists, and lists their titles in a `<titlar>` block marked as data. It is never read from `system/prompts`. The first photo call's prompts are unchanged.

**Why:** Malin 2026-11-21 (card, "Ja, i ett senare steg"): a recipe that came back without ingredients was dropped and the app said "Ett recept kunde inte läsas.".

**Expected impact:** Some dropped recipes come back. MINOR bump: added prompt, same schema.

**Linked metrics / tickets:** Watch `missingIngredientsCount`, `ingredientRetryOutcome` and `ingredientRetryRecoveredCount` on `ocr_recipe_image.complete`.

---

## v4.0.0 — 2026-11-19

**What changed:** The photo call answers with a new schema, `PHOTO_RECIPES_SCHEMA` (`{ recipes: [...] }`, each item `RECIPE_SCHEMA`'s fields with a nullable `title` and an optional `continuesFromPreviousPage`), used by `getVisionModel` and the NOT_FOUND fallback (`getPhotoFallbackModel`), with its own output cap `PHOTO_MAX_TOKENS`. The printed and handwritten photo prompts gain `ALL_RECIPES_RULE`: read every recipe on the image as its own entry in `recipes`, and return a part that continues a recipe from a previous page first, with `continuesFromPreviousPage=true` and an empty title. The photo user prompt asks for all recipes. `RECIPE_SCHEMA`, `MAX_TOKENS` and the text, URL, spoken and ingredient-line prompts are unchanged.

**Why:** Plan "läsa alla recept på en fotosida", Del 2 (Malin 2026-11-19): the photo reader had room for one recipe, so a page with two lost one.

**Expected impact:** `ocr_recipe_image.complete` carries `recipeCount`, `droppedRecipeCount` and `finishReason`; pages with several recipes return them all. MAJOR bump: output schema change. A `system/prompts` doc below 4.0.0 is no longer served (BUT-2317 check), so the compiled photo prompts apply until the doc is raised; the parser also accepts a one-recipe answer.

**Linked metrics / tickets:** Plan `flera-recept-plan.md` conditions 2.1–2.5. Watch `recipeCount`, `droppedRecipeCount` and `finishReason=MAX_TOKENS` on `ocr_recipe_image.complete`.

---

## v3.3.0 — 2026-10-09

**What changed:** New `OCR_RETRY_SYSTEM_PROMPT_RULES`, appended to the extraction system prompt (`recipeExtractionSystemPrompt`, compiled or Firestore-overridden) only when `runStructureRecipe` is called with `fromImageOcr: true`, which only the OCR rawText retry (`ocr-retry.ts`) sets; the `structureRecipe` callable drops the flag. The rules say the text was read from an image, that an `[oläsligt]` marker already in it must never be replaced by a guess, and then repeat the image prompts' `UNREADABLE_RULE` word for word (same constant). No schema change. Separately, `prompts-config.ts` no longer serves a `system/prompts` doc whose `promptVersion` is older than `PROMPT_VERSION` (or is not semver); it falls back to the compiled prompts and logs once per cache window.

**Why:** BUT-2317. When the photo prompt's JSON fails to parse, `ocrRecipeImage` retries on the model's raw text through the text extraction prompt, which had no unreadable-line rule, so the retry could turn a marker or a garbled word into a guessed ingredient (flow 03: an unreadable line reaches the review empty and marked, never as guessed text). The version check closes the v3.2.0 deploy note's gap: a `system/prompts` doc written before v3.2.0 kept serving the guessing instruction.

**Expected impact:** Retried photo imports keep `[oläsligt]` lines instead of guesses, so a few more retried recipes open the line review. Text, URL, spoken and ingredient-line imports send byte-identical prompts. If prod holds a `system/prompts` doc below 3.3.0, every call now uses the compiled prompts and `promptVersion` in analytics reads 3.3.0; to hot-edit again, raise the doc's `promptVersion` to 3.3.0 or newer.

**Linked metrics / tickets:** BUT-2317, BUT-2158. Watch `[prompts-config] Firestore doc older than compiled prompts` in Cloud Logging after the deploy (it names the doc's version), and the OCR retry outcome log.

---

## v3.2.0 — 2026-10-08

**What changed:** The photo (`IMAGE_OCR_SYSTEM_PROMPT`) and handwritten (`IMAGE_OCR_HANDWRITTEN_SYSTEM_PROMPT`) prompts gain a shared `UNREADABLE_RULE`: never guess an ingredient that cannot be read; write the exact marker `[oläsligt]` where the unreadable part stands, or as the whole line's `name`, and keep the line. An unreadable amount becomes `amount: null` with the marker in `preparation`, because `amount` is a NUMBER and cannot carry it. The handwritten prompt's instruction to "gissa det mest sannolika" for an unreadable word is removed; its "prefer partial extraction, never drop the line" half stays. No schema change: the marker is text inside an ingredient string.

**Why:** BUT-2158. Flow 03 requires an OCR line that could not be read to reach the review "med raden tom och markerad — aldrig gissad text" (design repo `flows-roles-budget.md`). The app shows an ingredient line carrying the marker empty and marked, and its editor line is emptied until the user writes it (`UnreadLineDetector.unreadMarker`). A guess is indistinguishable from a reading, so the app cannot mark it.

**Expected impact:** Some handwritten and photo imports now contain marker lines where they held a guess; each such recipe opens in the review with the line empty. No change to the text, URL or spoken prompts (byte-identical). MINOR bump: additive instruction, backward-compatible parser. An app from before BUT-2158 shows the marker as literal text.

**Linked metrics / tickets:** BUT-2158. Watch for markers on lines that were readable (the app's corpus rule allows 1 in 100). Deploy note: functions before the app; if the prod `system/prompts` doc overrides `imageOcrSystemPrompt` / `imageOcrHandwrittenSystemPrompt`, update those keys in the same deploy or the override keeps serving the guessing instruction.

---

## v3.1.0 — 2026-07-03

**What changed:** The ingredient-group rule ("Deg:"/"Fyllning:" set `section` per ingredient and are NEVER an ingredient of their own) is now extracted into a shared `INGREDIENT_GROUP_RULE` constant and included in the **photo (`IMAGE_OCR_SYSTEM_PROMPT`), handwritten (`IMAGE_OCR_HANDWRITTEN_SYSTEM_PROMPT`), and spoken (`SPOKEN_CONTENT_SYSTEM_PROMPT`) prompts** — previously only the text-extraction prompt carried it. The text prompt is byte-identical (it now references the same constant). No schema change (all four already share `RECIPE_SCHEMA`, where a bare `name:"Deg"` was structurally valid and thus emit-able).

**Why:** Deep-review Finding D — because OCR/spoken prompts lacked the group rule but share the schema, a grouped recipe photographed or transcribed could emit a phantom `name:"Deg"` ingredient into the flat list (unlike the same recipe pasted as text). Worst case is a junk ingredient row; "Deg"/"Fyllning" are never allergens, so never a false "fritt från" claim — hence LOW, but worth closing for parse consistency across import modes.

**Expected impact:** Fewer phantom heading-ingredient rows on photo/handwritten/voice imports of grouped recipes; correct `section` grouping now available on those paths too. No movement expected on ungrouped recipes or the text path (byte-identical). MINOR bump: additive instruction, backward-compatible parser (same schema, same client-side section handling shipped in v3.0.0).

**Linked metrics / tickets:** Deep-review Finding D (ingredient sections). Watch ingredient-count drift on OCR/spoken imports after deploy. Deploy note: like v3.0.0, if the prod `system/prompts` doc overrides `imageOcrSystemPrompt` / `imageOcrHandwrittenSystemPrompt` / `spokenContentSystemPrompt`, update those keys in the same deploy or the compiled fallback serves.

---

## v3.0.0 — 2026-07-02

**What changed:** Ingredient group headings ("Deg:", "Fyllning:", "Glasyr:") now land in a dedicated nullable `section` field on each ingredient (added to `INGREDIENT_SCHEMA`, so it applies to extract, OCR printed, OCR handwritten, and spoken — they all share the schema). The old workaround — flattening the group name into the free-text `preparation` field ("smält, deg") — is replaced: the extraction prompt's group rule now instructs `section="Deg"` per grouped ingredient, forbids emitting the heading as an ingredient of its own, and forbids repeating the group name in `preparation`. EXEMPEL 4 (Kanelbullar) reworked accordingly. Server-side output shaping (`validateIngredient`) trims and caps `section` at 60 chars (responseSchema cannot enforce length).

**Why:** Ingredient section headers feature (plan in `tasks/todo.md`, PR #211) — the pipeline detected groups but threw the information away, and the `preparation` flattening polluted genuine prep notes. Client displays/edits sections from this field.

**Expected impact:** No exact-match-rate regression expected on ungrouped recipes (rule and example only touch grouped inputs). On grouped recipes: `preparation` gets cleaner (no more ", deg" suffixes — false-positive prep-note rate down), ingredient rows/counts unchanged. MAJOR bump: output schema change (`ExtractedIngredient` gained a field; parsers updated in the same commit). No new LLM calls, no model change, token growth negligible (one short field per grouped ingredient).

**Linked metrics / tickets:** PR #211 (ingredient sections). Before/after sample-capture run per acceptance criterion 13; watch import-success + ingredient-count drift after deploy.

---

## v2.2.0 — 2026-07-02

**What changed:** Added a new dedicated OCR system prompt `IMAGE_OCR_HANDWRITTEN_SYSTEM_PROMPT` for handwritten recipe cards/notes, alongside the existing printed `IMAGE_OCR_SYSTEM_PROMPT` (which is unchanged). The handwritten variant instructs the model to expect cursive/skrivstil, tolerate spelling variants and inconsistent spacing, infer missing/ambiguous å/ä/ö from context, read handwritten digits carefully, and prefer partial extraction over refusing when a word is unclear. Same injection defense and identical JSON output contract as the printed prompt. Selected at call time by the `ocrRecipeImage` callable when the client passes `isHandwritten: true`; absent/false keeps the printed prompt.

**Why:** [BUT-684](https://linear.app/butlery/issue/BUT-684) — handwritten Swedish recipes parsed poorly because a single printed-oriented prompt gave the model no signal to expect cursive, spelling drift, or partial words. This is a new-prompt addition, not an edit to the printed path.

**Expected impact:** Higher OCR recall + fewer outright refusals on handwritten recipe photos when the handwritten toggle is on. No expected movement on the printed/screenshot path (it still uses the unchanged `IMAGE_OCR_SYSTEM_PROMPT`). MINOR bump: additive new instruction set, backward-compatible parser (same schema).

**Linked metrics / tickets:** [BUT-684](https://linear.app/butlery/issue/BUT-684). Watch OCR retry rate + import-success on handwritten imports once the client toggle ships.

---

## v2.1.0 — 2026-05-04

**What changed:** `INGREDIENT_LINE_SYSTEM_PROMPT` expanded from 2 to 6 few-shot examples. Added EXEMPEL 3 (unicode-bråkdelar: ½ tsk, ¼ kopp, 1½ dl), EXEMPEL 4 (parenthetical weights: "kycklingfilé (ca 600 g)"), EXEMPEL 5 ("ca"/"cirka"/"ungefär" approximations resolved to numeric amounts with `cirka` in preparation), and EXEMPEL 6 (instruction-text leaking into the ingredient list, recovered as low-info preparation). No schema or output-shape change — additive few-shot bulk only.

**Why:** [BUT-676](https://linear.app/butlery/issue/BUT-676) — parse-quality reports flagged that 2 examples sat at the low end of what a Swedish-specific structured-extraction task needs to lock onto edge cases. The four added cases each correspond to a real failure pattern observed in user imports (fractions in baking recipes, parenthetical brand-pack weights, "ca"-prefixed approximations, and ingredient-list rows that turned out to be instructions).

**Expected impact:** Higher recall + amount accuracy on the four pattern families above; minor token-count increase per request (~120 tokens at p99). Watch parse-correction-rate dashboard for regression — if any worsens, the `EXEMPEL 6` instruction-leak case is the most likely culprit (training the model to extract from instructions can over-extract from clean ingredient lists).

**Linked metrics / tickets:** [BUT-676](https://linear.app/butlery/issue/BUT-676). Re-run parse-quality goldens before/after.

---

## v2.0.0 — 2026-04-26

**What changed:** Remote Config prompts + `promptVersion` threading + OCR cache key fix. The `PROMPT_VERSION` constant in `gemini-client.ts` became the canonical version source; downstream Cloud Functions (`structure-recipe.ts`, `ocr-recipe-image.ts`) now record the version that produced each result onto the parse output (`promptVersion` field), and the OCR result cache keys it so prompt revisions invalidate stale cached extractions automatically.

**Why:** [BUT-621](https://linear.app/butlery/issue/BUT-621) (Remote Config prompts) — needed an authoritative version field threaded through every parse path so quality regressions could be attributed to specific prompt edits rather than guessed from git blame. [BUT-606](https://linear.app/butlery/issue/BUT-606) and [BUT-666](https://linear.app/butlery/issue/BUT-666) addressed the OCR-side gaps that made cache invalidation flaky when prompts moved.

**Expected impact:** No direct extraction-quality movement (this was a plumbing change). Enables future A/B work without re-piping. Cache hit rate may dip transiently when v2.x → v3.0 ships, by design.

**Linked metrics / tickets:** [BUT-621](https://linear.app/butlery/issue/BUT-621), [BUT-606](https://linear.app/butlery/issue/BUT-606), [BUT-666](https://linear.app/butlery/issue/BUT-666). Commit `4f0c65af0`.

---

## Backfilled history (pre-changelog)

The entries below are reconstructed from git log for context. They are **not** guaranteed to match the precise prompt-version semantics adopted from v2.0.0 forward. Use them for narrative, not for metric attribution.

### v1.x era — 2025-Q4

- **`001c2f5e1`** — On-device BERT NER for ingredients moved off the LLM into a local inference path. The LLM ingredient-line prompt narrowed scope: it now handles parsing ingredients only when NER cannot match (fallback path), reducing token spend ~60%.
- **`00635cf84`** — LLM prompt improvements + line-level routing + model unification. Multiple prompts converged on a single Mistral model; `INGREDIENT_LINE_SYSTEM_PROMPT` was extracted as a discrete constant for the per-line fallback case.
- **`f38edf76a`** — Initial smart recipe import system with multi-strategy parsing. Prompts here were authored from scratch.

---

## Adding a new entry — checklist

When you bump `PROMPT_VERSION`:

1. Edit the prompt source (`gemini-client.ts` / `structure-recipe.ts` / `ocr-recipe-image.ts` / `INGREDIENT_LINE_SYSTEM_PROMPT`).
2. Bump `PROMPT_VERSION` in `gemini-client.ts:25` (PATCH/MINOR/MAJOR per the rule above).
3. Add a new entry **above** the previous most-recent entry in this file (newest first).
4. Reference the Linear ticket and any metric/dashboard you expect to move.
5. If reverting, link the original entry being reverted.
6. CI lint (planned, not yet active): a `PROMPT_VERSION` bump without a corresponding changelog entry will warn on PR.

## See also

- [`gemini-client.ts`](./gemini-client.ts) — `PROMPT_VERSION` constant + `INGREDIENT_LINE_SYSTEM_PROMPT`
- [`structure-recipe.ts`](./structure-recipe.ts) — recipe structuring prompt
- [`ocr-recipe-image.ts`](./ocr-recipe-image.ts) — OCR system prompt
- [`prompts-config.ts`](./prompts-config.ts) — Remote Config override path with `FALLBACK_PROMPT_VERSION` re-export
