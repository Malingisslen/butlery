# ADR-0046: A missing baked-in part found at import gets no kill switch and no counters

- **Date:** 2026-12-05
- **Status:** Decided (CTO priority order)
- **Trigger:** `/mnt/project-files/lankade-recept/del5-plan.md` (BUT-2518/2519 del 5), copied to `tasks/lankade-recept-del5-plan.md`
- **Blast-radius tier:** single (plan mode; eight roles matched, four seated)
- **Stakeholders seated:** Data / Integrations Engineer, Product Manager, UX Writer / Content Strategist, Accessibility Specialist

## The disagreement
The Product Manager asked for a Remote Config flag that turns off the import step which marks a
recipe's referenced part as missing, plus three analytics counters (parts found, how each was
resolved, still missing after seven days). The Data / Integrations Engineer asked for no new
telemetry beyond `AppLogger` counts and for the step to fail toward "missing"; it said nothing about
a flag. The flag was decided by the build thread against the Product Manager alone.

## Decision
No flag and no counters. Priority order: user safety and trust above velocity. Switching the step
off would let a dish whose part is not in the app read "fri från" again, which is the failure the
step exists to prevent; a wrong "ej kontrollerat" costs one tap to clear. Counters would be a new
event stream for a deterministic rule that the corpus measurement in the plan already checks in
both directions. `AppLogger` logs the number of parts found per import, no recipe text.

## Stakes (per role)
- **Product Manager:** visible false "ej kontrollerat" on fine recipes with no way to stop it
  without a release.
- **Data / Integrations Engineer:** no new telemetry around an allergen-safety rule; keep it
  zero-read and fail toward missing.

## Consequence
The plan's stop rule (any real part classed as related or none, or more than two of twenty
needlessly missing) is the release criterion, measured on the corpus before merge. A recipe saved
several at a time shows its missing part in the recipe view (screen 12); no summary at save time.
