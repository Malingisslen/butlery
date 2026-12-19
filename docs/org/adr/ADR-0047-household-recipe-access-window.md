# ADR-0047: Household recipe access opens only inside an eight-week window

- **Date:** 2026-12-09
- **Status:** Decided (priority order)
- **Trigger:** `/mnt/project-files/hushallet/del3-plan.md` (BUT-2561 del 3), copied to `tasks/hushallet-del3-plan.md`
- **Blast-radius tier:** full-panel (router; five seated one at a time)
- **Stakeholders seated:** Security Architect, Privacy / Data Protection Officer (GDPR), Database Administrator / Data-layer Engineer, Product Manager, Codebase Archaeologist

## The disagreement
The Security Architect (and the cold plan audit) required that a dish placed in a week far ahead
gives no read access: the week key allows 2020–2099, so a dish parked years ahead would hold a
reader on someone else's recipe for years, beyond switching sharing off. The Product Manager
required that every dish that came in through the app's own paths can be opened, with no dead ends.

## Decision
Security wins by priority order (data integrity and security above convenience), with the Product
Manager's mitigation. A week grants readers only from last week to eight weeks ahead. A week further
ahead is stored with the basis it was granted on (owner, share, copy) and gets no readers; the weekly
family sweep activates it once it enters the window. The app says "Receptet går att öppna närmare
dagen" for such a dish, computed from the week key without a read.

## Stakes (per role)
- **Security Architect:** no long-lived read grant on a private recipe that outlives the reason for it.
- **Product Manager:** no silent or false dead end on a dish the user planned.

## Consequence
A dish planned more than eight weeks ahead opens only once its week is within eight weeks, at most a
week late because the sweep runs on Sundays.

**SUPERSEDES, 2026-12-19:** the pass runs on Mondays at 03:00 Stockholm time
(`activate-household-recipe-access.ts`, `schedule: "0 3 * * 1"`). Retired: "because the sweep runs on Sundays".
