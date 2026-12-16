# ADR-0050: Malin's nutrition review is written by the callable, not by a workflow

- **Date:** 2026-12-16
- **Status:** Decided (plan approved by Malin 2026-12-16 19:27)
- **Trigger:** `tasks/but-2499-adminvy-plan.md` (BUT-2499 del G2, the admin view's Nutrition tab)
- **Blast-radius tier:** full-panel (Security, Operations, Data, Legal, Cost, Codebase history), all "approve with conditions"

## Decision

When Malin sends her nutrition review from the admin view, the callable
`createIngredientChangePr` writes every changed file in one commit on its own
rolling branch: the cells of `Butlery_Ingredients_NUTRITION.csv`, her review
file `nutrition_malin_review.csv`, and the two generated files
`assets/data/naring_matchning.json` and `docs/tagging/data/naring_granskning.json`.
It rebuilds the generated files with a TypeScript copy of the Dart builder's
output step (`functions/src/admin/nutrition-table.ts`,
`nutrition-review-data.ts`).

## Alternative rejected

A GitHub Actions workflow that runs the Dart builder on the bot branch and
pushes the result. It needs a GitHub App key in Actions and a second push per
review, which starts CI twice. Security, Operations and Cost named the key as
the largest risk.

## Cost accepted

Two copies of the build. They are held together by
`functions/src/__tests__/nutrition-table.test.ts`, which builds both files from
the repo's real CSVs and requires the committed bytes, and by the fixtures in
`test/fixtures/nutrition/` that the Dart and TypeScript tests both read.

## Livsmedelsverket's volume weights

PM 2024 has no open licence. Its weights live only in the admin-only Firestore
document `admin_data/naring_lv` and are shown to Malin in the tab as a check.
The repo guard (`test/unit/tools/nutrition_review_data_test.dart`) looks for the
shape of their rows (source `lv`, ids `lv<n>`) in the data folders, not for the
values: a list of the values, or hashes of them, in the public repo would be the
copy it is meant to prevent.
