# ADR-0051: "Hur gick veckan" settles the household week in one client batch

- **Date:** 2026-12-21
- **Status:** Decided (plan draft 3 with panel conditions K1–K14; Malin's cards P1 and P2 answered 2026-12-21, P3 and P4 built to the recommendation)
- **Trigger:** `/mnt/project-files/hushallet/del8/plan.md` (BUT-2561 del 8, BUT-2538)
- **Blast-radius tier:** full-panel

## Decision

The card's answer, or the silent deduction from Thursday, is written as one client batch: the
week's `review`, the pantry rows, the cook events and the recipe counts. Ångra is one batch too.
Measured on the emulator against the new rules with the largest possible week: an Ångra batch
fails above 9 deleted cook events (the rules' document-access limit), so a settling writes at most
7, one per dinner day (`kMaxWeekReviewCooks`). Every member, teens included, may write `review`
and `cooked`; `review` is set once and never removed.

## Malin's answers

- P1 "Ska Hur gick veckan spara vem i hushållet som svarade?" → "Nej, bara att veckan är klar".
- P2 "Vad ska krysset på kortet Hur gick veckan göra?" → "Bara dölja kortet" (not the
  recommendation): the cross hides the card on the phone, nothing is deducted, Thursday deducts as
  if nobody answered.
- P3 (Ångra on the deducting phone only, three days) and P4 ("Lagat idag" marks the household
  week, teens too): built to the recommendation, awaiting her answer.

## Alternative rejected

A callable that settles the week on the server. It would remove the 9-event limit and the
client-side pantry write, at the cost of a new Cloud Function, cold starts and no offline queue;
the limit is far above a week's 7 dinners.
