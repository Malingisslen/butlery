# Architecture / org Decision Records (ADRs)

Append-only, dated records of **disagreements** surfaced by the Phase-2
stakeholder-review system (`/stakeholder-review`) — whether resolved by the
Chief-Architect priority order or escalated to Malin. The org remembers its own
arguments so a settled tradeoff isn't silently re-litigated.

**The good outcome is "approve WITH CONDITIONS"** — productive convergence, not a
unanimous rubber-stamp or a veto. A thin "just do it" plan turning into an
N-condition safe plan (plus escalations and follow-up tickets) is the value these
records exist to preserve.

- **Written by** `/stakeholder-review` whenever a panel produces a genuine conflict.
- **One file per decision:** `ADR-NNNN-<slug>.md` (zero-padded, incrementing).
- **Two series, never confusable:** this one is four digits (`ADR-0002` = the age rule). The
  older technical series in `docs/architecture/` is three digits (`ADR-002` = the shared-list
  membership guard) and has no index. Always cite an ADR with its full digit count, and a
  three-digit one with its path.
- **Append-only:** never edit a decided ADR's substance. To change a decision,
  write a new ADR that supersedes it and flip the old one's status to `Superseded by ADR-NNNN`.
- ADRs **record** decisions; they don't authorize action. The review is advisory —
  Malin decides whether to proceed.

## Format

```markdown
# ADR-0001: <short title>

- **Date:** YYYY-MM-DD
- **Status:** Decided (CTO priority order) | Escalated to Malin | Accepted | Superseded by ADR-NNNN
- **Trigger:** the plan/ticket/fileset reviewed
- **Blast-radius tier:** full-panel | single
- **Stakeholders seated:** Role A, Role B, …

## The disagreement
Which roles disagreed and their positions (who wanted what, and why — each from its stake).

## Decision
What was decided and **by whom** — the CTO priority-order rule applied (cite the level),
or "escalated to Malin → <her choice>". Keep it concrete.

## Stakes (per role)
- **Role A:** position + the risk it was protecting against.
- **Role B:** …

## Consequence
What follows if Butlery proceeds; any conditions the panel attached. Advisory only.
```

## Index

<!-- newest first; one line per ADR -->
- [ADR-0049](ADR-0049-household-list-pantry-panel.md) — the household pantry does not fill itself from the start; the Product Manager required the weekly deduction first, decided by priority order (moved to del 8); a former household's list and pantry are not exported pending Malin's card (BUT-2561 del 4, 2026-12-16).
- [ADR-0048](ADR-0048-link-import-page-text-stored-owner-only.md) — a link import's page text is kept after the save, readable by the owner only; Legal, DPO, Product Manager and Software Architect favoured not storing it, Malin chose to store it with the cost shown — escalated to Malin (källtext, 2026-12-09).
- [ADR-0046](ADR-0046-missing-part-no-kill-switch.md) — the import step that marks a referenced part as missing gets no kill switch and no counters; the Product Manager asked for both, Data / Integrations against counters, decided by priority order (BUT-2518/2519 del 5, 2026-12-05).
- [ADR-0047](ADR-0047-household-recipe-access-window.md) — household recipe access opens only from last week to eight weeks ahead; Security against Product Manager, decided by priority order with a "går att öppna närmare dagen" line (BUT-2561 del 3, 2026-12-09).
- [ADR-0048](ADR-0048-aip-hidden-without-notice.md) — AIP-vänlig hidden with no notice to users who had it ticked; Product Manager against the plan, default taken and put to Malin (BUT-2576, 2026-12-11).
- [ADR-0043](ADR-0043-a-429-keeps-its-internal-error-in-the-library-swap.md) — the Gemini library swap leaves the "rate limit" message check alone, so a 429 still reaches the app as `internal`; Security asked for a status check, the Codebase Archaeologist pointed at ADR-001 — CTO priority order (genai migration plan, 2026-11-22).
- [ADR-0044](ADR-0044-shopping-allergy-reminder-scope.md) — the shopping-list allergy reminder counts diner profiles only under a new guardian consent and keeps the approved wording plus a "read the label" line; Privacy and Legal raised both, Malin decided (BUT-2494, 2026-11-24).
- [ADR-0045](ADR-0045-meal-box-data-before-flows.md) — meal-box data and rules ship before the flows, the policy row with the flows; Product Manager against Security and Privacy, decided by priority order (BUT-2486, 2026-11-24).
- [ADR-0042](ADR-0042-old-private-bios-not-published.md) — old private "Om mig" texts are not published automatically; every seated role objected to a silent move to `public_profiles`, Malin chose to delete the private copy on the next save, and no text for under-18 accounts — escalated to Malin (BUT-2509, 2026-11-13).
- [ADR-0041](ADR-0041-public-recipe-photo-copies.md) — a recipe shown on the profile shows its own photo copies, deleted when it stops being shown, so the link stops working; Malin chose the copy over pointing at the owner's photo — escalated to Malin (steg 10E plan, 2026-10-31).
- [ADR-0040](ADR-0040-public-recipes-imports-allowed.md) — imported recipes may be shown on the profile; Legal Counsel asked for hand-written only, Malin chose "Allt kan bli publikt" — escalated to Malin (steg 10E plan, 2026-10-31).
- [ADR-0039](ADR-0039-no-inactivity-logout.md) — the 45-minute inactivity logout is removed; the user stays signed in until she signs out herself, Malin accepted the unattended-device risk — accepted (session-timeout removal plan, 2026-10-30).
- [ADR-0038](ADR-0038-llm-samples-keep-running-until-policy-1-25.md) — the existing `llm_response_samples` capture keeps running although policy 1.24 does not mention it; the DPO asked to switch it off until 1.25, Malin chose to keep it and order 1.25 first — escalated to Malin (parser-shadow plan, 2026-10-29).
- [ADR-0037](ADR-0037-parser-shadow-ai-consent-only.md) — parser shadow sampling runs only for users with AI consent, not on legitimate interest — escalated to Malin (parser-shadow plan, 2026-10-29).
- [ADR-0035](ADR-0035-short-links-kept-14-days.md) — how long `deep_links` short links are kept; the plan said 30 days, the DPO asked for 7–14, Malin chose 14 — escalated to Malin (BUT-2463, 2026-10-28).
- [ADR-0036](ADR-0036-remove-freerasp.md) — freeRASP sent integrity data to Talsec, which also uses it for its own products; Legal Counsel escalated LEK 9:28 and Play "shared", Malin chose to remove the SDK — escalated to Malin (policy 1.24 plan, 2026-10-29).
- [ADR-0034](ADR-0034-guest-list-password-sign-ups.md) — whether password sign-ups may use a guest-list invite, since they do not prove the address; Malin chose password sign-ups with the invite consumed on verification — escalated to Malin (BUT-2452, 2026-10-24).
- [ADR-0033](ADR-0033-new-prod-project-conditions.md) — a new production project in the EU replaces `butlery-app-1`: the old deploy key stays until retirement day and is then revoked and deleted together, the Storage bucket follows the `moderateUpload` trigger into europe-west1, and Malin's card decisions are recorded — resolved by synthesis (BUT-451 follow-up, 2026-10-20).
- [ADR-0032](ADR-0032-malins-real-account-in-staging.md) — Malin signs in to staging with her real Google account; staging is recorded as a place where personal data is processed, with production's TTLs and erasure cascade — escalated to Malin (BUT-451, 2026-10-20).
- [ADR-0031](ADR-0031-staging-mirrors-every-scheduled-job.md) — Staging runs every scheduled job production runs; privacy over cost, within the 50 kr budget (BUT-451, 2026-10-20).
- [ADR-0030](ADR-0030-a-group-owners-export-leaves-out-the-joiners-verdicts.md) — The household export widens to every diner profile and rating only for the sole remaining member; a group owner with joiners keeps today's section, since the joiners' private verdicts the teardown deletes are theirs (Art. 15(4)) — priority order, over the DPO's exact-mirror ask (BUT-2414, 2026-10-20).
- [ADR-0029](ADR-0029-a-misattributed-dish-loses-the-reporters-name-at-once.md) — "Det här är inte min rätt" removes the reporter's own uid from that dish at once and still goes to a moderator; only `misattribution` skips the strike and the erasure hold; no re-consent, since no build carried the old toggle text; CTO priority order (2026-10-10).
- [ADR-0028](ADR-0028-list-admins-manage-members.md) — A shared-list admin may manage members as the owner may, never the owner; the map is bounded at 200 keys; no friendship check on added keys; CTO priority order (2026-10-09).
- [ADR-0026](ADR-0026-an-admin-may-delete-a-trash-copy-but-not-read-it.md) — An admin may delete a recipe's trash copy but not read it, so a recipe reported after its owner deleted it cannot be restored; user safety over the DBA's owner-only delete (2026-10-09).
- [ADR-0027](ADR-0027-live-menu-vote-options-unfiltered-and-settled-in-two-writes.md) — Live-menu vote options carry no content filter, like the menu itself, and a vote is settled by writing the dish first and the vote after; a stated exemption over Trust & Safety's filter, and write order over the DBA's atomic settle (2026-10-09).
- [ADR-0025](ADR-0025-pooled-rating-event-storage-shape.md) — Pooled-rating events live in `users/{uid}/canonical_rating_events/{poolKey}` (frozen key, doc-ID dedupe), not as a field on recipe_ratings; CTO ruled data-integrity/correctness > cost (2026-07-02).
- [ADR-0022](ADR-0022-a-reporters-erasure-keeps-an-open-case.md) — A reporter's account deletion keeps an open case's report without their uid but with their free text (Trust & Safety over the plan), treats the remainder as the reporter's personal data (DPO) so they get the Art. 12(4) notice, and deletes it on close or after 180 days — all Malin's calls; supersedes ADR-0016 for open cases (2026-09-18).
- [ADR-0023](ADR-0023-live-collaboration-collection-and-export-names.md) — BUT-2151: which collection carries live collaboration (build out `realtime_resources`, recommended) and whether the Art. 15 export strips other people's names (strip, keep uids, recommended) — decided by Malin 2026-09-30: build out `realtime_resources`; strip names, keep uids.
- [ADR-0021](ADR-0021-the-erasure-handle-stays-out-of-the-bundle.md) — Four Art. 15 withholdings that had been chosen without asking Malin were put to her; she answered KEEP on the group-menu erasure handle, then REVERSED herself when the panel measured that the field is client-written and unverified, that any signed-in account resolves a uid through `public_profiles`, and that a minor's uid can be in it — so it stays stripped and no production behaviour changed. Row 4 (shared-list item rows) deferred to BUT-1747 as a pre-launch gate once it was measured that no client may read that path (2026-09-17).
- [ADR-0020](ADR-0020-rate-limit-stamp-and-message-exemption.md) — Rate limits are stamped in the same request and bound to the guarded document id; messages carry no burst guard because queued offline sends replay back to back; sharing and new-DM windows drop to 3 s — escalated to Malin (2026-09-14).
- [ADR-0019](ADR-0019-a-failed-moderation-read-is-not-a-clean-bill-of-health.md) — The pre-deletion moderation warning reads a tri-state, not a `bool`: Trust & Safety required a failed read to surface no UI, Security required it not to read as "never reported" — one value was answering two questions, and the fail-closed `hasOnly` limb means a future field added elsewhere would silently switch the warning off for exactly the people who have an open case. Also carries the shared-device escalation and Malin's answer to it (2026-09-12).
- [ADR-0018](ADR-0018-self-removal-uses-the-one-named-membership-write.md) — Leaving a shared shopping list goes through the ONE named membership write with a required `MembershipWriteIntent`, not a second repository method; the panel split on layering and ADR-002's zero-callers incident decided it (2026-09-12).
- [ADR-0017](ADR-0017-withholding-a-subjects-own-moderation-count.md) — **SUPERSEDED the same day: Malin reversed it and the count IS exported** (2026-09-08), after a search found that withholding a subject's OWN data to protect an ongoing process is an Art. 23 restriction requiring a legislative measure, and none exists. Original entry: **Malin: withhold the moderation COUNT too** (2026-09-08), after the DPO seat showed her single "whole collection" reason covered only half of it: the reporters' identities are third-party data (Art. 15(4), strong), but `totalReports` is the requester's OWN data and 15(4) does not reach it. Recorded as the weaker of the two positions, with the alternative (export the count alone) named. The two grounds must not be merged back into one sentence.
- [ADR-0016](ADR-0016-the-reporters-derived-moderation-row.md) — **Malin: DELETE the row** (2026-09-08), against T&S's alternative, with their condition riding along (the runbook must say a report's trace disappears entirely when its reporter erases). When the person who FILED a report erases their account, does the derived `system_events/content_report_*` row get deleted (consistent with `deleteUserReports`, which already hard-deletes the source `reports` row) or anonymized (T&S: keep the row, null `reporterId`, so a moderator can still see that a report existed). Both stakes are top-tier, so the panel did not resolve it (2026-09-08).
- [ADR-0015](ADR-0015-user-moderation-stays-out-of-BUT-2032.md) — `user_moderation` is kept OUT of BUT-2032 despite being the bigger Art. 17 gap: `reportHistory[].reporterId` is the only data surviving the reporter's own erasure that can answer whether one account repeatedly reports the same target (DSA art. 23), so stripping it must be a Trust & Safety decision, not a side effect of tidying two collections that share a trigger. User-safety over shared-truth consistency; own ticket, filed before BUT-2032 closes (2026-09-08).
- [ADR-0014](ADR-0014-the-new-system-events-cascade-steps-keep-their-audit-rows.md) — The new `system_events` cascade steps stage their own `stageCascadeAuditEntry` rows rather than inheriting the cascade's zero-audit posture. The plan had argued the steps "mirror BUT-781"; Security measured that BUT-781's anonymization runs in the TRIGGER, where it DOES audit per row — the analogy carries the action, not the record. Data-integrity over cost, ~1 write per mutated row (2026-09-08).
- [ADR-0013](ADR-0013-two-fixes-whose-obvious-form-was-wrong.md) — The panel refuted the plan's own prescriptions on both items with real user impact: routing three chat-group callables through `withRateLimit` would have gated *leaving a group* on the shared LLM budget (use `enforceRateLimit`, a convention that lives in two inline comments and nowhere else), and `??=` on the Art. 15 export would only have changed which of two failures vanishes (a dedicated key, mirroring `poll_votes_error_code`). Third item: mirroring `viewedBase` into rules may guard an unreachable path while a non-owner admin cannot manage members at all — so it became a measurement, not a build (2026-09-03).
- [ADR-0012](ADR-0012-real-recipe-pages-as-test-fixtures-in-a-public-repo.md) — **SUPERSEDED 2026-09-05 by its own terms review** (koket.se forbids copying outright and ends its terms with "Do not mine us"; recept.se blocks ClaudeBot with an express art. 4 reservation; and full capture buys nothing technically because the parser reads JSON-LD and DOM, not prose). Malin withdrew the override and chose structure + placeholder text, keeping ingredient lines verbatim because they are data and the parser's hardest logic. Original entry: BUT-1490's fabricated site fixtures get replaced with real captured pages; Legal Counsel recommended DOM structure with placeholder text instead, because `Malingisslen/butlery` is PUBLIC and the DSM art. 4 TDM exception covers the fetch but not indefinite redistribution, with the sui generis database right (URL 49 §) running separately from copyright — Malin overrode it and chose full capture, keeping every condition: clause text shown before any fetch, restrictive-or-silent sites keep fabricated HTML, provenance is hygiene not permission (2026-09-03).
- [ADR-0011](ADR-0011-which-user-subcollections-belong-in-the-article-15-export.md) — Which `users/{uid}` subcollections belong in the Article 15 export — decided by Malin question by question and built the same day (BUT-1992, 2026-09-03).
- [ADR-0010](ADR-0010-edit-trail-is-not-an-audit-row.md) — BUT-1971's edit trail was chosen INSTEAD of restoring the granted audit row, on the premise that it buys the same attribution for free; Security and the DBA independently refuted that (a client-written trail can name the wrong person, and a legitimate row can vanish under two concurrent editors), so it went to Malin — she chose to ship BOTH, the trail to show and the audit row to prove, superseding the BUT-1981/BUT-1971 resolution on the GROUP repository only. Same sitting: the trail's export filter now also carries rows where the requester is the subject, not just the actor (2026-08-29).
- [ADR-0009](ADR-0009-the-duplicate-guard-marks-instead-of-deleting.md) — The chat duplicate guard marks a message instead of deleting it — decided by Malin in the BUT-1904 planning session (2026-08-26).
- [ADR-0008](ADR-0008-clock-bound-on-message-timestamps-and-its-error-message.md) — A future-dated `Timestamp` pinned a chat message to the top AND froze the chat-list preview every participant sees without opening the thread; the bound had to trade a harassment window against locking out a device with a wrong clock, so it went to Malin — she chose ONE HOUR plus a real error message over 24 hours plus no app change, and the two ship together because neither is defensible alone (2026-08-19).
- [ADR-0007](ADR-0007-silent-deletion-of-duplicate-chat-messages.md) — The chat duplicate guard has never fired (wrong trigger path, same bug BUT-1766 already fixed once in this subsystem); repointing it switches on SILENT server-side deletion of people's messages, so the panel's five conditions and the deletion question itself went to Malin — she said yes, but only on real spam, with the switch shipping OFF. The `sentAt is timestamp` rules fix beside it: unanimous approve (2026-08-19).
- [ADR-0006](ADR-0006-unread-count-query-limit.md) — The unread-conversations query keeps `limit(500)`; Performance's must-have to lower it to 100 declined on a factual objection (Firestore bills per document returned, so the lower ceiling saves nothing typical and undercounts first) — priority order, correctness > cost (2026-08-15).
- [ADR-0005](ADR-0005-household-allergen-sharing.md) — Household allergen sharing scopes to `households/{householdId}` (priority order, over the friend category); Malin escalations: one combined allergens+diet toggle, live household scope incl. later joiners, June minimisation override re-confirmed, papers before code (2026-08-12).
- [ADR-0004](ADR-0004-shared-list-self-removal-rule-allowlist.md) — Shared-list self-removal allowlists exactly `memberPermissions` + `updatedAt`; Security's blocklist objection was correct and the synthesizer's three-key override rested on a false verification the cold audit caught (2026-07-31).
- [ADR-0003](ADR-0003-household-diner-profiles.md) — Household diner profiles for under-15s are managed and guardian-consented; decided by Malin, DPO-approved and launch-cleared (2026-06-29).
- [ADR-0002](ADR-0002-age-enforcement-mechanism.md) — Age enforcement = signup Cloud Function (authoritative) + Firestore rule (gate); CTO ruled security/correctness > cost (2026-06-27).
- [ADR-0001](ADR-0001-minimum-age-floor.md) — Butlery's single minimum age is **15**; escalated to Malin (interpretive Swedish-law split, 13 vs 15) → she chose 15 (2026-06-27).
