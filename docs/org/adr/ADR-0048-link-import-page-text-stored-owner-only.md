# ADR-0048: A link import's page text is stored, for the owner only

- **Date:** 2026-12-09
- **Status:** Escalated to Malin (decided 2026-12-09)
- **Trigger:** `tasks/source-text-owner-only-plan.md` (PR #1463, källtext)
- **Blast-radius tier:** full-panel
- **Stakeholders seated:** Customer Support/Operations, Data Analyst/BI, DBA/Data-layer, FinOps,
  Information Architect, Legal Counsel, Performance Engineer, DPO, Product Manager, Security
  Architect, Software Architect, Trust & Safety, Vendor

## The disagreement

Whether to keep the page text a link import read after the recipe is saved.

- **Legal Counsel, DPO, Product Manager, Software Architect:** do not store it (option 0). The
  text is needed while the import is reviewed; after the save it is a copy of a third party's
  page, kept on our servers, with its own rules block, export leg, deletion path and policy
  sentence.
- **Malin:** store it, so "Original" works when a saved recipe is opened again, with the cost of
  the extra parts shown to her.

## Decision

Escalated to Malin, who decided on 2026-12-09, with the cost visible: store the text privately
and permanently, readable by the recipe's owner only.

As built: `users/{uid}/recipe_source_texts/{recipeId}` holds `text` (at most 20 000 UTF-16
units) and a server `updatedAt`; `firestore.rules` lets only the owner read, write and delete
it, with no admin read; the recipe document never carries it; the server deletes it with the
recipe's photos, and the account deletion with the account; the Art. 15 export carries it.

## Stakes (per role)

- **Legal Counsel:** copyright. The position the build rests on: the copy is framed as the
  user's private use, capped at 20 000 characters, never published, never shown to anyone the
  recipe is shared with, and deleted with the recipe. Legal noted the VCAST judgment as an
  uncertainty for a copy a service keeps on the user's behalf; that point is not verified.
- **DPO:** the page can carry personal data of people other than the user beyond what the scrub
  replaces (it replaces email addresses, phone numbers, personnummer and street addresses).
  Whether Art. 14(5)(b) covers that text is left open as a follow-up.
- **Security Architect / Trust & Safety:** owner-only by path, no admin read; a moderator
  cannot read the text, and takedown is by deleting the recipe, the account, or an operator
  delete with the Admin SDK.
- **Product Manager:** "Original" for a saved recipe; recipients see no page text.
- **Software Architect:** one mechanism (the serializer never writes the field) instead of
  strip steps at every path that copies a recipe.
- **FinOps / Performance:** one extra write after a link import's save, one read when
  "Original" is opened, no AI call.

## Consequence

Rules and functions are deployed before an app that writes the text reaches users; the app
treats a refused text write as logged, not failed, so a save never depends on the rules
version. Open follow-ups: the DPO's Art. 14(5)(b) question, a user-facing control to delete
the saved page text, and whether "Ersätt" should clear an earlier text.

## Supersession, 2026-12-09: two follow-ups built

Retires, in Consequence, "a user-facing control to delete the saved page text, and whether
"Ersätt" should clear an earlier text" as open follow-ups.

- The recipe editor shows "Sparad text från sidan" with "Ta bort" on the owner's own saved recipe
  while a stored text exists; confirmed, the app deletes
  `users/{uid}/recipe_source_texts/{recipeId}`.
- "Ersätt" with an import that kept no page text deletes the stored text after the save.
- Recorded in `docs/architecture/ACCEPTED_DEVIATIONS.md` (SUPERSEDES, "Ersätt" without page text).

## Supersession, 2026-12-09: the delete wins over the device queue

Retires, in the deviation entry the supersession above records (SUPERSEDES, "Ersätt" without
page text), "A recipe write still in the device queue whose row carries the text
(`OfflineUserStorage._withRevisionBase` keeps it on the row) writes the text again when the queue
sends it, after either delete."

- Both deletes ("Ta bort" in the editor and "Ersätt") first take the text off the recipe's device
  row (`OfflineUserStorage.clearQueuedSourceText`), so a write still waiting in the queue sends no
  text.
- A send that had already read the row when the delete was made can still write the text after
  it.
- Recorded in `docs/architecture/ACCEPTED_DEVIATIONS.md` (SUPERSEDES, the owner's delete also takes
  the page text off the device queue).
- Superseded by "the owner's text delete also wins over a queued send" in `docs/architecture/ACCEPTED_DEVIATIONS.md`: the row is stripped whenever the device database is open, and a delete asked for in the process stops the text write for the rest of the process.
- Superseded again in `docs/architecture/ACCEPTED_DEVIATIONS.md` (the deleted-text list lives on the device until the server answers): the process memory became a per-account list in shared_preferences that outlives a restart and ends when the server answers the delete.
