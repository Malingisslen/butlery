# ADR-0049: The household list and pantry: automatic pantry filling waits for the weekly deduction

- **Date:** 2026-12-16
- **Status:** Decided (priority order); one question escalated to Malin
- **Trigger:** `tasks/hushallet-del4-plan.md` (Hushållet del 4, utkast 5; BUT-2561, BUT-2491)
- **Blast-radius tier:** full-panel (router; five seated one at a time, blind)
- **Stakeholders seated:** Privacy / Data Protection Officer (GDPR), Security Architect, Database Administrator / Data-layer Engineer (with FinOps), Product Manager, Codebase Archaeologist

All five approved with conditions; the conditions are in the plan. Two conflicts are recorded
here.

## The disagreement

1. **"Lägg i skafferiet automatiskt" on from the start.** BUT-2491 puts a shared pantry that
   fills itself from the check-off first. The Product Manager required that the deduction ("Hur
   gick veckan") exists before the filling is on for everyone: a shared pantry that only fills
   goes stale, and a stale pantry silently strikes items from the shopping list.
2. **Exporting a former household's list and pantry.** Whether a person who left a household
   gets that household's list and pantry in their Art. 15 export. Rows there can still carry
   their uid and name until erasure; the rows are also the remaining members' data. The panel
   could not settle the legal reading (Art. 15 and Art. 20).

## Decision

1. Decided by priority order, user trust above velocity: "on from the start" moves to del 8,
   together with the deduction and "Har du hemma?" for fresh produce (BUT-2491's second half).
   In del 4 the check-off's pantry setting works as it does today.
2. Escalated to Malin as a card. Until she answers, the default is the one taken for the
   household weeks: a household the person left is not exported.

## Stakes (per role)
- **Product Manager:** a pantry that strikes items the household needs costs more trust than a
  later feature costs time.
- **Privacy / Data Protection Officer:** the leaver's right of access against the remaining
  members' data in the same rows.

## Consequence
Del 4 ships the shared list and pantry without automatic filling. A leaver's export lacks that
household's list and pantry until Malin decides otherwise.
