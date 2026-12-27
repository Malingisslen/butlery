# Moderation Runbook

Operational guide for Butlery admins actioning user-submitted reports.
Meets Apple App Store guideline 1.2 and Google Play UGC policy, both of
which require a 24-hour SLA for acting on reported content.

## Seeding an admin UID

Admins are identified by the presence of a document at `admins/{uid}`.
The collection is write-locked at the rules layer; entries must be seeded
server-side.

1. Open Firebase Console -> Firestore -> `admins` collection (create if
   absent).
2. Click "Add document". Document ID is the admin's Firebase Auth UID
   (find it under Authentication -> Users).
3. Body can be empty `{}`, or include bookkeeping fields:
   - `addedBy` (string, optional) - UID of the founder seeding the doc.
   - `addedAt` (timestamp, optional) - when the grant was made.
4. Save. The new admin will see the "Review reports" tile appear in
   Settings within seconds (stream-driven).

To revoke admin rights, delete the document. All admin powers lapse
immediately because every rule re-evaluates `exists(admins/{uid})` on
each request.

## Actioning a report

1. Open the app, go to Settings -> "Review reports" (the tile only
   renders for admins).
2. You will see the list of open reports (status != `closed`), newest
   first. Each card shows:
   - Content type and target content ID.
   - Status pill (`new`, `in_review`, `actioned`).
   - Reporter UID and free-text reason.
3. Decide per report:
   - **Advance** - moves the status one step forward along
     `new -> in_review -> actioned -> closed`. Transitions are
     forward-only; rules reject backward moves.
   - **Delete content** - calls the collection-appropriate delete.
     Admin-override rules permit delete on `recipes` (under
     `users/{ownerId}/recipes`), `recipe_comments`, `messages`,
     `recipe_ratings` and `cook_snaps`.
     For a recipe it also deletes the owner's trash copy
     (`users/{ownerId}/trash/{recipeId}`), so an owner who deleted the
     recipe before the review cannot restore it afterwards. An admin may
     delete a trash copy but cannot read one (ADR-0026).
   - **Close report** - skips to `closed` without touching the target
     (used for spam/duplicate reports).
4. Once a report is `closed` it leaves the list.

### A dish in a shared menu (`menu_dish`)

A report on a dish names the menu (`contentId`), the dish (`dishId`) and the
person who shared the menu as owner. Anyone in the menu can write a dish, so the
sharer is not known to have written it.

- **"Det här är inte min rätt"** (reason `misattribution`) is filed by someone
  whose name is on the dish. The server has already removed their uid from that
  dish, gives nobody a strike and holds no erasure for it. The text copy says
  whether the dish named the reporter when the report came in. Close it when
  nothing else needs doing.
- **Any other reason** counts against the sharer like other shared content.
- **Ta bort rätten ur menyn** removes that dish from the menu and leaves the
  rest of the menu alone (admins may read a shared menu and change only its
  `menuSnapshot`).

Typical turnaround: under 24 hours from report creation to action.

### A mail about an open recipe link (`recipe_link`)

Whoever reads the page behind a link (`https://butlery.se/r/…`) may have no account, so the report comes by
mail to support@butlery.se and is in no queue (BUT-681).

1. Answer that the mail has come in, and act within 24 hours.
2. In the moderator view, choose "Stäng en receptlänk", paste the address and check that the title is the
   recipe the mail is about.
3. If it breaks the rules, pick the reason and close it. The page stops at once. The owner is told, gets a
   strike and can appeal. The recipe and its pictures stay in their account, so suspected `csam` is not dealt
   with by this step alone: the sheet has no such reason, so pick "Olämpligt innehåll" to stop the page, and
   handle the pictures on the recipe the case names.
4. Tell the person who wrote what was decided, by hand. Their address is not stored in the app.

"Länken finns inte": the owner may have closed it and opened a new one. Ask for the new address, or hide the
profile.

Closed the wrong link: reopen the case from the closed cases and close it again with no action. Several links
from the same person: hide the profile, which stops all of them.

### Closing a report against an account that was already deleted

If the reported person deletes their account while their case is open, the erasure
does **not** take the evidence with it. A legal hold under GDPR Art. 17(3)(e) keeps
the report, the `user_moderation` counter and the reported person's uid until the
last open case against them closes — or 180 days from the deletion, whichever comes
first. That person was told, in a dialog, before the app navigated them away.

What this means at the console:

- A report can name a `contentOwnerId` whose account no longer exists. That is the
  hold working, not stale data.
- **Closing the report is what releases the erasure.** A daily sweep
  (`sweepErasureHolds`, first task in `dailyAnalytics`, 06:00 UTC) then finishes the
  deletion, so the uid disappears within about a day of your click rather than at the
  moment of it.
- `actioned` does **not** release the hold — only `closed` does. If you act on a case
  and leave it there, the evidence is kept until you close it or the 180 days run out.

A hold is recorded in `erasure_holds/{uid}` (Admin SDK only), and the kept
records are listed under `retained` on the `deletion_audit_logs` row beside
`gdprCompliant`. The hold itself is not a failure and does not flip that flag —
but a hold whose own steps went wrong (a failed TTL push, say) does, because
that is a real failure and is reported as one.

## SLA notes (Apple 1.2 / Google Play UGC)

- Apple guideline 1.2 requires "a method for filtering objectionable
  material" and "the ability to block abusive users", and expects
  moderation within 24 hours.
- Google Play's UGC policy requires "a user-accessible in-app system
  for reporting" and "action against users or UGC that violates the
  app's terms".

Both are satisfied by this flow:
- In-app report entry points exist for recipes, comments, messages,
  cook snaps, profiles, ratings and dishes in shared menus.
- This runbook plus the in-app moderator screen closes the 24-hour
  action loop.
- The `Settings -> Appeal a decision` mailto, the "Överklaga beslutet"
  button on a closed report in My reports (its mail names the report id),
  and ToS section 6.1 satisfy Google Play's appeal requirement.

## Support: "I can't send to X" / "I can't start a chat with X"

Since BUT-2017 a person someone has blocked is refused when they write to that
person, open a DM with them, or vote on a menu they share. The app never says
why, and support must not either:
confirming a block to the blocked person turns a silent safety control into a
notification. Check `blocks/{other}_{reporter}` (or the reporter's
`users/{uid}/block_mirror/current`) to understand the ticket, then answer only
that it could not be sent. A clock-skew symptom (the app's own message names
the device clock) is a different cause and is safe to explain.

## Rollback procedure

Content deletes via the admin review screen are hard deletes at the
Firestore layer - no soft-delete flag today. Before using **Delete
content** on anything high-risk, consider:

1. **Recipes** - the owner's local Hive cache may still hold a copy;
   they can re-import from backup until it syncs.
2. **Messages / comments / ratings** - no recovery once deleted.
   Prefer **Advance** then manual contact via support@butlery.se if the
   admin is unsure.
3. **Cook snaps** - the Storage image is garbage-collected by the
   `cleanup-recipe-storage` Cloud Function shortly after. Deletions in
   the first minutes may still be recoverable by an ops engineer with
   Storage console access.

There is no "undo" button. If a content deletion was made in error:

1. Ask the affected user (via overklagande@butlery.se) to re-submit the
   content.
2. If re-submission is not possible, file an incident in Linear tagged
   `moderation-rollback` describing the mistake and the user.
3. For recipes specifically, check Firestore's PITR (point-in-time
   recovery) snapshots - retention window is seven days once PITR
   lands in production (see BUT-608 / BUT-546).

## Audit trail

Every report creation triggers a `system_events` document of type
`content_report`. If the reported user passes the five-reports
threshold, a `moderation_threshold_reached` event is also written.
The same event is written when closing a reported recipe link takes its
owner past the threshold (BUT-2731).
Admin actions (status transitions, deletes) currently rely on
Firestore's built-in audit logs only; a richer moderator-action log is
tracked in a follow-up ticket.

**A closed report disappears 12 months after its decision** (BUT-2566), with its
`content_report` row and its line in the reporter's "Mina anmälningar". Reopening it
stops the clock. A "Det här är inte min rätt" report is kept.

**What an account deletion leaves behind** (BUT-2032). Read this before
concluding from the console that nothing happened:

- The person who **filed** a report deletes their account while the case is
  **closed** → the `content_report` row is **deleted**, and so is the `reports`
  document it came from. Nothing records that the report was ever filed.
  Silence here is not evidence that no report existed (ADR-0016).
- The person who **filed** a report deletes their account while the case is
  **open** → the report **stays** so you can finish it. It shows "Anmälarens
  konto är raderat" where the reporter's id was; their own words
  (`description`) are still there. The `content_report` and `report_history`
  rows stay too, with the reporter's id set to `null`. When you close the
  case, or 180 days after their deletion at the latest, the daily sweep
  deletes all three — even if the reported person's legal hold is still
  standing (Malin, 2026-09-18). You cannot tell the reporter the
  outcome — there is no account left to tell.
- The person who was **reported** deletes their account → the
  `content_report` row **stays**, with `details.contentOwnerId` set to `null`
  and a `contentOwnerAnonymizedAt` stamp. Their
  `moderation_threshold_<uid>` alert is deleted, because its document id is
  the identifier. Both of those are deferred while a legal hold stands — see
  the section above.

## Notifications

`onReportCreated` logs `moderation_review_needed` (report id, content type,
reason) and `onSuggestionCreated` logs `ingredient_suggestion_review_needed`
(suggestion id). Two Cloud Monitoring log-match alert policies, created by
`infrastructure/alerting/setup-gcp-alerts.sh`, email the "Butlery Alerts"
notification channel when either appears, at most once per 5 minutes each.
The email says a condition was met and links the incident; open the moderator
review screen for the details. No email provider is involved.

Renaming either log message silences its alert.
