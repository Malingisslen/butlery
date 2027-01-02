# Accepted Deviations — full rationale

Decision record (doc class 1). The **verdicts** live always-on in
`.claude/rules/accepted-deviations.md`, so no plan can propose something already decided
against. This file holds the reasoning behind each one, and the review gate names it in
every block message — so a reviewer about to file a finding is pointed here at exactly
the right moment.

**Review agents MUST consult this list before filing a finding.** These are decided;
reopening one needs a new decision, not a review comment.

Append-only. Supersede an entry with a newer dated entry; never silently delete. Format
per entry: **what it deviates from** — the deviation — **Why:** rationale — date. A new
entry gets its one-line verdict added to the always-on file in the same edit.

---

### [Firebase] Pure-equality Firestore queries need no composite index
Multi-field **equality** filters do not require a composite index — Firestore's automatic
single-field indexes merge equality constraints. Only `orderBy` or range (`<`, `>`, `!=`,
`in` + sort) combinations need a composite.
**Why:** A reviewer once flagged a missing composite index on an equality-only query as a
Critical; it was a false positive. Don't flag missing composites unless an `orderBy`/range is
involved. (See memory `reference_firestore_equality_index.md`.) — 2026-06-22

### [Code Quality] Files >500 lines listed in ACCEPTED_LARGE_FILES.md
The 500-line limit (`.claude/rules/code-style.md`) is waived for every file enumerated in
`docs/architecture/ACCEPTED_LARGE_FILES.md`, each with a per-file rationale.
**Why:** Some files are cohesive facades or generated/config and splitting them would hurt
clarity. Don't propose refactoring a large file without first reading its rationale there;
don't file "exceeds 500 lines" findings for listed files. — 2026-06-22

### [UI/UX] Deliberate departures from the mockup
The following intentionally differ from the design mockup — do **not** file
"doesn't match mockup" findings for them:
- **Rating badge** is a green pill, not the gold from the mockup.
- **"Lagat idag" chip** stays in the recipe metadata row even though it's absent from the mockup (it's useful).
- **UNKNOWN allergen status** is intentionally hidden — only FREE and CONTAINS badges render. *(Retired 2026-10-13 by B-160, see the dated note below.)*
- **Cream color scale** is left as-is, intentionally not realigned to mockup values.

**Why:** Each was a considered product/UX call recorded in project memory ("UI/UX Design
Preferences"). The mockup is a reference, not a contract, on these points. — 2026-06-22

**Superseded 2026-10-13 (B-160 in `design/beslutslogg.md`):** the line "UNKNOWN allergen status
is intentionally hidden — only FREE and CONTAINS badges render" no longer holds. Malin decided
that a recipe whose allergen status is unknown says "Ej kontrollerat" in words on every surface
that shows a recipe (card, detail, menu, sharing). On this date the code still filters UNKNOWN out
of the allergen badges and shows `tagResultNoAllergens` ("Inga allergener att visa") when nothing
is left to show (`allergen_status_badge.dart` cites a 2026-08-18 call for the filter). Code that
still hides UNKNOWN is what the decision retires, not a deviation to protect.

**2026-10-17:** `design/beslutslogg.md` was removed (PR #885); the B-160 decision above stands as written here.

### [Privacy/GDPR] notification_delivery counterparty is exported, not anonymised (BUT-1450)
The GDPR data export (`DataExportService`) includes the `notification_delivery` records' raw
counterparty identifier (`senderId` / `targetUserId`) **without anonymisation or redaction**.
A blind Privacy/DPO + Legal panel recommended stripping the counterparty UID; that
recommendation was **consciously overridden by Malin**.
**Why:** Art. 15(4) is a case-by-case *balancing* test, not a blanket "redact all third parties"
rule. Mainstream exports (Facebook, Google) include the counterparty so the subject sees their
own interaction data as they experienced it; the human-readable notification is already in
`notification_history` (joined via `notificationId`). The only thing deliberately *not* exported
is bulk UID→name resolution (cost). Do **not** file a "third-party PII / must redact `senderId`"
finding against the notification-export path — it is a decided product+legal call. (The narrow
exception the panel flagged — a counterparty in a notification the user never saw — does not
apply: all exported notification categories are user-facing.) — 2026-06-30

### [Privacy/GDPR] Shared shopping lists export other members' UIDs but not their display names (BUT-1732)
The `shared_shopping_lists` Article-15 section (`SharedShoppingListExport`) exports a shared list
the requester owns, is a member of, or contributed rows to — including the whole `items` array,
`memberPermissions` and `contributorUserIds`, so every other household member's raw UID appears.
What it strips is the CACHED DISPLAY NAME of anyone other than the requester — all SIX that the
two models persist: `ownerDisplayName`, `lastActivityByDisplayName`, and each row's
`addedByDisplayName`, `purchasedByDisplayName`, `lastModifiedByDisplayName` and
`assignedToDisplayName`. The section states this in a `data_minimisation` field, so the count has
to be exhaustive or the bundle makes a false statement about itself; the first version enumerated
four and shipped the two that every tick of a shared list writes. `nameKeysByOwnerIdKey` is now
pinned against the models' own key sets by a test, so a new attribution field cannot be added
without appearing there.
**Why:** this is the BUT-1450 balancing call applied to a second surface, and it lands the same
way. A shared list is joint household data the requester can already read byte for byte inside
the app, so withholding the list or pseudonymising the counterparty would protect nobody and
would gut the subject's own shopping history; Art. 15(4) is a case-by-case balance, not a blanket
redaction rule. The cached display name is the one field that is purely another data subject's
profile rather than a record of the requester's own activity, and dropping it costs the bundle
nothing — the paired `*UserId` keeps every row attributable. Do **not** file "third-party PII —
must redact member UIDs from the shared-list export" against this path; and do not file "the
export should resolve UIDs to names for readability" either — that is the same bulk UID→name
resolution BUT-1450 declined on cost.
**Known gap, deliberate:** lists the requester has LEFT are NOT in the export. The
`contributorUserIds` probe that finds them is refused by `firestore.rules` (read requires
`ownerId == uid || uid in memberPermissions`), so only the Admin-SDK deletion cascade can reach
them. The section carries a plain-language `note` when the probe is refused — and only on an
actual `permission-denied`; any other failure gets neutral wording plus a
`contributor_probe_failed` flag (removed with the probe in f487402b, BUT-1747), because an Art. 15 bundle may say it is incomplete but must not
invent WHY. Closing the gap itself needs a Cloud Function export path, not a client change —
tracked as **BUT-1747**. — 2026-07-30

**Decided by Malin, 2026-07-30 — this is a founder call, not an inherited one.** The paragraph
above originally justified itself by analogy from BUT-1450. The security review at ship refused
that analogy and escalated instead, on two grounds worth keeping: BUT-1450's verdict is scoped to
"the raw notification counterparty id" and records a HUMAN override, and this entry was authored
inside the very change it authorised — a deviation written by the same uncommitted diff it
permits is not prior approval. Malin was shown what leaves the device (every other member's raw
UID **and permission level**, the full `contributorUserIds` array — which by design names people
who have LEFT the list — and the per-row `addedBy`/`purchasedBy`/`lastModifiedBy`/`assignedTo`
UIDs, in a file the requester can forward anywhere) and chose to ship it unredacted. Accepted
rationale: the requester's own client can already read every one of those documents under
`firestore.rules`, so the export packages data they can already see rather than disclosing
anything new, and the export's four selectors deliberately mirror the deletion cascade's — the
Art. 15 "show me" side matching the Art. 17 "erase me" side. Display names are still stripped.

**Process lesson this produced:** a deviation entry authored inside the change it authorises is
not a decided call. Before treating an entry as prior human approval, check `git status` on the
deviation files, and check whether the entry it argues by analogy from actually records a human
override of its own.

### [Privacy/GDPR] The conversations export keeps other participants' display names and read timestamps, strips their avatar URLs and notification settings (BUT-1772 / BUT-1774 / BUT-1775)
**Decided by Malin, 2026-07-30.** The `messages` Article-15 section exports each conversation's
whole document as `conversation_info`, which carries every other participant's raw UID, the
`participantDisplayNames` map, `lastReadTimestamps`, and the embedded `lastMessage` (its
`senderId`, `senderDisplayName` and `content`). What it now strips is every OTHER participant's
`participantAvatarUrls` entry, and `lastMessage.senderAvatarUrl` when the sender is not the
requester. The requester's own avatar stays — it is their data, and Art. 15 is a right to receive
it.

This is deliberately the OPPOSITE call to the shared-shopping-list entry above, which strips names
and keeps ids. The asymmetry is the decision, not an oversight, and it was made with both
sections on the table. A shopping row's cached `addedByDisplayName` is a denormalised copy of
someone's profile that the paired `*UserId` makes redundant — dropping it costs the bundle
nothing. A conversation is the opposite: strip the names and the section becomes a list of
opaque UIDs with no way to tell who said what, which fails the "concise, intelligible" limb of
Art. 12(1) while protecting a name the requester has seen in the app every time they opened the
thread.

**Why the avatar URL is the line, and the name is not.** A display name in a bundle the requester
already reads on screen discloses nothing new. An avatar URL is different in kind: it is a
durable, directly-dereferenceable pointer to another person's photograph, it survives outside the
app in any file the bundle is forwarded to, and it keeps resolving after that person leaves the
conversation or deletes their account. It also buys the requester nothing — nobody reads a JSON
export to look at a thumbnail. That is a clean Art. 15(4) balance: real cost to the other data
subject, no benefit to the requester.

Do **not** file "third-party PII — must redact participant names/UIDs from the conversations
export" against this path; that is the decided call. Do not file "strip the requester's own
avatar" either — withholding the subject's own data is the opposite failure.

**Scope note:** it governs `conversation_info`, the message rows under it, and — since **BUT-1775**,
which is this same decision applied consistently rather than a reopening of it — the
`shared_recipes_received` / `shared_menus_received` rows, whose `shared_content` documents carry
`sharedByAvatarUrl`: when a friend shares a recipe with you, their profile-picture URL landed
verbatim in your bundle three sections below the one that had just been fixed. All three sites now
go through ONE helper (`dropAvatarUnlessOwn` in `social_export_redaction.dart`), because a second copy of the logic is exactly how
two sections implementing one verdict drift apart. Nothing else is governed.

**Extended 2026-08-01 (BUT-1798).** `shared_shopping_lists_received` was added to the export the
same day and routes through that same helper, so the avatar strip now covers all three
`shared_content` content types. Still one helper, for the same reason.

### [Privacy/GDPR] The `shared_content` export keeps other recipients' UIDs and the sharer's display name (BUT-1798)

**Malin's explicit call, 2026-08-01**, taken on its own merits and NOT by analogy.

**What she was shown**, for one row: the other recipients' UID list, the sharer's
`sharedByDisplayName`, the shared item's title, the share timestamp, and `sharedByAvatarUrl`
already stripped by the entry above. She chose to keep the UIDs and the name.

**Reasoning.** The requester's own client can already read every one of these documents under
`firestore.rules` :720-728 — they are in `sharedToUserIds`, which is what grants the read. So the
export discloses nothing the app does not already hand them. Stripping the sharer's name would
leave an opaque UID and fail Art. 12(1) intelligibility, the same argument that carried BUT-1772.
Scoped to rows where the requester is a RECIPIENT.

**Both spellings are named deliberately.** The writers emit the same recipient list twice, as
`sharedToUserIds` and `sharedWithUserIds`. An entry naming only one invites a future reviewer to
strip the other "for consistency" and call it a tidy-up.

**Explicitly not derived from BUT-1732 or BUT-1772.** BUT-1732 decided a different collection and
DROPPED other members' display names; BUT-1772 decided conversation participants. Citing either as
authority for this question is the exact error the BUT-1732 entry records having made, and this
entry exists partly so nobody repeats it.

### [Privacy/GDPR] Inside a shared shopping list's nested copy, other members' names are stripped (BUT-1798)

**Malin's explicit call, 2026-08-01.**

A shopping-list share embeds a whole copy of the sender's list under `listData`, so the section's
top-level avatar strip never reached inside it. That nested copy carries `memberPermissions` keyed
by uid, `ownerId` / `ownerDisplayName`, `lastActivityByUserId` / `lastActivityByDisplayName`, and —
per item — three uid + displayName pairs (`addedBy`, `purchasedBy`, `lastModifiedBy`).

**Verdict:** other members' UIDs and permission levels are KEPT; their display names are STRIPPED;
the requester's own name is KEPT so they can recognise their own entries.

**Why this follows BUT-1732 and not the entry directly above it.** This is the same class of data
seen from the same angle — a shopping list controlled by someone else — which is precisely what
BUT-1732 decided. The entry above governs the sharer's single name on the wrapper document, not a
roster of everyone who ever touched the list. The asymmetry between the two is the decision, not an
oversight; do not "harmonise" them.

The walk fails CLOSED: a display-name field whose paired uid field is missing or unrecognised is
dropped rather than passed through.

**Correction, same sprint — the MENU half of that sentence was not true when it was written.**
BUT-1775 shipped the redaction on `shared_menus_received` and this record asserted a leak there as
fact, but `exportSharedMenusReceived` was reading the top-level `menus` collection filtered on
`sharedToUserIds` — a field `SharedMenu.toFirestore()` does not emit, on documents that never carry
`sharedByAvatarUrl` either. Real shared menus are `shared_content` documents with
`contentType: 'menu'`. So the section had never returned a single row: nothing leaked, and nothing
was redacted. The query is now repointed at `shared_content`, which makes the claim above true
going forward and closes an Article-15 gap (shared menus were missing from the bundle entirely) —
but the record must not read as though the redaction had ever fired. This is the wrong-path-read
class in `.claude/rules/lessons-digest.md`: a syntactically perfect query against a collection or
field nothing writes throws nothing and returns empty, and an empty export section looks normal.

**Related, found in the same pass:** `shared_content` carried membership under TWO field names —
`sharedToUserIds` (written by `BaseSharedContentRepository`, and the only spelling
`firestore.rules`' recipient branch at :722/:727 recognises) and `sharedWithUserIds` (written
directly by `recipe_sharing_manager.dart`, `social_menu_operations.dart` and
`shopping_social_share_module.dart`). Documents written the second way were unreadable by their own
recipients — a recipient's `list` is evaluated against `sharedToUserIds` and denied — and therefore
unexportable. All three direct writers now emit both fields; the export reads the rules-sanctioned
one. Documents written before that fix carry only `sharedWithUserIds` and no client query can reach
them at all; a backfill, not an export change, is the remedy.

**Same sweep, BUT-1775's side-finding:** both writers of those documents
(`recipe_sharing_manager.dart`, `social_menu_operations.dart`) took the name from
`PermissionService.currentUser`, which is synthesized straight from `FirebaseAuth.currentUser` —
the legal name on the user's Google/Apple account. Both now use `UserService.profileDisplayName`
(the BUT-1705/BUT-1736 class): the profile name is what `on-profile-updated.ts` renames and what
account deletion scrubs, so an Auth-sourced stamp on a document every recipient reads would be
both unconsented and un-erasable. **The default MENU TITLE (`menuDefaultTitle`) was left behind in
that pass and is now fixed too** — it reads as content rather than attribution, which is exactly why
it was missed, but it is persisted on the same document, rendered to every recipient, exported
verbatim, and `on-profile-updated.ts` does not rename titles, so it was the one copy neither the
rename propagator nor the deletion cascade could ever reach.

**Status changed 2026-07-30 (same day):** when this entry was first written the section had NO
production effect — the export read `conversations/{id}/messages`, a subcollection with no `match`
block in `firestore.rules`, so the catch-all `match /{document=**} { allow read, write: if false }`
DENIED the query and `exportMessages` failed the whole section as `messages-export-failed`.
**BUT-1767 repointed it** at the TOP-LEVEL `messages` collection keyed on `conversationId`,
removed the `recipientIds` filter that dropped every RECEIVED message, and fixed the
`orderBy('timestamp')` on a field no message document carries. The section now SHIPS, so this
verdict is live rather than unit-level only. Each message row carries its own
`senderDisplayName` and `senderAvatarUrl`, and the rule applies there too: `dropAvatarUnlessOwn`
(called with `ownerIdField: 'senderId'`) strips another sender's avatar from every row and fails closed on an unrecognised shape.

**The two fields this entry left open are now decided — DIFFERENTLY (BUT-1774, Malin,
2026-07-30).** The conversation document's key set is not `ConversationDto.toFirestore()`: the
mutation module writes `perUserSettings.<uid>.<key>` by dot-path
(`conversation_mutation_module.dart:416-441`) while the DTO reads back only the current user's
sub-map, so the raw export would carry every other participant's `isMuted`, `isPinned`,
`isArchived`, `pinnedAt` and `archivedAt`.

- **`perUserSettings` for other participants is STRIPPED.** It is pure third-party behavioural
  data that the client never renders for anyone but yourself, so the argument that carried the
  display names — "the requester has seen this on screen every time they opened the thread" — is
  simply false for it. Nothing Art. 15 owes the requester is withheld: another member's
  mute/pin/archive state says nothing about the requester.
- **`lastReadTimestamps` is KEPT.** Zero hits in `lib/views/` and `lib/widgets/`, so it is not
  rendered either — but the app already shows *that* someone read your message via
  `MessageStatus.read` in `message_status_widget.dart`, just not the clock time, and the timestamp
  describes the thread's progression as much as the other person. Weak but real counterpart, and
  it sits inside the requester's own thread history. **Do not propose stripping it "for
  consistency" — the asymmetry between these two fields is the verdict.**

The line is drawn where it does the most good and the least harm. Both halves are pinned by unit
tests in `social_export_manager_test.dart`, in both directions, so neither "strip more" nor "ship
more" can drift in unnoticed. Also kept and not separately argued: `lastMessage.reactions`
(emoji → uids) and poll `metadata.options[].voterIds` — all uids, so covered by the same balance
as the participant ids, but named here rather than left implicit.

**Fail-closed, by construction:** an unrecognised shape for either redacted field drops that field
wholesale and sets `redaction_fell_back: true`, rather than falling through to the untouched copy.
A redaction that silently no-ops on a schema it has not seen ships the data while the bundle's own
`data_minimisation` line claims it was removed, and nothing surfaces it. The `data_minimisation`
line states the DROP and does not enumerate the keeps, for the same reason the shared-list section
learned the hard way: a positive list that must stay exhaustive to stay true will stop being true.
— 2026-07-30

### [Tagging/Safety] Draft (AI-generated, unverified) ingredients may ground "fritt från X" verdicts
The 2026-07-01 register audit recommended that draft-status ingredients (54% of the register,
AI-generated, never human-verified) should not be able to prove FREE verdicts — only CONTAINS
or UNKNOWN. **Malin decided 2026-07-01: keep full verdict authority for drafts, including
FREE.** The existing draft-warning banner + the 87-row fix-list + register structural hygiene
are the accepted mitigations.
**Why:** Downgrading drafts to UNKNOWN-for-FREE would strip "fritt från" badges from most of
the app pre-launch; the register's structure is clean and the known-bad rows are being fixed
in the Sheet. Do not file findings proposing draft-status downgrades of FREE verdicts or
"drafts are unverified" warnings against the tagging pipeline — decided. — 2026-07-01

### [Ratings] Two accepted rare-edge behaviours in the pooled-ratings mirror CF (v1)
The Stage-A mirror (`functions/src/ratings/canonical-rating-aggregation.ts`) keys each pool
event by `poolKey` in the rater's `users/{uid}/canonical_rating_events` subcollection (doc-ID =
poolKey ⇒ free one-vote-per-user-per-pool). Two rare corners are **consciously accepted**; do NOT
file findings against them (the "correct" fixes each cost an unbounded per-delete read sweep,
which violates the cost-minimisation rule, and both corners are bounded to ±1 vote in a pool that
only displays at n ≥ 5 and self-heal on the user's next rating):
1. **Retraction of a shared-pool-backing copy.** If a user rates *two of their own* recipe copies
   that normalise to the *same* poolKey, they share one event doc (stamped with the last-rated
   recipeId). Deleting that last-rated copy removes the shared doc even though the other copy is
   still rated (or deleting the other is a no-op). Retraction is by stored `recipeId` (edit-proof —
   it must survive poolKey drift after a recipe edit, the common flow); the two-own-copies-same-pool
   case is the rare price. Do NOT propose recompute-the-key-on-delete — it breaks the common
   rate→edit→delete flow (recomputes the *new* dish's key and orphans the frozen event).
2. **Phantom re-pool from a rating touch after a recipe edit.** There is no `skipped_unchanged`
   gate (it was removed because it made a rating first cast while the account was immature never
   pool after maturity — a common miss, review finding #5). Consequence: if a user rates, then
   edits the recipe into a different dish, then touches the rating without changing the star, a
   fresh event is filed at the new dish's pool. Rare (needs all three, in order); the removed gate
   would cost the far more common immature-then-matured pool. **Why:** both fixes trade a rare ±1
   for either unbounded reads or a common systematic under-count. Decided at the 2026-07-03 xhigh
   review rework. — 2026-07-03
3. **No cost gate on unchanged rating writes.** Because the `skipped_unchanged` early-return was
   removed (edge #2), an incidental unchanged rating write (review-text edit, `updatedAt` touch)
   now pays a `users/{uid}/recipes/{recipeId}` read + a pool-event re-write. There is no cheap safe
   gate: skipping requires knowing an event already exists for this rating, which needs the poolKey
   (i.e. the recipe read) — so any gate that avoids the read reintroduces edge #2's #5 miss. The
   cost (one read + one write on a low-frequency action) is accepted over reintroducing a
   systematic pooling miss. Do NOT re-file "unchanged rating write does a redundant read/write." — 2026-07-03

### [Ratings] Pooled ratings have NO edit-triggered detachment (decision 6 superseded)
The pooled-ratings plan's draft decision 6 (`tasks/archive/pooled-ratings-plan.md`) proposed a
recipe-write trigger that removes a user's contribution from the old pool when an edit changes
the recipe's poolKey, plus a one-time user notice. **Malin decided 2026-07-03: NO detachment.**
A rating is frozen to the pool of the dish it judged; editing a recipe never moves or removes a
past rating; the edited dish gets a rating only when the user rates it again.
**Why:** it is the pure form of decision 4 ("an edit never reclassifies past ratings"), simpler,
and strictly harder to game (you cannot remove your vote from a pool by editing). Do NOT file a
"missing edit-detachment trigger" / "recipe edit doesn't update the old pool" / "no one-time
detach notice" finding against the pooled-ratings code — the frozen-only behavior is the decided
design. (GDPR deletion still recomputes affected pools — that is unrelated to edits.) — 2026-07-03

### [Security/Age-gate] cook_snaps + activity_events create paths are intentionally NOT age-gated
The 15+ age gate (`isAgeCompliant()`) is applied to most UGC create paths in `firestore.rules`,
but the `cook_snaps` and `activity_events` create rules deliberately do NOT carry it. A blind
Security-Architect scan (role #4) flagged the omission; **Malin decided 2026-07-04: leave both
ungated — intentional.** Do NOT file a "missing age gate on cook_snaps/activity_events" finding
against `firestore.rules` (create paths ~1137-1153 and ~1230-1242).
**Why:** the age gate governs the account-creation boundary; these two paths are downstream
activity of an already-gated account and don't re-open the age surface. Decided scope call. — 2026-07-04

### [Security/Age-gate] SUPERSEDES the entry above — both creates ARE age-gated (resolved in favour of the code)
The 2026-07-04 entry directly above is **retired**. It states that `cook_snaps` and
`activity_events` creates are deliberately ungated; the code says otherwise and always did by
the time that entry was written:

- `cook_snaps` create — `isAuthenticated() && request.auth.uid == request.resource.data.userId && isAgeCompliant()`
- `activity_events` create — the same shape on `actorId`

Both carry an inline comment citing BUT-1418/ADR-0002, and four rules tests pin them:
`cook_snaps: owner without ageCompliant claim cannot create a snap`, `…with ageCompliant=false…`,
and the two matching `activity_events` denies. So the gate is enforced, tested, and was never
actually removed — the deviation entry was written against a stale view of the rules.

**Malin decided 2026-07-24: resolve as the code stands.** Both age gates are correct and
required. Do NOT file a "these should be ungated per the accepted deviation" finding, and do
NOT remove either gate citing the retired entry. If a future change genuinely needs to relax
an age gate on a UGC create path, that is a new decision requiring its own entry — not an
appeal to this one.

**Why the mistake mattered enough to record:** the stale entry sat in always-on context for
three weeks telling every session that a live child-safety control was intentionally absent.
It surfaced only because the file was being compressed. A decision record that describes code
is only as good as its last verification — when an entry names a specific rule or predicate,
check it against the file before relying on it. — 2026-07-24

### [Privacy/GDPR] `socialFeatures` consent is intentionally NOT a gate — social runs on contract basis (BUT-1523 closed, honoring BUT-1395)
The `socialFeatures` field on `ConsentPurposes` (`lib/models/account/user_consent.dart`) exists but
gates NOTHING, and that is deliberate. BUT-1395 removed the social-features toggle from the consent
UI (`lib/views/account/consent_management_view.dart` ~L297) because social features (comments,
sharing, friends, ratings) run on the GDPR **contract** basis — they are part of the service the
user signs up for — not on consent. The field is kept only for Firestore back-compat
deserialization (and its viewmodel getter/setter round-trip stays test-covered for that).
**Malin decided 2026-07-11 (BUT-1523): close it — do NOT wire social writes to
`ConsentService.checkSafely(socialFeatures)`.** Wiring it would (a) re-introduce the
"misleading-consent" pattern IMY (Swedish DPA) has fined for, and (b) — because the consent
defaults FALSE and `checkSafely` fails CLOSED — block all social features for every existing user
until they flipped a toggle that no longer exists in the UI.
**Why:** a control shown as consent for something provided on a contract basis is the consent-theatre
anti-pattern; BUT-1395 already resolved the original "visible control does nothing" risk by removing
the control. Do NOT re-file "socialFeatures gates nothing / wire the consent gate / consent theatre"
against the consent model or social write paths — it is a decided product+legal call. — 2026-07-12

### [Privacy/GDPR] Account deletion does NOT cascade to parse_events — 30-day TTL residual accepted (BUT-1570)
The account-deletion cascade intentionally leaves `parse_events` docs (raw userId + sanitized
import URL) untouched; they self-delete via the Firestore TTL policy on `expireAt` (ACTIVE since
2026-07-16, backfill run the same day). A deleted user's parse events therefore persist at most
30 days after account deletion. **Malin decided 2026-07-16: accept the residual — do NOT wire
parse_events into the deletion cascade.**
**Why:** GDPR Art. 17 permits a reasonable erasure window; 30 days mirrors the accepted storage
noncurrent-version posture, and the cascade addition would be code + test surface for no
compliance need. Do NOT file "account deletion misses parse_events / add to cascade" findings
against the deletion path — decided. — 2026-07-16

### [Privacy/GDPR] SUPERSEDES BUT-1570: account deletion DOES erase parse_events (u10, 2026-11-03)
Malin decided 2026-11-03 (decision card, option "Radera också vid kontoradering"): a user's
`parse_events` rows are deleted by the account-deletion cascade (`deleteParseEvents`, tier 1),
and the residual probe counts them. This retires "do NOT wire parse_events into the deletion
cascade" in the BUT-1570 entry above. The 30-day TTL on `expireAt` stays.
The import log is erased by the cascade and is not in the Art. 15 export; the privacy policy
sends the user to integritet@butlery.se to see it.
**Why the query is complete:** the only writer is `logParseEvent`, which sets `userId` from
`request.auth.uid`, so `where userId == uid` reaches every row.
**Accepted residuals, both bounded by the TTL:** a deletion that bypasses the cascade (Auth
or console only; `onUserDeleted` has no parse_events leg) leaves the rows to the TTL, and an
import still running on another device can write a row after the delete, which the residual
probe then reports. Do NOT file either as a cascade bug. — 2026-11-03

### [Tagging/Safety] Weekly-menu presence does NOT scope menu generation (BUT-1611 → BUT-1625)
BUT-1611 added per-meal "who's home" presence to the weekly menu. It deliberately drives
**display, portions, and the who's-eating record only** — it does NOT feed the menu generator
a present-diner set to scope the candidate pool. A high-effort /code-review (2026-07-17) proved
that scoping generation by a present-diner union **narrows allergen filtering below the
whole-household baseline**: övrigt (snacks/baking) is eaten by everyone regardless of who's
present for lunch/middag, and single-section re-rolls reuse a stale union. On a children's
allergen app that is unacceptable, so generation always keeps the safe household-aggregated
filtering (BUT-1464). Safe present-aware generation (per-slot, övrigt-exempt, re-roll-fresh) is
deferred to **BUT-1625**.
**Why:** presence must never under-filter an allergen for a member who might eat. Do NOT file a
"presence should scope generation" / "presentUnionForGeneration missing" / "menu ignores who's
home" finding against the weekly-menu or generator code — it is a decided safety call. — 2026-07-17

- **SUPERSEDES the scope of this entry (BUT-1625, 2026-10-10).** Presence now steers DISLIKES:
  `WeeklyMenuPlanService.distributeFromGeneratedMenu` places a lunch/middag dish on a free meal
  where nobody at home dislikes it before any other free meal, and `MenuGenerator` gives a dish
  no meal of its kind this week could take a 0.05× weight (`MenuScoringContext.dislikedRecipeIds`)
  and tries it last in a swap.
  Övrigt always counts the whole household. The allergen pool (`getAvailableRecipesAsync`,
  `_resolveActivePrefs`) is unchanged and still never presence-scoped; `presentMemberIds` still
  has no writer in `lib/`.
  Retired verbatim: "deliberately drives **display, portions, and the who's-eating record only**"
- **SUPERSEDES the allergen half of the BUT-1625 supersession (BUT-2362, Malin 2026-10-10).**
  With `UserProfile.useMealAllergenScope` on (default off; counted only while
  `useHouseholdAllergens` is on and a household exists, `MealAllergenScope.isOn`), the generator
  keeps a dish the household filter removed when some lunch or middag of the week on screen can
  take it (`MenuGenerator.mealScopedIds`), and `distributeFromGeneratedMenu` places a dish only
  where `MealAllergenScope.safeAt` allows it. A meal's people are the whole household minus
  `WeeklyMenuPlan.allergenAwayIdsFor`, which is empty for an unset, emptied or pre-`awayBySlot`
  selection; övrigt always follows the whole household. The calendar marks any entry that fails
  its meal's preferences, with the setting on or off (`WeeklyAllergenMarks`).
  Retired verbatim: "the allergen pool is still never presence-scoped"

### [Shopping/Offline] A shared-list EDIT made offline may still lose another member's concurrent edit (BUT-1665 → BUT-1683)
`ShoppingRepositoryRoutingModule.mutateCollaborativeList` writes through a Firestore transaction
that re-reads the live document — that is what BUT-1665 shipped. When the transaction cannot
reach a server inside its 8-second budget (`unavailable` / `deadline-exceeded`),
`_mutateFromCache` takes over. BUT-1683 split that fallback in two:
- **Appends are now safe.** A mutation that only adds rows is queued as `FieldValue.arrayUnion`
  on `items`, so the replay MERGES with whatever the household did meanwhile. Nothing can be
  lost on the add path any more.
- **Edits of an existing row (tick, amend, remove) still queue the cached base**, and that write
  replaces the whole `items` array on replay. If another member ticked a different item inside
  the same window, their tick is overwritten. **Accepted.**
**Why:** Firestore has no offline-replayable primitive for "change element X of this array" —
`arrayRemove` + `arrayUnion` is not atomic and loses the row if the replay half-lands, and a
transaction by definition needs a server. The only alternative is refusing offline ticks, which
breaks the app's core moment: standing in a shop with poor reception, ticking items off. The
window is narrow (offline device AND another member editing the same list at the same time), the
loss is a single tick rather than the list, and it is no longer silent — the write logs a warning
and BUT-1696 surfaces a rules-rejected replay distinctly in the audit trail. Do NOT file "the
offline fallback re-opens BUT-1665 / client-side merge forbidden by AC2" against
`_mutateFromCache` — decided. Revisit only if `items` becomes a map keyed by item id, which would
make per-row offline writes mergeable. — 2026-07-26

### [Shopping/Offline] "Ersätt listan" offline may drop a tick made on another device (BUT-2140, B1)
`ShoppingPersonalMergeModule.applyPersonalMerge` writes the week menu's rows into the personal
week list per operation. Online it reads the server's copy, and "Ersätt listan" runs a
transaction that reads the recipe rows `menuItemIds` names and carries their bought ticks over.
When the server read or the transaction fails with `unavailable` / `deadline-exceeded`,
`_mergeFromMemory` takes over, in the BUT-1683 shape:
- **An add is safe.** The rows are their own documents and `menuItemIds` is extended with
  `FieldValue.arrayUnion`, so the queued write merges on replay.
- **A replace is computed from the copy in memory.** It deletes the recipe rows that copy knows
  of, carries ticks from that copy, and sets `menuItemIds` outright. A tick the same account made
  on a recipe row on another device in the meantime can be lost, and a recipe row another
  device's merge added meanwhile is not taken off and drops out of `menuItemIds`. **Accepted.**
- The receipt reports no change from another device on this path, because none could be read.
**Why:** the BUT-2140 plan's recommended default B1, applied 2026-10-08: shopping lists stay on Firestore's cache
and not in the offline queue (BUT-2162 F3-1), and a sheet that refuses "Ersätt listan" in a shop
without reception is worse than the narrow window. Do NOT file "the offline replace overwrites
another device's tick" against `_mergeFromMemory` — decided. The alternative, B2, is switching
"Ersätt listan" off offline with the sheet saying why. — 2026-10-08

**Superseded 2026-10-31 (kärnflöde steg 8B):** there is no "Ersätt listan" and no add-only
branch any more. Every merge is one sync (`WeekListReconciler`). Online it runs one transaction
that reads the rows `menuItemIds` names. Offline, `_mergeFromMemory` computes the sync from the
copy in memory, writes added and overwritten rows with `set`, deletes the rows it takes off, and
changes `menuItemIds` with `arrayUnion`/`arrayRemove`. A tick the same account made on another
device in the meantime, on a row the memory copy holds as untouched and unticked, can be lost when
that row is overwritten or taken off. It retires "An add is safe" and "sets `menuItemIds`
outright".
**Accepted** by Malin 2026-10-31 13:36 on the decision card "Är det ok att en avbockning gjord
utan nät ibland försvinner när listan uppdateras?": "Ja, det är ok".

### [Shopping/Offline] A version lost to an offline cached-base replay is not kept for restore (BUT-2140, PR 3)
The 30-day restore keeps a row's earlier version (`previous`) and a removed row
(`recentlyRemoved`) in the same write as the change, computed from the document that write
starts from. Offline, `_mutateFromCache` starts from the cached copy and queues the whole
`items` array (BUT-1683). When that replay overwrites another member's edit or tick made in the
meantime, the overwritten version is not in `previous` or `recentlyRemoved`: the writing device
never saw it. **Accepted.**
**Why:** it is the same window as the BUT-1683 entry above and has the same cause; catching it
needs the server's copy, which an offline write does not have. `recentlyRemoved` itself is queued
as `arrayUnion` (a restore with no new entry as `arrayRemove`), never as the cached array, so an
offline write cannot drop entries another device added. Entries older than 30 days are not
pruned offline. Offline, a removal past 30 cached entries is not kept for restore. — 2026-10-08

### [Shopping/Compat] An app version from before BUT-2140 drops `previous` on a shared list (BUT-2140, PR 3)
A shared list's rows sit inline in `items`. An app
from before BUT-2140 does not know `UnifiedShoppingItem.previous`.
**Accepted.** No current content is lost, only the restore point. `recentlyRemoved` is a
top-level field such an app never sends, so its merge-set leaves it as stored. — 2026-10-08

### [Tagging/Safety] A colon-terminated bare GLUTEN word stays an ingredient; other allergens keep colon-wins (BUT-1691 → BUT-1714)
`RecipeSectionDetector.componentSubHeadingLabel` is the single hinge that decides whether an
imported line is a component heading (pulled OUT of the flat ingredient list that tagging reads)
or an ingredient (kept). Its audited contract treats a trailing colon as a strong heading signal,
so a lone word plus a colon — "Deg:", "Fyllning:", "Mjölk:" — is a heading. BUT-1691 fixed the
unit guard's ASCII `\b` (which had matched the trailing `l` of "Kål" and `g` of "Råg" and thereby
kept those lines as ingredients *by accident*), and that correctness fix silently ENLARGED the
heading set to include "Mjöl:", "Vetemjöl:", "Råg:" and "Öl:" — four gluten sources.
**BUT-1714 decision (2026-07-27): carve gluten out. A bare gluten word plus a colon returns null
and stays an ingredient. Every other allergen — dairy, egg, soy, nuts — keeps the colon-wins
contract.** The word list is `HeadingWordLists.bareGlutenWords` plus an `endsWith('mjöl')` suffix
rule; it applies to single-word labels only, so "Till degen:" and "Mjölblandning:" remain
headings.
**Why:** the two errors are not symmetric. Import sources include OCR'd cookbooks where a
quantity routinely sits in another column, so "Mjöl:" is as plausibly a quantity-less ingredient
row as a group name — and reading it as a heading DELETES the gluten from the tagging input,
while reading it as an ingredient only adds a noisy row a user can clear. Gluten-only, not all
fourteen EU allergens, because gluten is where the "heading" reading is least plausible (no
Swedish recipe groups its components under "Råg:"); widening to dairy/egg/nuts would start
turning genuine component groups into phantom ingredient rows and needs its own evidence.
Do NOT file "this is inconsistent — Mjölk: should behave like Mjöl:" or "the gluten list is
incomplete" findings against `heading_word_lists.dart` — the asymmetry is the decision, and it is
pinned in `recipe_section_detector_test.dart`. — 2026-07-27
**Implementation constraint the decision depends on (2026-07-28, verified in code that day):** the
preserved row must be re-inserted COLON-STRIPPED, via
`RecipeSectionDetector.bareGlutenIngredientLabel`, at both re-insertion sites
(`swedish_line_classifier.dart`, `schema_org_tier.dart`). Ingredient lookup folds diacritics but
strips no punctuation, so a re-inserted "Mjöl:" queries `mjol:`, matches no registry document and
leaves the row unmatched — which drops lookup coverage below 1.0 and turns EVERY allergen verdict
on the recipe to UNKNOWN instead of resolving gluten to YES. Measured end-to-end both ways
(raw: coverage 0.5, gluten UNKNOWN; stripped: coverage 1.0, gluten CONTAINS) and pinned in
`swedish_line_classifier_test.dart`. Re-inserting the raw line looks harmless and is not; this
sentence is here because the code cannot say it out loud.
**Third re-insertion site added (BUT-1727, 2026-07-30):** the decision was only ever wired into the
URL/OCR tiers. `TextImportStrategy` — the pasted-caption / photo / voice path — ran its OWN
`_ingredientSubHeading` heuristic, which never consulted the shared list, so "Råg:", "Öl:" and
"Havregryn:" were still pulled out of the flat list on the real import path. It now calls
`HeadingWordLists.isBareGlutenWord` and re-inserts the row colon-stripped like the other two sites.
Two extra facts that path forced and that a future reader will otherwise re-discover the hard way:
refusing the heading is NOT sufficient there (the rescued word is short enough that
`isValidIngredient` drops it as an orphan fragment and `isGarbage` reads it as a section header, so
the row must be added explicitly and exempted from those two filters), and the rescue is
colon-terminated-only — a colon-less bare "Mjöl" keeps its long-standing orphan-fragment handling,
because the decision above is about the colon form. **Corrected in review, 2026-07-30 —** an
earlier draft of this paragraph said "Mjöl:" was "already surviving by accident on this path". That
is true of the HEADING heuristic only and false of the outcome: `looksLikeIngredient` does list
"mjöl", so `_ingredientSubHeading` already refused it as a heading — but the row was then dropped
anyway by `isValidIngredient`'s orphan-fragment rule (`recipe_section_detector.dart:308-312`:
"Mjöl:" is 5 characters, single token, no digit). It never reached the flat list. The carve-out is
therefore a strict improvement here, not the replacement of a working accident. The row that does
ride through colon-and-all is the 6-character "Mjölk:", which is the decided BUT-1714 asymmetry.
**Third filter the rescue must survive (added in review, 2026-07-30):** `_deduplicateIngredients`
also replaces a shorter ingredient NAME with any longer one CONTAINING it. A rescued row is a bare
stem, so "potatismjöl" swallowed "Mjöl", "bovetemjöl" swallowed "Vete" and "majskorn" swallowed
"Korn" — every swallower gluten-FREE, so the recipe lost its only gluten row and could resolve
FREE. Rescued rows are therefore exempt from the CONTAINMENT branch in both directions, but not
from exact-name dedup ("Råg:" still collapses into "2 dl råg"). Do not "simplify" that back to one
exemption flag covering the whole loop.
**SUPERSEDES "Rescued rows are therefore exempt from the CONTAINMENT branch … Do not "simplify"
that back to one exemption flag covering the whole loop." (BUT-2455, 2026-10-30):**
`_deduplicateIngredients` has no containment branch; it merges only rows whose whole names match
under the same heading. A rescued row (`_IngredientRow.rescued`) skips the garbage and
orphan-fragment filters and goes through the exact-name merge like any other row.

### [Privacy/GDPR] Feature-retention DAILY AGGREGATES keep a deleted user's contribution; the per-user rows are erased (BUT-1789)
`compute-feature-retention.ts` writes two things per run. The per-user-per-day rows,
`analytics/feature_retention/users/{uid}_{yyyy-mm-dd}`, carry a live uid and a behavioural
profile of that person's day (cooked / imported / shared / meal-planned / shopped) — those
are personal data, and **as of BUT-1789 the deletion cascade erases them**
(`deleteFeatureRetentionFlags`, tier 1, with a matching `probeResidualData` leg on the same
`userId == uid` handle). The daily aggregates, `analytics/feature_retention/daily/{date}`,
are **NOT touched and are NOT recomputed** when an account is erased: the counts a deleted
user contributed stay in every historical `dau` / `wau7d` / `wau28d` figure.
**Why:** an aggregate row holds five integers and a date. It carries no uid, no pseudonymous
key and nothing that singles anyone out — there is no personal data left in it to erase, so
Article 17 does not reach it, and the trailing-window rollups shed the user naturally within
28 days as the window advances. Recomputing history instead would mean re-reading every
deleted user's rows to subtract them — the exact documents Article 17 just required us to
destroy — or rewriting up to 28 aggregate docs per deletion for a number nobody can attribute
to a person. The residual is deliberate, not a gap in the cascade.
**Also decided here: NO TTL on the per-user rows.** They live in the subcollection
`analytics/feature_retention/users`, whose collectionGroup id is `users` — the same id as the
top-level profile collection — so a TTL fieldOverride on that collectionGroup would arm a
delete policy over real user documents. The cascade step is the only safe erasure route here;
a TTL must not be proposed as a "simpler" substitute. — 2026-08-01

### [Tagging/Safety] An unreadable household member WIDENS the allergen union with a common-allergen floor instead of being skipped (BUT-1663)
`HouseholdService._aggregatePreferences` resolves every household member's profile. When a
read FAILS (`ProfileLookupStatus.unavailable` or `foundSettingsUnavailable`), that member is
**not** dropped from the aggregate: the union keeps every allergen that DID resolve, adds
`UserAllergenPreferences.defaults.trackedAllergens` on top as a floor, and closes the UNKNOWN
escape hatch (`includeUnknownInMenu: false`) so only recipes proven free reach the menu. The
same floor is the whole answer on the two total-failure paths (aggregation threw, roster
resolved to no members) and for a member whose profile loaded without its private settings
sub-doc (`settingsMerged == false` — always the case for another account holder, since
`firestore.rules` lets only the owner read that doc). The result is a **superset** of the
household's real preferences: some recipes are hidden from a household nobody in it is
allergic to.
**Why:** the alternative — skipping the unread member — silently filters as if they had no
allergies, which on a children's allergen app is the one failure mode that can hurt someone.
Over-filtering costs dinner variety for as long as the read keeps failing; under-filtering
costs a reaction. The floor is deliberately a WIDENING and never a replacement, so a member
who did resolve never loses an allergen to it. The degradation is not silent: the aggregate
carries `isRosterComplete: false` and `unresolvedMemberIds`, the service logs a warning, the
allergen opt-out dialog appends `householdAllergenRosterIncomplete`, and — since **BUT-1685** —
the generated menu shows that same warning instead of the healthy-run "familjens allergier"
attribution. A profile that simply does NOT exist (`ProfileLookupStatus.missing`) is the
opposite call and does **not** degrade the roster: nobody is at that seat to protect, and
treating a stale roster entry as unknown-forever would hold the household in a safety crouch
it can never leave. Do NOT file "unread members should be excluded from the union", "the floor
over-filters", or "the fallback should trust the resolved members only" — decided. BUT-1693
(part 2 — members sharing their own allergen list) is what makes the guess unnecessary; until
it ships, the floor is the only protection this household has. — shipped 2026-07-26, recorded
here 2026-08-11 (BUT-1685)

### [Tagging/Safety] The common-allergen floor is now CONDITIONAL on opt-in (BUT-1663 → BUT-1693)
Supersedes the "unreadable member widens with the floor" entry ABOVE on one point only, and
leaves the rest of it standing. As of 2026-08-12 a household member can share their own
allergen list (`household_allergen_shares`, Art. 9(2)(a) consent). Where a share exists,
`HouseholdService` uses the member's REAL list and does not add the floor on top — adding it
would put four allergens back that the member has told the household they do not have.
**Three parts of the old rule survive on purpose:**
- a member who has NOT shared is unchanged: floor, exactly as before;
- a member whose profile READ FAILED (`unavailable` / `foundSettingsUnavailable`) still
  degrades the roster **even when they shared**. Their share contributes what it knows, but
  it does not cancel the degradation: until the settings edit and the share move in one
  atomic write (DPIA R4 — not built), a share can lag behind the list its owner has already
  changed, so it is evidence rather than proof that this member is known;
- the signed-in user is never read from a share. Their own device reads their real settings,
  and no document written about them may stand in for that.
**Why:** the floor exists because the app could not read another adult's allergies at all.
Where it now can — because that adult chose to be read — guessing is strictly worse than
knowing: it misses the allergens they actually have (egg, shellfish) and invents four they
may not. **Also decided: a switched-off feature is knowledge, not an outage.** With
`enable_household_allergen_sharing` false, `_sharedListsByMember` returns an EMPTY map
rather than an unknown one, so a household where nobody could possibly have shared is not
reported as incomplete — but a share read that FAILS while the flag is on returns null and
does degrade, because someone may have shared a list the menu is now filtering without.
Do NOT file "the floor is missing for member X" without first checking whether X shared.
— 2026-08-12

**SUPERSEDED 2026-09-16 (BUT-1693) — the DECISION stands, one premise does not.** Note that
the two mirrors word this differently, so a grep for one will not find the other; this entry
retires its own sentence. Retired verbatim: "a household where nobody could possibly have
shared is not". `firestore.rules` now carries a `household_allergen_shares` block, and its
create limb admits a household member writing their own valid, consented row; rules cannot
read a Remote Config flag, so the flag gates the APP and not the server (Malin's call,
2026-09-15, recorded in its own entry). A share CAN therefore exist while the flag is off.
What the decision actually rests on is unchanged: with the flag off `_sharedListsByMember`
returns an EMPTY map without reading anything, which is a known-empty result rather than an
outage. No code changes — such a row is not read, so that member keeps the floor, which is
the safe direction. — 2026-09-16

### [Tagging/Safety] The safety floor takes allergens only — `trackedDietary` is deliberately NOT inherited from the defaults (BUT-1663)
`HouseholdService._allergenSafetyFloor` is `UserAllergenPreferences.defaults.trackedAllergens`
and nothing else. `defaults` also carries `trackedDietary: {vegetarisk, vegansk}`, and every
floor-applying path above passes `dietary: unionDietary` (or `const {}`) rather than folding
the defaults in.
**Why:** the menu's dietary filter treats a tracked diet as a **hard requirement**, not a
warning. Inheriting the defaults would restrict an omnivore household to vegan dishes the
moment one profile read failed — that is not a safety property, it just empties the menu, and
an empty menu teaches the user to switch the household filter off entirely, which removes the
real allergen protection with it. Widening the ALLERGEN set only ever removes dishes that
might hurt someone; widening the DIETARY set removes dishes nobody objects to. Do NOT
"harmonise" the floor with `defaults` or file "the floor drops the default dietary
restrictions" — the asymmetry is the decision. — shipped 2026-07-26, recorded here 2026-08-11
(BUT-1685)

---

## The free on-device OCR tier ships ON despite losing the measured comparison — 2026-08-03

**Verdict.** `enable_on_device_ocr` is TRUE in production even though the corrected corpus
eval scores the free on-device reader BELOW the paid chain. Malin's explicit call.

**The numbers.** 39 verified recipes across 21 cookbook pages, gold-token recall, both arms
given identical production preprocessing: on-device **96.1**, paid chain **96.6**. Measured
again after the corpus grew from 27 recipes to 39 — and the gap WIDENED, 0.3 -> 0.5. Three
consecutive runs all put the on-device reader behind (-0.3, -0.3, -0.5), so this is a small
consistent deficit, not noise waiting to average out. That is a stronger reason to keep the
paid chain behind the tier than the first, thinner measurement gave. The plan
(`tasks/butlery-ocr-sites-plan.md`, step A3) set the gate at "at least as good as the paid
chain on the same pages". 96.1 < 96.6, so the gate is **not met**. (This read "96.1 < 96.4"
until 2026-08-08. 96.4 is the paid chain's PRE-CORRECTION figure, which the history
paragraph below identifies as artifact-tainted — the comparison must use the corrected 96.6
recorded above, or the two halves of this entry contradict each other.)

**Why it ships anyway.** Half a point of recall, on a metric where both arms sit above 96.
The on-device reader still wins outright on several pages and loses on others. Against that, every photo import currently costs a paid
call, the free tier works offline, and the image never leaves the phone. Malin judged the
quality difference not worth paying for. That is a product call about an economics/quality
tradeoff, which is hers to make; the engineering position (the gate as written) is recorded
above so the override is visible rather than implied.

**What protects the user anyway.** The tier is not a replacement, it is a first pass. A read
that fails either accept gate — the recipe heuristic or the same `confidence >= 0.6` bar every
paid provider must clear — falls straight through to OCR.space → Vision → Tesseract exactly as
before. So the failure mode of a bad on-device read is a paid call, not a bad recipe.

**Do not flip it off citing the gate.** The gate was overridden knowingly, with the numbers on
the table. A future session that finds 96.1 < 96.6 and "fixes" it would be re-litigating a
decided call. Legitimate reasons to revisit: a materially larger gold corpus showing a real
gap (75 more prelabelled pages are available), a user-visible regression in photo import, or
a new ML Kit version worth re-measuring. The re-measure is
`integration_test/ocr_engine_comparison_test.dart` on a device and takes minutes.

**History worth keeping.** The first measurement of this same comparison reported 96.6 vs 96.4
and was used to switch the flag on. It was wrong: the harness fed the recognizer raw photos
while production preprocesses first, and the paid arm it compared against had been captured
through that preprocessing. The artifact was larger than the margin. The harness was fixed and
the eval re-run before this decision was taken.

**Superseded in part 2026-11-11:** retires *"A read that fails either accept gate — the recipe
heuristic or the same `confidence >= 0.6` bar every paid provider must clear — falls straight
through to OCR.space → Vision → Tesseract exactly as before. So the failure mode of a bad
on-device read is a paid call, not a bad recipe."* No OCR.space, Google Vision OCR or Tesseract
client exists in `lib/` or `functions/src/`. A page the phone cannot read makes the app offer
the AI reader (`PhotoAiOfferReason.phoneCouldNotRead` / `noRecipeFound` in
`lib/viewmodels/photo_import/photo_import_ai_offer_mixin.dart`), which calls `ocrRecipeImage`
only after the user says yes.

### [Engineering] `shared_content` membership collapses to one field — supersedes the dual-spelling clause (2026-08-03)

**Supersedes**, in part, the BUT-1798 export entry: the clause reading *"Both spellings are
named deliberately — the writers emit the same list twice, and an entry naming one invites a
future reviewer to strip the other 'for consistency'."* That clause was written precisely to
stop this change being made casually. It is not being overruled casually.

**What changed.** `shared_content` documents now carry the recipient list once, as
`sharedToUserIds` — the field `firestore.rules` grants recipient read on (:722, :727), the
Art. 15 export selects on, and the Art. 17 cascade scrubs.

**Why the earlier reasoning no longer holds.** It rested on a premise: that documents exist
which only the retired spelling can reach, so dropping it would strand them. **Malin,
2026-08-03: the project holds only TEST recipes.** There is no such corpus. The compatibility
field was protecting nothing, while costing a union query in the deletion cascade, a second
residual probe pair, a `legacyOnly` counter, and a standing risk that the two copies disagree
— which they did, producing both an Art. 15 export gap and an un-erasable uid.

**What the collapse actually involved.** Not a deletion. The plan initially recorded the
retired field as write-only; a grep before implementation found **eight readers**, three of
them access checks (`social_menu_operations.dart:330`,
`shopping_social_share_module.dart:292` and `:381`). Deleting the write without repointing
those would have silently denied people access to menus and lists they could legitimately
see. All were repointed.

**The trap, recorded so it is not rediscovered the hard way.** `sharedWithUserIds` remains
the legitimate and sole membership field on an unrelated collection: `recipe_comments`
(`firestore.rules:1247`, BUT-458, plus `recipe_comment.dart` and
`firebase_comments_repository.dart`). A repo-wide rename would silently break who can read a
comment. Scope by COLLECTION, never by field name.

**Consequence for the backlog.** BUT-1809 — the one-off backfill to rescue legacy
`sharedWithUserIds`-only documents — is moot for the same reason this entry exists: there is
no legacy corpus. Close it rather than running it.

### [Safety and privacy] Group revoke keeps a member who also has a direct share (2026-08-04)

**Malin's decisions, 2026-08-03, all three settled before implementation:**

1. The feature is wanted: share to a group, and be able to take that share back.
2. A member who ALSO has a direct share **keeps access** when the group is revoked.
3. A group share is a **snapshot**: it reaches whoever is in the group at that moment.
   Adding someone to the group later does not silently grant them access to recipes shared
   before they joined.

**Why the feature could not be built before.** Access lives in
`socialData.memberPermissions`. A group share expanded the group into individual entries and
recorded nothing about where each entry came from, so a member reached through the group was
indistinguishable from one invited directly. "Remove the group's members" would have silently
cut people who were invited individually. The honest interim behaviour was to drop the display
label only, and to say so in the UI copy — a privacy control that lies is worse than one that
visibly fails, because the user stops looking.

**The provenance.** `RecipeSocialData.grants` maps uid -> `['direct', 'group:<categoryId>', ...]`.
Per-member rather than per-group, because revoking has to answer *"does this person still have
any reason to be here?"*, and that is a question about a member.

**The invariant that keeps this safe.** `grants` is descriptive. `memberPermissions` remains
the sole source of truth for access, `firestore.rules` reads only that, and no rules change was
needed — which is the point: the access model is untouched, so this cannot open a hole.

**The asymmetry is the decision.** Revoking a group removes only that group's reason; an
explicit "remove this person" drops the member's whole entry, every grant included. Leaving a
stale group grant behind after an explicit removal would make a later group-revoke look like it
had already run. Do not "harmonise" the two paths.

**No compatibility path, deliberately.** A missing `grants` is NOT read as "everyone is
direct". Such a document loses only its label on a group revoke. The field is written from the
start and the only documents without it are test data (Malin, 2026-08-03), so the tolerance code
would be dead the day it shipped.

**Three things the implementation found that the plan had not.**

- `GroupRecipeSelectionViewModel.shareSelectedRecipes` never passed `categoryIds` at all, so
  the group id was not merely dropped downstream — it was never supplied. Fixed at the source.
- `UnifiedRecipeService.createCollaborativeRecipe` accepted `categoryIds` and silently dropped
  it, along with `descriptionCollaborative`, `allowGuestViewing`, `allowMemberInvites`,
  `imageUrls`, `mealType`, `rating` and `sourceUrl`. Only `categoryIds` is fixed here; **the
  rest are still dropped** and are not covered by this entry.
- Re-sharing an ALREADY-collaborative recipe wrote only the `shared_recipes` row and sent
  notifications — the new people were never added to `memberPermissions`, so they were told
  about a recipe they could not open. Granting a recorded reason for access that does not exist
  would be meaningless, so `_grantAccessOnReshare` now writes the permission entry too. Members
  already present keep the permission they hold: a re-share must never silently demote an editor.

**There are TWO group-share paths, and both had to be fixed.** The plan named only
`GroupRecipeSelectionViewModel`. `UniversalShareDialogViewModel` reaches
`SocialRecipeSharingService.shareRecipeWithGroups`, an entirely separate implementation that
also recorded no provenance — so a group share would have been revocable or not depending on
which dialog the user happened to open. Found by grepping for the sibling by NAME rather than
trusting the plan's file list; the repo's own lesson about twin classes is what prompted the
grep.

That path needed one extra piece of care: it resolves every group to a union of member ids and
then shares once, which throws away which group each person came through. The attribution is
captured before the union, so a member reached via two groups carries both tokens and survives
either one being revoked.

**The commit gate caught eight defects this plan and its author did not.** Nineteen reviewers
across three specialists read the staged set; six of them independently found the same one.
Recorded because the pattern is the lesson, not the individual bugs:

- **`updateMemberPermission` deleted `grants`.** Three of four `RecipeSocialData` rebuilds in
  that file were updated; the fourth enumerated seven of eight fields. The document is written
  whole, so the field was DELETED, not left alone — one permission change disarmed the revoke
  for the entire recipe, which then cut nobody and reported success. Fixed by rebuilding through
  `copyWith`, which cannot drop a field it never enumerates.
- **A THIRD membership path.** `SocialRecipeMembershipService` add/remove is a sibling to the two
  group-share paths this ticket fixed, and was missed. Its add recorded no grant — so a member
  invited there and later swept into a group share would be CUT by revoking that group, the one
  outcome the decision above forbids. Its remove left a stale grant.
- **The creator was granted, and demoted.** Every friend category contains its own owner, and the
  group-share caller passes the roster straight through — so `initialMembers` contains the
  creator on the ORDINARY path. The loop overwrote their `admin` with `editor` and recorded them
  a revocable grant, while the comment above it claimed the opposite.
- **Three of my own tests were weak or false:** a snapshot test asserting the absence of a uid
  present in neither input map (structurally unfailable), a comment claiming one assertion caught
  a revert in both directions when it caught one, and a `_grantAccessOnReshare` recorder installed
  in the test setup and never asserted on — so that half of the ticket could have been deleted
  with every suite green.
- **The Swedish copy was not idiomatic:** a stranded possessive, a singular subject for what is
  usually several people, and a `{name}s` genitive that breaks on group names ending in s/x/z.
  Both strings now also carry the carve-out at the DECISION point, not only in the snackbar —
  the panel's own rule is that a snackbar cannot undo a promise already made.

**Three review rounds, and each one found more writers of the same field.** This is the part
worth keeping, because the lesson is not any individual bug:

- Round 1 found the field-by-field rebuild that DELETED `grants` (six reviewers, independently).
- Round 2 found a third membership path that recorded none, and the creator being granted and
  demoted on the ordinary path.
- Round 3 found three more — a remove that left a stale grant, and two methods named *update*
  that will happily CREATE a member with no reason recorded. A member created that way is later
  cut by revoking a group they were swept into: the one outcome the decision above forbids.

Each round I believed the list was complete. A comment shipped in round 3 saying "the sixth and
last membership writer" was falsified 25 lines below itself, in the same file. The enumeration
that actually closed it was a reviewer walking EVERY writer of `memberPermissions` in `lib/` and
tabulating them — nine sites, of which two legitimately need no grant write because they refuse
non-members. If a tenth is ever added, it must maintain `grants` too; the invariant is
"`grants` never contains a uid absent from `memberPermissions`", and the reverse is normal
because access can come from ownership.

**Deliberately left, recorded rather than silently dropped:**

- `lib/models/realtime/recipe_serialization.dart` holds a SECOND, hand-rolled `RecipeSocialData`
  deserializer that never learned `grants` (it also already mis-reads `descriptionCollaborative`).
  **Corrected 2026-08-05.** This entry originally said "no live path round-trips a
  collaborative recipe through it". That was asserted, not traced, and a whole-range
  reviewer found one: `firebase_sync_manager.dart:225` deserializes every
  `realtime_recipes` document through this file and hands the result to
  `onRecipeUpdated`, which lands it in the same in-memory list
  `RecipeMemberManager._getRecipes()` reads.

  The write-back is NOT the open question — that half is proven:
  `RecipeMemberManager` writes whatever `_getRecipes()` returns, whole, through
  `saveRecipeForSocialModule`. The genuinely unproven step is one earlier: whether a
  `realtime_recipes` document ever exists for a recipe that ALSO lives under
  `users/{uid}/recipes` carrying `grants` — i.e. whether the grants-less copy can
  shadow the grants-bearing one in that list. That is a data question, not a code
  one, and it is what the ticket should be scoped to.

  Failure direction: fail-safe for ACCESS — a missing `grants` makes a revoke drop
  the label and cut nobody, never the reverse. But not fail-safe for honesty. Since
  BUT-1797 the snackbar on that path reads "Gruppen {name} har inte längre åtkomst
  till receptet", so it asserts a revocation that did not happen. Under BUT-1785 the
  same no-op said the opposite, which is what made failing visibly honest.

  So: still deferred, but on "not proven to round-trip", NOT on "no live path".
  Scope the ticket to that sync path. Do not cite the original wording to close it.
- **SUPERSEDED 2026-10-08 (BUT-2213)** — the sync-path half of the entry above.
  `firebase_sync_manager.dart` reads no realtime collection, `firestore.rules` has no
  `realtime_recipes` block, and a production count (measure-production run 37810901681)
  printed `realtime_recipes_docs=0`. Retires "`firebase_sync_manager.dart:225` deserializes
  every `realtime_recipes` document". The second deserializer in `recipe_serialization.dart`
  is unchanged.
- **A revoke does not trim `shared_content.sharedToUserIds`.** A revoked member loses the recipe
  document but keeps the discovery row — title, description, image — and its Art. 15 export line.
  Pre-existing for `removeMember`; this ticket makes it more visible because the copy now promises
  a revocation. Needs a decision, not a unilateral fix.
- **RULED 2026-08-05 — `grants` never reaches `shared_content`, and the premise of the earlier
  bullet was simply wrong.** Two independent barriers, traced rather than assumed:
  `SharedRecipe.create` takes `recipeSnapshot` but reads only five scalars off it and never
  passes it to the constructor, so `_recipeSnapshot` is null on that path; and
  `SharedRecipe.toFirestore()` — which is what `BaseSharedContentRepository.createSharedContent`
  actually writes — emits no snapshot key at all. Only `toJson()` does, and its one caller is a
  local device cache on a device that can already read the recipe.
  I had recorded this as an open security question on an unverified claim. It was never true.

  **The surface that DOES exist, and the ruling on it: acceptable.** `grants` is persisted on the
  recipe document, which `firestore.rules:360-363` opens to every uid in `memberPermissions`, and
  Firestore has no field-level read control. Acceptable on two verified grounds: `memberPermissions`
  (every co-member's uid) and `categoryIds` (the group-id set) already sit on that same document for
  that same audience, so the only new information is the partition; and `firestore.rules:2213-2216`
  grants `friend_categories` read only to someone already in that group's `friendUserIds`, so a
  recipient can dereference `group:<categoryId>` to a NAME only for groups they are already in —
  where they can already read the whole roster. Every other token is an opaque UUID.

  **EXPIRES if a category NAME is ever denormalized onto `socialData`** (e.g. for the sharing
  panel). The ruling rests on that opacity; adding names lapses it and it must be re-decided.

- **A second copy of an already-unerasable uid, recorded so it is fixed in one edit when the time
  comes.** No cascade step scrubs a deleted user's uid from ANOTHER owner's recipe —
  `deleteRecipes` is own-scoped, and the `memberPermissions.${uid}` sweeps target top-level
  collections, not `users/{other}/recipes/{id}.socialData`. So a foreign uid already survives
  erasure there, and `grants` now holds a second copy in the same document, same audience, no new
  collection or reader. When that pre-existing gap is closed, the scrub must drop `grants` in the
  SAME `update()` — the repo's own "one fact, two spellings" rule.
- The three copies of the (memberIds, groupIds) → tokens loop agree today. The
  `categoryIds` write beside them did NOT: two sites merged the raw argument while
  `mergeCategoryIds` derives from the grants actually written, and they diverged on a
  reachable input (a group whose roster is only the sharer). Fixed 2026-08-05 at both
  sites. Pinning lagged the fix by one commit: the re-share site was pinned
  immediately, the CREATE site — the ordinary path, since a first-time group share of
  a personal recipe never reaches the re-share branch — shipped unpinned, and a
  whole-range reviewer measured that mutant leaving 162 tests green. Both are pinned
  now. The tokens-loop collapse is still owed. Collapsing them into
  `RecipeShareGrants` is right and is its own change, not a fix round for a failed gate.
- The group-share success snackbar reports "0 recept delade" — `clearSelections()` runs before the
  count is read. Pre-existing and unrelated to provenance.
- `FirebaseRecipeRepository.addCollaborator` / `removeCollaborator` are not on the
  `RecipeRepository` interface and have ZERO callers in `lib/`. They were brought in line with the
  invariant anyway, because a writer that ignores it is how the next caller reintroduces the
  split — but the better end state is deleting them, and a test would only pin dead code and make
  that harder. Ticket the deletion. **`RecipeFactory.convertToCollaborative` belongs to the same
  ticket:** it builds members from `initialMembers` with no way to supply grants, and likewise has
  zero `lib/` callers. Its two siblings (`createCollaborative`, `Recipe.collaborative`) are safe
  because the one live caller passes an empty member map and sets members and grants together in
  the same `copyWith`.

**Not done, stated rather than implied.** The panel renders one row per group, as before, but
without a member count ("Familjen (4 personer)" in the plan). Cosmetic, and the count is not
available where the row is built.

## Column ordering for on-device OCR — measured and declined (2026-08-07)

**Decision: do not build it.** Step 8 of the layout plan proposed sorting a photographed
page's lines into reading order (left column fully, then right) before splitting. The plan
already flagged it as the one part of that work that could regress a path already working,
and guessed it might prove unnecessary because ML Kit groups lines into `TextBlock`s.

**Every figure below is a PROXY.** The stored geometry is `layout-winocr.json` — Windows'
offline recognizer, chosen because it runs on a dev machine — so these numbers describe
that engine's line ordering, not ML Kit's. `corpus_paths.dart` says as much where the file
is named, and step 6b's record carries the same label.

That matters for the plan's actual hypothesis, which this does NOT settle: ⑦ guessed ML
Kit's `TextBlock` grouping might already emit a two-column spread column-wise, and
`device_text_recognizer_mlkit.dart` really does flatten blocks in order. **ML Kit's
ordering remains unmeasured** — it needs a device, which is the plan's own open question
#1. The decision below does not rest on it.

**Interleaving is real in the proxy.** Over the 250 stored captures, 208 pages carry at
least 8 lines, 134 of those are two-column by a widest-gutter test, and **49 of the 134
(37 %) come out of capture interleaved**. So for at least one real recognizer, reading
order is not free.

**Fixing it does not pay.** A sorter that splits at the widest horizontal gap and emits
each column top-to-bottom (identity when no clear gutter is found) reorders **116 of the
181 verified pages — 64 %**, and scores:

| arm | right block count | recipes never emitted |
|---|---|---|
| text rules, no geometry | 131/181 (72 %) | 47 |
| layout, as it ships | 138/181 (76 %) | 39 |
| layout + column sort | 139/181 (77 %) | 39 |

**Stale as of 2026-08-08, in the row labelled "as it ships".** `--layout` replays an
UNCROPPED pipeline, and since BUT-1816 the adapter edge-crops before the string is taken, so
the cropped replay scores 139/181 where that row says 138. All three rows share the
crop-blind caveat, so the comparison between them is EXPECTED to survive — but the sorter
arm was not re-run under cropping, so that is an expectation, not a result. Still a PROXY
either way: nothing here says what the phone does. `corpus_split_eval.dart --edge-crop`
prints the cropped pair.

Five pages fixed, four broken. One page net, which is noise — bought by changing the text
of two pages in every three. Only 48 of the 181 are multi-recipe, so at least 68
single-recipe pages were reordered: the sorter necessarily touches the population the
whole plan was gated on not regressing.

**And if ML Kit turns out to order columns correctly, the case is weaker still**, not
stronger: the benefit measured here would shrink toward zero while the risk of reordering
a page that was already right remains.

**A second probe, not part of the plan, fails too.** Deskewing was proposed here rather
than by the plan's ⑦, and an earlier comment wrongly called it step 8's real fix. The
residual error on the motivating page is that an
axis-aligned box around a TILTED word grows with the word's width. Fitting each line's
word heights against their widths and taking the intercept — the width-free estimate —
scores 136/181 with 42 recipes lost, 0 pages fixed and 2 broken. Worse. Within one line
the longest/shortest spread is usually negligible (median 1.02 over 6,280 samples), so the
fit is mostly noise. Reading the numbers rather than measuring: what would constrain such
a fit is the tail of wide-spread lines, and the motivating page's heading is one — but that
is an inference from a single page, not a result, and whether a different estimator could
exploit it is untested.

**What this leaves standing.** The corpus page the feature was designed against
(`blandat-svart/PXL_20260803_204246157`) still yields one heading instead of two, and
there is no known cheap correction. That is recorded as a passing test in
`heading_detector_test.dart` — a known miss with its measured cause — rather than tidied
away or tuned around by loosening `titleSizeSpread`, which was separately measured to cost
a working page.

**How to re-derive this**, since both probes were throwaway and are gone. Baseline:
`dart run tools/corpus_split_eval.dart --layout`, which scores the shipped splitter over
`layout-winocr.json` and prints both arms. For the sorter and the deskew fit, rebuild them
against the same captures — a page counts as two-column when the widest gap between line
lefts exceeds 18 % of the page's **widest ink extent** (`max(line.box.right)`) and both
sides hold at least four lines, and note that this same heuristic defines the 134 AND
drives the sorter, so the two stand or fall together.

**The denominator is load-bearing and this entry got it wrong once**, on 2026-08-07, in the
sentence above. Re-derived on 2026-08-08 over the same 250 captures, twice and by two
independent implementations that agreed to the unit: 208 pages carry >= 8 lines under both
denominators, but the ink extent yields **134** two-column pages and **49** interleaved —
reproducing the figures above exactly — while the DECLARED page width
(`PageLayout.imageWidth`, the `width` key in the capture) yields **124** and **45**. Median
ink extent is ~0.91 of the declared width over those 208 pages, which walks ten of them
across the bar. A session following the wrong denominator would conclude this entry's
numbers are fabricated; matching to the unit is what identifies which probe was really run.

Related trap, but **not** a blocker on the device measurement this entry asks for: if you
re-derive against `PageLayout.imageWidth` instead, note it defaults to 0 (`text_layout.dart`)
and `MlKitTextRecognizer.toPageLayout` never fills it, so on a phone the ratio degenerates
silently — `Infinity` for any non-zero gap, `NaN` for a zero gap, no exception and no empty
result to notice. The ink extent has no such problem, but not for the reason it looks like:
it is a LINE box, which a device fills from ML Kit's own line rect
(`device_text_recognizer_mlkit.dart`) while a replay derives it from the word union
(`OcrLine.fromJson`) — two different mechanisms, both non-zero, so the ratio holds on a
phone either way. They are not guaranteed byte-equal, so do not compare a device figure
against a replay figure at the unit.

Re-open only with a new measurement, not a new argument — and the measurement worth having
is ML Kit's block ordering on a device, which nothing here supplies.

---

## A single surviving layout block does NOT get to stand — measured and declined (2026-08-08)

**Verdict.** `MultiRecipeSplitter._splitByLayout` keeps its closing
`if (blocks.length < 2) return null`. Accepting one block was measured, is safe within a
narrow bound, and buys four tokens across the whole corpus. BUT-1816.

**What prompted it.** Malin photographed a cookbook page and the import carried the NEXT
recipe's heading: *"rubriken identifieras som tillhörande ett nytt recept och plockas bort
från importen."* The obvious reading — the detector misses it — is wrong. The layout path
finds that heading, opens a block on it, discards the block for being under
`_minLayoutBlockChars`, and then throws its own correct answer away because only one block
survived. The text rules take over and put the heading back. So the defect is real and the
diagnosis in the ticket was not.

**Measured** (mutation probe on that one line, `dart run tools/corpus_split_eval.dart
--layout` for the block counts and `--edge-crop` for the tokens):

| discard bound | single pages | spreads | recipes never emitted | pages broken |
|---|---|---|---|---|
| today (>= 2 blocks required) | 122/133 | 16/48 | 39 | 0 |
| one block accepted, discard < 40 / 80 / 120 | 122/133 | 16/48 | 39 | 0 |
| one block accepted, discard < 200 (the live budget) | 122/133 | **15/48** | **40** | **1** |

Those block counts come from `--layout`, and the token pair below them is the `--edge-crop`
arm's BEFORE column — both replay an UNCROPPED pipeline, the same caveat the older entry's
table carries since 2026-08-08. The shipped, cropped baseline is 91.54 % recall and 66.64 %
precision; a re-deriver reading the AFTER column will find neither number quoted here. The
comparison stands because every row shares the caveat.

So it is safe only if the discard budget is tightened to ~120 characters at the same time —
at the live 200 it costs a spread and a recipe. And at any safe bound it is worth nothing:
gold-token recall unchanged at 91.56 %, precision 66.26 -> 66.27 %, **four tokens across 181
pages**. The corpus simply does not hold the case in measurable quantity.

**PROXY figures** — the geometry is `layout-winocr.json` (Windows' offline recognizer), not
ML Kit, exactly as everything else on this path.

**How to re-derive this.** Back up `multi_recipe_splitter.dart`, replace
`if (blocks.length < 2) return null;` with
`if (blocks.length < 1) return null;` plus
`if (blocks.length < 2 && discarded >= N) return null;`, run both eval arms, restore, and
verify the file is byte-identical. Sweep N over 40/80/120/200 — the cliff is between 120 and
200, and it is the discard budget that moves it, not the block rule.

**Why the ticket still shipped something.** Its OTHER half — cropping the neighbouring
column a phone photo catches at the frame's edge — measured positive and was built
(`lib/services/ocr/edge_crop.dart`). Do not read this entry as declining BUT-1816; it
declines one of its two halves.

**But do not read it as "Malin's import is fixed" either.** The crop runs on every tier-0
recognition and only REACHES an import on the geometry arm: with `enable_layout_recipe_split`
off — the code default — `OCRExtractionService` ships `providerText`, which is uncropped and
has no geometry to crop against. So the built half is dark by default until that flag flips,
by construction rather than by oversight.

**CORRECTED the same day, 2026-08-08.** This entry originally closed on "re-open only with a
corpus that contains the case". The corpus DOES contain it, and the corpus is Malin's own
Pixel photos (`PXL_*.jpg`, thumb and cushion visible in frame) rather than the scans an
earlier draft called them — a claim that was never checked against the images and was simply
wrong.

Measured on ALL 247 stored captures — a one-off probe, not the eval arms, which score only
the 181 pages that carry gold: **19 of 247 end their import on a next-recipe heading**
(`Inlagd sill`, `Mandelforell`, `Annas hurtbullar`, plus frame-cut titles like `Provensa`,
`Köttsa/l`). All 19 arrive because the layout path declined — but the gate this entry tested
is not the one that declines:

| why the layout path gave up on those 19 | pages |
|---|---|
| `flat.length < 2` — only the orphan title was detected | **14** |
| the discard budget was blown | 3 |
| only one block survived — **the gate measured above** | **2** |

So the verdict stands for the single-block rule and is worth what it says, but it covers 2 of
19 cases. The generalisation it invited — "the case is not there" — was false, and it would
have stopped the next session from looking.

**What the symptom actually needs is a TRIM, not a split** — and that is now BUILT.
`withoutOrphanTail` (`lib/services/import/layout/orphan_tail.dart`) cuts the page at its
last detected heading when under 120 characters follow it. `ImportManager` applies it
before `split` — **AMENDED 2026-08-12: through `withoutFrameNoise`
(`frame_trim.dart`) since that date, not by calling `withoutOrphanTail` itself, which now
has no production caller. The rule's DECISION (`orphanTailCutRow`) is the old function's
body gate for gate and still reads the untouched page, so every figure in this entry is
unmoved — that is precisely why this shape was chosen over swapping the two trims, which
would have changed this rule's input and silently un-measured it. Choosing the
restructure over the cheaper swap was MALIN'S CALL on 2026-08-12, taken with the swap
and its cost put to her explicitly; this paragraph is the tracked record of it, and
`frame_trim.dart` points here rather than at the gitignored plan snapshot.** So `MultiRecipeSplitter` keeps its "never hands back a single SHORTENED
block" contract untouched (it still drops furniture when it splits — a separate promise,
stated on `split`) and `corpus_split_eval.dart --trim` can still compare two columns.
Shipped: 10 pages trimmed, precision 66.64 -> 66.77 %, recall 91.54 -> 91.52 %, right
block counts unchanged at 139. `--trim` now prints WHICH ten pages, with the heading text
and the character count under it, so the list in `orphan_tail.dart` is verifiable by
command rather than by trust.

**The recall column is biased AGAINST this rule — BUT-1818, filed the same day.** The gold
records frame-cut half recipes as complete ones (>=12 of 242 verified entries, by a screen
that only inspects the last instruction and the title, so a floor). **SUPERSEDED by the
paragraph below:** hand grading against the photographs put it at 14 entries, of which 11
bias recall; the BUT-1847 re-grade of every verified entry put it at 23, of which 13 bias
recall. The `>=12` is the screen's number and is left here as the record of what was
known before the grading. **Two different instruments are involved and must not both be called
"the screen":** the `>=12` came from a screen that inspects only the last instruction and the
title (89 false positives on word shape); a separate terminal-punctuation screen, re-run over
the FINISHED grading, recovers 9 of the 23 with 0 false positives (13 if it also looks for an
explicit `...`). Either way "floor" was the right word twice over. Recall therefore scores
retained frame-cut debris as a hit, and the trim is penalised for removing exactly what it
exists to remove. Read `91.54 -> 91.52` as an UPPER BOUND on the content cost, and the 200
row's `-> 91.33 %` as the figure most exposed — **it was re-measured on de-biased gold in
BUT-1847 and is exposed no longer: see the BUT-1847 budget sweep below.** None of the
verdicts in this entry rest on
that column: all 10 shipped tails and all 9 band tails were graded against the
PHOTOGRAPHS. Comparisons between two arms (column ordering, the single-block rule) scored
the same gold on both sides and survive; the ABSOLUTE percentages are softer than they look.

**BUT-1818 re-measured the recall column, and the trim's content cost is ZERO — BUT-1847
re-graded the gold behind it and the zero held.** The set now stands at **23 marked entries
on 20 pages: 13 `fragment` and 10 `tail`.** BUT-1818 graded 14 on 2026-08-09 from what a text
screen surfaced; BUT-1847 opened all 181 pages as images on 2026-08-19, **confirmed all 14
unchanged** and added nine — two `fragment` and seven `tail`. The two fragments are
`Annas fisks` (`blandat-svart/PXL_20260803_204323606/recipe-02` — the facing page's recipe
sliced lengthwise, its gold carrying a truncated title, 14 of 15 ingredient lines broken
mid-word and 21 of 24 instruction lines) and `Inlagd sill`, the borderline case priced at the
end of this entry. **How an entry is
graded, and the four things that are NOT a frame cut, now live in
`docs/testing/cookbook-corpus-gold-grading.md`** — the reason two gradings in a row undercounted
is that both read TEXT, and that file exists so a third does not.
The 2026-08-09 set was: 11 `fragment` (the whole entry is a frame-cut sliver of the next recipe — `Mästerkockens f`,
`Den gl`, `Enkla fisken`, `Kavling av mandelmassa`, `Mandelforell`, `Mixade vitaminer`,
`Dillstuvad potatis`, `Hasselbackspotatis`, `Sallad med vita bönor`, `Böngryta`,
`Soppa med vita bönor`) and 3 `tail` (a real recipe whose last line the frame took —
`Hembakad pasta`, `Madames saffransfisk`, `Lammstek`). `corpus_split_eval.dart --no-frame-cut`
drops the `fragment` ones — see the next paragraph for why never the `tail` ones. It is OFF
by default so every figure quoted elsewhere keeps reproducing.

The seven `tail`s BUT-1847 added are `Avocadosoppa`, `Provençalska kotletter`,
`Igelkottstårta`, `Potatis- och gurksallad`, `Grekisk bondsallad`,
`Transsylvansk pepparrotssallad` and `Grynigt potatismos med endivsallad`. **Five of them are a
different mechanism entirely** — not the camera frame but the BOOK's own page break, a recipe
that starts at the foot of one page and finishes on a page the photograph does not include
(four in `potatisratter`, plus `Igelkottstårta` at
`blandat-svart/PXL_20260803_204954922/recipe-02` — a tårt book photographed into the
`blandat-svart` slug, not a slug of its own; the other two are ordinary bottom-of-frame cuts). No screen aimed at broken words can see the page-break class — the gold ends on a clean
full stop — which is most of why the earlier count was low.

**Only the `fragment` entries are dropped, never the `tail` ones.** A `tail` gold is a real
recipe the page holds whose ending the capture took, so it is SHORT of tokens, not long —
dropping it removes no bias, only a page. BUT-1818's three were flat single-recipe pages, so an earlier
draft that dropped them moved the population 181 -> 178 and took one TRIMMED page (`Köttsa/l`)
with it; the conclusion survived but the comparison ran across two populations, which is not a
measurement. On a multi-recipe page it would be worse: a dropped `tail` lowers the expected count
while the recipe is still there, marking a CORRECT split as spurious.

Scoped to `fragment`, the two columns are ONE population — same 181 pages, same 10 trimmed:

| arm | biased gold | `--no-frame-cut` |
|---|---|---|
| trim recall | 91.54 -> 91.52 % | **91.64 -> 91.64 %** |
| trim precision | 66.64 -> 66.77 % | 65.83 -> 65.97 % |
| right block counts | 139 of 181 | **145 of 181** |

**Exactly zero, not a rounded 0.00** — the report carries raw integers: `15925 -> 15925 of
17378` gold tokens, against the biased run's `16121 -> 16118 of 17611`. A percentage pair
reading `X -> X` never proves zero on its own. Note also that the 13 are the recall-BIASING
subset; the other 10 (`tail`) bias nothing, and both numbers are floors rather than counts,
since an unfound fragment only makes the trim look worse.
(BUT-1818's own de-biased column read `91.59 -> 91.59 %`, `66.03 -> 66.18 %`, `144 of 181`,
`15974 -> 15974 of 17441` — two fragments fewer in the dropped set. The de-biased column moves
whenever the grading does, so never quote it without naming the grading it came from; the
BIASED column has not moved and still reproduces.)

So the 0.02 points were the biased gold, in full. **The block counts move 139 -> 145 as SEVEN pages
gained and ONE lost, not six clean gains** — an aggregate that hides a swap is the one thing this
tool exists to prevent, so `--trim --no-frame-cut` prints the per-page movement (`gold N -> M, blocks B`)
rather than leaving it to a probe — the table lives in the trim arm, so the flag alone does not
emit it. The seven are pages where the splitter emitted one block fewer
than the biased gold demanded: it correctly declined to make a recipe out of a sliver. The one
lost, `PXL_20260803_204205028`, is the opposite and the more useful case — the splitter emitted 3
blocks on a page holding 1 real recipe — and NOT one per sliver, which is what a block COUNT
tempts you to assume. Read out of the real splitter: block 1 is the recipe with the
`Dillstuvad potatis` sliver swallowed INSIDE it, block 2 is that recipe's own variant subsection
`Med mangold eller nässlor` opened as a second recipe, block 3 is the `Hasselbackspotatis` sliver.
One sliver opens nothing, the false split is INSIDE a real recipe, and the biased gold had been
scoring all of it as RIGHT. (A first draft said "one per sliver", inferred from the count. A count
matching gold never tells you WHICH blocks came out.) So removing the bias
does not only stop punishing correct declines; it stops rewarding a real false split. TEN
pages carry a dropped fragment and only eight of them move: seven gained plus the one lost.
The other two are wrong under BOTH golds and move nothing — `PXL_20260803_204143402` (gold
5 -> 2, the most-biased page in the corpus) and `PXL_20260803_204345256` (gold 3 -> 2) — named
because seven plus one otherwise leaves two cases unaccounted for. **No page is ALL fragment**,
so `--no-frame-cut` never drops a page out of the population; that invariant is what makes the
two columns one population, and it is worth re-checking after any re-grade. The run prints how many entries
it dropped and writes a `-nofc` report file, so the two populations can never be confused after
the fact.

**The 200-budget row is no longer unre-measured, and it is the reason BUT-1847 existed
(2026-08-19).** The whole budget sweep, re-run on the re-graded gold with `--no-frame-cut` —
same 181 pages, same trimmed pages per budget, only the scored population differs:

| budget | pages | precision | recall | right block counts | gold tokens lost |
|---|---|---|---|---|---|
| 60 | 7 | 65.83 -> 65.87 % | 91.64 -> 91.64 % | 145, unchanged | **0** (15925 -> 15925) |
| **120 (shipped)** | **10** | 65.83 -> 65.97 % | 91.64 -> 91.64 % | 145, unchanged | **0** (15925 -> 15925) |
| 200 | 19 | 65.83 -> 66.27 % | 91.64 -> **91.59 %** | **144 — a page lost** | **9** (15925 -> 15916) |

**The shipped budget still costs exactly zero; the 200 budget does not.** Of the 36 gold
tokens it cost on biased gold (`16121 -> 16085 of 17611`), 27 were frame-cut debris and
**9 are real recipe text** — so the band's refusal, which had been argued from nine hand
readings, is now priced, and the two agree. The BIASED rows (`91.54 -> 91.33 %`, `139 -> 138`)
reproduce unchanged, as they must: `frameCut` scopes the population only under
`--no-frame-cut`. (The default arm does READ the field — it tallies the census it prints —
but nothing downstream of that tally touches a score.)

**That 9 rests on one borderline label, and the label is written down rather than assumed.**
Of the nine tails in the 120-200 band, TWO are themselves marked `fragment` — `Mixade
vitaminer` (166 chars) and `Inlagd sill` (159) — so cutting either costs nothing. They are the
same case seven characters apart: the next recipe's opening, taken by the bottom frame edge,
with no ingredient block and a line or two of method. The only thing that differs is that
`Inlagd sill`'s cut landed after a full stop, so its transcription READS finished. Labelling
from that would be the same text-shaped mistake this ticket exists to retire, so both are
`fragment` on the criterion in `docs/testing/cookbook-corpus-gold-grading.md`. **The label that
moves the row is `Inlagd sill` alone** — the one BUT-1847 decided; with it a `tail` the row
reads **23** tokens instead of 9, and that state was measured. `Mixade vitaminer` has been a
`fragment` since BUT-1818 (it is in the eleven listed above), so flipping BOTH is an unmeasured
state and would cost MORE than 23, a `tail` there re-entering the denominator on a page the 200
budget also cuts. Non-zero and a lost block count in every measured state, so the verdict does
not turn on the call, but the magnitude does. The claim
below that every tail in the band carries readable content is right about the ink on the page
and wrong about what the gold is worth, for those two.

**A zero-ingredient gold entry is NOT a defect signal** — `Fisk i ugn` and `Koka piggvar` are
complete recipes that genuinely carry no ingredient list, and the screen that reads only the last
instruction plus the title flags 89 false positives on word-shape alone (`deg`, `cm`, `bär`). The
14 above were each opened as an image, and so were all 242 verified entries in BUT-1847. Do
not re-derive this set from any text screen — a screen run over the FINISHED grading recovers
only 9 of the 23, or 13 if it also looks for an explicit `...`; the remaining ten are clean
prose that simply stops. Exactly ONE of the 13 fragments sits on a page the shipped budget
actually trims (`Mandelforell`), so the other twelve bias the recall LEVEL rather than the
trim's own delta. Procedure and rubric: `docs/testing/cookbook-corpus-gold-grading.md`.


**The gate on the 120-200 band closed.** That band was designed as a third outcome — show
the tail unticked in the picker so Malin could judge it — and the plan pre-committed to
reading the nine tails by hand first, with a sharp threshold: one tail that would lose real
content and the band stays off.

**CORRECTED 2026-08-09, and the correction is the more useful record.** The first reading
was done on 2026-08-08 from the bare TEXT and reported two "subheadings inside a recipe"
(`I stället för sås`, `Chokladkräm`). Both labels were wrong. Re-read against the
PHOTOGRAPHS the next day: `Chokladkräm` is a whole small recipe — title, two ingredients, a
parenthetical note, all of it on the page — so cutting it would delete a recipe outright;
`I stället för sås` is a new SECTION's display heading with its own paragraph and bullet
list under it. Neither is a subheading. The verdict survived; the reason did not.

The right reason is simpler and covers all nine rather than two: **every tail in the band
carries readable content under the heading** — a whole recipe (`Chokladkräm`), an intro
paragraph (`Annas hurtbullar`), the start of the next recipe (`Inlagd sill`,
`Mixade vitaminer`, `Hallonsmoothie`, plus frame-cut `Provensa`, `Pott`, `Indi`), or a tip
section with a list (`I stället för sås`). Below 120 characters the corpus holds only
frame-cut debris. The character budget is a PROXY for that distinction and nothing more; do
not re-derive it from the retracted "subheading" wording. So the band stays `none`, and the
UI half it existed for — `uncertainIndices` through the viewmodel to the picker, an ARB
string, a widget test — was never built rather than shipped dark and untriggerable.

**The same text-only reading also mis-graded the SHIPPED window, in Malin's favour and
against the feature.** It reported 8 of 10 correct, calling the two section headings
(`Olika fyllningar med vaniljkräm`, `Djupfrysning av tårtor`) in-recipe subheadings. Malin
pushed back on the report — "i dessa båda fall ser kapningen rätt ut för mig" — and she was
right. All ten were then opened as images: **10 of 10 are correct cuts**, and two of them
(`Sina ingredienser`, `Sina ingr`) are not from the cookbook at all but from the back-cover
blurb of a different book lying on the table behind it. The per-case record with the
photographs is `claude-reports/butlery/2026-08-09-klippet-fall-for-fall.html`.

**One behaviour deliberately left unpinned, with its failure mode recorded rather than
guessed.** `ImportManager` hands `split` the TRIMMED layout, and nothing at the unit,
wiring or corpus level fails if that is swapped for the stale one — the unit tests never
call the manager, the eval arm builds and passes its own trimmed pair and never calls
`autoParseMulti` at all — so it does not measure that pairing either — and the wiring spy sees
only text. Measured 2026-08-08: with the stale layout, `matchesLineCountOf` refuses the
mismatched pair and `split` returns byte-identically to a run with no geometry at all. So
the whole effect is that the layout path goes DARK on exactly the pages the trim fires on
— silent, but fail-safe: the output degrades to today's shipped text-rule behaviour and
nothing new is lost. A fixture that would pin it exists (two headings whose blocks each
clear `_minLayoutBlockChars` and carry an instruction signal, plus the tail; the tell is
which row the SECOND block opens on, never the block count), and it was priced rather than
written. Write it if this ever stops being fail-safe.

**Re-open the band when the picker can MERGE two blocks (BUT-1817).** The whole reason a
wrong cut is expensive is that `BatchImportPreview` cannot rejoin what it was handed. Make
that undoable and this trade is a different one.

Re-open the single-block rule only with a new measurement of THAT gate.

## BUT-1819 — `sanitizeUrl` blanks a provenance sentence that merely CONTAINS `data:`

**Decision: accepted, and deliberately not fixed in this ticket. 2026-08-10.**

`HtmlSanitizer.sanitizeUrl` matches `javascript:`, `data:` and `vbscript:` as
**unanchored** substrings (`html_sanitizer.dart` :40-44). Turning the recipe
sanitizer on — which BUT-1819 did, after five months in which it silently never
ran — means a `sourceUrl` is blanked in full whenever those five characters
appear anywhere in it. `sourceUrl` is a PROVENANCE field for a dozen writers, so
the value being destroyed is often a Swedish sentence rather than a URL, and the
destruction is total, silent, and repeats on every subsequent write.

Why it stands:

- The plan Malin approved names this consequence explicitly and defers the fix.
  Anchoring the pattern edits `html_sanitizer.dart`, which is shared and has
  other callers, and it is a separate judgement about how aggressive URL
  blocking should be across the app — not a detail of this ticket.
- The probability is low. It needs the literal `data:` inside a free-text
  provenance value.
- The user-facing protection is the render guard, not this. Since BUT-1819 the
  recipe detail view draws a source as a link only when `isSafeExternalUrl`
  accepts it (http/https with a non-empty host), so a hostile value is inert on
  screen whether or not storage blanked it.

**The counter-argument, recorded because it is strong.** The security review of
2026-08-10 pointed out that `isSafeExternalUrl` is a positive allowlist that
strictly dominates this blocklist for the threat it was aimed at, so the
blocklist's only remaining NET effect is destroying provenance. Anchoring to
`^\s*(javascript|data|vbscript):` would keep 100 % of the scheme protection at
zero cost. That is a real improvement and it is written down here rather than
lost; it needs its own ticket, its own sweep of `sanitizeUrl`'s other callers,
and Malin's call — not a quiet widening of this commit.

**One neighbouring effect, recorded so it is a known gap rather than an assumed
one:** `sanitizeUrl` also runs `normalizeHomoglyphs`, so a `sourceUrl`
containing Cyrillic lookalikes is silently rewritten to a DIFFERENT url rather
than blanked. Near-zero probability for Swedish provenance text, and it is not
what this entry decides — but do not read the entry as covering it.

Pinned by `test/unit/repositories/firebase_recipe_repository_sanitize_test.dart`
(`a sentence CONTAINING data: is blanked`), which also carries a discriminator
fixture proving a bare colon is harmless, so a future reader cannot mistake the
rule for "any colon blanks the field". BUT-1819, 2026-08-10

**SUPERSEDED 2026-09-15 — the counter-argument above is built.** `sanitizeUrl` first builds
the value it returns (null bytes removed, trimmed, homoglyphs folded), then tests ONE anchored
pattern, `^[\x00-\x20]*(?:javascript|data|vbscript):` (case-insensitive), against that value
with tab/CR/LF removed, and returns `''` on a match. A value that merely CONTAINS `data:`
keeps its provenance.
Retired verbatim: "`HtmlSanitizer.sanitizeUrl` matches `javascript:`, `data:` and `vbscript:` as"
Retired verbatim: "**unanchored** substrings (`html_sanitizer.dart` :40-44). Turning the recipe"
Retired verbatim: "Decision: accepted, and deliberately not fixed in this ticket. 2026-08-10."
Retired verbatim: "(`a sentence CONTAINING data: is blanked`), which also carries a discriminator"
— that test is now `a sentence CONTAINING data: keeps its provenance — only a leading scheme blanks`.
**Malin's explicit call, 2026-09-14**, taken over the literal `^\s*(javascript|data|vbscript):` the
counter-argument proposed. She was shown that the literal pattern lets a dangerous scheme
through behind a leading control character or null byte — which the unanchored pattern had
blocked — and that the markdown share export (`share_service.dart`) turns `sourceUrl` into a
link with no scheme check of its own. **What she was NOT shown:** a measurement of how many
stored `sourceUrl` values carry `data:` mid-sentence.
The homoglyph-rewrite paragraph above is unchanged. The discriminator fixture stays in
`firebase_recipe_repository_sanitize_test.dart`; the anchoring is pinned by the
`sanitizeUrl - scheme anchoring` group in `html_sanitizer_test.dart`.

**AMENDED 2026-09-15 — the markdown export premise.** `ShareService.formatRecipeMarkdown`
writes `sourceUrl` as a link only when `isSafeExternalUrl` accepts it, and backslash-escapes
`\`, `[`, `]`, `<` and `>` in the title, description, meal type, ingredients and instructions;
tag ids are written in code spans with backticks and line breaks removed. It is reached only through
`shareRecipeWithFormat`, `getFormattedRecipe` and `copyRecipe`, none of which is called from
`lib/` outside `share_service.dart`; the app's share button calls `shareRecipe`, which writes
plain text. Retired verbatim: "blocked — and that the markdown share export (`share_service.dart`) turns `sourceUrl` into a"
Malin was told the path is unreachable on 2026-09-15 and chose to ship the escaping anyway.
The anchoring decision above was not re-asked. Pinned by `Recipe Formatting - Markdown link safety`
in `test/unit/services/share_service_test.dart`.

## Messaging — the conversation roster (2026-08-12)

> **SUPERSEDED IN PART, 2026-08-22 (BUT-1831).** The section below describes
> `MessageMutationModule`'s fabricate-a-conversation fallback in the PRESENT tense and
> counts two of its Dart tests as pinning an invariant. **That branch and those two tests
> are deleted.** The fallback's write is refused by `firestore.rules` on both horns as the
> rules stand today — update deny-lists the re-stamped `createdAt`, create requires
> `metadata.creatorId == request.auth.uid`. Read every sentence below about "the module
> falls through to its fallback" as history.
>
> **What still stands, unchanged:** the create rule's behaviour on `metadata: null`, and
> test C7B that pins it. What changed is only WHO sends that shape. It is no longer sent
> deliberately by our own client — but it is not unreachable either: a `merge: true` set is
> a CREATE when the document is absent, so a merge-set carrying a null metadata still
> arrives at that limb. It fails closed.
>
> **What is NO LONGER pinned where this section says.** The claim "the invariant is
> THREE-sided, and all three sides are pinned as of this commit" is now false as written.
> Side 1 (the rule denies `metadata: null`) is still C7B, and C6B covers the key being
> absent. Side 2 (the fallback records no `creatorId`) has no subject any more — there is
> no caller constructing a creator-less conversation on that path, so there is nothing left
> to assert. Side 3 (`ConversationDto.toFirestore` emits the KEY even when the value is
> null) lives in `conversation_dto_test.dart`, untouched by this ticket — what changed is
> that the duplicate in `message_mutation_module_test.dart` was deleted. It sits there as a
> control line inside the BUT-1838 test, so it survives only while nobody trims that control.
>
> **The BUT-1830 squat this section describes is separately stale**, and not by this
> ticket: `directIdBinds` (BUT-1838) requires `participantIds.size() == 2` and an id
> derived from the pair, so the one-participant create at a known group id described below
> is refused. `firestore.rules` says so at that limb. Left in place rather than rewritten,
> per the rule that a decision record is superseded and not deleted.


### The bootstrap branch, and why it cannot just be tightened

`conversations/{conversationId}/participants/{participantId}` had **no `match` block at
all** until 2026-08-12. It fell to the terminal default-deny, which meant
`ConversationParticipantModule.addParticipants` — reached on every group and direct
conversation creation — was denied. LOUDLY, unlike the other four: `addParticipants` has no
local catch, so `batch.commit()` throws up through `createGroupConversation`. That is what
made it the priority of the five `hasOnly`/missing-rule drifts found after the three-week
recipe-save outage — the others were swallowed and merely stopped working.

The obvious rule (`get()` the conversation and check `participantIds`) denies GROUP creation
permanently. `FirebaseMessagingRepository` mixes in `UserScopedFirebaseRepository`, so the
group document is written under `users/{uid}/conversations/{id}`, while the roster goes to
the TOP-LEVEL path — whose parent only materialises when the first message is sent
(BUT-1795). So the shipped rule is `attested || unclaimed`:

    allow read: if isAuthenticated()
      && (parentNames(request.auth.uid)
          || (parentDoc() == null && exists(<own row>)));

`rosterUnclaimed()` additionally excludes `^direct_.*` ids, because a direct id is
guessable from two uids that are readable in `public_profiles`.

### Residual (a): pre-seat

An unattested user who knows a never-chatted group's id can seat a row, and then read the
roster. Pinned by test **P3B**, which is written to PASS — it is the honest record of the
cost, not a hidden hole. If P3B ever starts failing, the bootstrap was removed and group
creation should be re-checked before celebrating.

**A third actor on the same branch, recorded separately because the two lists above do not
reach them.** Between group creation and the first REAL message, every legitimately seated
member can LIST the roster through the unclaimed fallback — including a minor added by a
non-friend who has not been evicted yet. `enforceGroupMinorMembership` is an
`onDocumentCreated` trigger on the TOP-LEVEL `conversations/{id}` document, and that document
does not exist until the first real message: group creation writes only the user-scoped copy,
and the system message `createGroupConversation` sends immediately after is refused twice over: the client's own participant check
rejects `isParticipant('system')` before any write, and the messages create rule would deny it
anyway (`senderId == request.auth.uid` against `Message.system`'s literal `"system"` — already documented at `conversation_mutation_module.dart:226`). So the
child-safety cut cannot fire during that window, and the roster it would have cleaned is
readable to everyone in it.

**And the window is closed by the CREATOR, not by "someone" — but not for the reason it first
appears, and the real reason is fragile.** The first version of this paragraph said a
non-creator's send is "refused before any write" and that the create conjunct
`metadata.creatorId == request.auth.uid` denies it. Neither is what happens.

`readConversation` is the user-scoped `read`, which RETURNS NULL on a missing document rather
than throwing, so the `ResourceNotFoundException` never fires — a non-creator has no
`users/{uid}/conversations/{id}` copy, and nothing refuses before the write. The module falls
through to its fallback, builds `Conversation(participantIds: [senderId], isGroup: false)` with
no metadata, and stages a top-level create. `ConversationDto.toFirestore` emits
`'metadata': conversation.metadata` UNCONDITIONALLY, so the payload carries `metadata: null`,
and the create rule evaluates `!('creatorId' in request.resource.data.metadata)` against null —
an `in` on a null is a CEL EVALUATION ERROR, which denies. The named equality conjunct is never
reached.

**So the barrier is an evaluation error, and the UPDATE rule thirty lines below answers the
same null-metadata question the opposite way, with an `is map` ternary.** Harmonising the two
spellings "for consistency" is an obvious, well-intentioned edit and it would disarm the
child-safety trigger outright: the non-creator's create would land a top-level document with
`isGroup: false` AND a single participant, `enforceGroupMinorMembership` would return early on
it (both halves of its guard, not the flag alone — see below), and
`onDocumentCreated` cannot fire twice — so the cut would never run for that group at all, while
every other member's roster read would die because the parent now exists and names only the
sender. Pinned by test C7B, which is the only test in the suite that puts `metadata: null`
through the CREATE rule; mutation-proven — making the two rules agree reddens exactly it.

**The evaluation error is NOT a security bound, and this record must not be read as claiming
one.** It binds the app's own client, which sends `metadata: null`. It does not bind a tampered
one. Measured against the staged rules: any authenticated caller who knows a group's id can
create `conversations/{id}` with `{participantIds: [self], createdAt, isGroup: false,
metadata: {creatorId: self}}` — no null anywhere, the conjunct satisfied, **ALLOW**. That ends
the window degenerately and IRREVERSIBLY: the trigger returns early on it — that payload trips BOTH halves of its
guard (`isGroup: false` AND a single participant), so do not read the flag alone as sufficient
— and `onDocumentCreated` cannot fire twice, so the child-safety cut never runs for that group; the
real creator's later first message is now an UPDATE against `participantIds: [attacker]` and is
denied, so they cannot repair it; and every member loses roster read, because the parent now
exists and names nobody real. A member who wants the eviction never to run has a one-write way
to guarantee it.

That squat is PRE-EXISTING — the conversations create rule is not changed by this commit — and
is filed separately as **BUT-1830** (Urgent), which also warns against adding an explicit
`metadata is map` to the create rule alone: that removes the accidental barrier stopping our
own client while leaving the deliberate attack untouched. What is recorded here is only this: "only the creator can end the window"
is true of the honest client and false in general, and the thing standing between the two is an
error rather than a rule.

**The invariant is THREE-sided, and all three sides are pinned as of this commit.** C7B proves
the rule denies `metadata: null`. Two Dart assertions in
`message_mutation_module_test.dart` prove the writer keeps sending it: one that the fallback
records no `creatorId` (stamping one — an obvious, well-intentioned fix — makes the create land
and leaves C7B green), and one that `ConversationDto.toFirestore` emits the KEY even when null
(omitting it, the standard "don't write nulls" cleanup, satisfies the rule's
`!('metadata' in data)` disjunct and lands the create just as effectively). Each is
mutation-proven against exactly the edit it exists for, and `conversation_dto.dart` carries a
comment saying why that line is unconditional.

Whether a non-creator's first message SHOULD fail is a product question; today it is a failed
send, not a graceful refusal, and this record should not be read as endorsing it. So for a group whose creator stays silent, `enforceGroupMinorMembership` never fires
at all. In the threat model this trigger exists for, the non-friend adder IS the creator: in the
honest-client model described above — and only there, see the "NOT a security bound" paragraph
— they control whether the child-safety cut ever runs, and this block is what makes the roster
readable in the meantime. Pre-existing (BUT-1626/BUT-1795) but sharper than "until the first
message" suggests, and it should weigh on BUT-1795's priority.

This window is NEW with this block: the path was default-deny before, so a seated row granted
nothing. It is not a regression against a working state — group creation was throwing
outright until this sprint (D2) — but it is a real cost of turning the path on, and it is the
strongest single argument for landing BUT-1795, which removes it along with (a) and (b).

Bounded by the id: `Conversation.group` mints a UUIDv4 and `BaseFirebaseRepository.create`
writes `doc(getId(entity))`, so it is ~122 bits and client-generated. (An earlier version of
this record said "a 20-char Firestore auto-id". That was wrong about the mechanism; the
security conclusion was unchanged, but the sentence was corrected in three places.)

### Residual (b): orphan — and why the scoping does NOT close it

Firestore rules cannot distinguish "the parent has never been written" from "the parent was
deleted". Both are `parentDoc() == null`. So every deletion of a conversation re-opens the
permissive branch over its surviving roster rows, permanently. `allow delete` on the
conversation does not cascade, and the per-row delete rule admits only the row's own subject,
so the deleting client cannot clean up after itself.

The first version of the rule comment claimed the scoping "closes it, and closes the pre-seat
residual with it". It does neither; a five-minute emulator probe disproved both. That
sentence was written in the same edit that created the branch, which is the general hazard:
a claim about a control, authored by the person adding it, at the moment they are most
convinced.

Reachable deleters:

1. **`enforceGroupMinorMembership`** — when evicting non-friend-added minors leaves fewer
   than two members, it deletes the whole conversation. This was the sharp case: the evicted
   MINOR kept roster read on a group they had been removed from, and their own name and
   avatar stayed readable to it. **CLOSED in code, 2026-08-12.** The trigger now enumerates
   the roster with a bounded `.limit(MAX_ROSTER_ROWS + 1).get()` and deletes every row
   BEFORE deleting the parent — order matters, because the parent delete is the write that
   opens the branch. `tryClearRoster` REPORTS rather than throws (a throw inside a
   `retry:true` trigger is a loop); a false verdict makes the caller take the UPDATE branch
   instead, leaving the parent standing, which is what keeps the roster denied. Pinned at three levels, each
   mutation-proven and each proving something the others cannot. The integration suite pins
   the CLEANUP (remove the roster delete and the update and collapse branches redden, the
   keep path stays green) and the CALLER'S INVARIANT (neutralise the gate so the parent is
   deleted despite a false verdict, and the shell test alone reddens — that gate was
   invisible to every fixture until a test staged an unclearable roster, because every other
   fixture's roster clears). Fake-database unit tests pin the helper's READ- and
   DELETE-failure paths, which the emulator cannot reach at all: nothing there can make
   either fail, since the Admin SDK bypasses rules and deleting a missing document succeeds.
   (Its cap refusal is a different matter — the emulator reaches that one, and the shell
   test above is how the false verdict is staged.)
2. **`ConversationMutationModule.deleteConversation`**, from the conversations list view —
   **NOT closed**, tracked as BUT-1825.
3. **`account-deletion-cascade.ts:1185-1191`**, the GDPR erasure — it deletes any
   conversation with **two or fewer participants WHOLE** and never touches the roster.
   **NOT closed.** Two consequences neither the first version of this record nor BUT-1825
   named: a group that has shrunk to two members is deleted this way, so residual (a) is
   reachable without ever needing an unchatted group; and for a DIRECT conversation the
   `direct_` exclusion in `rosterUnclaimed()` blocks the WRITE but not the READ fallback, so
   the surviving partner keeps LIST over a roster still holding the erased user's
   `displayName` and `avatarUrl` — a live read immediately after an Art. 17 erasure, not
   merely stored residue. That is BUT-1822 seen from the other end.

**Consequence for the remedy:** BUT-1825's option 2 (widen the per-row delete rule so a
client can cascade) reaches deleter **2** only — the user's own delete from the conversations
list view, which is the one a client-side rule can see. Deleters **1 and 3** run server-side
under the Admin SDK, where rules do not apply. **Only BUT-1795 closes all three.**

(The numbering above is this section's own: 1 = `enforceGroupMinorMembership`, 2 = the client
delete, 3 = the GDPR cascade. `.claude/rules/accepted-deviations.md` lists the same three in a
different order and refers to them by description rather than number, deliberately — an index
copied between two differently-ordered lists is how this sentence was wrong on its first
writing. **`firestore.rules` numbers them too, in a THIRD order** — 1 client delete,
2 eviction CF, 3 cascade — so those are the two places that both use indices, and they are the
pair a copied number breaks. Never move a "deleter N" between documents; re-read the list you
are writing into.)

### Why this is accepted rather than fixed now

The alternative to the branch is landing BUT-1795 (write the group to the top-level path at
creation), after which the branch can be deleted outright and both residuals go with it.
Widening the roster `delete` rule so a client could cascade is more surface for a residual
that, in practice, shows a former group member the names and avatars of people they already
chatted with.

**Also worth knowing:** nothing in the app reads this path today — `getParticipants`,
`watchParticipants`, `isParticipant` and `updateLastRead` have no callers outside their
module. The read rule ships ahead of its reader. That is a fair argument for `allow read: if
false` until one exists, and it is recorded here rather than acted on.

### The zero-member shell

`tryClearRoster` refuses a roster larger than `MAX_ROSTER_ROWS` (5x the participant cap)
and returns false, whereupon the trigger takes the update branch instead of the delete
branch. When `remaining` is empty — every participant a minor, no `metadata.creatorId` —
that writes `participantIds: []`, and since every rule in the conversations block gates on
`uid in participantIds`, the document becomes permanently unreadable, unupdatable and
undeletable.

Accepted as the safest of three bad outcomes. **A later sweep must clear the roster BEFORE
deleting such a shell** — deleting it flips `parentDoc()` to null and re-opens
`rosterUnclaimed()` plus the own-row read fallback over every surviving row, including the
legitimate members and the evicted minor. The shell is safe only while it stands, so the
naive cleanup performs exactly the disclosure the shell was chosen to avoid. A live parent naming nobody makes the seeded
roster unreadable; deleting the conversation would re-open the bootstrap branch over those
rows; throwing would hand a `retry:true` trigger a deterministic error to loop on forever,
re-billing a ≤501-document roster read plus the ≤100-document participant fan-out each time. The cap exists precisely because rules
let any signed-in user write that path while the parent is absent, with no rate limit — so
an unbounded enumeration inside a retrying trigger was a real self-repeating bill, the same
one the `MAX_GROUP_PARTICIPANTS` guard beside it already refuses.

**AMENDED 2026-08-15 (BUT-1838) — everything above is the 2026-08-12 record, and three of
its present-tense claims are now false. The verdict and the cap are unchanged.**

1. **The caller moved.** This is written as the eviction trigger choosing between an update
   and a delete branch. BUT-1838 removed that collapse branch; `tryClearRoster` is now called
   from `deleteEmptyGroup` (`groups/remove-chat-group-member.ts`) and from `deleteMessages`
   and `deleteChatGroupMemberships` in the account cascade. None of them lives in the trigger.
2. **The branches it fears are gone.** `rosterUnclaimed()` and the own-row read fallback were
   both deleted. Deleting a shell no longer re-opens them — it makes the surviving rows
   UNREADABLE instead (every predicate that could surface a row reads through the parent).
   Not un-writable: the `(u1)` self-cursor update and `allow delete` are parent-free self
   checks, so the row's own subject could still stamp or delete it, and no client flow does.
   The ordering rule survives on the milder consequence: orphaning is still a one-way door.
3. **"The cap exists precisely because rules let any signed-in user write that path while the
   parent is absent" is the sentence this whole amendment exists to retire.** That hole is
   closed. `MAX_ROSTER_ROWS` stays load-bearing for the same three sources as its sibling
   `MAX_ROSTER_SWEEP_ROWS` — rows planted before BUT-1838 and still on disk (backfill closed
   unbuilt, BUT-1839); a tampered or non-standard Admin-SDK writer; and a bounded but LIVE
   attested client write. Do not cite the retired hole as the reason for a live control, and
   do not conclude from its removal that the control can go.

### Art. 17 — CLOSED 2026-08-13 (BUT-1822)

Account deletion erased `users/{uid}/conversation_memberships` and nothing erased the roster
row, which carries the deleted user's `displayName` and `avatarUrl`. Inert until 2026-08-12
(no rows could exist), live from then. Fixed in `deleteMessages`, in two legs, because the
scope note below made one leg insufficient:

1. the ≤2-participant branch now calls `tryClearRoster` BEFORE the parent delete and
   **abandons the delete** if it answers false, applying `buildGroupDepartureUpdate` to the
   surviving document instead. This is what protects the SURVIVING partner's row, whose
   `participantId` is not the erased uid and which no uid-keyed query can find. It is also
   the first path that can leave a `direct_` conversation standing with fewer than two
   participants — no client can leave a direct chat, because the departure callable takes a
   `groupId` and a direct conversation cannot be addressed at all, so no client has rendered
   that state before (it degrades: every "other participant" lookup in `conversation.dart`
   carries an `orElse`). For a DIRECT conversation the seeded-roster route is not reachable:
   only the two attested participants may write rows, `directIdBinds` pins `participantIds`
   to exactly two and the update rule denies any diff touching it, so such a roster holds at
   most TWO client-written rows and can never reach the refusal cap. For a DIRECT id this
   branch therefore means a transient read or delete failure, i.e. an outage. A LEGACY
   non-direct conversation is the other population it serves, and there source 1 (rows
   seeded before BUT-1838) can genuinely hit the cap — so a `gdprCompliant: false` here is
   not necessarily an outage.
   *(Corrected 2026-08-15. This clause used to cite `rosterUnclaimed()`, deleted by
   BUT-1838, and `authorizeDeparture` refusing direct chats — that function survived the
   ticket by moving to `groups/remove-chat-group-member.ts`, where it takes `{memberIds,
   adminIds}` and never sees a direct conversation. See the AMENDED block below.)*
   **That branch reports the step INCOMPLETE** (`deleteMessages` returns false →
   `failedCollections` → `gdprCompliant: false`). A `direct_` id is literally
   `direct_<erasedUid>_<survivorUid>`, so a conversation left standing keeps the erased
   user's identifier in its own document id, where no field-keyed probe can ever see it.
   The erasure is not done and the audit row must not say it is.
2. a `collectionGroup("participants").where("participantId","==",uid)` sweep, capped at
   `MAX_ROSTER_SWEEP_ROWS` (2000) and DECLINING rather than truncating above it, because a
   planted roster lets somebody else choose the size of a victim's erasure bill (BUT-1830). Both outcomes would be
   loud — the probe beside it is an uncapped `count()` — so declining is chosen for being
   strictly less erasure at the same alarm, not for being the only loud one. Its cost: a
   planted roster also blocks the sweep of the victim's LEGITIMATE rows, with no automatic
   retry (the auth user is gone), so recovery is a human running `admin/reset-user-data.ts`.

**AMENDED 2026-09-03 (BUT-1917/BUT-2010) — the recovery this entry names cannot currently
run. The cap and the decline are unchanged; only the sentence about what happens afterwards
is wrong.** `admin/reset-user-data.ts` aborts before it deletes anything: `tag_configs` sits
in both `COLLECTIONS_TO_DELETE` and `COLLECTIONS_TO_KEEP`, and `main()`'s overlap guard
`process.exit(1)`s ahead of Phase 1, in dry-run and live alike. Measured 2026-09-03 while
building BUT-1917's sibling cap; the overlap dates to `b9a95bd02` (2026-03-19), where the
KEEP entry was renamed into collision. Filed as BUT-2010, deliberately NOT fixed inside a
GDPR commit — repairing it revives a destructive whole-project reset that has been inert for
months, which is Malin's call.

The clause is left standing rather than struck, per this file's rule that a decision record is
superseded and never deleted. What it should say once BUT-2010 lands: recovery is a human with
the Admin SDK. Even repaired, that script is a whole-project clean slate (Phase 1 deletes every
auth user, Phase 3 wipes both storage prefixes), so it is a dev-reset tool rather than a
per-user remedy for one declined sweep. The equivalent clauses in
`account-deletion-cascade.ts` were struck in BUT-1917's commit.

**SUPERSEDED 2026-09-05 (BUT-2010) — the overlap is gone.** Malin chose to
fix it rather than delete it, once it emerged that this entry and `MAX_BLOCK_SWEEP_ROWS` name
it as the recovery for a declined Art. 17 sweep, i.e. an Art. 17 promise rather than dead code.
The `tag_configs` entry is out of `COLLECTIONS_TO_DELETE`, and
`scenario_resetScriptListsDoNotOverlap` now reddens if the two lists ever overlap again — the
guard worked for five and a half months and nothing watched it fire, which is what made this
silent.
One clause above is now false and is corrected here rather than in place: the equivalent
clauses in `account-deletion-cascade.ts` were NOT struck in BUT-1917's commit — that docstring names the script to this day and was amended,
not removed.
**What has NOT changed is the part that matters most.** This entry's own reading stands: even
repaired, the script is a whole-project clean slate (Phase 1 deletes every auth user), so it is
a dev-reset tool and not a per-user remedy for one declined sweep. The honest recovery for that
case is a human with the Admin SDK. And making it runnable exposed two dormant defects — its
header claimed to wipe all user data while collections with `firestore.rules` blocks sit in
neither list, and Phase 1 races the live `onUserDeleted` — so BUT-2028 now forbids running it
against real data until those are resolved. BUT-2010, 2026-09-05

**AMENDED 2026-09-05 (BUT-2028), same commit.** The prohibition above is enforced in code, not
in prose: `main()` exits 1 on a live run unless `--but-2028-acknowledged` is passed, ahead of
`initializeAdminApp()` and Phase 1, with `--dry-run` unaffected. Written because repairing the
overlap guard removed the only mechanism standing between `npm run reset-user-data` and a
hardcoded production project — the same shape as the guard it replaced, so
`scenario_resetScriptRefusesLiveRuns` watches this one. The recovery named in this entry is
therefore refused-unless-acknowledged rather than unavailable. BUT-2028, 2026-09-05

**SUPERSEDED 2026-09-06 (BUT-2028) — this entry's PROHIBITION ON LIVE RUNS is lifted, in both
places it is stated: the BUT-2010 block's closing sentence ("BUT-2028 now forbids running it
against real data until those are resolved") and the 2026-09-05 amendment above. Keyed on the
claim rather than on a position, because a supersession that points at "the paragraph above"
leaves the same claim standing wherever else it was written.** These symbols are gone:
`--but-2028-acknowledged`, the `exit 1`, and `scenario_resetScriptRefusesLiveRuns`. The
prohibition was temporary by construction — it existed only while the hazards BUT-2028
records stood open, and they are closed: every collection is now decided (delete / keep /
registered-untouched, with a two-source coverage guard), and the Phase-1 race is NARROWED and
DETECTED — not eliminated — by a kill switch the run sets and clears, **exercised in
production on 2026-09-06 in both directions** (flag set: `onUserDeleted` skipped and logged
`SKIPPED`; flag clear: the cleanup ran). A gen1 trigger has no bounded delivery time, so an
event can still arrive after the flag is cleared; Phase 4 prints `EXPIRED before the run
ended` when the suppression lapsed mid-wipe, and that run is raced.

The last barrier on a live run is now the typed `CONFIRMATION_PHRASE` in `main()`,
`!dryRun`-scoped and above the only `runPhases(` call, watched by
`scenario_resetScriptRequiresTheConfirmationPhrase` — which keeps the check that carried the
BUT-2010 lesson: no npm script may type the phrase for the operator. Note the one ordering
change: the old refusal sat above `initializeAdminApp()` and fired without credentials, while
the phrase prompt sits below it, so a credential failure now pre-empts the prompt. That fails
toward not running.

Still true, and the reason this entry exists: the script is a whole-project clean slate, never
a per-user remedy.

**Malin's instruction, 2026-09-06** — she was shown that the kill switch had been exercised
in production in both directions and said to lift the refusal. She was NOT shown the
alternative of keeping it until the Cloud Scheduler question (BUT-2036) is decided; that
option was never put to her, so reinstating the refusal on that ground is hers to take.
BUT-2028, 2026-09-06

**OPEN:** whether Cloud Scheduler must be paused for a live run. The weekly jobs delete and write in the same collections,
unaware a reset is running. BUT-2036, not a strike. BUT-2028, 2026-09-06

- **SUPERSEDED 2026-09-10 (BUT-2036): the run PAUSES Cloud Scheduler itself, and a run that
  cannot refuses before Phase 1.** Retired verbatim: `**OPEN:** whether Cloud Scheduler must be paused for a live run. The weekly jobs delete and write in the same collections,`
  Retired verbatim, from the paragraph above it: `alternative of keeping it until the Cloud Scheduler question (BUT-2036) is decided; that`
  — that ground no longer exists once the question is decided, so the sentence resting on it
  goes with the line it qualified.
  What the code does: `main()` enumerates every ENABLED job in the project through
  `admin/reset-scheduler-pause.ts` — every region, asked for at run time — writes the list to
  `ops/resets/{runId}.json` before touching anything, pauses them, and resumes them in the
  same `finally` that clears the kill switch and in the SIGINT/SIGTERM handler — registered
  before the first pause, because everything between that pause and the `try` is outside
  `finally`, and the kill-switch write lives there. That write is guarded too: a run that
  cannot set the flag resumes what it paused and refuses, rather than throwing past every
  release path. Only what the run paused is resumed. Phase 4 re-reads Cloud Scheduler rather than the resume step's own
  report; a job still paused makes the verdict NOT CLEAN and carries its
  `gcloud scheduler jobs resume` command. A dry run enumerates and prints, and pauses nothing.
  Why the regions are asked for rather than named: a dry run against butlery-app-1 on
  2026-09-10 listed 16 enabled jobs, and one of them — `firestore-weekly-export` — sits in
  europe-west3, not the europe-west1 every function in this repo is pinned to. A region
  constant would have missed it on the first real run. That output is attributed, not
  reproducible from this repo; it was a hand run committed nowhere.
  **Malin's explicit call, 2026-09-10**, over the alternative she was shown: write it down as
  an accepted risk on the ground that Phase 4 answers NOT CLEAN. She was also shown, and
  chose, the refusal on a failed pause rather than warn-and-continue, and was told the price:
  a live run is blocked until the operator holds `roles/cloudscheduler.admin`. No escape flag
  was built — the shape was removed from this same file on 2026-09-06.
  **What she was NOT shown**, stated because an attribution is a claim about a person no test
  can hold: no measurement of how often a scheduled job would actually land inside a wipe
  window (there is no live population to measure), and no measurement of how long a real wipe
  takes, which is what decides how wide that window is.
  Named residuals the pause cannot close: an execution already in flight when the pause lands
  runs to completion; a job a person paused by hand before the run stays paused after it;
  and the list is taken before the confirmation prompt while the pause happens after it
  (`listEnabledSchedulerJobs` above `promptUser`, `pauseJobs` below it), so a job enabled in
  that gap is in no list. The runbook's "Before a live run" carries them.
  Pinned by `scenario_resetScriptPausesAndResumesScheduler` (the wiring) and
  `src/__tests__/reset-scheduler-pause.test.ts` (the decisions, against a fake). Both
  mutation-probed. BUT-2036, 2026-09-10

**AMENDED 2026-08-15 (BUT-1838) — the cap's stated reason went stale one day after it was
written; the cap itself is unchanged and still must not be removed.**

This section, and four comments in the code, justified `MAX_ROSTER_SWEEP_ROWS` by the
bootstrap write branch. BUT-1838 deleted that branch on 2026-08-13 — a day after this was
written — and a whole-range integration review caught the code still citing it, including as
the reason for a control this document says must stay. Rewriting a control's rationale is how
the control gets removed later, so the replacement is stated precisely rather than loosely.

What BUT-1838 closed: the UNATTESTED branch, where anyone who guessed a conversation id could
seat rows under a parent that did not exist, on a path carrying no `rateLimitWrite`.

What still puts rows there, and therefore keeps the cap load-bearing:

1. **Rows seeded before BUT-1838 shipped.** Still on disk — the backfill (BUT-1839) was closed
   unbuilt by Malin on 2026-08-13 because the app is not live. Not hypothetical, just test data
   for now.
2. **A tampered or non-standard Admin-SDK writer.** Rules never see it.
3. **An ATTESTED client write — bounded, but live.** `attestedWriter()` (`firestore.rules`
   :1706-1708) requires the parent to name the writer AND the subject. A direct conversation
   `direct_A_B` names both, so A may write B's roster row with a `displayName` of A's
   choosing. A may also create that conversation: the create rule asks only for
   `directIdBinds`, two distinct uids and A's own presence — two adults need no friendship,
   because `passesMinorDmGate` fires only when the other party is a minor. The 10-second
   `rateLimitWrite('conversations', 10)` does NOT cap the rate: it reads
   `users/{uid}/rate_limits/conversations`, a bucket no writer in `lib/` ever stamps — the
   six that exist stamp `activity_events`, `comments`, `social_requests`, `messages`,
   `imports` and `friendSearchMigrated` — so `!exists(limitsPath)` is permanently true. The
   bucket is self-written (`firestore.rules`:522-524), so even a stamped one would not bind
   a tampered client. *(Corrected 2026-08-15: this clause previously credited that limiter,
   which understated the attacker and so understated the case for the cap.)* Against a
   CHOSEN victim this
   yields at most two rows per distinct peer account — `directIdBinds` accepts both
   orderings, so A may create `direct_A_V` and `direct_V_A`, each holding one such row — so
   it is unbounded only against your OWN uid. The write rule constrains a row's id SHAPE not
   at all: attestation requires only that the id APPEAR IN `participantIds`, which is itself
   never shape-validated. Both halves matter — dropping the second makes this bullet say an
   attested writer can seat rows at arbitrary ids, which contradicts leg 1 above.

**Frozen, and not up for simplification:** the DECLINE-rather-than-truncate behaviour and the
uncapped `count()` probe beside it. They are the Art. 17 completeness signal and do not depend
on which of the three sources is live. Raised by the Privacy/DPO seat on the 2026-08-15 panel,
which asked for exactly this sentence so that a future "the threat is gone, let's simplify"
edit cannot quietly weaken an erasure alarm this change never touched.

**Also restated, because it reads like the same fact and is not:** orphaning is still a one-way
door. Every predicate that could SURFACE a row reads through the parent, so deleting a
conversation leaves its surviving rows unreadable forever. It does NOT make them un-writable: the `(u1)` self-cursor update branch
and `allow delete` are parent-free self checks (`firestore.rules`:1860-1862, :1873-1874), so
the row's own subject could still stamp or delete it, and no client flow does. Measured with a
throwaway probe against the live rules, orphaned row acting as its own subject: READ denied,
UPDATE allowed, DELETE allowed. The verdict and the ordering are unaffected — but do not lean
an Art. 17 argument on "un-deletable", which is the sentence this note exists to stop.
Before BUT-1838
that write was worse — it re-opened the bootstrap branch over those rows — but the ordering in
leg 1 (clear the roster first, abandon the parent delete if that fails) is unchanged, because
the milder consequence is still bad.

The phrase "not a live client write path" appears at none of the amended sites, on the Security
Architect's condition: it is the sentence a future reader would cite to remove the cap.

Erasure of the user's OWN `conversation_memberships` rows is untouched by all of this and
already happens in `deleteUserSubcollections` — noted because the same change set stopped
READING that collection, and a later reader should not mistake that for an erasure change.

A third thing changed for the same reason. `tryClearRoster`'s three error logs, and the
new "conversation left standing" warning, HASH a `direct_` conversation id
(`logSafeConversationId`). The helper's code did not change; its key space did — until
BUT-1822 its only caller was a group-only trigger with UUIDv4 ids, and a direct id is two
raw uids in a sink that outlives the account.

`probeResidualData` gained the matching collection-group leg — it could not see this class
at all before, so it certified every such erasure clean. It fails CLOSED while the new
index builds (FAILED_PRECONDITION counts as residual, a false alarm rather than a false
all-clear). Index: a `fieldOverrides` entry on `participants`/`participantId`, both query
scopes, deployed to READY before the function.

**Still open:** the fix is forward-only. Rows orphaned by deletions that ran BEFORE this
shipped have no future deletion event to hang a sweep on, and case 1 of the three deleters
(a participant deleting the conversation from the UI) still orphans rows naming other
people.

The forward-looking half stays open under BUT-1825. The historical half does not: **Malin
closed the backfill (BUT-1839) unbuilt on 2026-08-13** — the app is not live and the project
holds development data only, so every row a pre-BUT-1822 deletion left behind belongs to a
test account. That is a fact about the DATA, not about the code, so it expires the day real
users exist; the ticket records what would have to be built and when to reopen it. Do not
read this entry as saying the roster is clean.

---

## BUT-1838 — group chat becomes a chat with a shared group (2026-08-13)

### The roster bootstrap branch is closed, and so is its twin on the read side

`conversations/{id}/participants` used to authorise a write as
`attestedWriter() || rosterUnclaimed()`, and a read as
`parentNames(uid) || (parentDoc() == null && you hold a row)`. Both permissive halves
existed for one reason: `createGroupConversation` wrote the conversation to
`users/{creatorUid}/conversations/{id}` while the roster went to the top-level path, so the
parent legitimately did not exist when the rows were written. Rules cannot distinguish "not
written yet" from "deleted", which is what made the branch reusable by an attacker and
permanent after any delete.

`createChatGroup` writes the group document, the top-level conversation and every roster row
in ONE Admin-SDK transaction. The parent therefore exists before any row does — for groups
and for directs — so attestation alone is sufficient and both branches are deleted.

Two things about this are easy to get wrong later:

1. **The read fallback was a SECOND, textually separate spelling of the same idea.** Deleting
   `rosterUnclaimed()` alone would have left the pre-seat residual (test P3B) alive through
   the read rule. They went in the same edit.
2. **The remaining write rule is NARROWER than "attested".** It is
   `attestedWriter() && !('groupId' in parentDoc().data)`. Without the second conjunct any
   attested group member could `set()` a peer's roster row directly, bypassing
   `addChatGroupMembers` and therefore the minor-membership gate, while also choosing what
   that peer is called in a roster the whole group reads.

Test P3B flips from ALLOW to DENY. That flip is the intended signal of this change; a future
session finding it red should not restore the branch.

### A client can no longer create a group conversation at all

The `conversations` create rule now requires a `direct_` id bound to its own two participants
(`directIdBinds`, both orderings), a de-duplicated participant list of at least two, the
caller in it, and `metadata.creatorId` PRESENT and equal to the caller. Group conversations
are created only by `createChatGroup` under the Admin SDK.

This closes BUT-1830 rather than bounding it: the squat it recorded — one write at a known
group id that permanently disarmed the child-safety trigger and bricked the group with no
recovery — has no reachable payload left.

`metadata: null` on create still denies (test C7B). **A warning that used to sit here is now
false and was corrected the same day.** The old conjunct was
`!('metadata' in d) || !('creatorId' in d.metadata) || … == uid`, whose `||` hatches allowed an
absent creator, so only a CEL evaluation error stood in the way — hence the standing
instruction never to harmonise it with the update rule's `is map` ternary. Against the new bare
equality that is untrue: a ternary resolving to null still fails `null == uid`. The
`firestore-rules-tester` gate found it by running the forbidden edit as a mutation probe and
watching NOTHING redden. The behaviour is stronger than the accident it replaced; do not
re-introduce the `||` hatches to restore the old asymmetry.

### The minor gate moved from a trigger to the invite path — and the residual is decided

`enforceGroupMinorMembership` was an `onDocumentCreated` trigger on `conversations/{id}`: it
judged the participant list in the instant the chat was born and never ran again, so anyone
added later had been checked by nobody. There was no "was invited" moment to move it to,
because the chat WAS the list.

`chat_groups` supplies that moment. `groups/minor-membership-gate.ts` is now the single
policy, asked BEFORE every membership write by all three callables, and asked again after the
fact by the same trigger — repointed to `onDocumentWritten("chat_groups/{groupId}")` and kept
as belt-and-braces on a child-safety control. Because membership records `memberAddedBy`, the
backstop judges each member against whoever actually seated THEM; the old core could only ask
about the group's creator, which is the defect in one sentence.

**The residual, decided by Malin on 2026-08-13:** the gate checks the INVITER, not everyone
present. A minor invited by a friend can be messaged in that group by adults who are strangers
to them. She was shown the stricter alternative — every existing member must be a friend of
the minor — and its cost: a group containing a teenager becomes possible only when everyone
knows the teenager, and any later invite of a stranger is blocked while they remain. Trust and
Safety observed that both the DSA and app-store guidance are converging on who may CONTACT a
minor rather than who may ADD one, and still recommended shipping this and filing the stricter
variant separately. Do not widen it silently; do not narrow it back to "the creator".

### "A new member sees only from now on" is a rule, not a filter

Malin's decision 2: membership is live, but history before you joined is invisible to you.
The stamp is `conversations/{id}.memberSince.{uid}` — on the CONVERSATION, because that is the
document `firestore.rules` already gets to authorise a message read, so the cut-off costs
zero extra reads.

Two halves, and neither works alone:

* The `messages` READ rule refuses `sentAt < memberSince[uid]` for any conversation carrying a
  `groupId`, spelled `.get('memberSince', {}).get(uid, request.time)` — fail-closed twice, since
  indexing an absent key would be an evaluation error and the default denies everything.
* The `conversations` UPDATE rule adds `memberSince` and `groupId` to its deny-list. That rule
  is a DENY-list, not an allowlist, so without this any group member could rewrite their own
  stamp and read the backlog, or raise someone else's to hide history from them. **The first
  draft of this change shipped the read rule without the update rule and was caught in
  review.** If you add another server-owned field to a conversation, add it to that list in the
  same edit.

The client mirrors the rule as a `sentAt >=` query filter. That is not belt-and-braces: a
Firestore query returning even one document the rules refuse fails ENTIRELY, so a stale client
stamp shows an error rather than silently missing messages.

### Sending a message now requires being in the conversation

The `messages` create rule checked only that you were who you claimed to be, so any signed-in
user who knew a conversation id could inject messages into strangers' chats — unreadable to
them, but written. Direct ids are derivable from two uids and `public_profiles` is readable by
any signed-in user, so the id was never a secret. Fixed in the same change at Trust and
Safety's insistence. It costs one document read per message sent; checking the sender's own
roster row instead would cost the same read and bind the write to a mirror rather than to the
membership.

### Membership has exactly one writer

`groups/chat-group-writes.ts` is the only code permitted to write `memberIds`,
`participantIds`, `memberSince` or the roster's `joinedAt`. The same fact lives in three
documents because three readers need it and none can read the others (the group is the truth,
the conversation is what rules can see, the roster is what the client lists). Three copies is
the shape BUT-1798 and BUT-1732 both punished; the mitigation is not fewer readers but one
writer, one transaction, one computed `Timestamp`. The GDPR cascade imports that writer rather
than re-implementing removal, and `deleteMessages` skips any conversation with a `groupId` so
the two legs cannot race.

### Renaming a group is gated by ORDER, not by a rule on the visible name

`updateConversation` writes `chat_groups.name` first and lets it throw, then
`conversations.title`. That ordering IS the control, and it is worth stating
plainly because it is weaker than it looks: `firestore.rules` gates the group
write on `uid in adminIds`, but the conversations update rule has **no conjunct
on `title`** — any participant may change it. So a hand-rolled client that skips
the group write can rename what members SEE, while the group document and the
Art. 15 export keep the true name.

What holds today: the app's only rename path goes through this method, so the
server's refusal of the group write is what stops a non-admin before anything
visible changes. What does not hold: this is not a rules-level guarantee, and a
future caller reaching `MessagingService.updateGroupTitle` another way would walk
past it.

The same shape applies to DELETING a group conversation: `MessageDeletionModule`
refuses one carrying a `groupId` and the conversation list hides the delete tile
for one, but `firestore.rules` still permits any participant to delete the
document. Both are UX, not controls, and they close with the same kind of rules
change.

Recorded rather than fixed because the real close is a rules conjunct (`title` in
`affectedKeys()` on a `groupId` conversation ⇒ caller in `adminIds`), which is a
rules change with its own test surface and its own ticket. Raised by the
`firebase-backend-security` gate, 2026-08-14, on the grounds that a residual
living only in a code comment is not a decided deviation.

### `adminIds` is immutable, on purpose

Set at creation, denied by every rule and touched by no callable. Promoting or demoting an
admin is a feature that does not exist; when it is built it needs its own gated callable, not
a widened update rule. A widened update rule here is the same mistake as the
`metadata.creatorId` smuggling BUT-1788 had to close.

### GDPR

Erasure gained `deleteChatGroupMemberships`, with its matching `probeResidualData` leg in the
same edit (a leg without a probe is how an erasure becomes silently incomplete), a `createdBy`
re-homing to a surviving admin mirroring `deleteFamilyData`, and a capped sweep that DECLINES
rather than truncating.

Export: other members' `memberSince` is stripped and the requester's own kept — reasoned on
its own merits, following `perUserSettings` (dropped) rather than `lastReadTimestamps` (kept),
because when someone else joined is third-party behaviour. A `chat_groups` PROJECTION was
added for the one fact the conversation does not carry (who added YOU); never the raw
document, because a second copy of a redaction decision is how two sections drift.
**That redaction was chosen conservatively without asking Malin**; widening it to keep other
members' stamps is hers to decide.

## Pantry — the unit dropdown (2026-08-15)

### The unit dropdown keeps its eight units and widens per item (BUT-1858, 2026-08-15)

**Verdict: the pantry sheet offers the same eight units it always has, and a stored unit it
does not offer is added to the list for that one item.** Malin's explicit call, 2026-08-15.

**The defect.** The sheet clamped any stored unit outside `st, g, kg, ml, dl, l, tsk, msk` to
`st`, because `DropdownButtonFormField` asserts in its constructor, on every build, that
exactly one item matches its value — in debug the screen falls, in release the control renders
blank. `_submit` then wrote the clamped value unconditionally, so opening a row stored as
`1 knippe rosmarin`, changing nothing, and pressing Save silently rewrote it to `1 st`.

Off-list units are not hypothetical. The shopping-checkoff flow
(`ShoppingCheckoffPantryService.onItemCheckedOff` → `PantryService.addFromShoppingItem` →
`addFromText`) stores a shopping item's unit verbatim — `UnifiedShoppingItem.unit` is a
non-nullable free-text String, so neither fallback on the way down fires — and that text comes
from a plain input field or from parsed recipe units (`förp`, `påse`, `krm`, and `''` for an
amount-less line). The flow sits behind the `autoAddBoughtToPantry` opt-in, off by default but
shipped.

**Second-order cost, which is what made this worth fixing rather than documenting.** That same
flow dedups on name + exact unit. Once a `förp` row had been clamped to `st`, the next
check-off of the same item no longer matched it and created a duplicate pantry row instead of
aggregating.

**The two rejected alternatives**, both put to Malin with their costs:

1. *Adopt `UnitDefinitions.standaloneUnits` as the menu* (88 entries). No data loss, and it
   looks like the tidy answer — one list instead of two. Rejected because that set exists to
   RECOGNISE what a parser may find in a recipe: it holds `pers`, `personer`, `gallons`,
   `tablespoons`. A set you must recognise is not a set you should offer, and conflating the
   two questions would make the dropdown worse, not just longer.
2. *Keep the clamp for display, write back the original if untouched.* Smallest change, but
   it makes the screen disagree with storage — its own trap, and a harder one to see.

**What shipped.** `AddPantryItemSheet.unitOptions(storedUnit)` returns `(values, selected)`:
an off-list stored unit is prepended and selected, an on-list one leaves the list untouched,
and an EMPTY stored unit selects nothing — `PantryItem.copyWith(unit: null)` then preserves it
rather than inventing `st`. `_unit` became `String?` for that last case.

**The deliberate divergence from `RecipeFormState.mealTypeOptions`.** The two seams solve the
same bug class (BUT-1845) and are keyed
differently BY THEIR CALLERS. The two BODIES are identical apart from the vocabulary each
closes over, so one parameterised helper would serve — what differs is the ARGUMENT each caller
passes, and that is the part test 8 refuses. (They are not interchangeable as they stand:
swapping a call site would offer meal types in the unit dropdown.) Meal type is called with the
CURRENT selection, so its injected row disappears once you
pick something else; this one keys on the STORED unit, so the injected row stays on offer and
a mis-pick is undoable. Do not harmonise them. If a third copy of the seam appears, that is
the moment to extract one helper — not before.

**Pinned by:** `test/unit/views/pantry/pantry_unit_options_test.dart` (the widening rule, and
a literal assertion on the eight-entry vocabulary and its display order — the case whose red
message says WHY, though it is not the only one: half-applying alternative 1 also reddens the
off-list-prepend case and widget tests 7-8, because `knippe` is itself in `standaloneUnits`)
and `test/widget/views/pantry/add_pantry_item_sheet_test.dart` tests **1 and 7-10** (an off-list unit survives an untouched
save; the injected row survives a pick and can be chosen back; an empty unit is preserved; and
both add branches send the picked unit — test 1 for the ingredient path, test 10 for raw text.
Test 1 is the ingredient branch's ONLY guard; do not read the 7-10 range as
complete). Test 7 pins the widening and stays green under the
harmonisation mutant — test 8 is the one that catches it.

**Known and out of scope:** an empty unit renders a trailing space in the pantry list, at
`pantry_item_card.dart`'s `'${item.formattedQuantity} ${item.unit}'`. Filed as BUT-1863, and
that line carries a pointer back. It existed before, but this change makes it durable, because
opening and saving no longer normalises the unit away.

### An empty unit no longer leaves a trailing space — supersedes the BUT-1858 "Known and out of scope" paragraph (2026-10-21)

**Supersedes** the paragraph reading *"an empty unit renders a trailing space in the pantry list, at
`pantry_item_card.dart`'s `'${item.formattedQuantity} ${item.unit}'`. Filed as BUT-1863, and that
line carries a pointer back."* What the code does today: `pantry_item_card.dart` builds that string
with `.trim()` (`'${item.formattedQuantity} ${item.unit}'.trim()`), so an empty unit leaves no
trailing space, and the line carries no pointer comment. Closes BUT-2120.

## Pantry — Återställ the previous version (BUT-2140, 2026-10-08)

### An older version stays in the document after 30 days (Malin, 2026-10-08)

**Verdict: Malin's call, 2026-10-08.** An edit-sheet save writes `previous: {fields, at}` on
the pantry item in the same update. The sheet offers Återställ only while
`PantryPreviousVersion.isRestorableAt` holds (younger than `restoreWindow`, 30 days). After
that the version stays in the document, unshown, until the next edit-sheet save replaces it
or the item or the account is deleted, and until then it is in the Art. 15 pantry export.
Firestore TTL deletes whole documents, not fields. There is no nightly job.

### Återställ can use a local copy older than another device's save (2026-10-08)

`PantryViewModel` loads the pantry once and holds no live stream. `restorePrevious` swaps the
values in the `previous` of the item it holds, so after a save the same user made on another
device it writes back the version that copy carries, not the newer one. BUT-1683 shape.

### Shopping: the same rule for rows and removed rows (ADR-0024, 2026-10-08)

**Verdict: Malin's call, 2026-10-08.** A shopping row's `previous` older than 30 days is not
offered by "Återställ varor" and stays on the row until that row is written again or deleted. A
`recentlyRemoved` entry older than 30 days stays on the list until `RestorableRows.withRemoved`
runs again: on a shared list at its next online row write, on a personal list at its next
removal. Both are in the Art. 15 export meanwhile. There is no nightly job.

## Poll votes on non-poll messages, and the missing `memberSince` cut-off (BUT-1832, 2026-08-17)

**Decision (Malin, 2026-08-17): ship, fix separately, record it.**

### What the gap is

`match /messages/{messageId}/poll_votes/{voterId}` gates writes on `pollIsOpen()`:

```
pollMessage().data.get('metadata', {}).get('poll', {}).get('isClosed', false) == false
```

A nullable map has four states here and this chain gives three answers. Measured 2026-08-17,
and each row has its own green test in `functions/src/__tests__/poll-votes-rules.test.ts`:

| `metadata` | result | test |
| -- | -- | -- |
| absent | ALLOWS a vote | V10e |
| `null` | DENIES (CEL error on the second `.get`) | V10d |
| a map with no `poll` key | **ALLOWS a vote** | V10f |
| a real open poll | ALLOWS | V1 / V2 |

Row 3 is the live one. `Message.recipeShare`, `Message.menuShare`, `Message.shoppingListShare`
and the group system-message Cloud Function all write a metadata map with no `poll` key, so every
share card and every system row in every chat currently accepts a `poll_votes` row.

Eleven further shapes were swept during review; every one either falls inside row 3's class or
fails closed. Notably `isClosed: "true"` denies, so a tampered client cannot force the branch open
with a non-boolean.

### Why it ships

The harm bound Malin was shown, and decided on:

- the row carries only the caller's own uid — `isValidVote()` pins `data.voterId == voterId` and
  every write verb pins `request.auth.uid == voterId`;
- it is limited to three keys and at most 20 option ids;
- reading the tally is gated on conversation membership;
- `deletePollVotes` erases it by collection group at account deletion;
- no UI renders it.

And the counter-argument against fixing it here: this is a salvage of a batch that was already
held once, and a rules-semantics change inside a salvage is precisely how the preceding sprint
lost three tickets. The rule is new but the *shape* is not a regression this change introduced.

### The repair, and the trap in it

**Test `poll` for PRESENCE, not `metadata` for TYPE.** The obvious repair — the
`x is map ? ... : null` ternary BUT-1788 established for the conversations rule — does NOT close
row 3, because a map without the key is still a map. A repair written from the null case alone
would land, look finished, and leave the live case open.

Mutation-probed during review, all three through a copy (the rules file was never written):

| mutant | result |
| -- | -- |
| the owed repair (`is map && 'poll' in metadata && ...`) | 31/33 — reddens exactly V10e and V10f |
| `is map ? metadata : null` | 33/33 — the gap stays open, silently |
| `is map ? metadata : {}` | 32/33 — reddens V10d; flips null to ALLOW |

So the tests do not *force* the repair; they register which cases it has decided. That is stated
in their own comments rather than left to be discovered.

**Art. 15 / Art. 17 asymmetry to close in the same change:** the export probes only messages where
`metadata['poll'] is Map`, while the cascade erases by collection group regardless of parent shape.
A vote row planted on a share card is therefore erasable but not exportable. Cover both sides.

### The second entry: `inPollConversation()` is not full parity

The helper's own comment introduced it as "the same membership test the message read rule uses,
one document further out". The membership half is the same; the rest is not. BUT-1838's
`memberSince` history cut-off is **not** reproduced. Measured 2026-08-17 on a group whose
`memberSince` postdates the poll:

- late joiner reads the poll MESSAGE → **DENIED** (the cut-off)
- late joiner reads the poll_votes TALLY → **ALLOWED**
- late joiner CASTS a vote in it → **ALLOWED**

The write half is the part a read-focused reading misses; a future editor repairing "the read"
would have no reason to look at `create`. Also deferred out of the salvage, for the same reason,
and the fix is the cut-off on the read AND the create/update limbs.

**Second Art. 15 route, orthogonal to the map-without-`poll` one above.** Because a late
joiner may CAST a vote in a pre-join poll, and the conversations export applies the
`memberSince` filter that drops that message before the vote probe runs, such a row is
erasable (the collection-group sweep ignores parent shape) but never exportable. The entry
above names the export gap for the map-without-`poll` case only; this is a different way in
to the same shortfall, and the repair must cover both. Raised by the
`firebase-backend-security` gate, 2026-08-17.

Both raised by the `firestore-rules-tester` gate during the BUT-1801 salvage review.

## BUT-1906 — the recipe grid card draws no dietary row

**Decided 2026-08-23 by Malin, shown against two alternatives and their costs.**

The ticket asked for the vegansk/vegetarisk row to appear on grid cards, so that a recipe
does not appear to lose its dietary information when the user flips the view toggle. Its
prescribed remedy was to raise the tile's aspect ratio to make room. That remedy was already
refuted by measurement under BUT-1906's first pass: the shortfall is not vertical.

It is horizontal, and it does not close. Measured on a 2-column tile with the production
card:

| | needs | has on 360dp | has on 320dp |
|---|---|---|---|
| `vegansk` at 1.0 | 111 px | 88 px | 68 px |
| `vegetarisk` at 1.0 | 145 px | 88 px | 68 px |
| `vegansk` at 2.0 | 188 px | 88 px | 68 px |
| `vegetarisk` at 2.0 | 255 px | 88 px | 68 px |
| any allergen badge | 28 px | 88 px | 68 px |

A grid tile's whole content column is 68 logical pixels wide on a 320dp phone once the card
margin and the container padding are taken off. The allergen badges fit because they are
icon-only. A dietary badge carries its word, and the word does not fit at any text size on
any phone.

**Alternative 1 — icon-only, matching the allergen row.** Available, and useless. The badge
takes a `showLabel` flag and the allergen row already passes `showLabel: false`, so it is one
argument away — but `DietaryStatusBadge` selects its icon from the STATUS, not from the diet,
so vegansk and vegetarisk both render `Icons.eco_outlined`. Dropping the label would replace the row with
two identical green leaves: not a compact treatment, an information loss. Giving each diet
its own icon is a real option, and a real design decision — it is not this ticket.

**Alternative 2 — ellipsize the word.** Fits by definition, and reads as broken: at normal
text size roughly half of `vegetarisk` survives, and at 2x about two characters do. It also
degrades precisely for the user who most needs the label.

**What was chosen.** Neither. The grid keeps its icon-only allergen row and no dietary row;
the DETAILED layout is full-width, has the room, and keeps the word. The asymmetry between
the two view toggles is therefore the decision rather than the gap the ticket described.

*(Corrected 2026-08-23, before the commit landed: the first draft of this entry, and the two
comments quoting it, offered the COMPACT layout as further evidence that the word survives
outside the grid. It draws neither badge row, so it was never evidence. The decision is
unchanged; only the false half of its supporting sentence is struck. Raised by the
`integration-reviewer` gate.)*

**Pinned by** `test/widget/recipe/recipe_card_grid_badges_test.dart`: one case asserts the
grid draws no `CompactDietaryRow` when the card is handed dietary preferences and the recipe
is FREE on a diet, and its control asserts the detailed layout still does — so a change that
removed the row everywhere cannot pass as satisfying this decision.

**Superseded 2026-10-31 (Malin).** `RecipeCard` takes no allergen or dietary parameters and
draws no allergen row, dietary row or "Ej kontrollerat" in any style. The pin above is deleted;
`test/widget/recipe/recipe_card_test.dart` ("a tagged recipe shows no allergen or dietary
info") now covers it. `CompactAllergenRow` and `CompactDietaryRow`, named above, are deleted.

---

## The chat duplicate guard marks; the comment guard deletes

**BUT-1904 / ADR-0009, Malin's explicit call 2026-08-26.**

`guardDuplicateMessage` no longer ends a duplicate with `tx.delete`. It empties the message
(`content: ""`) and stamps `type: "duplicateBlocked"` in place. `senderId`, `conversationId`
and `sentAt` are untouched — `sentAt` is the row's position in the thread, and the whole
promise to the sender is a row where the message would have been. That sender sees a
localized notice there; every other participant's client drops the row in
`MessagingService._filterBlocked`.

`guardDuplicateComment` is unchanged and still deletes: global per-author key, no length
floor, no flag, live since 2026-05-04. The two surfaces now differ in five settings, and that
is the decision. A duplicate one-word comment is spam; a duplicate one-word chat message is
conversation, and a chat message that vanishes reads as the app losing it.

**The full reasoning, the alternative it was chosen over, and what it costs are in
[ADR-0009](../org/adr/ADR-0009-the-duplicate-guard-marks-instead-of-deleting.md).** Read it
before arguing with any line here. In one sentence: marking also kills the
`syncConversationLastMessage` race by construction, because nothing on this path is destroyed
any more, and it keeps the row inside the Art. 15 export and the Art. 17 cascade with no new
collection.

### The parts that are load-bearing, and each die alone

1. **The guard uses `tx.update` and never `tx.set(..., {merge: true})`.** A sender who deletes
   the message between the create and the trigger must not have it written back, and a merge-set
   would RESURRECT it — a deleted message reappearing, emptied and stamped, is worse than the
   duplicate ever was. That property comes from the VERB: `tx.update` on a missing document
   throws NOT_FOUND and the document stays absent.

   *(Corrected 2026-08-26, before this landed: this item credited the transactional READ for the
   property and cited D10 as pinning it. Both halves were wrong, and the two other copies of this
   decision already said so — the code at `duplicate-content-guard.ts` and D10's own header, which
   states it pins the OUTCOME and deliberately not the existence check. A future editor reading
   only this file could have swapped the verb for a merge-set believing the read protected them.
   What the read actually buys is a clean no-op instead of a burnt transaction attempt and a
   spurious error log. Raised by the `integration-reviewer` gate.)*
2. **`firestore.rules` refuses a client update to an already-blocked message.** The sender's
   own update branch otherwise places no constraint on `type` and lets `content` become
   anything, so without the conjunct the sender could write the duplicate text straight back
   in and hand it to the other participants after all. Deleting a blocked row stays allowed by
   the rules. Pinned in `cook-snaps-and-message-mod-rules.test.ts` with an ALLOW control on an
   ordinary message by the same sender, and mutation-probed.

   *(Corrected 2026-08-26, before this landed: that sentence read "Deleting a blocked row stays
   allowed: that is how the notice is dismissed", with the test citation attached — which made
   the false half read as proven. The rules test pins that the RULE allows the delete. It cannot
   pin the dismissal, because no screen in the app reaches it: `MessageBubble` returns before it
   installs the long-press gesture, and that menu is dead for every message type anyway. **The
   sender cannot remove the row from inside the app.** See ADR-0009; whether the notice needs its
   own dismiss control is Malin's call.)*

   *(Superseded 2026-08-26, same day, before landing: "cannot remove the row from inside the app"
   is too broad. No PER-ROW dismissal reaches the delete — that part holds — but deleting the
   whole CONVERSATION reaches it in a DIRECT message. In a GROUP it does not: the
   delete-conversation tile is gated on `conversation.groupId == null`
   (`conversations_list_view.dart`), so a blocked row in a group has no removal path from inside
   the app at all. Measured by the `firestore-rules-tester` and `integration-reviewer` gates, in
   that order — the second correcting the first.)*
3. **`syncConversationLastMessage` tests `after.type` for blocked-ness DIRECTLY, never behind
   the candidate gate.** The mark's own invocation arrives already carrying
   `duplicateBlocked`, which is not a duplicate-guard candidate — so a gated test never runs,
   and `shouldReplaceLastMessage`'s `>=` tie rule then projects the blocked row and leaves
   every participant with an empty preview. This was a real defect in the first draft of the
   plan, caught by the plan auditor before any code was written. Pinned by the update-side
   replay case, and mutation-probed.

### What it costs, stated rather than implied

The duplicate's TEXT is destroyed and cannot be recovered from the row. The same text is a
few rows above — that it is the same text is why the row exists — but the copy is gone.
Weighed and accepted.

### Not a privacy control

Hiding the row from the other participants is a UI rule. What protects them is that the
SERVER removed the text; the client-side filter withholds only the bare fact that somebody's
message was stopped.

*(Corrected 2026-08-26, before this landed: that sentence read "removed the text before the
document was ever readable". False — and this was the THIRD copy of it. The other two were struck
first and this one was missed, which is exactly why a false claim gets swept file by file rather
than fixed where you noticed it. `guardDuplicateMessage` is `onDocumentCreated`: the client
commits the full text and the trigger runs after, so a participant with the thread open sees the
duplicate until the mark propagates. Harm nil — it is the same text they received moments
earlier, and it was equally true of the delete behaviour — but the guarantee did not exist.
Raised by the `code-reviewer` gate, twice.)* Do not cite it as a
boundary, and do not move it inside `_filterBlocked`'s fail-open try/catch — it is pure local
logic with nothing to fetch and nothing to throw. Two different moves are possible: into the
catch, or below the `filter == null` exit.

*(SUPERSEDED 2026-08-26 — Malin: build the dismiss control. Two claims in this section are
now false, and each bolded paragraph below quotes the one it retires.

**The sender CAN remove the row, from anywhere.** The notice carries its own `x`:
`SystemMessageWidget.onDismiss` -> `MessageBubble.onDismissBlocked` -> `_dismissBlockedNotice`
-> `ChatViewModel.deleteMessage`. That is the per-MESSAGE delete, not the conversation-level
one, so it works identically in a group and in a direct message. That closes the group gap
this section measured when it said a blocked row in a group had no removal path at all. No confirm dialog and no undo -- a fourth friction class, written
into `.claude/rules/ui-conventions.md` section "Destructive-action confirmation" rather than
here. The control is drawn only on the viewer's OWN row (`_isFromCurrentUser`), because
`firestore.rules` `allow delete` on `messages` is sender-only.

**And "withholds only the bare fact" is false for a client-stamped row.** No `firestore.rules`
limb bounds what `type` is written TO on a create or a sender update -- B16/B17 in
`cook-snaps-and-message-mod-rules.test.ts` both ALLOW, and B17 creates a stamped row still
carrying its full sentence. `_withoutOthersBlockedRows` is type+sender only, so for such a row
the filter withholds the TEXT as well. That does not promote it to a privacy control: the row
was readable before any filter ran, and a hand-rolled client applies none. The conclusion of
this section stands; the reason given for it does not.

The Art. 15 export deliberately DIVERGES here and KEEPS such a row -- `isOthersBlockedRow`
requires `content == ''` -- because withholding a record from its own subject is the worse
failure. Do not harmonise the two. BUT-1954 carries the third surface, `searchMessages`, which
filters neither. Mirrored from `.claude/rules/accepted-deviations.md`, which was amended in the
same change; both files are edited together by this file's own header rule.)*

**SUPERSEDED 2026-09-16 (BUT-1954): `MessagingService.searchMessages` applies the sender-only
filter.** Retired verbatim: "failure. Do not harmonise the two. BUT-1954 carries the third surface, `searchMessages`, which"

`searchMessages` runs the SAME `_withoutOthersBlockedRows` the conversation read paths run, never
a second copy of the predicate, so another participant's stamped row is dropped from a hit list
with its text. The refusal to harmonise with the EXPORT is unchanged and still correct:
`isOthersBlockedRow` keeps its `content == ''` conjunct and this change does not touch it.

No view, viewmodel or widget calls `MessagingService.searchMessages`, so nothing a user can see
changes; this is the guard in place for the day a search UI lands. Pinned by `another
participant's blocked row is dropped (search)` in `messaging_service_test.dart`, mutation-probed
-- removing the call reddens that case and no other.

**NOT closed here:** the `firestore.rules` half, bounding what `type` may be written TO, still
needs a migration for already-stamped rows. **Named residual, pre-existing and NOT introduced by
this change:** `searchMessages` does not run `_filterBlocked`, the blocked-AUTHOR filter the two
read paths run, so a blocked person's ordinary messages still match a search. Its own ticket.
BUT-1954, 2026-09-16

**SUPERSEDED 2026-09-17 (BUT-2103): `searchMessages` runs `_filterBlocked`.** Retired verbatim:
"this change:** `searchMessages` does not run `_filterBlocked`, the blocked-AUTHOR filter the two"

Retired verbatim (the adjacent mutation claim, falsified by the same change):
"-- removing the call reddens that case and no other."

The call site returns `_filterBlocked(hits)`, which runs `_withoutOthersBlockedRows` as its own
first statement, so the sender-only drop is unchanged; the blocked-AUTHOR filter and the
BUT-1909/BUT-1917 ballot strip now apply to a hit list as well. A hit list holding a poll
therefore reaches `currentBlockedByIds()`, the incoming-block read `_filterBlocked` defers until
a page holds one -- that deferral's reasoning did not range over this caller. Pinned by `a
blocked sender's message is dropped from a search` in `messaging_service_test.dart`,
mutation-probed: reverting the call site reddens that case and no other, while its CONTROL stays
green. BUT-2103, 2026-09-17

*(The sentence that stood here explaining why both placement cases exist — "neither kills the
other's" — was STRUCK 2026-08-26. The testing-specialist gate measured it false: on the
into-the-catch move the unregistered-filter case kills the throwing-filter case's mutant as
well. Both cases still earn their place, but not for the reason given, and no replacement
reason is written here — a fresh one would be another unmeasured claim in a ticket that has
already shipped several repairing each other. The tests themselves carry it.)*

### A fourth part, added after the first version of this entry

**The sync trigger's re-read covers UPDATES, not only creates.** `messages` has a second update
path — the read-receipt branch (`status`/`deliveredAt`/`readAt`/`updatedAt`) that every
recipient's client writes seconds after every message it is online for. That invocation carries a
PRE-MARK payload, so a create-only re-read skipped it and re-projected the blocked duplicate's
TEXT to every participant. Reproduced against the emulator by the `cloud-functions-specialist`
gate. Cost is bounded by running the two cheap checks (`sentAt` type, `shouldReplaceLastMessage`)
BEFORE the read, so an invocation that cannot end in a write pays nothing. Do NOT bound it by
gating on `enable_chat_duplicate_guard` instead: that flag caches per isolate for five minutes,
so switching it on would leave a window where one isolate marks while another skips its re-read.

**And do not gate the UPDATE side on candidacy either** — that was the second measured hole in the
same design. The guard decides candidacy from the CREATE payload and marks regardless, while the
sender update branch leaves `content` and `type` writable, so an update edited OUT of candidacy (a
sender trimming their message to "ok", reachable from shipped UI) skipped the re-read and landed
last on a blocked, emptied row. Creates stay gated on candidacy; updates re-read whenever they
survive the cheap pre-read gate.

**Every writer of the `messages` collection wakes this trigger** — client sends, the delayed
`status: "sent"` self-update, receipts, edits, deletes, the guard's own mark, the group system
rows, the profile-rename fan-out, and each leg of the GDPR cascade. That is why the gate is keyed
on the KIND of write (`isDelete` / `payloadBlocked` / `!!before`) and not on a list of writers: a
writer nobody thought of is closed for free. No count is given here on purpose — an earlier
version of this very sentence said "the create, the mark, every read receipt and every edit —
enumerate all four", which was itself a reasoned, incomplete enumeration embedded as the
corrective. Measured 2026-08-26: at least eight writers, and the omitted ones were already safe.

**The cost, accepted knowingly.** Every update that survives the pre-read gate pays one
transactional read — on the newest message that is the delayed `status: "sent"` self-update plus
each recipient's delivered and read receipts, so roughly two to three extra reads per message,
permanently, including while the flag is OFF and nothing can be marked. The bulk writers
(`onProfileUpdated`'s rename fan-out, the GDPR legs) are nearly free by comparison: the pre-read
gate stops them at one read per CONVERSATION rather than one per message. The cheaper shape —
gating on the flag — is refused above and must stay refused.

**Cosmetic consequences, listed so nobody rediscovers them as bugs.** No count: a third was
found the round after this paragraph was written — a reply whose target the guard marks loses its
quote block entirely for every OTHER participant, because the lookup resolves against the
already-filtered list, throws, and is caught. A blocked row shrinks
the loaded page, which can make `chat_message_stream`'s "you joined here" divider draw when the
join point is actually off-screen; and a blocked row sits between two messages from the same
sender, so `shouldShowAvatar` suppresses the avatar across it. These are pre-existing consequences
of BUT-544's block filter that this change widens, not new mechanisms.

## An offline weekly-plan read trusts a cached absence (BUT-1961, 2026-08-27)

**Decision.** `FirebaseWeeklyMenuPlanRepository.fetchForWeek` passes
`acceptCachedAbsence: true` to `BaseFirebaseRepository.getDocCacheFirst`. No other caller
does, and the parameter defaults to `false`.

**What it changes.** Firestore caches negative answers: a document fetched while online and
found missing is remembered as missing. `getDocCacheFirst` used to discard that answer and
re-ask the server, which throws with no connection. Since BUT-1939 that throw mints
`readFailed: true` and the viewmodel refuses to save — so planning a brand-new week offline
stopped working, because an empty week has no document to cache-hit on.

The flag applies ONLY after the server read has already failed. An earlier version of this change returned the cached absence *instead of*
asking, which made a stale "missing" authoritative without asking at all; that was caught in
review and is why the ordering is load-bearing. The catch is on ANY error, so a
`deadline-exceeded` on a flaky-but-connected network can still serve the cached absence —
the ordering narrows the window, it does not close it.

**The residual, stated plainly.** `fetchForWeek` is not a display-only read.
`WeeklyMenuPlanService._loadPlanForWrite` reaches it from the bulk write paths
(`setSlotPresence`, `setDayPresence`, `bulkMoveEntries`, `bulkAssignRecipes`,
`assignRecipeToTargets`), and a `null` there becomes `WeeklyMenuPlan.empty`, which `save()`
writes back as a full `set()`. So offline, a stale absence lets a write build on "empty".
`copyWeek` reaches `fetchForWeek` directly on both its source and destination fetch: the
destination side carries the same residual, and the source side turns a stale absence into a
silent `return 0`, i.e. "there was nothing to copy".

What bounds it is the rules layer, not the client: `firestore.rules`' `weekly_menu_plans`
update limb gates on `cannotModify(['userId','createdAt'])`, and `WeeklyMenuPlan.empty`
stamps a fresh `createdAt`. The write is therefore DENIED at reconnect. The server keeps
whatever another device wrote; what is lost is the user's own local edit, plus an
unexplained failure.

**AMENDED 2026-09-12 (BUT-1925).** The sentence above — "The server keeps whatever another
device wrote; what is lost is the user's own local edit, plus an unexplained failure" — is
quoted from this file rather than from its twin in `.claude/rules/accepted-deviations.md`,
which words the same fact differently; each mirror carries its own amendment because a grep
for one wording does not find the other. It still holds of the server. On the MEAL-POLL path
it is now incomplete in two ways. `readWeek` mints `readFailed: false` for a cached absence,
so BUT-1928's guard does not fire, the one-entry week is built, and the refusal lands AFTER
the poll has been closed — so that path also spends a one-way close. And the failure is no
longer unexplained there: the user is told the vote ended without the dish being added, and
asked to add it by hand. Read by the `firebase-backend-security` gate while reviewing
BUT-1925; nobody ran it offline. That is the same residual shape BUT-1939 already accepted, and it is
why this is a deviation rather than a bug.

**Do not widen it.** A negative cache entry has no expiry — it lives until the cache passes
its configured size limit and LRU evicts it, or until a server read of that document
succeeds. Offline it can outlast the install.

The flag must not reach anything an allergen or a permission decision reads, and the profile
path shows why the direction matters. `UserService.lookupUserProfile` branches on HOW the
read failed: for anyone other than the signed-in user a null return gives
`ProfileLookup.missing()`, while a throw gives `ProfileLookup.unavailable()`. (For the
signed-in user null also gives `unavailable()` — they are definitionally at the table.) Per BUT-1663 those are opposite calls — `unavailable` widens
the union with the common-allergen floor, `missing` does not degrade the roster and the
member is left out of it. A stale cached absence produces the NULL, so it would drop a
member's allergens from the union rather than fall back to the cautious floor. That is the
unsafe direction, and it is the one this flag would take.

**Added 2026-08-27, same day, after the whole-range review.** The entry above named
`_loadPlanForWrite` and `copyWeek` as the consumers that matter, and that enumeration is
short. `WeeklyMenuPlanService.readWeek` also calls `fetchForWeek`, and it mints
`readFailed: false` for ANY null return — its own docstring already warned that a repository
mapping an unreachable week to null "reports `readFailed: false`", which is precisely what
this flag makes it do for a negatively-cached week.

The scope needs no counting and is one grep to check: the flag reaches only
`FirebaseWeeklyMenuPlanRepository.fetchForWeek`, so only the PERSONAL
`WeeklyMenuPlanService.readWeek` guards are weakened — including BUT-1928's PERSONAL
poll-close guard. The GROUP chain is untouched: `GroupWeeklyMenuPlanService` reads through a
different repository, which does not pass the flag, so the group poll-close guard beside it
still fires.

That is intended where the absence is TRUE — the week really is empty and there is nothing
to protect. Where the absence is STALE it means BUT-1928's guard, which sits on a one-way
door (closing a poll writes a winner into the plan), proceeds on a fabricated empty plan.
The same `cannotModify(['userId','createdAt'])` limb denies the resulting write, so the
server keeps what another device wrote. **That limb was unguarded when this entry was
written.** Measured 2026-08-27: neither `weekly_menu_plans` nor `group_weekly_menu_plans`
had any rules test. The protection was a side effect of
`WeeklyMenuPlan.empty` stamping a fresh `createdAt` — while the neighbouring `copyWith`
deliberately preserves it and has a test saying so, which is what a future "symmetry"
cleanup would copy. Both collections are now pinned by
`functions/src/__tests__/weekly-menu-plans-rules.test.ts` (W2 and G1), each mutation-probed
by dropping `createdAt` from its own rule and confirming exactly that one test reddens.
The guard Malin signed off in BUT-1928 is
weaker for this case than its own comment says, and that is worth her knowing rather than
discovering.

**Also not closed:** the fix only helps a week whose document was fetched while ONLINE at
some earlier point. A never-fetched week's `Source.cache` read throws, `cached` stays null,
and `getDocCacheFirst` rethrows — deliberately, and pinned by the test named "a cache MISS
is not a cached absence". So "planning a new week offline works again" is true only for a
week the device has seen before.

**Not closed by this.** The WRITE half of offline planning is a separate question:
`applyGeneratedMenu` awaits a `save()` whose Future does not complete until the server
acknowledges, so a generated week may still fail to render offline. Filed as BUT-1965, and
explicitly unverified on a device.

**SUPERSEDED IN PART 2026-08-29 (BUT-1975).** The paragraph above still describes the
await correctly — `applyGeneratedMenu` does await a `save()` that waits for the server.
Its CONSEQUENCE clause is now narrower rather than gone: while the calendar is ALREADY on
screen (kalender mode) a generated week does render offline. From the lista-mode
"Placera automatiskt" footer it still does not — `_onPlaceAutomatically` awaits the
result before switching the view mode, and the calendar widget is not in the tree until
it does, so offline the published week goes to a widget nobody is rendering. That
view-side half is unbuilt; it is written up in a comment on BUT-1975 (Linear's issue
limit refused a new ticket on 2026-08-29). Two things changed on the VM side, and only both together:
the distributed week is published to
`_plan` BEFORE the save is awaited, and `applyGeneratedMenu` now runs through
`_executeWrite`, which does not raise `isLoading` (`LoadingStateBuilder` consults that
before it looks at `data`, so a pending write used to render as a spinner regardless). Either alone leaves the week invisible offline, which is
why fas 2's reordering measured as no change and was rolled back.
The mechanism the paragraph describes was reproduced first — Chrome plus the Firestore
emulator plus `disableNetwork()`, 2026-08-28, on the WEB SDK: offline `set()` applies
locally
(`hasPendingWrites: true`) and its Future stays uncompleted until the connection returns.
That measurement is on BUT-1965. It was NOT reproduced on a phone; this machine offers only
Windows, Chrome and Edge, so the "unverified on a device" half of the sentence above stands.
A refused save now rolls the calendar back, guarded on the published plan still being the
resident one. Malin's decision, 2026-08-28.

**AMENDED 2026-10-08 (BUT-2215).** Retires, for the week-menu path only: "what is lost is
the user's own local edit, plus an unexplained failure." When a save from
`WeeklyMenuPlanViewModel` is refused, `FirebaseWeeklyMenuPlanRepository.save` reads the
stored week once from the server and throws `WeekPlanConflictException` when the stored
`revId` is not the save's `baseRevId` or the stored `createdAt` differs. The week menu
then shows the stored week, sets no error, and shows "Veckan sparades på en annan enhet" for
30 s with "Behåll min"; the button writes the user's dishes and who's-home choices over the
stored week and says "Din version sparades" or "Kunde inte spara din version". Without the
tap the user's edit is lost, as before. On the meal-poll path (BUT-1925) a save whose week
moved on between the poll's read and its write is now refused rather than written over the
other save, and reaches the user through the message BUT-1925 already shows.
`acceptCachedAbsence` is unchanged and still passed only by `fetchForWeek`.

## The weekly-menu `save` audits refusals only (BUT-1981, 2026-08-28)


`logPermissionCheck` moved inside the `if (!canWrite)` branch in both
`FirebaseWeeklyMenuPlanRepository.save` and `FirebaseGroupWeeklyMenuPlanRepository.save`.
Each granted save had written a plan document plus an audit document — two writes where one
would do. **Malin's explicit call, 2026-08-28.**

### The ticket's own framing was wrong, and is retracted

The row was described as a GDPR Art. 30 record. It is not. Art. 30 requires a *register of
processing activities*: controller and DPO details, purposes, **categories** of data subjects
and personal data, **categories** of recipients, third-country transfers, envisaged erasure
limits, and a *general description* of technical and organisational security measures. It
mandates no per-operation access logging, no granted-vs-denied decisions, and no
transaction-level records. Checked 2026-08-29.

Calling it an Art. 30 row turned a house rule into a legal requirement. The real source is
`lib/repositories/CLAUDE.md`, which now says `logPermissionCheck()` is required on a REFUSAL,
that logging grants is the default and right for most repositories, and that this is a
traceability rule rather than a legal one. Art. 32 (security measures) and Art. 5(2)
(accountability) remain arguments for keeping the **refusals** — not for a row per successful
write.

The same retraction was applied to `FirebaseAuditRepository`'s header and
`PermissionValidationMixin`. The sweep is NOT done: `lib/models/audit_log.dart` — the model of the row itself — still
calls it an Art. 30 record, and it is not the only one.
**[SUPERSEDED 2026-09-16 — retired verbatim, quoted on one line so a grep returns both copies:
"The sweep is NOT done: `lib/models/audit_log.dart` — the model of the row itself — still".
`lib/models/audit_log.dart` no longer calls it an Art. 30 record, and neither does any other
file under `lib/` or `test/`: the claim is struck, including the
`firestore.rules` section banner. The sentences BELOW about
`docs/security/audit-logs-retention.md` are NOT superseded and remain true — that register
still rests on the retracted premise and is still a legal document to re-derive.]**
**The heaviest survivor is not code:**
`docs/security/audit-logs-retention.md` is titled as the Art. 30 record for `audit_logs`, gives
every field the lawful basis "Art 6(1)(c) — legal obligation (Art 30 record)", and keeps a
deleted user's rows on Art 17(3)(b) on the same ground. That register rests on the premise
retracted here, so it is a legal document to re-derive, not a comment to strike — and it is why
this entry does not point `FirebaseAuditRepository`'s header at it: a citation would re-import
the premise. A retraction that lands in some
places is how the next session re-derives the requirement from a file that still asserts it.

### The two halves are NOT the same trade

**Per-user: the granted row recorded no decision.** `validateUpdatePermission` is
`entity.userId == userId && resourceId.startsWith('${userId}_')`, called as
`validateUpdatePermission(plan.userId, plan.id, plan)` — so the first conjunct is a tautology
and only a mis-keyed doc id can refuse. A cross-user `save` is refused by
`firestore.rules`.

**Group: it is a real reduction.** That gate takes the actor as a separate argument
(`entity.canEdit(userId)`), so its refusals are genuine permission decisions, and dropping the
granted row loses **edit history** on a document more than one person can write —
`lastModifiedBy` keeps only the last writer. Accepted because the only live caller is the
meal-poll close, so the history was thin. Do not re-describe this half as "a redundant row
removed"; the asymmetry is the decision.

### Load-bearing

`requireCurrentUserId()` is resolved **above** the gate in both repositories. It is the only
client-side authentication assertion on `save`, and from inside the refusal branch it
would throw on the way to the audit call — losing the very row this entry keeps. On the group
repo it sits inside the `userId != null` limb; a `save` with no `userId` asserts nothing
client-side, unchanged and bounded by the rules.

Both repositories' granted, refused and signed-out paths are pinned in their unit suites,
each mutation-probed. Before that, the entire change was invisible to the repository suites: they stayed green when the
audit call moved, and both group suites were green against the pre-change bytes, because
neither passed an `auditRepository` at all.

- **AMENDED 2026-08-29 (BUT-1971): the BUT-1981 entry says "the only live caller is the
  meal-poll close". That is no longer true, and the reduction it justified is now larger than
  what Malin weighed.** The group weekly-menu SCREEN adds an interactive write path —
  `GroupWeeklyMenuViewModel._edit` -> `GroupWeeklyMenuPlanService.save` ->
  `FirebaseGroupWeeklyMenuPlanRepository.save` — reached by remove and undo, from two
  entry points (the group chat and the menu tab), by every editor of the plan. The cost the
  entry names is exactly what this screen now produces: edit history on a document more than
  one person can write, unaudited, with `lastModifiedBy` keeping only the last writer.
  Nothing here is a re-filing of the decided call, and the granted-audit row has NOT been
  restored — that is a code change scoped to Malin. **Open for her: does the refusal-only audit
  still hold now that the writers are people rather than one server trigger?** Raised by the
  `integration-reviewer` gate. BUT-1971, 2026-08-29
  **RESOLVED 2026-08-29 — Malin: build an EDIT TRAIL instead. SUPERSEDED 2026-08-30 by
  ADR-0010 — see the BUT-1971 entry at the end of this file: the trail is client-written and
  not durable, so it does not buy what this paragraph claims, and the granted row is
  restored on the GROUP repository. Kept as the record of what was decided that day.** She was shown the
  security review's recommendation (restore the granted row on the GROUP repository only,
  ~1 extra write per interactive remove/undo) and chose the alternative it named beside it:
  an append-only trail on the plan document itself, which buys the same attribution with no
  second write. So the refusal-only audit STANDS as BUT-1981 decided it, and the traceability
  gap is closed by a design change rather than a revert. Not built here; it shares its model
  change, its `firestore.rules` change and its GDPR review with the per-entry provenance
  BUT-1971 needs for "framröstad av", and Malin asked for those to be planned as ONE build.

- **SUPERSEDES the BUT-1981/BUT-1971 audit entry, 2026-08-30 (ADR-0010): the granted audit row IS restored on
  the GROUP repository, and the edit trail ships beside it — both, not either.** That
  entry's RESOLVED clause chose the trail over the audit row on the stated ground that it "buys the
  same attribution with no second write". A full panel measured that the premise is false on
  both axes that made the audit row trustworthy. **(1) The trail can be lied in:** it is
  written by the client and `editTrail` is bounded only by its row cap, never validated
  element-wise, so any editor can write
  `{actorId: <another member's uid>}` and point at a groupmate for an edit they never made;
  the audit row stamps the AUTHENTICATED actor and `audit_logs` refuses a create whose uid
  does not match the caller. **(2) A genuine row can vanish:** `save` writes the whole
  document with `set()`, so of two legitimate editors on the same week the later one
  discards the earlier one's trail row — precisely the multi-editor case the trail was built
  for. Malin was shown both and chose to build both: the trail shows, the audit row proves.
  Cost: ~1 extra write per interactive remove/undo, not per view.
  **GROUP repository only.** The per-user repository keeps BUT-1981's reduction untouched —
  its gate is a tautology that never recorded a decision which could have gone the other
  way. Do not "harmonise" the two repositories. BUT-1971, 2026-08-30

- **A group menu's provenance is FORGEABLE, and that is accepted.** `entries` is not
  validated element-wise anywhere in `firestore.rules` — the name appears in exactly one rule
  expression, inside a `hasAll` presence list — so any editor may write any uid into
  `proposedBy` or `votedInBy`. No permission hangs on either field; they are descriptive.
  Malin's explicit call, 2026-08-29. **Corollary that is NOT covered by this entry and has
  its own dated line:** the same absence lets a trail row name the wrong person, which is a
  different harm. BUT-1971, 2026-08-30

- **A trail row can name someone who did not do it, and that is a different accepted risk
  from the forgeable-provenance entry.** Attribution under a dish is a wrong name on a suggestion;
  a trail row is an accusation about an action. Both are accepted, separately and knowingly
  (ADR-0010), and the mitigation for the second is that the audit row exists beside it. Do
  not cite the provenance entry as authority for this one — a decision about one field does
  not transfer to a field with another purpose, which is the citation error the BUT-1798
  entries already record. BUT-1971, 2026-08-30

- **The edit trail is NOT durable, and must never be used as evidence in a dispute.** Two
  legitimate editors on the same week means the later `set()` silently discards the earlier
  writer's row. Accepted because the alternative — a rules conjunct requiring the list never
  to shrink — would REFUSE the losing writer's whole write, so an ordinary removal would
  start failing. The record that can be relied on is the audit row. BUT-1971, 2026-08-30

- **Art. 15, group weekly menu: other members' per-dish provenance is KEPT.** `proposedBy`
  and `votedInBy` are uids the requester has already seen acted out — the whole group can
  open the week and read who put a dish there and how many voted it in. Malin's explicit
  call, 2026-08-29, **on its own merits**: NOT derived from BUT-1732, BUT-1772 or BUT-1774,
  which decided other collections, and citing any of them as authority here is the precise
  error the BUT-1732 entry records having made. **AMENDED 2026-08-30, same build:** this said "no code implements this — the export
  ships the document whole". That is no longer true: `_redactGroupPlan` now rewrites
  `editTrail`, so the section IS a projection and the keep decision depends on that
  helper leaving `entries` alone. It also gained a `data_minimisation` sentence naming
  what was withheld.
  BUT-1971, 2026-08-30

- **Art. 15, group weekly menu: the edit trail is FILTERED to rows where the requester is
  the ACTOR or the SUBJECT.** Another member's edits are third-party behaviour no screen
  shows; a row where somebody removed the REQUESTER's dish is about the requester, and an
  actor-only filter would drop it. Malin's explicit call, 2026-08-29, revised the same day
  from actor-only after Legal Counsel showed the under-disclosure. That second half is the
  only reason a trail row carries `subjectId` at all. **The asymmetry with the keep decision —
  votes kept, edits filtered — IS the decision.** Do not harmonise them "for consistency";
  that is the same shape BUT-1774 already had to defend once. The filter fails CLOSED: an
  unrecognised row shape is dropped. BUT-1971, 2026-08-30

- **OPEN, named rather than silent: a member who LEAVES a group without deleting their
  account keeps their uid on the plan's dishes and in the trail, indefinitely.** No cascade
  touches it — account deletion does (that is built), leaving does not. Malin has not taken
  a position; this is recorded so it is a known residual rather than a side effect of "we do
  not backfill". Related and equally unclosed: the "already visible on screen" reasoning
  behind the keep decision has NOT been tested against a week that predates a
  requester's membership. BUT-1971, 2026-08-30

- **SUPERSEDES the reasoning, not the decision, of the Art. 15 provenance entry —
  2026-08-30, same build.** That entry rests on "the requester has already seen it
  acted out: the whole group can open the week and read who voted a dish in". The
  screen does not show that. `group_weekly_menu_widget.dart` renders
  `groupMenuVotedInBy(entry.votedInBy.length)` — a COUNT — and no widget in `lib/`
  renders another member's voter uids. So the bundle ships names the app has never
  displayed. The KEEP decision is unchanged and still Malin's; what is withdrawn is
  the sentence justifying it, which was refuted by the same build that wrote it.
  **Open for her: does the keep still hold now that "you have already seen it" is
  false?** BUT-1971, 2026-08-30

- **RESOLVED 2026-08-30 — Malin: make the app show them.** Shown that the keep decision's
  basis was refuted (the screen drew a COUNT, the bundle shipped names), she was offered
  three ways out: keep with an honest new reason, strip the uids, or make the old reason
  true. She chose the third. The provenance row is now a tap target opening a sheet that
  lists the voters by name (`groupMenuVotersTitle`), so "the requester has already seen it
  in the app" is true as written rather than as hoped. Pinned by
  `tapping the row shows who voted`, and the sheet renders a neutral mark rather than a uid
  for a profile it cannot read. The KEEP decision is unchanged; what changed is that the
  app now earns it. BUT-1971, 2026-08-30

- **The edit trail does not explain a dish that was DISPLACED.** `addEntry` on a
  lunch or middag slot drops whatever was there and appends one row saying `added` or
  `pollWinner`; nothing records what went. Out of scope for BUT-1971, and named here
  rather than left to be discovered: it is the one edit a reader of the trail cannot
  account for, and the trail is a reading aid precisely for edits like it.
  BUT-1971, 2026-08-30

- **A client that read the plan BEFORE an erasure can write the uid back.**
  `FirebaseGroupWeeklyMenuPlanRepository.save` writes the whole document from the client's
  cached copy, so a member whose screen holds a pre-cascade snapshot resurrects the erased
  uid in `participants`, `memberPermissions`, `entries[].votedInBy` and the trail on their
  next remove or undo. Narrow — the screen is realtime-subscribed and the poll-close path
  re-reads first — and the roster half of it predates BUT-1971, but this build widened the
  surface beyond the roster field it started with. Named beside the leaving-a-group residual rather than left
  to be discovered; the close is the whole-write ticket, not a wrapper.
  BUT-1971, 2026-08-30

- **`GroupWeeklyMenuPlanService.removeParticipant` drops a uid from the two rosters and
  leaves it on `entries[].proposedBy`, `entries[].votedInBy` and every trail row.** Dormant
  today — the method has no caller in `lib/` — and named here rather than left to be
  discovered, because the person who eventually wires an admin roster control is the one who
  needs to know.
  **AMENDED 2026-08-31:** a leave path now exists and does this correctly —
  `cutGroupMenuPlanAccess` in `groups/group-menu-access.ts`. Wire an admin control through THAT
  shape, not through this dormant method. Raised by the
  `integration-reviewer` gate. BUT-1971, 2026-08-30

- **RESOLVED 2026-08-30 — Malin: a member who LEAVES a group KEEPS their name on the dishes
  and in the trail; only deleting the account erases it.** Closes the first half of the OPEN
  entry above, which said she had taken no position.
  **Does NOT close** the second half of the entry above: the "already visible on screen"
  reasoning has still not been tested against a week predating a requester's membership.
  **AMENDED 2026-08-31 — the DECISION stands, its MECHANISM does not.** As written this entry
  said a leave needs no code because it never touches the plan, that the leaver stays in
  `memberPermissions` and is erasable through it, and that a departed member keeping EDIT
  access was separate and still open. All three were falsified the next day by the entry below
  ("Leaving a group now CUTS…"), which removes the leaver from `participants` on the
  `remaining > 0` branch, closes the edit-access hole, and makes `contributorUserIds` — not
  `memberPermissions` — what keeps the name erasable. The sentences are struck rather than
  rewritten; the decision they were arguing for is unchanged. Raised by the
  `integration-reviewer` gate, the only pass that sees a decision record and the code that
  falsified it in one commit. BUT-1971, 2026-08-30

- **Leaving a group now CUTS the leaver's read and write access to that group's weeks, and
  `contributorUserIds` is what keeps their name erasable afterwards.** Malin's call,
  2026-08-31, chosen over the cheaper alternative of cutting only WRITE. `removeChatGroupMember`
  gains a per-plan step that takes the departing member out of `participants` — the two fields
  `firestore.rules` actually reads, `participantUserIds` and `memberPermissions`, are PROJECTIONS
  the Dart model recomputes from it, so editing only the projections would work until the next
  `save()` regenerated them and handed the access back.
  Their uid stays on the dishes and in the trail (2026-08-30), so removing them from the roster
  would leave it reachable by NO query. `contributorUserIds` — a straight mirror of
  `unified_shared_shopping_lists`' field of the same name (BUT-1725), including its rule shape —
  is the fourth discovery handle for the cascade and the probe. Do not "simplify" it away as a
  duplicate of the roster: the roster is what a departure CLEARS, which is the whole point.
  The rules split follows the precedent: `hasAll` on UPDATE only (there is no prior array on a
  create), the size cap on BOTH — a cap on update alone lets a hand-rolled client seed an
  oversized array at create, the same hole `groupMenuTrailWithinCap` exists to close.
  BUT-1971, 2026-08-31

- **`contributorUserIds` is CLIENT-written, so a hand-rolled client can omit a uid and make it
  un-erasable.** `firestore.rules` refuses a write that DROPS an entry, which stops a remaining
  member stripping a departed one — but nothing forces a uid INTO the array in the first place.
  Same trust model as the already-accepted forgeable provenance on the same document, and named
  rather than left to be discovered. The cascade's other three handles are unaffected.
  BUT-1971, 2026-08-31

- **A remaining member whose screen cached the week BEFORE someone left can write the old roster
  back and restore that person's access.** `save()` writes the whole document from the client's
  copy. **Malin's explicit call, 2026-08-31: accepted, not stopped**, against the alternative of
  re-reading before every write. This EXTENDS the existing stale-client entry from erasure to
  DEPARTURE, which is a much more common event and where the resurrected party is a live account
  that can act on the access. The window is bounded by the screen being realtime-subscribed, and
  it closes the next time anyone leaves. Do not cite the erasure entry as authority for this one
  — it was decided separately, on its own facts.
  BUT-1971, 2026-08-31

- **A week whose ONLY remaining participant leaves is DELETED.** The plan's roster is a
  snapshot taken when the week was built and is never re-synced, so a leaver can be the sole
  participant of an OLD week while the chat group still has members — and `remaining === 0`
  never fires, so no sweep cleans up.
  This entry first said the shell was left standing, on the belief that it merely went
  unreadable. The `cloud-functions-specialist` gate measured otherwise: `save()` is a
  whole-document `set()` on the deterministic `{groupId}_{ISO week}` id, which evaluates the
  UPDATE limb, and every limb of this collection gates on `memberPermissions` — so an empty map
  BRICKS that ISO week for the whole group, poll-close included. The group loses the week for
  good, reachable by ordinary churn.
  Deleting costs the provenance of people who have ALL left, which no remaining member can read
  or export either way, and it takes the un-erasable residual with it. The alternative — a rules
  limb letting anyone adopt an empty-roster plan — hands that provenance to a stranger, because
  the create limb already lets any signed-in account write this doc-id shape. Chosen without
  asking Malin; reversing it is hers. BUT-1971, 2026-08-31

- **When the last ADMIN leaves a plan that still has participants, the lowest remaining uid is
  promoted, and the promotion writes an `adminPromoted` trail row.** Without it the update rule
  leaves nobody able to change that week's membership ever again. Lowest uid is deterministic,
  not meaningful — nothing in the document ranks members. The trail row is not decoration: an
  unaudited privilege grant does not belong in a build whose whole point is attribution
  (ADR-0010), and nobody is notified. BUT-1971, 2026-08-31

- **RESOLVED 2026-08-31 — the "already visible on screen" reasoning CANNOT be reached by a week
  that predates someone's membership, measured.** The open half of the earlier entry asked
  whether it had been tested against such a week. It cannot occur: a plan is created only at
  poll close, for the CURRENT week, with the chat roster of that moment
  (`messaging_service.dart`, "Existing plans keep their membership intact"), and nothing adds a
  member to an existing plan — `addParticipant`/`removeParticipant` have no callers in `lib/`.
  The export discovers on `memberPermissions.<uid>` alone, so a later joiner never receives such
  a week at all. No code was built for it. BUT-1971, 2026-08-31

- **A leaver's Art. 15 export contains a documented GAP, not their rows.** Malin first chose "only
  what concerns her"; the panel then measured that a client cannot deliver it — Firestore refuses
  a WHOLE query the moment it matches one document the caller may not read, and this repo already
  says so about the identical shopping-list probe ("Only an Admin-SDK context can enumerate
  those"). **Her revised call, 2026-08-31.** The export runs a `.limit(1)` probe whose only
  product would be its own refusal.
  **There is no probe.** The `firebase-backend-security` gate caught that the refusal is
  UNCONDITIONAL, and the emulator confirmed it: the contributor query is denied even to a
  CURRENT member of the week it matches, because rules are not filters — a list query is refused
  unless the rule proves every returnable document is readable, and the read rule tests
  `memberPermissions`, which implies nothing about `contributorUserIds`. A probe would have
  thrown for every user on every export, so a note derived from it would have told people who
  have left nothing that they had. The bundle states the gap unconditionally instead, in
  `data_minimisation` — which had to change anyway, because it claimed provenance was included
  "in full", false for a leaver, and a bundle that misdescribes itself is its own Art. 12(1)
  defect. The two MEASUREMENT cases in `weekly-menu-plans-rules.test.ts` are the pin.
  **The same reading applies to the shopping-list precedent** (`exportSharedShoppingListsAsContributor`),
  whose contributor branch therefore also never returns a row and whose note also always fires.
  Pre-existing, not introduced here, and its own ticket.
  **Superseded 2026-10-27:** the shopping-list precedent named above,
  "`exportSharedShoppingListsAsContributor`", no longer exists (removed in BUT-1747, 2026-10-08).
  `SharedShoppingListExport.export` queries `exportSharedShoppingListsOwned` and
  `exportSharedShoppingListsAsMember`; `SocialExportManager` queries
  `exportSharedShoppingListsReceived`. None of them queries `contributorUserIds`.
  Residual, named rather than discovered: a leaver's contribution can vanish from the export
  entirely if the dish is later displaced and the trail row ages past the 50-row cap. That is the
  already-accepted displacement gap, but it weighs more here — the leaver has no in-app fallback.
  BUT-1971, 2026-08-31

- **OPEN, named rather than left to be found: THREE other membership-removal paths do NOT cut
  group-menu access.** `cutGroupMenuPlanAccess` is wired only into `removeChatGroupMember`.
  `stageBackstopRemovals` (`enforce-group-minor-membership.ts`) — the CHILD-SAFETY eviction —
  and the category sync's eviction loop (`ensure-category-chat.ts`) both remove a member and
  leave their read and write access to every one of that group's weeks intact. The minor-safety
  one is the highest-stakes: a minor evicted for their own protection keeps write access to the
  group's menu. Not a regression — nothing cut before this build — but it is now an
  inconsistency rather than a uniform gap. Raised by the `cloud-functions-specialist` gate.
  BUT-1971, 2026-08-31

- **The union can create the only surviving record that a PASSIVE participant was ever on a
  week.** `contributorUserIds` unions every roster member, not only people who wrote something,
  so a member who never proposed, voted or edited gains a durable uid on the document at the
  moment they leave — where previously the roster entry was removed and nothing remained. For a
  contributor the array is belt-and-braces; for a passive participant it is new retention. It is
  what makes erasure able to find them, so it is not removable without giving that up. A
  minimisation question for Malin rather than a defect, and unasked.
  BUT-1971, 2026-08-31

- **The Admin SDK bypasses the 200-row contributor cap, and a plan pushed past it can never be
  saved by a client again.** `cutGroupMenuPlanAccess` unions without measuring, and nothing
  prunes the array client-side — pruning would drop uids, which is the one thing the array
  exists to prevent. Implausible (200 distinct uids on one week), unguarded, and the same
  bricking shape the emptied-roster entry above records; `weekly-menu-plans-rules.test.ts` pins
  the frozen-document behaviour so it is found in a test rather than in production.
  BUT-1971, 2026-08-31

- **`contributorUserIds` is STRIPPED from the Art. 15 bundle.** It is an erasure handle, not
  content: its only job is to let the deletion cascade find a plan after the roster stops
  naming someone, so it accumulates the uids of people who have LEFT the group. **No widget
  renders it**, and that is why the keep decision for other members' per-dish provenance does
  not reach it — that decision was re-grounded on 2026-08-30 precisely on the app now showing
  the voters by name, and the ground does not extend to a field the app never shows.
  Do NOT read the identically named field's keep on `unified_shared_shopping_lists` (BUT-1732)
  as authority: that entry itself records that arguing across collections by field NAME is the
  error it exists to document.
  Chosen conservatively without asking Malin, the way the `chat_groups` projection was;
  KEEPING it is hers to decide. Raised by the `firebase-backend-security` gate.
  BUT-1971, 2026-08-31

- **The contributor union is BOUNDED at 200 and skipped above it, losing erasability on that
  document rather than freezing the week.** The Admin SDK bypasses `firestore.rules`, so an
  unbounded union past `groupMenuContributorsWithinCap` would be accepted and would then refuse
  every subsequent CLIENT save of that week — the same bricking the emptied roster caused, one
  field over. The access cut still happens at the cap; only the recording is skipped, and it is
  logged at ERROR because nothing retries the step. Unlike the edit trail, which the client
  prunes on every write and which therefore heals itself, this array only grows: the freeze it
  would cause is permanent, which is why the bound is a skip rather than a truncation — dropping
  a uid is the one thing the array exists to prevent. The number lives in THREE languages now
  (Dart, rules, the Cloud Function) and all three are pinned against each other.
  BUT-1971, 2026-08-31

- **The append-only conjunct on `contributorUserIds` REFUSES a stale writer's whole save — the
  exact cost Malin was told was unacceptable for the edit trail.** BUT-1971 rejected an
  append-only rules conjunct on `editTrail` because it "would refuse the losing writer's whole
  write, breaking ordinary removals". The same shape now guards `contributorUserIds`, so a
  member whose cached snapshot predates another member's FIRST contribution to that week has
  their remove or undo denied outright rather than merged.
  It is accepted here because the frequency is not comparable: the trail changes on every edit,
  while this array changes only when a person who has never touched that week touches it for
  the first time. The screen is realtime-subscribed, so a retry succeeds. And the alternative
  is losing the handle that makes a departed member erasable at all, which is the whole point.
  Named rather than left to be discovered, because the cost is the one that was refused
  before. Raised by the `code-reviewer` gate. BUT-1971, 2026-08-31

- **`contributorUserIds` is a DISCOVERY handle, never a witness on a destructive gate — and the
  two files that could disagree about that now do not.** For part of the BUT-1971 follow-up the
  account cascade blocked its empty-roster DELETE when a departed contributor remained. That was
  wrong, and reachable by ordinary churn the same build created: B leaves a group, `cutGroupMenuPlanAccess`
  takes B off the roster and unions B into `contributorUserIds`, then A deletes their account —
  every roster empties, the contributor witness blocks the delete, and the document is left with
  an EMPTY `memberPermissions`. Every limb of this collection gates on that map, so nobody can
  read, write, re-plan or delete that ISO week again, on a deterministic id poll-close will mint
  once more. The provenance the block preserved was unreachable by everyone.
  A contributor is not a READER. The gate keeps the three witnesses that name readers, and
  `cutGroupMenuPlanAccess` already answers this shape the same way: a week no one can open is
  deleted rather than left standing. Caught by the `integration-reviewer` gate, which is the
  only pass that could see the two files ship opposite verdicts about one document.
  BUT-1971, 2026-08-31

- **The Art. 15 `delivered_notifications` section exports another user's NAME, inside the text
  of a friend-share win-back push.** `users/{uid}/notifications` is passed through unprojected
  rather than field-projected like its neighbour `exportNotifications`.
  **Why:** the section exists because BUT-1957 made the account-deletion cascade erase that
  subcollection. Projecting named fields would risk dropping a field the cascade erases and
  re-open the gap the ticket exists to close.
  (The export ⊇ erasure invariant is stated SCOPED in
  `docs/security/notification-analytics-retention.md`, per collection and with its one named
  exception. Do not restate it unscoped: it does not hold repo-wide, and this same commit
  falsifies an unscoped version of it twice — `analytics/notifications/effectiveness` is
  erased and deliberately not exported, and ten `users/{uid}` subcollections gained a deleter
  with no export section. That asymmetry is BUT-1992.)
  The first version of this change shipped three sentences asserting that no third party appears
  in these rows. That was FALSE and the `firebase-backend-security` gate measured it:
  `resolveContextualWinbackCopy` builds `"<namn> delade ett recept med dig"` from
  `shared_recipes.sharedByDisplayName` (`functions/src/analytics/winback-context.ts`), stored
  verbatim in `message` and `bodyShown` on `contextKey == 'ctx_friend_share'` rows. It is the
  NAME, not reliably a first name: `firstName()` splits on the first whitespace and falls back
  to the whole trimmed name when there is none. All three sentences were struck, not reworded.
  The name is KEPT because the requester received and read that exact push on their own device,
  so the bundle discloses nothing new, and redacting it would hand them a falsified copy of
  their own record. Decided on these facts alone — NOT by analogy to BUT-1772 (conversations)
  or BUT-1732 (shopping lists), which govern different collections; the BUT-1732 entry itself
  records that arguing across collections by shape is the error it exists to document.
  The section carries a `data_minimisation` sentence saying so, and that sentence is pinned by
  a test, because it is the only thing telling the data subject a third party is in there.
  **Named residual, not closed:** the sharer's name is baked into free text on the RECIPIENT's
  row, so it outlives the sharer's own erasure — `on-user-deleted.ts` tombstones
  `sharedByDisplayName`, but no id-keyed cascade reaches a copy sitting inside a sentence.
  Pre-existing; this change is what makes it exportable, and erasable through the recipient's
  deletion.
  **Chosen conservatively without asking Malin, the way the `chat_groups` projection was —
  STRIPPING the name is hers to decide, and it is open.**
  **Decision 2026-09-10 — Malin explicitly decided to RETAIN the name.** She was shown that
  the current implementation already retains it as a pass-through and that stripping the name
  was the remaining open choice. No code change is required. This supersedes the open question
  above.
  Residual worth knowing: because this is a pass-through, "every field is safe" is a property of
  two functions' CURRENT field lists, not of the shape. A writer that later stores a counterparty
  uid lands it in a GDPR bundle with no rules change and no red test. Raised by the
  `code-reviewer` gate as a follow-up rather than a blocker. BUT-1957, 2026-09-02

- **`users/{uid}/notifications` needs its own `firestore.rules` read block, and the Art. 15
  export section is dead without it.** Owner-only read; `allow write: if false`.
  **Why:** rules do NOT cascade — `allow read` on `match /users/{userId}` grants nothing on a
  subcollection beneath it. The collection had no block because every writer is the Admin SDK
  and no client had ever read it, so nothing was denied and nothing looked missing. The export
  is the first client read; without the block it returns its failure envelope for every user on
  every export while the retention doc claims the rows are exported — a gap that reads as
  closed. Writes stay `if false` because the rows record what the SERVER sent: a client able to
  write one could fabricate a notification it never received, and that record is now reachable
  through the export. `git log -S` confirms no client has ever written the path, so the closure
  breaks nothing.
  Found by the `firebase-backend-security` and `code-reviewer` gates independently. Three green
  manager tests could not see it: `fake_cloud_firestore` enforces no rules. Proven by
  `delivered-notifications-rules.test.ts`, which tests the LIST shape production actually issues
  — a `get()`-only proof would not have covered it — plus a collection-group deny; both mutants
  killed. BUT-1957, 2026-09-02

- **The `poll_votes` block gate FAILS OPEN on a missing mirror, and absence has FOUR
  meanings the rule cannot tell apart (BUT-1917, 2026-09-05).** `notBlockedByAnyoneHere()`
  permits the vote when `users/{uid}/block_mirror/current` does not exist. Absence means:
  nobody has ever blocked this person; the first block landed but the trigger has not run;
  the account was erased; or `rebuildMirrorFor` deleted the mirror as an orphan. Only the
  first is safe to permit. Failing CLOSED was rejected because it refuses every vote from
  every user until a backfill writes a document for all of them.
  The fourth meaning was CLIENT-REACHABLE and is now closed: the orphan check keyed on
  `users/{uid}`, which `firestore.rules` lets its owner DELETE, so the constrained person
  could delete their own profile and disarm their own mirror — permanently, since the weekly
  pass ran the same check and deleted it again, counting it as `skipped` so the run that
  disarmed the control still logged clean. `rebuildMirrorFor` now asks **Auth**, not
  Firestore. Pinned by `deleting your own PROFILE does not delete your mirror`, mutation-probed.
  That fix trades transactional atomicity for correctness, and the residual it leaves is
  WIDER than the one it replaces on the erasure path, measured: `auth.deleteUser` is the LAST
  step of `requestAccountDeletion`, after the `block_mirrors` sweep, after `deleteUserProfile`
  and after `probeResidualData` — so throughout an erasure the check answers "exists" for the
  user being erased, where the old document-keyed check answered "gone" from tier 3 onward.
  A trigger landing late in the cascade therefore writes a mirror under the erased uid's path.
  The weekly pass does reach it: `reconcileMirrors` no longer fast-paths an EMPTY stored
  mirror, which is exactly that orphan's shape and which it used to skip forever while three
  comments claimed otherwise. Two gates measured that independently.
  Raised by the `firebase-backend-security` and `cloud-functions-specialist` gates, which
  measured the same false sentence independently. BUT-1917, 2026-09-05

- **A TRUNCATED mirror silently under-blocks, and the `truncated` flag has no reader
  (BUT-1917, 2026-09-05).** `sync-block-mirror.ts` caps at `MAX_MIRROR_ENTRIES = 1000` and
  stamps the flag; the rule reads only `blockedByUserIds`. Above the cap a blocker falls off
  and stops being enforced. Both queries use `.limit(cap + 1)` with **no `orderBy`**, so
  truncation keeps the lexicographically lowest `{blockerId}_{blockedId}` document ids — a
  harasser with ~1000 sockpuppet accounts can therefore inflate their OWN mirror until a real
  blocker sorts off the end. Implausible pre-launch, and denying while truncated would refuse
  every vote from anyone blocked by that many people. Pinned GREEN by B11 in
  `poll-votes-rules.test.ts`, so the day somebody adds the conjunct that test reddens and
  names the decision being reversed. Raised by the `cloud-functions-specialist` gate.
  BUT-1917, 2026-09-05

- **READ of a poll tally is deliberately NOT block-gated, and neither is DELETE
  (BUT-1917, 2026-09-05).** Hiding the tally from a blocked person would tell them a block
  exists, turning a silent control into a notification. Delete stays open because erasing
  your own row (Art. 17) cannot depend on somebody else having blocked you. B7 and B8 pin
  both. BUT-1917, 2026-09-05

- **The gate is ONE-DIRECTIONAL in the rules and TWO-DIRECTIONAL in the client tally, and
  message DISPLAY stays one-directional (BUT-1917, 2026-09-05).** The rule refuses the
  blocked person's vote and lets the blocker vote normally — refusing the blocker would
  punish the person who used the safety feature. The on-screen tally and `closePoll`'s winner
  resolution both strip BOTH directions, from one set, because filtering the count but not
  the winner makes the number and the recipe contradict each other. What that person SAYS
  stays visible: hiding it would disclose the block. The asymmetry is the decision; do not
  harmonise it. Pinned by `the ASYMMETRY: their ballot goes, their MESSAGE stays`.
  BUT-1917, 2026-09-05

- **The rule is NOT retroactive, and the client strip is a DISPLAY control, not a server one
  (BUT-1917, 2026-09-05).** Rows written before the rule landed stay on the document; B6
  pins that a blocked voter can no longer STEER such a row, not that it is removed. The
  window between a `blocks` write and the trigger's mirror write is NARROWED by `retry: true`
  and the weekly reconciliation, never closed — closing it would mean reading `blocks` per
  participant, which is the 10-access cap the mirror exists to avoid. Bounded in practice
  because `closePoll` reads `blocks` from the SERVER, so a vote slipping through the lag
  window still cannot decide the week. The reconciliation is LAST in a weekly chain that
  skips tail tasks under budget pressure, so the only net under a silent safety control is
  the first thing dropped. BUT-1917, 2026-09-05

- **The client can now ENUMERATE everyone who blocked it, and that capability is what buys
  the two-directional tally (BUT-1917, 2026-09-05).** `FirebaseBlockRepository` gained three
  readers on `where('blockedId', isEqualTo: uid)`, permitted by the `blocks` read limb's
  second disjunct. This is wider than `isBlockedBy`, which only answers about a uid the client
  already holds: enumeration returns blockers the client has no other way to name, and
  `public_profiles/{uid}` resolves each to a name and avatar. Nothing renders the set — it
  reaches only the ballot strip — so the exposure is to a hand-rolled client.
  It sits ACROSS the grain of this same change's `block_mirror` deny block, which refuses the
  owner that very list, and across the grain of BUT-2018 — where Malin decided on 2026-09-05
  to drop `incoming_blocks` from the Art. 15 bundle entirely. That decision is recorded on the
  ticket and is NOT yet built, so the export still ships the section today.
  **Open for Malin, and named rather than buried:** the rule could be split (`allow get` both
  directions, `allow list` blocker-only), which would kill all three readers and the client
  half of the tally. What that half actually covers is votes cast BEFORE the rule landed, and
  the app is not live, so today it covers nothing. Bounded at `maxIncomingBlocks = 1000`,
  mirroring the server cap, because the incoming set is chosen by OTHER people and nothing
  rate-limits a `blocks` create. Raised by the `firebase-backend-security` gate.
  BUT-1917, 2026-09-05
  **CORRECTED 2026-09-05, same day, by the whole-range push review.** "The client can now
  ENUMERATE" is false as a novelty claim: `FirebaseDataExportRepository.getIncomingBlocks`
  (`lib/repositories/firebase/firebase_data_export_repository.dart:687`) already ran
  `where('blockedId', isEqualTo: userId)` from the Flutter client, under the same read limb,
  before this change. BUT-1917 added three readers on a DIFFERENT repository; it widened no
  permission and introduced no capability.
  This changes what the open question costs, which is why it is corrected rather than left:
  the split it offers Malin (`allow get` both directions, `allow list` blocker-only) would
  also kill the Art. 15 `incoming_blocks` section, not just the ballot strip. That section is
  the one BUT-2018 already decides to remove — so the two questions are the same question,
  and should be put to her together.
  **SUPERSEDED 2026-09-09 by BUT-2018, which is built.** `SocialExportManager.exportBlocks`
  returns only `outgoing_blocks`, and `FirebaseDataExportRepository.exportIncomingBlocks` is
  deleted. Retired verbatim: "That decision is recorded on the
  ticket and is NOT yet built, so the export still ships the section today." Retired verbatim:
  "the split it offers Malin (`allow get` both
  directions, `allow list` blocker-only) would
  also kill the Art. 15 `incoming_blocks` section, not just the ballot strip. That section is
  the one BUT-2018 already decides to remove — so the two questions are the same question,
  and should be put to her together." The split now costs the ballot strip alone. Retired
  verbatim: "`FirebaseDataExportRepository.getIncomingBlocks`
  (`lib/repositories/firebase/firebase_data_export_repository.dart:687`)" — the method was
  named `exportIncomingBlocks` and no longer exists. The correction's own point stands: the
  enumeration capability predates BUT-1917 and that ticket widened no permission.

- **Making the tally two-directional WIDENS an existing provenance gap on the group menu, and
  that is named rather than left to be discovered (BUT-1917, 2026-09-05).** `closePoll`
  resolves `votedInBy` from the FILTERED poll, so the group weekly menu's voter sheet — the
  surface BUT-1971 built specifically to earn its Art. 15 keep — omits anyone the closer has
  blocked, and now anyone who has blocked the CLOSER too. A member can therefore remove their
  own name from that sheet by blocking whoever closes the poll. Pre-existing in the outgoing
  direction (BUT-1909); this change adds the second direction. Not fixed here because the
  winner must stay filtered while the provenance probably must not, which is a decision rather
  than an edit. Raised by the `integration-reviewer` gate. BUT-1917, 2026-09-05

- **`parse_corrections_v2` is DELETED by the reset script while `metrics` is LEFT ALONE, and
  the ground is CONTENT rather than identifiability (BUT-2028, 2026-09-07).** `metrics` sits in
  `COLLECTIONS_DELIBERATELY_UNTOUCHED` — the register, which the script neither deletes nor
  protects — and NOT in `COLLECTIONS_TO_KEEP`, which is the list with runtime teeth. The
  register's own convention is that a collection carrying a verdict is filed per that verdict,
  citing it; this entry is that verdict. Malin's explicit
  call, made with both collections on the table. A correction row carries the user's own
  words — `toValue` is what she typed into the field, `fromValue` is the parser's output over
  a third-party page that she chose to correct — scrubbed by `scrubPii` and truncated to
  `MAX_VALUE_CHARS`, and still text a person wrote or edited. That is the same ground as
  `llm_response_samples`. `metrics` is aggregates with no uid and no text a person wrote
  (the first wording said "integers per ISO week and no text" — struck 2026-09-07, measured
  false: `north-star-weekly.ts` writes ratios, an `isoWeek` string and three timestamps.
  The decision is unaffected; the description was wrong), so a reset that
  takes what people wrote does not reach it.
  **She was shown** that this restarts the parse-quality corpus from zero. **She was NOT
  shown** a measurement of how large that corpus is; nobody has counted it against
  production.
  The uid and recipeId arrive pre-hashed, and the `recipeIdHash` resolves to nothing. That was
  the first mechanism written into the code comment, and it decides nothing — nothing is
  orphaned either way. Do not re-argue the call from it, and do not "harmonise" the two
  collections in either direction.
  (An earlier wording opened this paragraph with "The row also carries no personal data" and
  called it TRUE. Struck 2026-09-07: whether the row is personal data is not settled here, and
  a flat assertion that it is not would have been cited as a finding that the collection is out
  of scope. The decision is unaffected — it never rested on this. A first replacement said the
  hash was recomputable and therefore pseudonymisation; that was struck the same day, measured
  false — `ParseCorrectionUploader.hashId` salts with a per-install `Random.secure()` value held
  in SharedPreferences that is never sent, so the server holds no salt. Settling the legal
  question needs its own ADR, not a sentence here.)

- **The reset script's Phase 4 COUNTS and JUDGES; it does not sweep a second time (BUT-2028,
  2026-09-07).** Malin's explicit call, against the `cloud-functions-specialist` gate's own
  recommendation on the ticket, which was to repeat the Firestore sweep at the end to catch
  what the triggers wrote behind the first one.
  **She was shown** that the kill switch (`shared/reset-kill-switch.ts`) removes the cause
  rather than the symptom, and that a second sweep buys a stronger claim about residue and no
  claim at all about completion — `onUserDeleted` is gen1, with no bounded delivery time and
  no `retry`, so no stopping rule based on elapsed time or number of passes is correct.
  **She was NOT shown** a measurement of how much residue a real run leaves. Do not add the
  sweep back without one, and do not read the absence of a second pass as an oversight.
  (An earlier wording added "no live run has been made since the script became executable".
  Struck 2026-09-07: unmeasured, and contradicted by `reset-user-data.ts` in the same commit —
  whether a run has happened is not answerable from this repo, since the only record is
  `ops/resets/{runId}.json` in the Storage bucket, which nothing here reads.)

- **`ingredient_suggestions` gets BOTH GDPR legs, and that is the decision (BUT-2028,
  2026-09-07).** Malin's explicit call, shown the alternative of
  closing the door instead (`allow create: if false`) and its cost. Nothing in `lib/` creates
  a suggestion, and `onSuggestionCreated` updates rows rather than creating them — so what keeps the
  collection reachable is the `allow create` limb in `firestore.rules`, which lets any
  signed-in client write a row keyed to their own uid.
  `deleteIngredientSuggestions` (with a leg in `probeResidualData`) and the Art. 15 export
  section therefore ship together. The point is that the FIRST client write
  is erasable and exportable on the day it happens rather than the day someone notices it.
  Do not delete either leg as dead code; the pair is what makes the open door safe.

- **The Art. 15 `ingredient_suggestions` section is PROJECTED (BUT-2028, 2026-09-07).**
  `ContentExportManager._ingredientSuggestionFields` is an ALLOWLIST, so the section fails
  closed: a field it does not name is withheld. Two fields the declared type
  (`functions/src/ingredients/on-suggestion-created.ts`) carries are deliberately omitted —
  `reviewedBy`, a moderator's raw uid, and `reviewNotes`, internal moderation text. No widget
  renders either, which is the `chat_groups` precedent rather than the BUT-1732/BUT-1772 keeps: those decided different collections, and
  the BUT-1732 entry itself records that arguing across collections by shape is the error it
  exists to document.
  `userId` is neither kept nor withheld as a decision — it is the requester's own uid and the
  field the query already filters on.
  The cost of failing closed is real and is why the section carries a `data_minimisation`
  line: the collection's create rule uses `hasRequiredFields`, not `hasOnly`, so a client can
  store fields outside the declared type, and the allowlist would then drop the requester's
  OWN content — an Art. 15 defect in the other direction.
  **Chosen conservatively WITHOUT asking Malin, the way the `chat_groups` projection was.
  KEEPING `reviewedBy`/`reviewNotes` is hers to decide, and it is OPEN.**
  **Named residual, not closed:** if a moderator is themselves a user of the app, their uid
  in `reviewedBy` sits on somebody else's row and is reached by no cascade query, no probe
  and now no export. The projection makes it invisible; it does not make it erasable.
  Second residual: `deleteIngredientSuggestions` reads unbounded, on a collection whose create
  limb has no `rateLimitWrite` — same shape as `deleteCookSnaps`, and bounded by BUT-2038
  rather than here.
  Raised by the `firebase-backend-security` and `code-reviewer` gates.
  BUT-2028, 2026-09-07

- **`users/{uid}/rateLimits` INHERITS `rate_limits`' Art. 15 exemption rather than getting a
  decision of its own, and the DPO residual beside it is now measured NON-EMPTY for the first
  time (BUT-2040, 2026-09-08).** The camelCase spelling is one collection under two spellings,
  not two collections: commit `b9a95bd02` (2026-03-19) changed
  `FirestoreCollections.userRateLimits` from `'rateLimits'` to `'rate_limits'`, and
  `firestore.rules` has no block for the camelCase path, so no client can create a new row.
  That rename commit touches the CONSTANTS file, not the writer — the commit touching the
  writer (`7854e2a8a`) renames nothing, and it was cited as the proof before anyone ran the
  two commands. So the inheritance is evidenced by a rename, which is NOT the "arguing across
  collections by NAME" error BUT-1732 exists to record.
  What it inherits is Malin's explicit call of 2026-09-03 (ADR-0011): EXEMPT, made AGAINST the
  recommendation to export it, weighing bundle legibility higher.
  **ASKED AND ANSWERED 2026-09-08: the exemption STAYS inherited.** The entry first shipped
  saying the inheritance was chosen without asking her and that giving the legacy spelling its
  own decision was hers. It was put to her the same day, with the recommendation to leave it
  inherited on the ground that two decision records about one fact are the drift BUT-1732
  exists to document. She took it. There is no separate decision for the camelCase spelling,
  and one must not be written.
  **Named and open:** the exemption group's own header already says that for an account still
  holding legacy rows they are erasable but WERE never exportable, and that whether that is
  worth an export section is Malin's and has not been asked. Until now nobody knew that set
  was non-empty.
  **ASKED AND ANSWERED 2026-09-08: NO Art. 15 export section is built for `rateLimits`.** She
  was shown that the measured set is 5 rows on two pre-launch test accounts (see the
  provenance note below), and that
  `admin/reset-user-data.ts` empties it on its next run because it enumerates rather than
  consulting a list — so the residual is self-clearing before there is any real subject to
  owe a bundle to. The question is REOPENED, not closed, if that set is ever non-empty with
  live users in it. Nobody is watching for that; it rests on the same dry run as everything
  else in this entry.
  **SUPERSEDED 2026-09-08, same day, by the commit-gate review — the MECHANISM in the
  paragraph above is wrong, and it is the premise Malin answered on.** That paragraph says
  `admin/reset-user-data.ts` "empties it on its next run because it enumerates rather than
  consulting a list". The enumeration half is true. The "next run" half is not: a DRY run
  deletes nothing — `deleteCollection` returns a `count()` and `docRef.delete()` sits behind
  `if (!dryRun)` — and the runbook shipped in this same commit instructs a DRY run before
  launch (BUT-2045). Only a LIVE run empties it, and no live run is known to have happened:
  the script was inert 2026-03-19 to 2026-09-05 (BUT-2010), and the only record a run leaves
  is `ops/resets/{runId}.json` in Storage, which nothing in this repo reads.
  **The DECISION is unchanged and still Malin's; what is withdrawn is the sentence saying the
  residual clears itself.** It clears when someone runs the script live, which is a thing a
  person must do, not a thing that happens. Raised independently by the
  `firebase-backend-security` and `integration-reviewer` gates.
  The population figure it rests on — 5 rows, 2 Auth users — was measured by the dry run
  against butlery-app-1 on 2026-09-07 and re-measured 2026-09-08; that output is not
  committed anywhere, so it is attributed, not reproducible from this repo. The set being non-empty does not change the decision; it changes what the
  unasked question is worth.
  The deleter side is NOT a deviation and is simply a defect closed: `probeResidualData`
  enumerates while the deleter walked a hand-written list, so every such erasure reported
  `gdprCompliant: false` about itself, correctly and unclearably. BUT-2040, 2026-09-08

- **A `friend_requests` / `social_requests` row names TWO people, and erasing either
  account deletes the whole row — including the counterparty's record of a request they
  sent or received (BUT-2044, 2026-09-08).** `cleanupSocialRequests` runs two queries
  (`fromUserId`, `toUserId`) and deletes every match, staging one `audit_logs` row per
  delete with `targetUid` set to the OTHER party. BUT-2044 extended that same function to
  the pre-rename spelling rather than copying it, so the behaviour is unchanged and one
  implementation carries it.
  **Written down because it was NOT inherited from a decision — it was inherited from
  CODE.** No entry in this file records that the trade was ever put to Malin for
  `social_requests` itself, so "it inherits" describes what the code does, not a call
  somebody made. Chosen conservatively without asking her; deciding whether a counterparty
  keeps their copy of a request is hers, and it is open.
  Also open, and the reason this is not merely academic: the row carries a free-text
  `message` one person wrote to the other, so the deleted copy is content, not just a
  pointer. BUT-2044, 2026-09-08

- **Moving a `friendCategories` row to the live spelling GRANTS ITS MEMBERS A READ they did
  not have (BUT-2044, 2026-09-08).** `firestore.rules` carries a collection-group rule
  letting any uid in `friendUserIds` read a `friend_categories` row; the pre-rename
  camelCase path has no block at all, so a row sitting there was readable by nobody but the
  Admin SDK. `admin/migrate-friend-categories.ts` moves it, and the members named inside it
  can then read it.
  **Malin's explicit call, 2026-09-08**, taken over the alternative: building a new
  `firestore.rules` read block for the dead spelling so the Art. 15 export could reach it
  there. The export runs on the CLIENT SDK, so without a block every export read of that
  path is denied for every user — the choice was a new rules surface for a spelling nothing
  writes, or moving the row onto the reviewed path. She chose the move.
  Accepted because it is the SAME access every other category of that owner already grants,
  and because it is what makes the row erasable by `cleanupGroupMemberships` — which queries
  `friend_categories` and therefore never reached the orphan, so other people's uids inside
  it survived THEIR erasure too.
  Recorded here rather than only in the script's header, because a plan greps these files
  and not a one-time script. Raised by the `firebase-backend-security` and
  `cloud-functions-specialist` gates. BUT-2044, 2026-09-08

- **A `system_events` row about a report the ERASED USER FILED is DELETED, and the row about
  a report FILED AGAINST THEM is KEPT with the identifier nulled (BUT-2032, 2026-09-08).**
  `deleteModerationSystemEvents` derives both halves from the two outcomes already decided on
  the SOURCE collection rather than inventing a third policy for one event: `deleteUserReports`
  hard-deletes the `reports` document when the reporter erases, and
  `anonymizeReportsByContentOwner` (BUT-781) keeps the row and nulls `contentOwnerId` when the
  reported person erases.
  **The delete half is Malin's explicit call, 2026-09-08 (ADR-0016)**, taken over Trust &
  Safety's alternative of nulling `details.reporterId` and keeping the row for audit symmetry.
  She was shown that under her choice an admin reviewing an old `moderation_threshold_reached`
  alert cannot see that a report was ever filed there — silence and "no report" become
  indistinguishable. She was NOT shown any measurement of how often a reporter erases with
  live reports outstanding; nobody has counted it, and the app is not live. The T&S condition
  rides along: `docs/ops/moderation-runbook.md` states the post-erasure behaviour per row
  shape, so the console reader is not misled by that silence.
  The threshold row is deleted rather than anonymized because its document id IS the uid.
  Both legs are found by QUERY (`details.userId`, `details.reporterId`), never by rebuilding
  the id, so a row whose id ever departs from the convention is still reached and no audit row
  is staged for a document that never existed.
  BUT-2032, 2026-09-08

- **The step runs in the CASCADE and stages its own audit rows — the first
  `stageCascadeAuditEntry` calls in `account-deletion-cascade.ts` (ADR-0014, 2026-09-08).**
  Placement is forced: `probeResidualData` runs BEFORE `auth.deleteUser` and `onUserDeleted`
  after it, so a trigger-owned step with a probe leg turns every affected erasure into a false
  `gdprCompliant: false` — the BUT-2044 defect. The plan then accepted the cascade's
  zero-audit posture on the ground that the step "mirrors BUT-781". The panel measured that
  BUT-781's anonymization runs in the TRIGGER, where it DOES stage a row per mutation, so the
  analogy carries the action and not the record. Decided by the priority order
  (data-integrity above cost), roughly one extra write per mutated row on a path that runs
  once per account. Do not "align" this step with the rest of the cascade by removing the
  audit staging; the rest of the cascade is what is out of line.
  BUT-2032, 2026-09-08

- **`system_events` is NOT in the Art. 15 export, and the decision is recorded HERE rather
  than in `EXPORT_EXEMPT` (BUT-2032, 2026-09-08).** **Malin's explicit call, 2026-09-08**,
  over the alternative of building an export section: `firestore.rules` gives the collection
  `allow read: if isAdmin()` and no write limb at all, so exporting it would mean opening a
  client read on an admin surface. It is an internal ops log.
  The entry cannot live in `EXPORT_EXEMPT`: that map is scoped to `USER_SUBCOLLECTIONS`, and
  `scenario_exportCoversEveryDeletedSubcollection` fails any exemption naming something absent
  from that list — a top-level collection reddens it. The precedent for a Tier-1 top-level
  collection (`ingredient_suggestions`, BUT-2028) is to ship an export section instead, which
  is exactly what this decision declines to do, so there is no registry for it to sit in.
  BUT-2032, 2026-09-08

- **`onReportCreated` has NO ordering relationship to account deletion, so a row naming an
  erased uid can be written AFTER the erasure — accepted, not closed (BUT-2032, 2026-09-08).**
  It is an `onDocumentCreated` trigger on `reports/{reportId}` that re-throws for retry, so a
  report filed seconds before an erasure, or a delivery retried across it, lands a fresh
  `content_report` row afterwards and nothing sweeps it. This is a THIRD category the cascade
  has no concept for: neither cascade-owned nor trigger-owned, both of which are defined by
  their ordering against `auth.deleteUser`.
  **Malin's explicit call, 2026-09-08**, over the alternative the panel named beside it: a
  reconciliation pass, the way `runReconcileBlockMirrors` closes the identical race on the
  block mirror. The window requires a report created in the same seconds as an erasure.
  Nobody has measured how often that happens; the app is not live. Raised by the
  `Codebase Archaeologist` seat, which was the only pass looking for it.
  BUT-2032, 2026-09-08

- **`user_moderation` is deliberately OUT of BUT-2032, and its erasure is a Trust & Safety
  decision before it is a GDPR one (ADR-0015, 2026-09-08).** The document id is the reported
  person's uid and `reportHistory` is an array of maps each carrying a `reporterId`. No
  cascade, no probe, no export reaches it — a real and larger Art. 17 residual than the one
  BUT-2032 closes.
  The plan proposed folding it in; T&S showed that `reportHistory` is the only data surviving
  the REPORTER's own erasure that can answer whether one account repeatedly reports the same
  target (`reports` carries `reporterId` too, but `deleteUserReports` hard-deletes those rows
  — measured), i.e. Butlery's only signal against report-brigading, DSA Art. 23 territory.
  Decided by the priority order: user-safety above the shared-truth consistency argument.
  If it is ever built, the array rewrite must read `reportHistory` INSIDE the transaction that
  writes it, with contention retry — the live writer uses `arrayUnion` in its own transaction,
  and a `get()` followed by a later `update()` silently drops a report landing in between.
  **SUPERSEDED 2026-09-08 by the BUT-2046 entry below, on the same day.** Three sentences here
  no longer describe the code. "`reportHistory` is the only data surviving the REPORTER's own
  erasure that can answer whether one account repeatedly reports the same target" and
  "Butlery's only signal against report-brigading": the field is gone, its rows live in a
  `report_history` subcollection, and `deleteReportHistoryByReporter` erases them on the
  reporter's own erasure. And "the array rewrite must read `reportHistory` INSIDE the
  transaction that writes it": there is no array to rewrite — the hazard it names was removed
  rather than satisfied, and the migration is what carries the transactional requirement now.
  The SCOPE call this entry records was correct when made, and the T&S decision it protected
  was taken.
  BUT-2032, 2026-09-08

- **`user_moderation.reportHistory` becomes a `report_history` SUBCOLLECTION, and the
  brigading signal it could have carried is deliberately NOT built (BUT-2046, 2026-09-08).**
  Each entry names a REPORTER — another person's uid — and Firestore cannot query a uid
  inside an array of maps, so before this the uid was reachable by no erasure path and by no
  read: `deleteUserReports` could delete the document keyed on the erased user's OWN uid and
  nothing more. Same move BUT-1832/1835 made with `voterIds`, for the same reason.
  **Malin's explicit call, 2026-09-08**, over the alternative of building a queryable
  reporter-side counter first (DSA Art. 23) and erasing afterwards. She was shown that the
  GDPR gap stays open until such a counter exists, and that nothing is lost today: measured
  the same day, NO code in this repo reads the collection — the only references are the
  writer itself and the reset list — and the array shape cannot answer the brigading question
  anyway. This ANSWERS the question ADR-0015 deferred rather than reversing it.
  The measurement's limit, stated: the admin dashboard is a separate app this repo cannot
  grep. If it ever read `reportHistory` as an array, the migration breaks it.
  **Measured against butlery-app-1 on 2026-09-08, after the build and before any deploy:
  `user_moderation` holds ZERO documents and `reports` zero rows**, so no legacy array exists
  anywhere and the migration has nothing to move. That output is attributed, not reproducible
  from this repo — it was an Admin-SDK read run by hand, committed nowhere. It does not make
  the migration removable: it is what the erasure path needs the day a first report is filed
  on an account that predates the deploy.
  BUT-2046, 2026-09-08

- **The report rows carry a 180-day TTL (BUT-2046, 2026-09-08).** **Malin's explicit call**,
  over keeping them indefinitely with a dated note. The purpose they were kept for is the one
  deliberately not built, and storage without a purpose is what Art. 5(1)(e) is about. Same
  retention as the audit logs and as `report_processing_markers`, the sibling written in the
  same transaction. It is also what eventually removes a row the late-trigger race writes
  after the cascade's sweep has run.

- **The whole of `user_moderation` stays out of the Art. 15 export, and the two halves rest
  on DIFFERENT grounds — only one of which is strong (BUT-2046, 2026-09-08).**
  Withholding the REPORTERS' identities is a clean Art. 15(4) call: they are third parties,
  and disclosure would expose them.
  Withholding `totalReports`/`lastReportedAt` is NOT. Those are the requester's own aggregate
  about themselves, and Art. 15(4) does not reach a subject's own data. The ground is that
  disclosing an in-progress moderation count tells a reported person that review is under way,
  which invites account-switching and undermines the moderation itself. **That is a weaker
  position and is recorded as one.** **Malin's explicit call, 2026-09-08**, made after the
  panel showed her that the single "whole collection" justification she was first given
  covered only the reporter half; the alternative on the table was exporting the count alone.
  The two grounds must not be merged back into one sentence: that merge is the defect this
  entry exists to record, and it is the same shape as arguing across collections by analogy.
  BUT-2046, 2026-09-08

- **A reported person can erase their way out of an open moderation review, and no legal hold
  stops them (BUT-2046, 2026-09-08).** `deleteModerationRecord` removes the strike record and
  every row beneath it, including when `totalReports` has already crossed the five-report
  threshold and a review is outstanding. Named rather than left to be discovered; not weighed
  by Malin, because Art. 17 has no exception this build could rely on and inventing one is a
  legal question, not an implementation choice.

- **The migration is what makes a reporter's uid erasable at all, and it is not run by
  shipping (BUT-2046, 2026-09-08).** `admin/migrate-report-history.ts` moves each legacy array
  entry into the subcollection; `deleteReportHistoryByReporter` only reaches rows it has
  moved. Until a LIVE run happens, a reporter's uid inside another person's un-migrated
  document is reached by no code path. It must run only AFTER the new writer is deployed —
  an old writer appending to the array while the script clears it loses a report — and the
  per-document transaction covers a write landing DURING the run, not one landing after it.
  A dry run deletes nothing. Do not describe the residual as closed on the strength of the
  script existing: that is precisely the BUT-2010/BUT-2040 failure, where a written-but-unrun
  script was treated as having cleared what it never touched. The completion evidence is a
  live run reporting zero remaining `reportHistory` fields.
  **RAN LIVE 2026-09-09, after the writer deploy:**
  `{"mode":"live","scanned":0,"moved":0,"skippedExisting":0,"emptied":0,"failures":[]}`.
  Measured against butlery-app-1 immediately before it: `user_moderation` held 0 documents,
  0 carrying a legacy `reportHistory` array, and `reports` held 0 rows. The residual is
  therefore closed by there being nothing to migrate rather than by the script having moved
  anything — the gap was real in the code and empty in the data. The output is attributed,
  not reproducible from this repo: a hand run, committed nowhere.
  Deploy order held: indexes (waited to READY), then functions
  (`onReportCreated`, `requestAccountDeletion`, both `ACTIVE`), then rules, then this.
  BUT-2046, 2026-09-08


- **SUPERSEDES the Art. 15 half of the `user_moderation` entry above, same day: the report
  COUNT IS EXPORTED (2026-09-08).** That entry withholds `totalReports`/`lastReportedAt` on the
  ground that "disclosing an in-progress moderation count tells a reported person that review
  is under way", and labels it the weaker of two grounds. It is weaker than that: withholding a
  subject's OWN data to protect an ongoing process is a GDPR Art. 23 restriction, and Art. 23
  requires a legislative measure. None was found for this. **Malin reversed her own call the
  same day, having been told that.**
  What ships: `user_moderation/{uid}` gains a `firestore.rules` read limb for its own subject,
  and the export section projects the two counters through an ALLOWLIST. The REPORTERS stay
  withheld — that half rests on Art. 15(4), which does reach third-party data, and is unchanged.
  **The rules limb's conjunct is a control rather than decoration.** Rules cannot scope a read by FIELD, and before BUT-2046 this
  document carried a `reportHistory` array whose entries each named a REPORTER — so a plain owner
  read on a document the migration has not moved hands the reported person the uid of whoever
  reported them, which is the exact Art. 15(4) disclosure the other half of this decision exists
  to prevent. The `firestore-rules-tester` gate MEASURED that on the emulator before the conjunct
  existed. An un-migrated document is now denied whole, which needs no promise that anybody ran
  `admin/migrate-report-history.ts`.
  The first version of this entry justified the limb by asserting the document "holds NOTHING but"
  the two counters. That was a claim about the WRITER; the collection is what it is about, and
  three gates found it independently. The sentence is struck rather than reworded.
  The reporters themselves live in the `report_history` subcollection, which has no block of its
  own and is therefore denied to everyone including its own subject.
  **The conjunct is `hasOnly(['totalReports','lastReportedAt'])`, not a deny-list naming
  `reportHistory`.** The deny-list covers the shape we know about; `hasOnly` also denies the day
  somebody writes a field nobody has decided about — a moderator uid on a `lastReviewedBy`, say —
  instead of it becoming owner-readable because no human noticed. Both spellings were measured
  against six states by the `firestore-rules-tester` gate; their profiles differ on exactly that
  row.
  It carries a `resource == null` arm, and that arm is not a formality: the document exists only
  once somebody has reported you, so without it the rule denies every user who never has been, and
  the export section would return a FAILURE envelope where it should return "nothing to report" —
  the same BUT-1957 shape the block exists to prevent, reintroduced by the fix for the previous
  finding. Two gates measured that independently on the absent document.
  Pins: UM4 (the subcollection deny, which must never be "simplified" into a wildcard), UM5 (the
  un-migrated document), UM6 (no write limb), UM7 (the collection-group route), UM8/UM9 (the
  absent document, owner and stranger), UM10 (the undecided field), and
  `firebase_data_export_repository_moderation_test.dart` for the projection — which three gates
  found was executed by NOTHING, because every test faked the repository method it lives in.
  **The price, stated where the person who will pay it reads:** `hasOnly` couples the read to
  every WRITER of that document. The day someone legitimately adds a field — the moderator tool
  writing a `lastReviewedBy`, this entry's own example — the whole document becomes unreadable to
  its subject and the Art. 15 section fails closed and LOUD, carrying a warning and a
  `data_completeness` line for every reported user until the rule and the Dart projection are
  updated together. That is the intended direction, and it is easy to meet as an outage first.
  The key set lives in three languages — the rule, the Dart projection and the Cloud Function's
  write payload. The first two are now compared MECHANICALLY by
  `rules_allowlist_drift_test.dart`, which reads both out of their source files; the writer is
  still coupled by prose alone, and a key-set assertion over its payload is its own ticket.
  Three drift directions, and only two are loud: rules wider than the projection leaks a field
  nobody decided about; the projection wider than rules denies the whole document and fails the
  section for every reported user. **The third is SILENT** — rules and the writer widen together
  while the projection does not, and the new field is simply dropped from the bundle with nothing
  reddening. That is the direction the drift test cannot see, because it compares the two halves
  that now agree.
  UM8 was itself VACUOUS when first written: this suite shares one emulator and clears nothing
  between tests, so an earlier test's seed made "absent" a lie, and the case passed with the null
  arm deleted. It deletes the document first now.
  **Deploy order for this change is load-bearing and is NOT the order BUT-2046 states:** the
  functions (the new writer) go BEFORE the rules, or the old writer is still creating the exact
  documents the conjunct then denies.
  ADR-0017 carries the reversal. BUT-2046 follow-up, 2026-09-08

- **A legal hold for open moderation cases is DECIDED and NOT BUILT (2026-09-08).** The
  BUT-2046 entry says "a reported person can erase their way out of an open moderation review,
  and no legal hold stops them … not weighed by Malin, because Art. 17 has no exception this
  build could rely on". **That last clause is false and is retired**: Art. 17(3)(e) covers the
  open-case window and 17(3)(b) the period once a DSA Art. 17 statement-of-reasons duty is live.
  DSA Art. 17 sits in Section 2, which Art. 19 does NOT exempt micro/small enterprises from.
  **Malin's explicit call, 2026-09-08: build the hold.** It is planned (`tasks/todo.md`) and
  reviewed by a four-seat panel, and it is NOT in this commit — the panel measured it as a
  larger change than the plan described, and a half-built erasure path is worse than a named
  gap. Until it ships, the residual stands exactly as the BUT-2046 entry describes it.
  What the panel added, and what the build must carry: a lawful hold must NOT be expressed as
  `gdprCompliant: false` (that field means "something went wrong" throughout the cascade, and a
  disclosed refusal is not that); `probeResidualData` would otherwise flip it false permanently
  with nothing able to clear it; the hold needs an OUTER TIME CAP independent of case-close,
  because a case nobody triages never closes; the notice owes the person the Art. 12(4)
  elements, i.e. the right to complain to IMY and to a judicial remedy; the predicate is
  `status != 'closed'` and nothing narrower; and the hold as scoped is ONE-DIRECTIONAL —
  `deleteUserReports`, the reporter leg of `deleteModerationSystemEvents` (ADR-0016, decided
  hours earlier) and `deleteReportHistoryByReporter` all destroy the same evidence with no
  status check, so a REPORTER's erasure still empties an open case.
  BUT-2046 follow-up, 2026-09-08

- **The legal hold for an open moderation case is BUILT, and it keeps the reported person's
  uid while it stands (2026-09-09).** The entry above says the hold is "DECIDED and NOT
  BUILT". It ships here. What it does: when the erased account is `contentOwnerId` on at
  least one `reports` row whose `status != 'closed'`, the cascade keeps
  `user_moderation/{uid}`, its `report_history` rows, and that uid on both the report and on
  the `system_events` row derived from it. Everything else in the cascade runs unchanged.
  **Malin's explicit call, 2026-09-09: keep the uid while the hold lasts** — a deviation from
  BUT-781, which nulls `contentOwnerId` when the reported person erases. She was shown the two
  alternatives and what each costs: nulling it anyway (the hold then preserves evidence nobody
  can attach to a person, which the Trust & Safety seat called theatre), and not building the
  hold at all (the residual stays named, she is the sole moderator, and the system holds zero
  reports). The uid is nulled when the hold lifts, through the same two anonymizers as today.
  **What she was NOT shown**, stated because an attribution is a claim about a person that no
  test can hold: no measurement of how long a real case stays open (there are no reports to
  measure), that the hold is one-directional, and that the `report_history` TTL was about to
  eat the evidence mid-hold. The last two are the build's responsibility and are closed below.
  **The decision lives in `erasure_holds/{uid}`, NOT as a field on `user_moderation/{uid}`.**
  That document's read limb is `hasOnly(['totalReports','lastReportedAt'])`, and the entry
  above states the price of that allowlist in its own words: "the day someone legitimately
  adds a field … the whole document becomes unreadable to its subject and the Art. 15 section
  fails closed and LOUD". A hold field would have been that day. Worse than the general case,
  because the hold is written BEFORE `auth.deleteUser`: an erasure aborting after that write
  leaves a LIVE account whose Art. 15 moderation section is broken permanently. The new
  collection has no `firestore.rules` block, so the terminal `match /{document=**}` denies
  every client. `firestore.rules`, the Dart projection and `rules_allowlist_drift_test.dart`
  are untouched by this change, and that is the point.
  **`report_history.expireAt` is rewritten to `holdUntil` on the held rows.** The TTL policy
  runs 180 days from when the REPORT was written; the hold runs 180 days from the ERASURE. A
  report filed a month before the account is deleted would have aged out mid-hold and left the
  sweep guarding nothing. Somebody else's rows keep their own clock.
  **`gdprCompliant` is untouched and must stay untouched.** It is driven by
  `failedCollections` alone; `retained` sits beside it. A lawful Art. 17(3) refusal is a
  compliant outcome, and folding it into that flag would report a correct erasure as a broken
  one with nothing able to clear the record. For the same reason `probeResidualData` skips
  the legs a hold KEEPS — `residual own moderation rows`, `residual moderation
  record`, `[system_events, "details.userId", "=="]` (the threshold alert, which carries the
  REPORTED person's uid) and `[system_events, "details.contentOwnerId", "=="]`, whose own
  comment calls it "the only thing that measures whether the ANONYMIZE half ran". The set must
  stay in step with `deleteModerationSystemEvents`'s `legs` array — two spellings of one
  decision, and the day they disagree the erasure lies about itself. Named by LOG LABEL, not by
  collection: `report_history` has two legs, and the other one,
  `residual report rows as reporter`, must NEVER be skipped — it is the reporter side, and
  silencing it would hide a real failure of `deleteReportHistoryByReporter`.
  **TWO anonymizers are held, not one.** `anonymizeReportsByContentOwnerWithDb`
  (`moderation/anonymize-reports.ts`) and the cascade's own `system_events` sweep
  (`account-deletion-cascade.ts`). A first version of this build named only the first; holding
  the report while nulling its ops-log counterpart is a half-held case, and it would also have
  tripped the probe leg above on every held erasure, permanently.
  **The predicate is `status != 'closed'` and nothing narrower, so an `actioned` case is still
  open.** `actioned` reads as finished — the moderator HAS acted — and is deliberately held
  until they close it. The cautious direction, and the consequence is stated rather than
  implied: the close button now decides when evidence is destroyed.
  **ONE-DIRECTIONAL, and this is a gap rather than a subtlety.** `deleteUserReports`, the
  reporter leg of `deleteModerationSystemEvents` and `deleteReportHistoryByReporter` carry no
  status check, so a REPORTER erasing their account still empties an open case. Out of scope,
  named rather than left to be discovered.
  **The Art. 12(4) notice is ONE-SHOT and unrecoverable.** It is shown in a dialog, awaited,
  before the sign-out navigation — the last moment anything can be shown, because the account
  is already gone and there is no signed-in surface afterwards. If the app is killed,
  backgrounded or offline in that moment, the person never receives it, and there is no second
  channel: email infrastructure does not exist (BUT-417).
  **The sweep runs FIRST in `DAILY_ANALYTICS_TASKS`, and that has a cost in both directions.**
  Last would put the only thing that ever ENDS a hold in the tail, which is what gets dropped
  under budget pressure — the mistake this repo has already paid for with a silent safety
  control. First means a slow sweep aborts the whole chain, because `runTaskChain` aborts on a
  timeout. What makes first position survivable is the sweep's own wall-clock budget
  (`SWEEP_DEADLINE_MS`), which stops early and defers the rest a day. `MAX_ERASURE_HOLD_SWEEP_ROWS`
  beside it DECLINES rather than truncating, like every sibling cap in this domain, but it bounds
  what is READ rather than how long the run takes. An unbounded, unbudgeted sweep in first
  position is the combination to avoid. The chain runs `retryCount: 0`, so a failed sweep waits a day —
  acceptable against a 180-day cap.
  **`erasure_holds` is in `COLLECTIONS_TO_DELETE`, not in the register-only list.** A reset
  run removes the reports and the moderation record a hold protects, so a hold left standing
  would point at nothing while keeping a uid past the reset that erased everything it guarded.
  `COLLECTIONS_DELIBERATELY_UNTOUCHED` has no runtime teeth and would have left exactly that —
  the same trap the `metrics` entry records.
  **The hold FAILS CLOSED on an unanswerable question.** If the predicate query or the hold
  write throws — so a case KNOWN to be open whose hold write fails is provisional too —
  `applyErasureHold` records a PROVISIONAL hold rather than resolving
  to "nothing was held"; if the TTL push throws, the hold document is already written and it returns THAT one
  (not a provisional) with `ok: false`. Either way the answer survives the failure — because `held` is what stops the cascade's moderation steps and the trigger from
  destroying the evidence, so a transient Firestore error would otherwise produce exactly the
  outcome Art. 17(3)(e) was invoked to prevent, irreversibly. A provisional hold is not a guess
  that a case is open; it records that we could not tell, and the sweep lifts it on the first
  clean run. The `onUserDeleted` read fails closed the same way, and for a second reason: a
  gen1 trigger has no `failurePolicy`, so an unhandled throw there costs the steps behind it.
  Three gates found the fail-open independently, and all three then found that my fix for it
  had the same shape one level down: the fallback write was itself unguarded, so a read failure
  followed by a write failure — one outage, both calls — would have dropped every cascade step
  behind step 13. It is wrapped, and the doubly-failed case is pinned. That case leaves NO
  handle, which is accepted and named: the uid stays on third parties' `reports` rows, reached
  by no cascade, probe, sweep or export.
  **The TTL push is STRICT and the lift is RE-PROBED**, because `commitInChunks` defaults to
  swallowing a failed chunk with a warn and returns rows MATCHED rather than commits that
  succeeded. Without the strict flag, held rows would silently keep dying on the report's clock
  while the two probe legs that would have seen them are the ones a hold skips. Without the
  re-probe, a swallowed anonymize failure would delete the hold document — after which a report
  still naming the erased uid is reachable by NOTHING: no cascade (the account is gone), no
  probe (it ran months earlier and has no `reports` leg), and no sweep (its only handle was the
  document just removed).
  **`held` is keyed on `resourceType`, not on `retained` being non-empty.** `RetainedRecord` is
  a general shape, so a length test would silently disarm the moderation probe legs the day a
  second Art. 17(3) hold ships over some other collection.
  **The `details.userId` threshold alert is held too.** That field carries the REPORTED
  person's uid, not the reporter's — `on-report-created.ts` writes `userId: contentOwnerId` —
  so deleting it while keeping the report would destroy the alert derived from it. The first
  version of this build got that wrong in code and described it wrongly in a comment; the
  comment was struck rather than reworded.
  **The Art. 12(4) notice renders the cap DATE the server sent**, never a number in the copy: a
  hardcoded "180 days" becomes a false promise to the person it is legally owed to the moment
  `ERASURE_HOLD_MAX_DAYS` changes. A missing date says less rather than saying something
  unmeasured.
  **RESOLVED 2026-09-09 (BUT-2047) — Malin, TWO calls: hedge the provisional wording, and show
  the notice whenever something was KEPT rather than only when the erasure fully succeeded.**
  The second call was not one of the questions put to her. It surfaced because the first answer
  could not be built: a provisional hold returns `ok: false`, `runStep` lands that in
  `failedCollections`, `success` goes false, and the handler showed the ERROR dialog — so the
  hedged wording was unreachable on the only path that sets the flag, and a first version of
  this paragraph claimed it shipped. The `code-reviewer` gate traced it.
  What that uncovered is larger than the wording and predates this build: a person whose hold
  could not be evaluated was told "kontot kunde inte raderas helt" and never told that anything
  had been kept, or why. Malin's call: **Art. 12(4) is owed because data was KEPT, which does
  not depend on the rest of the erasure completing.** The notice now sits OUTSIDE the success
  branch; when both apply the person sees the notice first and the failure notice after, because
  the fact they cannot obtain later is what was kept.
  **But NOT when `auth.deleteUser` itself failed.** The notice opens with "Ditt konto är
  raderat", so showing it while the account is still there would put a false sentence above a
  true one. `AccountDeletionOutcome.owesRetentionNotice` therefore requires BOTH something
  retained and the Auth account gone, and `accountDeleted` is derived from
  `failedCollections` not containing `auth_deletion` — every OTHER failed step still leaves the
  account genuinely deleted, and that distinction is pinned in both directions. Found while
  building Malin's call, not by a gate; the first version of the hoist would have shipped it.
  **Named residual: `auth/user-not-found` is the one auth failure where the account IS gone** —
  a retried callable after a timed-out first run, or an out-of-band deletion. `authDeleted` goes
  false anyway, so a genuinely erased person with a live hold gets the error dialog and no
  Art. 12(4) notice. The direction is the safe one (withhold rather than print a title saying
  the account is deleted when it may not be), and the alternative — answering that code as
  "gone" in the callable — changes `success` on an existing path and is Malin's, not an edit.
  **Second residual, pre-existing and now paired with the notice:** the failure branch never
  navigated to `/auth`, so on the newly reachable combination (erasure incomplete, account gone,
  something kept) the person sees the notice, then the failure dialog. What happens to the
  route after that is NOT measured — `deleteUserAccount` signs out before returning and
  `AuthWrapper` rebuilds on that, which this entry already names as unmeasured below.
  On the wording itself: when the hold is provisional the WHAT line reads
  `profileDeletionNoticeWhatUnclear` instead of `profileDeletionNoticeWhat`. She was shown the
  argument on the other side — a vague line in a rights notice is its own problem — and chose
  the honest one.
  **ASKED AND ANSWERED 2026-09-09, after the build: the hedge stays on ONE line.** The
  `integration-reviewer` gate read the notice as a whole and found that the two lines beneath
  still assert as fact what the first withdraws — "Varför: vi måste kunna hantera anmälningen
  färdigt" and "Hur länge: tills granskningen är klar, senast {date}". Malin was shown that, and
  the two alternatives (provisional variants for all three lines; or one line carrying the whole
  reservation). **Her call: leave it.** The first line already says we do not know, and Art. 12(4)
  also requires the notice to be intelligible — hedging every line reads as a disclaimer rather
  than as information. Named residual, not an oversight.
  **ASKED AND ANSWERED the same day: the wording UNDER-CLAIMS on one branch, and stays.** The
  string says "vi kunde inte slutföra kontrollen", which is true when the predicate query threw
  and false when it succeeded and the hold WRITE threw — there the check did finish and did find
  a case. She was shown a wording covering both ("vi kunde inte bekräfta detta färdigt") and
  chose to leave it: the branch is narrow, and the sentence claims LESS than the truth rather
  than more, which is the only direction a notice like this may err in.
  The flag crosses the whole chain (`RetainedRecord.provisional` in TS, the callable's
  hand-written allowlist, the Dart model, the outcome, the dialog). Probed: the producer's flag
  on the undecidable path, the callable allowlist, the model's parse, and the dialog's string
  choice. The allowlist probe was GREEN first — the assertion was answered by a fixture that
  could only produce a NON-provisional hold — so the orchestration fake gained a
  `throwOnReportsQuery` seam, narrowed to the two-`where` predicate query so it cannot also fail
  `deleteUserReports`. NOT probed: the handler line that passes the flag, which is the same
  unpinned wiring named below.
  Question 2 STANDS as it was, deliberately: "En sak" is true today because the server emits at
  most one record, and the tripwire below is the right size of protection rather than a rewrite
  of a legal notice for a case that does not exist yet.
  **THE ORIGINAL QUESTIONS, kept because the decision is only legible beside them — and note
  that Question 1's premise ("On the PROVISIONAL path the notice speaks in the indicative") was
  itself false when it was put to her: on that path there was no notice at all.**
  **TWO OPEN QUESTIONS FOR MALIN, about the wording of a legal notice — named here rather
  than left in a handoff message, because an open question that lives outside this file is
  invisible to the next grep.** Neither is a mechanism question and neither was decided here.
  (1) On the PROVISIONAL path the notice speaks in the indicative — "En sak har sparats: en
  pågående granskning av innehåll som anmälts" — about a case the code could not determine
  exists. Say it plainly anyway, or hedge that one line? A hedge costs a fifth string, not a
  redesign. (2) The copy says "En sak" and `auth_action_handler.dart` renders
  `retained.first`, while the server is built to be able to hold more than one record. Today
  it emits at most one, so this is consistency rather than a defect — but
  `probeResidualData`'s own comment plans explicitly for a second Art. 17(3) hold, and on the
  day that ships BOTH the copy and the `.first` must change with it. Nothing today would tell
  whoever builds it; that is the tripwire this paragraph is.
  **The trigger's call site is graded in the EMULATOR lane, not the unit lane.** This entry
  first said it was "graded by nothing" and that `cleanupUserSocialData` "has no unit harness at
  all, and building one is a larger job than this build". The second half was false —
  `on-user-deleted.integration.test.ts` already drives that function — and it is the exact shape
  a false coverage pointer takes: the sentence a later run cites to skip writing the test. The
  gap is closed there instead, with a held and an unheld subject.
  **And the replacement sentence was false too, one notch weaker — the third revision of this
  paragraph and the second false coverage claim in it.** It said the guard is graded "in the
  emulator lane", which names a lane that does not contain the file. Measured:
  `functions/scripts/check-test-registration.js` lists
  `on-user-deleted.integration.test.ts` in `KNOWN_UNREACHABLE` ("BUT-1702 — emulator suite,
  unverified in CI"), the CI unit runner excludes every `test:integration:` prefix, and
  `test:rules:all` does not name it. NO automated lane runs it. The pin is real and was run
  (21/21 against a local emulator, and mutation-probed), but it is proven by a HAND run — while
  its `system_events` twin is proven in the unit lane. Wiring the suite up is BUT-1702's
  ticket, not this build's.
  **Not pinned, and said plainly rather than implied by a coverage claim:** the branch in
  `auth_action_handler.dart` that shows the notice has no widget test — and since BUT-2047 that
  same block carries two more decisions: it passes `provisional` through, and it sits OUTSIDE
  the success branch. An edit moving it back inside would restore the exact gap this change
  closed, silently. Both the dialog's own behaviour on the flag and the model's parsing of it
  ARE pinned; it is the wiring between them that is not. Its
  two collaborators are reached through `ServiceLocator` behind a re-auth step, and the setup
  was out of proportion to the line. Also unmeasured: whether `AuthWrapper`'s rebuild on
  sign-out can tear the notice down before it is read. What IS pinned: both halves of the
  hold's server side (`system_events` and `reports`, each with a control arm and, for the
  reports guard, a third arm proving it reads the DECISION rather than re-deriving the
  predicate), the dialog's four Art. 12(4) elements, the rendered date in both directions,
  `hasRetainedRecords` in both directions, the callable's RETURN, and the audit row's
  `retained`.
  **A hold that cannot be LIFTED outlives its own cap.** The 180 days end the PREDICATE, not the
  retention: if `liftErasureHold` keeps returning false — a missing index on the `system_events`
  sweep, say — the hold stands past the cap, logged at ERROR and counted in
  `HoldSweepResult.failed` every day, with nothing else raising it. Named rather than left to be
  discovered.
  **Mutation-probed, and this list is what the word covers**: the deleter's held `details.userId`
  leg, the probe's matching skip, the TTL-push failure still returning the hold, the undecidable
  predicate holding provisionally, the trigger guard leaving a handle, the lift's `reports`
  re-probe, both anonymizers on the lift, the `actioned` predicate, the chain's first position,
  the wrapped fallback write in the trigger guard (the doubly-failed case), the `held` ARGUMENT
  at the cascade's call site, `held` being keyed on `resourceType`, all three bounded branches
  (row cap, wall-clock budget, `report_history` cap), the sweep's per-uid isolation, the
  `cascade_retain` audit row, both Dart hops that carry `retained` out of the callable, and the
  trigger guard at its real call site — that last one against a live emulator (21/21), where
  swapping it back to the unguarded anonymizer reddens the held assertion. Two of them went
  GREEN on the first attempt and were real gaps rather than probe
  errors — the lift's re-probe had no scenario staging a silently-failed anonymize, and the
  `details.userId` leg had no fixture carrying the field. Three MORE probe runs came back INVALID — a mutant that left an unused
  import, so `tsc` aborted before a single assertion ran and the output carried neither
  FAIL nor a crash. Those are probe ERRORS, not results, and are counted separately from
  the two above on purpose: conflating them is how a working pin gets deleted as vacuous. The Dart pins were probed in the
  earlier round; the widget suite's date pair was not re-probed after the fix round.
  BUT-2046 follow-up, 2026-09-09

- **The Art. 15 bundle does NOT report who has blocked the requester — not the uids, not a
  count (BUT-2018, 2026-09-05).** `SocialExportManager.exportBlocks` returns only
  `outgoing_blocks`, the blocks this user PLACED; `FirebaseDataExportRepository.exportIncomingBlocks`
  is deleted rather than left callable, because dead code that looks callable is how a removed
  section returns.
  **Malin's explicit call, 2026-09-05**, over the two alternatives she was shown: keeping the
  uids unredacted with a dated entry here, and keeping a bare count without the uids. She chose
  the strictest of the three. **What she was NOT shown, stated because an attribution is a claim
  about a person no test can hold:** no reason is recorded for refusing the count specifically,
  and the argument that would have supported it was not put to her — a count is not one fact but
  a series, so a requester who exports twice reads the DIFFERENCE against what they did in
  between, which can re-identify the blocker the uids were withheld to protect. That argument is
  the review panel's, made after the decision, and it is written here so nobody later reads it
  back as hers.
  The basis is Art. 15(4): the right to a copy may not adversely affect the rights and freedoms
  of others, and a block is placed by someone wanting distance from — often — the very person now
  requesting the copy. Decided on the `blocks` collection's own facts. NOT derived from BUT-1450,
  BUT-1732 or BUT-1772, each of which says in its own text that arguing across collection
  boundaries is the error it exists to record.
  **The omission is STATED in the section's `data_minimisation` line, and that line is emitted on
  every path including the failure one.** Two separate requirements, and the second is the
  control: an omission the subject cannot see is an Art. 12(1) gap rather than a minimisation
  decision, and a note that appeared — or read differently — only when somebody HAD blocked them
  would reconstruct the withheld fact from its own presence. `exportBlocks` issues no query
  against the incoming direction at all, so it cannot know either way; the byte-identical note
  across an empty read, a populated one and a refusal is pinned.
  **`EXPORT_EXEMPT.block_mirror` is RE-ARGUED by this change, not inherited.** It previously
  excused the server's projection as redundant, retired verbatim: "the SAME facts the bundle
  already reproduces under `incoming_blocks`, which reads the `blocks` collection this mirror
  is derived from". That premise dies with the section. The mirror is now withheld
  by the SAME decision, which is about the FACT and therefore reaches every store of it: withholding
  the source while exporting the copy would hand over the disclosure through a second door. The
  guard test is inverted with it (`scenario_blockMirrorExemptionRestsOnTheSameDecision`): it now
  fails if the section COMES BACK, so the two halves cannot drift apart in silence.
  **Named residual, and the reason this is a disclosure removal rather than a closed door:** the
  `blocks` read rule still permits `blockedId == request.auth.uid`, because
  `FirebaseBlockRepository`'s three list queries need it for BUT-1917's ballot strip. A client —
  the app's own code, or a hand-rolled one — can therefore still enumerate exactly who blocked it,
  and `public_profiles` resolves each uid to a name. What BUT-2018 removes is the export handing
  that list over as a document. Do not read this entry as saying the capability is gone.
  **This makes the open rules question CHEAPER, and it is still Malin's.** BUT-1917's offer to
  split the `blocks` read limb (`allow get` both directions, `allow list` blocker-only) priced
  it as killing both the ballot strip and the Art. 15 section; that pricing is retired in the
  BUT-1917 entry itself. The split now costs only the ballot strip — which covers votes
  cast before the poll-vote rule landed, and the app is not live, so today it covers nothing.
  Measured, not assumed: the three readers are `.where()` LIST queries, so the split does break
  them. Verified in the same review that no privacy-policy or in-app copy claims this data is
  exported — `assets/legal/privacy_policy_en.md` and its Swedish twin describe the export by right,
  never by section. BUT-2018, 2026-09-05

- **The `blocks` read limb is NOT split, and the sentence that priced the split was false
  (BUT-1917/BUT-2018, 2026-09-09).** `allow read` keeps both disjuncts, so
  `FirebaseBlockRepository`'s three `.where('blockedId', isEqualTo: uid)` list queries keep
  working and a client can still enumerate its own blockers. **Malin's explicit call,
  2026-09-09**, taken twice: once on a price that was wrong, and again on the measured one.
  Retired verbatim, from the BUT-1917 entry: "What that half actually covers is votes cast
  BEFORE the rule landed, and
  the app is not live, so today it covers nothing." Retired verbatim, from the BUT-2018 entry:
  "The split now costs only the ballot strip — which covers votes
  cast before the poll-vote rule landed, and the app is not live, so today it covers nothing."
  Both are true of the OUTGOING direction and false of the INCOMING one, which is the half the
  split would actually remove.
  Measured in `blocked_user_filter.dart` and `firestore.rules`: `notBlockedByAnyoneHere()` is
  one-directional BY DESIGN — it refuses the blocked person's vote and lets the blocker vote
  normally, because refusing the blocker would punish the person who used the safety feature.
  So no server rule has ever covered a BLOCKER's ballot, and none is planned to. The client's
  incoming strip is the only thing that removes it, and it sits on the DECISION path
  (`MessagingService.closePoll` unions `requireBlockedByIds()` into the set it resolves the
  winner from), not only on the display path. That is a permanent case, not a pre-rule
  residue.
  So the split's real price is that a person who has blocked you gets their ballot counted in a
  poll you close, and the recipe it wins lands in your week. Weighed against an exposure that
  reaches only a hand-rolled client — BUT-2018 already stopped the export handing the list over
  as a document — and declined.
  **The open question BUT-1917 left for Malin is therefore CLOSED, not still open.** A future
  reader must not re-offer the split as cheap; if it is ever re-proposed, the incoming half of
  the tally has to be replaced first, and the only shape that does not re-disclose the fact is
  moving poll closure to the Admin SDK. That was offered and declined on cost, 2026-09-09.
  The false pricing was carried from BUT-1917 into BUT-2018 unmeasured, in the same commit that
  claimed "Measured, not assumed" about the neighbouring clause — the measurement covered which
  queries the split breaks, never what the broken half was protecting.
  BUT-1917/BUT-2018, 2026-09-09

- **The Art. 15 bundle does NOT name the block mirror among what it withholds
  (BUT-2018, 2026-09-09).** `EXPORT_EXEMPT.block_mirror` stays exempt and its omission is
  disclosed through the BLOCKS section's `data_minimisation` line, which tells the subject that
  who has blocked them is left out and why. It is deliberately NOT named in
  `PreferencesExportManager.exportAccountSubcollections`' `data_minimisation` text, where
  `rate_limits`, `counters` and `report_throttle` are.
  **Malin's explicit call, 2026-09-09**, over naming it: the bundle already withholds that fact
  and says so, and enumerating our internal copies would tell the subject we keep a list of who
  blocked whom — a disclosure nobody asked for, on the very fact BUT-2018 exists to withhold.
  This is why the universal "each exempt collection is named in that section's own
  `data_minimisation` text" was struck from `docs/security/account-subcollections-retention.md`
  and its twin from `account-deletion-cascade.ts`: the register now names each exemption's own
  disclosure site instead. BUT-2018, 2026-09-09

- **A blocked person MAY READ comments on the blocker's recipe, and that is a decision rather
  than a gap (BUT-2054, 2026-09-09).** The `recipe_comments` read limb carries no blocking
  conjunct — it is author OR `recipeOwnerId` OR `sharedWithUserIds`, plus the admin path — while
  the notification gate denies a blocked caller outright, and the comment and rating gates deny
  one whose payload carries `recipeOwnerId`. What that person may DO is gated; what they may SEE
  of a half-public surface is not.
  **Named residual, measured by the `firestore-rules-tester` gate while recording this:** those
  two gates read `!('recipeOwnerId' in request.resource.data) || isNotBlockedBy(...)`, so a
  hand-rolled client that OMITS the denormalised field is not gated at all. No suite pairs an
  omitting payload with a blocked actor. That is a separate defect from this decision and is
  filed as BUT-2057 — do not read this entry as saying the write side is closed.
  **Malin's explicit call,
  2026-09-09**, over adding the conjunct: hiding the comments would tell the blocked person that
  a block exists, which is the same reasoning that keeps the poll TALLY visible to them
  (BUT-1917) and that makes the ballot strip one-directional.
  Do not read the existing deny test as evidence for the other answer. `recipe_comments: blocked
  user cannot read comments on blocker's recipe` is a DUPLICATE of the stranger deny, measured
  with a fixture mutant: repoint the block document to an unused uid and that case still passes
  while the four cases that do turn on blocking go red (20/24). Its comment claimed
  "defence-in-depth … reading another blocked user's prior comment would still leak", which
  attributed the deny to blocking; that clause is struck rather than reworded. The test itself
  stays — a duplicate of the stranger deny is harmless, and deleting it costs a read-limb case.
  **Named residual, and the direction that would make today's fixture dangerous:** if
  `isNotBlockedBy` ever moves from a bare `exists()` to a FIELD READ, this suite's fixture
  starts deciding verdicts, and a gate written with a defaulting
  `.get('blockerId', '')` would pass silently on the wrong content. Raised by the
  `firestore-rules-tester` gate. BUT-2054, 2026-09-09

- **A `data_minimisation` note that carries a THIRD PARTY's fact is byte-invariant; one that
  reports OUR OWN read failing may vary with the outcome. The asymmetry is the decision
  (BUT-2056, 2026-09-09).** Two sections now answer the same question opposite ways, and nothing
  recorded which rule governs which — so a future "harmonise the export notes" would look like
  tidying and would break a decided privacy control in one direction while reddening nothing.
  BUT-2018's BLOCKS note is deliberately identical across an empty read, a populated one and a
  refusal, and that invariance is pinned: a note that read differently when somebody HAD blocked
  the requester would reconstruct the withheld fact from its own presence.
  BUT-2014's MESSAGES note is deliberately CONDITIONAL on whether the chat-groups leg answered:
  with the payload key now absent on failure, an unconditional sentence would describe a section
  the bundle does not carry, which is an Art. 12(1) defect in the other direction.
  **Malin's explicit call, 2026-09-09.** The criterion is whose fact the sentence bears, not
  which section it sits in — so it does not license arguing across collection boundaries, which
  the BUT-1732 entry records as the error it exists to document. A note reporting a read WE
  attempted and failed discloses nothing about anyone else; `error_code` already says so.
  A future edit that makes a third-party note vary must be caught by a test, not by this entry.
  BUT-2056, 2026-09-09

- **SUPERSEDES the "THREE other membership-removal paths do NOT cut group-menu access" entry
  above (BUT-2005, 2026-09-09).** Retired verbatim: "OPEN, named rather than left to be found:
  THREE other membership-removal paths do NOT cut group-menu access. `cutGroupMenuPlanAccess`
  is wired only into `removeChatGroupMember`." Both named paths call it now —
  `messaging/enforce-group-minor-membership.ts` (the child-safety backstop) and
  `groups/ensure-category-chat.ts` (the category sync's eviction loop) — from their existing
  post-transaction blocks. The function moved to `groups/group-menu-access.ts` and takes a LIST
  of departing uids, doing one scan and one update per plan for all of them.
  **Still open, and NOT closed by this:** `GroupWeeklyMenuPlanService.removeParticipant` in
  `lib/` has no cut. It remains callerless, as its own entry above records.
  **A promotion nobody performed writes NO `editTrail` row. Malin's explicit call, 2026-09-09**,
  against the alternative of a `"system"` sentinel in `actorId`. That value would be written
  only by the backstop, on a document every plan participant can read, in the same update that
  removes the evicted uid from `participants`, with no `memberLeft` row beside it — the same
  durable inference BUT-1856 refused a tombstone to prevent. `creatorId` is the plan's sole
  admin and the creator is whoever closed the poll, so an evicted minor who closed it reaches
  the promotion branch every time. The promotion
  still happens and is logged; only the row is skipped. This deviates knowingly, and on this
  path only, from the rule BUT-1971 set on 2026-08-31: a privilege grant this code makes
  silently belongs in the trail. The two call sites with a human actor still write the row.
  A second reason the sentinel was the wrong shape, measured by the `integration-reviewer` gate:
  `GroupWeeklyMenuPlan.contributorUserIdsForWrite` unions every trail row's `actorId` into the
  erasure handle, which `firestore.rules` makes append-only and caps at 200 — so a non-uid there
  is permanent, unclearable by any `arrayRemove(uid)`, and eats a slot for the document's life.
  The model already excludes the `'deleted'` tombstone for exactly that reason.
  **Widened and named rather than left to be discovered:** the emptied-roster DELETE now fires
  when the whole departing SET empties a plan, so the backstop and the category sync can delete
  an old week outright. The entry accepting that delete was reasoned about ONE leaver on
  `removeChatGroupMember`; the brick argument carries, but these two triggers are not what Malin
  weighed. BUT-2005, 2026-09-09

- **SUPERSEDES the BUT-2005 entry above: the CATEGORY SYNC does not cut group-menu access,
  and the child-safety backstop does (BUT-2005, 2026-09-10).** Retired verbatim:
  "Both named paths call it now —".
  Retired verbatim: "so the backstop and the category sync can delete".
  Retired verbatim:
  "The two call sites with a human actor still write the row."
  `cutGroupMenuPlanAccess` is called from `messaging/enforce-group-minor-membership.ts` and
  from `groups/remove-chat-group-member.ts`. `groups/ensure-category-chat.ts` does not call it,
  and does not import it. So the "THREE other membership-removal paths" entry that BUT-2005
  retired is live again for the category sync, and the emptied-roster DELETE is reachable from
  the backstop and from `removeChatGroupMember`, not from the sync.
  The reason is a contract the sync states three lines above where the call sat: "No tombstone:
  this removal MIRRORS the category. Putting somebody back into the social group must put them
  back into its chat, and a tombstone here would make that impossible." The cut has no inverse.
  Measured: no function under `functions/src` re-adds a plan participant, and
  `GroupWeeklyMenuPlanService.addParticipant` has no caller anywhere, tests included. An owner who removes a friend from a category and re-adds them
  therefore gets the chat membership back and never that person's access to weeks that already
  exist; where the departing set empties an old week's roster the week is deleted outright.
  **Open for Malin, and the reason this half is not built: her call of 2026-09-09 was to build
  both remaining eviction paths, and she was not shown that one of the two mirrors a REVERSIBLE
  admin action while the cut is one-way.** The backstop half is unaffected — an eviction for a
  minor's protection has no re-add that should silently restore write access — and ships.
  The backstop's CALL SITE is pinned by `an evicted minor loses their group weekly menu plan
  access` in `enforce-group-minor-membership.integration.test.ts`, which is named in
  `test:rules:all`; passing `[]` there instead of `toRemove` reddens that case and no other.
  BUT-2060 carries the question.
  Raised by the `integration-reviewer` push gate. BUT-2005, 2026-09-10

- **RESOLVED 2026-09-10 (BUT-2060) — Malin: LEAVE IT. The category sync does not cut
  group-menu access, and that is now a decision rather than an open question.** Retired
  verbatim, from the entry above:
  "Open for Malin, and the reason this half is not built: her call of 2026-09-09 was to build"
  — the question was put to her and answered the same day. No code changed: this is what
  already ships.
  What STAYS open as a consequence, stated because it is the price of the call: the original
  "THREE other membership-removal paths do NOT cut group-menu access" gap is permanent for
  `groups/ensure-category-chat.ts`. Somebody an owner removes from a friend category keeps
  READ and WRITE access to every weekly menu plan of that category's chat group that already
  exists, indefinitely, until the group loses them by some other path.
  She was shown: the three options; the concrete case (remove a friend from a category by
  mistake, re-add them, the chat returns and the menus never do, silently); that a departing
  set emptying an old week's roster would delete that week; and that the app is not live, so
  the gap reaches nobody today.
  **What she was NOT shown**, stated because an attribution is a claim about a person no test
  can hold: no measurement of how often a category removal is undone in practice — there are
  no users, so it is not measurable — and no enumeration of how many existing weeks a given
  category's group typically has. The choice was made on the shape of the trade, not on
  frequency data.
  The alternative she declined, and what it would have cost: cutting anyway (a reversible
  admin action becomes partly one-way, with no error shown), and building a restore path (the
  correct fix, but no such code exists at all today and it reaches `firestore.rules` and the
  Art. 15 surfaces, so it needs its own plan). Reversing this is hers; if it is ever
  re-proposed, the restore path is the half that has to exist first.
  The pin is `an eviction leaves group-menu access alone — the sync is reversible` in
  `ensure-category-chat.test.ts`: it reddens the day somebody wires the cut in, so the decision
  is enforced by a test rather than by this paragraph. BUT-2060, 2026-09-10

- **SUPERSEDES two sentences of the `ingredient_suggestions` Art. 15 entry above
  (BUT-2038, 2026-09-10).** Retired verbatim — note that the two mirrors word this
  decision DIFFERENTLY, a pre-existing drift, so each copy retires its own sentence and a
  grep for one will not find the other: "The cost of failing closed is real and is why the section carries a `data_minimisation` line: the collection's create rule uses `hasRequiredFields`, not `hasOnly`, so a client can store fields outside the declared type, and the allowlist would then drop the requester's OWN content — an Art. 15 defect in the other direction." The create limb now carries `keys().hasOnly(...)` over the SUBMISSION half
  of `IngredientSuggestion` — the five required fields plus `suggestedCategory`,
  `suggestedProperties` and `recipeContext` — so a client cannot store a field the export's
  allowlist would drop. `reviewedAt`, `reviewedBy`, `reviewNotes`, `notifiedAt` and `sourceApp` are outside it:
  every one is written by the Admin SDK — the first three by the console, the last two by
  `onSuggestionCreated` itself — and the Admin SDK bypasses rules. The limb also pins `status == 'pending'` BY VALUE — `hasOnly` admits any
  value of a field that is in the declared type, so only a value check refuses a forged
  approval — and bounds every free-text field and the array.
  Retired verbatim: "Second residual: `deleteIngredientSuggestions` reads unbounded, on a
  collection whose create limb has no `rateLimitWrite`". It reads `.limit(2000 + 1)` and
  DECLINES above the cap, returning false into `failedCollections` so the run reports
  `gdprCompliant: false` rather than silently half-erasing. `probeResidualData` still counts the
  collection unbounded, so deleter and probe cannot agree that nothing is left.
  **`rateLimitWrite` is deliberately NOT added, and that is Malin's call, 2026-09-09.** The
  helper only READS `users/{uid}/rate_limits/{type}`; the WRITING repository stamps that bucket,
  and no code in `lib/` creates a suggestion — so it would bound nothing and read as a control
  that never existed, which this repo already carries one of. She was NOT shown the following, which the `firebase-backend-security` gate measured
  afterwards: the helper FAILS OPEN on a missing bucket and the bucket is
  client-writable, so even after a client path exists it throttles only the app's own repository,
  never a hand-rolled one. Row COUNT therefore remains unbounded; what changed is that the
  cascade's cap turns that into the planter's own degraded erasure rather than a callable
  timeout. A real bound needs a callable-mediated create or a server counter.
  Still open and unchanged: whether `reviewedBy`/`reviewNotes` stay withheld is Malin's, and a
  moderator's uid sitting on somebody else's row is reached by no cascade, probe or export.
  BUT-2038, 2026-09-10

- **The Art. 15 comments and ratings sections are PROJECTED through a fail-closed allowlist,
  and four fields on a comment are withheld (BUT-2062, 2026-09-10).**
  `FirebaseCommentsRepository.exportCommentsByAuthor` and
  `FirebaseRatingsRepository.exportRatingsByUser` returned `{'id': doc.id, 'data': doc.data()}`
  — the whole document — so a comment author's own Art. 15 bundle reproduced `recipeOwnerId`
  (the recipe owner's uid), `sharedWithUserIds` (uids of everyone the recipe was shared with)
  and `reactions` (a `Map<emoji, List<uid>>` of who reacted with what).
  Decided on THESE two collections' own writers and rules. Nothing here is derived from
  BUT-1732, BUT-1772 or BUT-1450 — each of those entries records in its own text that
  arguing across collection boundaries is the error it exists to document.

  **It is MINIMISATION, not an access control.** The comment's own author may read their
  whole document under the `recipe_comments` read limb, and the `recipe_ratings` read limb is
  `allow read: if isAuthenticated()`, so any signed-in account already reads every rating
  document whole, `userId` and `review` included. The projection closes no disclosure
  channel. What it changes is what travels inside a durable, machine-readable file the
  subject may forward — which is where a third party's identifier does real work. A future
  reader must not cite this entry as having closed a leak.

  **What is KEPT, decided rather than defaulted.** `authorDisplayName` and `authorAvatarUrl`
  are the requester's own name and avatar; `imageUrls` are their own comment images;
  `likesCount` and `replyCount` are aggregates about their own row carrying no uid;
  `recipeId`, `text`, `createdAt`, `updatedAt`, `editedAt`, `parentCommentId` and `isDeleted`
  are the record itself. The image links are `getDownloadURL()` values carrying a `?token=`
  BEARER credential — anyone holding the string fetches the file without signing in — so a
  forwarded bundle forwards that access. Kept anyway: it is the requester's own content and
  Art. 15 favours inclusion. Stated here rather than in the user-facing note.

  **What is STRIPPED, and why each one.**
  * `authorId` / `userId` — the requester's own uid AND the query's own filter. Not a
    withholding of their own data: it adds nothing the bundle does not already say.
  * `recipeOwnerId` — a third party's raw uid. The requester can see whose recipe it is
    inside the app, so this is not secrecy: an opaque uid is an identifier they cannot
    resolve, and reproducing it hands on an identifier for somebody who did not ask for
    this bundle.
  * `sharedWithUserIds` — uids of people with no relationship to the requester at all.
  * `reactions` — a record of other people's behaviour on the requester's row. Withheld
    WHOLE: the requester's own uid can appear in the map, but splitting it by uid would
    still disclose how many others reacted and with what.

  **`sharedWithUserIds` is DECIDED, not routed to Malin.** The ticket framed it as an open
  question for her and the first plan carried it that way. Three seats measured against it:
  no widget in `lib/` renders the field; no re-share or unshare updates it, so
  the value is a frozen snapshot and keeping it would
  export a roster that may be WRONG as well as third-party; and routing a denormalised uid
  list to her by default is the over-flagging the disposition rule exists to prevent, while
  three sibling fields were being decided outright in the same commit.

  **`recipeOwnerId` on RATINGS is a decided strip although no writer emits it today.**
  `FirebaseRatingsRepository.rateRecipe` writes `recipeId, userId, rating, review, createdAt,
  updatedAt` and nothing else, but `RecipeRating.toFirestore` emits `recipeOwnerId` when it
  is set and `firestore.rules` permits it on create. BUT-2057 wants to make that field
  mandatory; naming it here is what stops a security fix widening this bundle on the way.

  **The `rating_id` still carries the uid.** The rating document id is `{recipeId}_{userId}`
  and the section emits it as `rating_id`. That is the requester's own data and stays. The
  FIELD is dropped; do not write anywhere that the uid is removed.

  **Layer: the projection lives in the MANAGER (`ActivityExportManager`), not in the two
  repositories.** The Security Architect seat argued for the repositories, so that a future
  second caller inherits the narrowing; the Software Architect seat OBJECTED, and the
  objection carries on two measurements neither the ticket nor the first plan had. First,
  both interface doc comments already state the layer contract and it is the opposite of the
  repository placement: raw `{id, data}` is returned "so the data-export pipeline can
  sanitize timestamps without round-tripping through the model". Second, the file sizes —
  `firebase_comments_repository.dart` is 479 lines with no `ACCEPTED_LARGE_FILES` row, so a
  projection there trips the 500-line guard with nothing to fall back on, and
  `firebase_ratings_repository.dart` is already 536 against a row that says 507. The
  future-second-caller risk is answered instead by the obligation now written into both
  interface doc comments and by the writer-derived drift test below. The mechanic — the
  allowlist loop itself, third copy of one idea — moved to `projectExportFields` in
  `export_pagination_helper.dart`; the FIELD LISTS stayed with the section, because the list
  is the privacy decision and belongs where that decision is reviewed.

  **The `data_minimisation` sentence is byte-identical on every path**, including the failure
  branch, which previously returned only `error`/`error_code`. It bears a fact about third
  parties, so BUT-2056's invariance half governs: a note that appeared only when a comment
  HAD reactions, or only when a recipe HAD been shared, would reconstruct from its own
  presence exactly what it withholds. Pinned across an empty read, a populated one and a
  refusal.

  **Tests failing in different directions, mutation-probed.** The fail-closed pin
  (an undeclared field does not travel) proves only the losing behaviour. The direction that
  reddens NOTHING on its own is the other one: a writer gains a field, the projection does
  not, and the user's own content disappears from their own bundle in silence. So the second
  test calls `RecipeComment.toFirestore()` and asserts every key it can emit is in the
  exported list or the withheld list. Probed: adding `recipeOwnerId` to the keep list reddens
  the withheld case and the overlap case; dropping the note from the failure branch reddens
  the invariance case; adding an undecided field to `toFirestore` reddens the writer case.

  **Named residuals.** A reactor's uid sits inside `Map<emoji, List<uid>>`, which Firestore
  cannot query, so no cascade can erase it — and it is now not exportable either. Un-erasable
  AND un-exportable: the BUT-1832 shape running the other way, named here rather than left to
  be discovered. And neither create limb carries `keys().hasOnly` (both use
  `hasRequiredFields`), so a hand-rolled client can store a field of its own on its own row
  and have its OWN content dropped by the allowlist — an Art. 15 defect in the other
  direction. The `data_minimisation` sentence says a field added later may be missing;
  tightening the two create limbs is a rules change and its own ticket.
  BUT-2062, 2026-09-10

- **The block gate on `recipe_ratings` stays CONDITIONAL on `recipeOwnerId`, on BOTH
  limbs, and the app now writes the field so the gate actually runs (BUT-2057, 2026-09-11).**
  Until this change `FirebaseRatingsRepository.rateRecipe` never wrote the field, so the
  left disjunct was always true and `isNotBlockedBy` never ran: **a blocked person could
  rate the recipe of someone who blocked them, from the ordinary app.** Measured, not
  inferred — `BlockedUserFilter` has exactly two consumers (`messaging_service.dart`,
  `comment_crud_operations.dart`), neither on a recipe surface, and `blockUser` does not
  touch `shared_recipes`/`sharedWithUserIds`, so an already-shared recipe keeps drawing a
  live star row.
  Making the field REQUIRED was the ticket's own prescribed fix and is refused: two
  legitimate write paths omit it — the ratings path before this change, and
  `FirebaseRecipeOwnershipResolver.resolve()` returning null deliberately in three cases
  for comments, which that file calls "degrade to author-only read". `hasRequiredFields`
  would have denied every rating in the app the second the rules deployed.
  The owner is derived from the `Recipe` object `RecipeRatingSystem.rateRecipe` ALREADY
  holds, so the stamp costs ZERO extra Firestore reads. A repository-side lookup was
  rejected twice over: the repository does not hold the owner uid, so it cannot
  construct the `users/{uid}/recipes` path, and the value was already in memory one
  frame above the call.
  **The key is OMITTED when the owner is null OR EMPTY, never written as either.**
  `'x' in data` is true for an explicit null, so a null would make the
  rule evaluate `isNotBlockedBy(null)` and break the path concatenation — converting a
  skipped gate into a hard failure.

- **The UPDATE limb carries the same conjunct, and that is not tidying (BUT-2057,
  2026-09-11).** `rateRecipe` writes with `set(merge: true)`, so re-rating an existing row
  evaluates UPDATE, which had no block conjunct. Without this the fix would be half a
  gate: a blocked person who had already rated could keep changing the score forever.
  Found independently by the Security Architect, Trust & Safety and DBA seats.

- **`recipeOwnerId` is deliberately NOT in `cannotModify`, so the field stays FORGEABLE
  and mutable (BUT-2057, 2026-09-11).** Measured: `cannotModify(fields)` is
  `!request.resource.data.diff(resource.data).affectedKeys().hasAny(fields)`, and a
  re-rate of a legacy row takes the field from absent to present — which `affectedKeys()`
  reports. Pinning it would therefore REFUSE re-rating of every rating row written before
  this change.
  The residual is named rather than left to be discovered: neither limb verifies that
  `recipeOwnerId` equals the recipe's actual owner, so a hand-rolled client can forge a
  non-blocking uid and bypass the gate. The only close is a rule that reads the recipe
  document, which costs a read per write — and cannot be spelled as a plain `get()`,
  because the path needs the very uid that is not trusted. Own ticket (BUT-2071).

- **Forward-only: rating rows written before this change carry no `recipeOwnerId`
  (BUT-2057, 2026-09-11).** No backfill, and one was considered and
  refused: the field's only consumer is the write gate, which never re-evaluates existing
  rows, so a backfill would buy zero enforcement while stamping a third party's uid onto
  rows that do not carry one. The comments precedent
  (`backfill-recipe-comments-denorm.ts`) does not transfer, because there the same field
  also drives the READ rule.

- **NAMED RESIDUAL, and it is Malin's to decide, not closed here: the stamp puts the
  recipe owner's uid on a row ANY signed-in account can read, and no erasure path reaches
  it (BUT-2057, 2026-09-11).** `recipe_ratings` read is `allow read: if isAuthenticated()`,
  so the field is not merely stored but broadly readable. A grep over
  `functions/src/account/` returns ZERO occurrences of `recipeOwnerId`. So an owner's uid
  sitting on other people's rating rows is reached by no cascade leg and no probe leg — and
  BUT-2062 already strips it from the Art. 15 export. That is the BUT-1832 shape exactly:
  un-erasable AND un-exportable. Before this change the exposure was irregular; this makes
  it happen on every new rating. The Art. 15 half needs no change — BUT-2062's allowlist
  was written in anticipation of exactly this writer. The ERASURE half is open (BUT-2072).

- **The refusal is deliberately SILENT and generic, and must stay so (BUT-2057,
  2026-09-11).** A refused rating surfaces `context.l10n.ratingError` — no block-specific
  copy, no distinct icon. A refusal that named the block would turn a silent safety control
  into a notification, which is the same reasoning that keeps the poll tally visible to a
  blocked person (BUT-1917) and the comments readable (BUT-2054).

- **The control ships UNMEASURED (BUT-2057, 2026-09-11).** Nothing counts how often a
  rating is refused for blocking. Same shape as BUT-1952. Named rather than built, because
  the counter is a new analytics surface and this change is a correctness fix. The case
  that makes it matter is not the blocked rater but a bug in the stamping: a wrong owner
  would deny ratings broadly and the user would see only a generic error (BUT-2073).

- **SUPERSEDES the BUT-2062 entry's claims about the ratings WRITER, which BUT-2057 falsified
  in the same repo (BUT-2057, 2026-09-11).** `FirebaseRatingsRepository.rateRecipe` now writes
  `recipeOwnerId` on every rating the app creates, derived from the already-fetched recipe, and
  omits the key only when the owner is unresolvable. The BUT-2062 STRIP decision is unchanged and
  still correct: the field is withheld from the Art. 15 bundle by `_ratingFields`, which this
  commit does not touch.
  Retired verbatim: "**`recipeOwnerId` on RATINGS is a decided strip although no writer emits it today.**"
  Retired verbatim (fragment; the original wraps): "`FirebaseRatingsRepository.rateRecipe` writes `recipeId, userId, rating, review, createdAt,"
  Retired verbatim (fragment; the original wraps): "is set and `firestore.rules` permits it on create. BUT-2057 wants to make that field"
  Retired verbatim: "`firebase_ratings_repository.dart` is already 536 against a row that says 507"
  BUT-2057 did NOT make the field mandatory: that was measured to deny every rating in the app,
  and its own entry records the refusal. The `ACCEPTED_LARGE_FILES` row is updated in this commit to the measured
  count. The layer argument that count supported is unaffected.
  The two mirrors word this fact DIFFERENTLY, so a grep for one misses the other. The sibling
  supersession is in `.claude/rules/accepted-deviations.md` and quotes that file's wording.

- **SUPERSEDES the BUT-2054 entry's coverage claim, which BUT-2057's own suites falsified
  (BUT-2057, 2026-09-11).** `recipe-comments-rules.test.ts` now carries C3 and R3: a blocked
  actor with an OMITTING payload, ALLOWED, on `recipe_comments` and on `recipe_ratings`, each
  commented as knowingly open. The DEFECT that entry records is unchanged and still open — a
  hand-rolled client omitting the field is still ungated; what changed is that it is now pinned
  rather than unobserved.
  Retired verbatim (fragment; the original wraps): "hand-rolled client that OMITS the denormalised field is not gated at all. No suite pairs an"

- **RESOLVED 2026-09-11 (BUT-2057) — Malin: an UNRESOLVABLE recipe owner keeps writing the
  rating ungated, and the open question is answered by MEASURING rather than by a refusal.**
  The BUT-2057 entries above describe the mechanism (the key is omitted when the owner is
  null or empty, so the gate is skipped); what was open, and named on the ticket rather than
  here, was whether that case should instead be refused. It is not.
  No code changed: this is what already ships.
  **She was shown:** that a refusal lands on the person RATING, not on the person who
  blocked — a new visible error path, with no copy written, on a recipe where nothing is
  wrong to them; that the owner is derived from the `Recipe` the caller already holds
  (`socialData.ownerId`, else `core.createdBy`), so the case arises only when BOTH are
  absent or empty; and that the behaviour is unchanged from before BUT-2057, the difference
  being that it is now a decision rather than a side effect.
  **What she was NOT shown, stated because an attribution is a claim about a person no test
  can hold:** nobody has counted how many recipes carry neither field. The expectation that
  it is almost none is an expectation, not a measurement, and no sentence anywhere may call
  the case negligible until somebody runs it.
  **The decision is deliberately PROVISIONAL and carries its own tripwire.** BUT-2073, which
  already owes a counter for how often the gate refuses a rating, is extended in the same
  breath to count how often `RecipeRatingSystem.rateRecipe` reaches the write with an
  unresolvable owner. Near zero closes this question permanently; anything else sends it
  back to her with the number that was missing when she answered. Do not re-propose the
  refusal without that figure, and do not delete the second counter as redundant with the
  first — they measure opposite halves (the gate firing, and the gate never running).
  BUT-2057/BUT-2073, 2026-09-11

- **SUPERSEDES the BUT-2062 entry's named residual about the two create limbs (BUT-2079,
  2026-09-11).** The `recipe_comments` and `recipe_ratings` create limbs in `firestore.rules`
  carry `keys().hasOnly([...])` over the key set of their client writer's map
  (`FirebaseCommentsRepository.addComment`, `FirebaseRatingsRepository.rateRecipe`). The
  `recipe_ratings` update limb carries `isAgeCompliant()` and
  `diff(resource.data).affectedKeys().hasOnly(['rating', 'review', 'updatedAt', 'recipeOwnerId'])`
  (BUT-2077). `rules_allowlist_drift_test.dart` holds each create list against
  `ActivityExportManager`'s exported and withheld lists.
  Retired verbatim (fragment; the original wraps): "And neither create limb carries `keys().hasOnly` (both use `hasRequiredFields`), so a hand-rolled client can store a field of its own on its own row and have its OWN content dropped by the allowlist — an Art. 15 defect in the other direction."
  The two mirrors word this fact DIFFERENTLY; the sibling supersession in
  `.claude/rules/accepted-deviations.md` quotes that file's wording. BUT-2079, 2026-09-11

- **SUPERSEDES the BUT-2057 entry's large-files sentence (BUT-2080, 2026-09-11).**
  `firebase_ratings_repository.dart` has no `ACCEPTED_LARGE_FILES` row; deleting `updateRating`
  took it under the 500-line limit.
  Retired verbatim (fragment; the original wraps): "The `ACCEPTED_LARGE_FILES` row is updated in this commit to the measured"

- **A total failure on the who's-eating menu path filters for the whole household plus the
  common-allergen floor, even when the user has turned household allergens OFF (BUT-2076,
  2026-09-11).** `PresentDinerPrefsResolver._unreadable` widens the household union with the
  floor and closes UNKNOWN without reading `useHouseholdAllergens`. **Malin's explicit call,
  2026-09-11**, over the alternative of honouring the setting (own allergies plus the floor),
  which she was shown drops a present child's non-floor allergy on that path. She was NOT shown
  how often a total roster failure happens; the path has no caller yet (BUT-1625). BUT-2076, 2026-09-11

### [Privacy/GDPR] A clean-slate reset preserves the analytics time series and prunes the rows about individual people underneath them (BUT-2044)

`analytics` is in `COLLECTIONS_TO_KEEP`, so the recursive walk never enters it, and
`pruneAnalytics` (`functions/src/admin/reset-analytics-prune.ts`) then deletes every
subcollection beneath it that `isKeptAnalyticsSeries` does not name. Kept: any `daily`
subcollection, plus `notifications/summary`. Deleted: `feature_retention/users`, `retention/events`,
`lapsed_users/events`, `notifications/effectiveness`, `ingredients/learned_aliases`,
`parsing/corrections` and `ingredients/unmatched`. The parent documents stay, so the kept
series is never orphaned. A prune that works on subcollections cannot see a field written onto a parent
document, so Phase 4 reads the parents too and reports any field outside `KEPT_PARENT_FIELDS`
rather than leaving that to a comment about what they carry today.

**Why the split rather than the whole collection either way.** The measured population, read
against butlery-app-1 on 2026-09-11 with a dry run the following day agreeing: 546 aggregate
rows carrying no uid and no uid-shaped string, 82 `feature_retention/users` rows carrying a uid
in the document id and in a field, 19 `lapsed_users/events` rows carrying a `userId`. Keeping
the collection whole would have preserved a behavioural profile per person per day for accounts
the same run deletes from Auth; deleting it whole loses a time series nothing can recompute
once its inputs are gone — which is the argument that already keeps `metrics`.

**Why an allowlist and not a list of the five uid paths.** A hand-written delete list keeps
tomorrow's per-person collection in silence, which is the failure BUT-2040 and BUT-2043 were
filed about. An allowlist fails the other way: a new series nobody declares is deleted, the run
prints that it was, and the loss is recoverable in a way an unnoticed retention is not. The
cost is that a series is recognised by the NAME `daily`, so
`functions/src/__tests__/reset-analytics-prune.test.ts` scans the whole of `functions/src` for
writers in both spellings and reddens when it finds one no reviewed list accounts for.

**Decision.** Malin, stated 2026-09-11 and dated by her to 2026-09-08: the measurement series
are kept. She was not shown, at that point, that per-person rows existed under `analytics` —
the split answers that and is not a choice she made — and the row count she reasoned from was
already out of date. Separately the same day, asked with three options, she chose to delete
`parsing/corrections` and `ingredients/unmatched`; she saw what both hold and that the
ingredient queue references recipes the run deletes, and saw no row counts, both being empty.

**Relationship to BUT-1789, which is a different decision about the same rows.** That entry
governs an ACCOUNT ERASURE: the cascade erases `analytics/feature_retention/users` and leaves
`analytics/feature_retention/daily`, because Art. 17 has nothing to reach in five integers and
a date. This entry governs the pre-launch reset, where the ground is not Art. 17 at all but
what a clean slate is for. The two outcomes coincide; the reasoning does not transfer in either
direction.

**Named cost.** Deleting `ingredients/learned_aliases` empties the alias review queue and
removes the ability to revoke an alias that was already approved. An approved alias is written
onto the ingredient document itself, which is preserved, so the aliases in use are unaffected.
— 2026-09-12

### [Security] A member can leave a shared shopping list, and the owner can no longer leave theirs (BUT-1718)

`firestore.rules` gains a third arm on `unified_shared_shopping_lists`' `allow update`:

```
request.auth.uid != resource.data.ownerId
  && request.auth.uid in resource.data.memberPermissions
  && !(request.auth.uid in request.resource.data.memberPermissions)
  && request.resource.data.memberPermissions
       .diff(resource.data.memberPermissions)
       .affectedKeys().hasOnly([request.auth.uid])
  && request.resource.data.diff(resource.data).affectedKeys()
       .hasOnly(['memberPermissions', 'updatedAt'])
```

**Why an ALLOWLIST.** `docs/org/adr/ADR-0004-shared-list-self-removal-rule-allowlist.md`
decided this on 2026-07-31, before the code existed. Under a deny-list everything not named
stays writable, so a VIEW-ONLY member — who cannot touch `items` at all through the member
arm — could wipe the entire item array in the same accepted write as leaving. A one-shot
grief on the way out. The same ADR records an override that widened the allowlist to three
keys on an unverified claim about what the client sends: with `contributorUserIds` in it, a
member could union up to 200 foreign uids into the append-only array `account-deletion-cascade.ts`
selects lists by, dragging a stranger's Art. 17 cascade into a household they were never in.
Two keys, and no third.

The map `diff` is what makes this self-removal rather than eviction. A keys-only comparison
sees who left the map; `affectedKeys()` also reports a changed VALUE, so promoting a remaining
member to `admin` on the way out is refused by the same conjunct. This is the file's first
nested-map `diff()` — every other one operates on the whole document — and it was measured on
the emulator rather than assumed.

`keepsContributorTrail()` stays OUTSIDE the OR and binds every arm, so a departure can never
be the write that strips the erasure handle.

**The owner half is Malin's explicit call, 2026-09-12.** Before `ownerStaysSeated()` the owner
arm carried no field constraint at all, so the server accepted an owner writing their own key
out of `memberPermissions` while `ownerId` still named them — and every other limb of this
collection gates on that map, so the document would be left unreadable and unwritable by
anyone. Only `ListMemberOperations.leaveList` refused it, which is a product rule in the app,
not a control. She was shown that closing it widens the change past what she decided on
2026-07-31, and that no legitimate owner path goes through that arm (deleting the list and
converting it to personal both delete the document; there is no ownership transfer). **What
she was NOT shown**, because an attribution is a claim about a person that no test can hold:
any measurement of how often an owner reaches that state. There are no users, so it is not
measurable. SSL56 is the control case — a too-broad conjunct on the owner arm would hide
behind a green deny test, so the pair asserts the owner can still remove somebody else.

**Client-side mirror, and why the argument is REQUIRED.** `updateCollaborativeListMembership`
takes a `MembershipWriteIntent`, and `selfRemoval` runs
`ShoppingListPermissionGuards.requireSelfRemovalOnly` instead of `requireEditRights` +
`requireNoPrivilegeEscalation`. Those two refuse exactly this write — the first turns a
view-only member away before any membership logic runs, the second throws for any non-owner
whose write touches the member map, including one removing only their own key. The intent is
required rather than defaulted because ADR-002's shipped incident was an OPTIONAL argument
nobody passed: green tests, and every membership write silently writing nothing. The guard's
predicate is scoped to the same two fields as the rule, so client and server cannot drift.

**Do not re-gate the button on `canManageShoppingList` / `_canManageSharing`.** Those govern
acting on OTHER members, which the rules still refuse to every non-owner, and hanging the
leave affordance on them would hide it from exactly the view-only member most likely to need
it. "Lämna listan" is gated on *not the owner* and *is a member*, and nothing else.

**Coverage.** The self-removal section of
`functions/src/__tests__/shared-shopping-lists-rules.test.ts`, run against the emulator. Each
conjunct was mutation-probed by deleting it alone; the cases no single conjunct flips are
marked OVER-DETERMINED in the file.

On the Dart side the decision that matters is the INTENT at the one production call site, and
it was executed by nothing until the `testing-specialist` gate read line coverage and found
every line of `ShoppingListManagementModule.leaveList` at zero. The widget suite mocks the
operations layer, the operations suite mocks the service, and the repository suite hand-passes
the argument — a fake sandwich with the real decision in the middle, which is verbatim the
ADR-002 incident. `shopping_list_management_leave_test.dart` closes it by constructing the real
module against a mock repository and capturing the intent; swapping `selfRemoval` for
`ordinary` there now reddens, as do the local-cleanup lines beside it.

The service wrapper above it — the try/catch that maps a refusal to a Swedish sentence — was
the last unreached line, and it is reached now: `unified_shopping_service_test.dart` gains four
cases against the real service, pinning the intent, its ordinary sibling as the control, the
parked reason on a refusal and its absence on a success. The first version of this paragraph
recorded that as a named gap and said closing it "needs a real-service harness that does not
exist". The harness existed. That sentence is the false-coverage-pointer shape this repo has
paid for before — an effort estimate a later run cites to skip the work — and the
`testing-specialist` gate measured it false in the same round it was written. On the Dart side, the two pre-existing `leaveList` tests were green
for months while the feature was impossible in production — they asserted that the method
called *something*, and that something was the write path the rules refuse. They now name the
seam, and routing a departure back through the ordinary one reddens them.

**Named residual — the export.** A list a member has LEFT is not in their Art. 15 bundle. The
contributor probe that would find it is refused by `firestore.rules` (the read limb requires
`ownerId == uid || uid in memberPermissions`, and a leaver is neither), so only an Admin-SDK
path can reach it. **BUT-1747** carries that and has been open since 2026-07-30. This is NOT
inherited silently from the BUT-1732 entry: that decision was taken when the only way out was
the owner removing you, and this change makes leaving a thing the user chooses, so the gap
goes from rare to routine. Shipped anyway — leaving people stuck in a household list to
protect an export that already misses the same rows protects nobody. Erasure is unaffected:
the cascade still finds the list by `contributorUserIds` and `lastActivityByUserId`.

**Named residual — the trail.** A leave does not union the departing member into
`contributorUserIds`. Every path that can put their uid or name on the document (adding an
item, ticking one, editing one, claiming one — which is self-only) is a write carrying
`items`, and `_withContributorTrail` stamps the trail on exactly those, so somebody not
already in it has left no name to erase. Unioning them anyway would create a new durable
record that a PASSIVE member was ever there, the minimisation objection recorded when the same
handle was built for the group weekly menus.

**Leaving is SILENT, and that is the decision.** No notification reaches the owner or the
other members, matching the owner-initiated removal that already ships. Trust & Safety's
reasoning: an announcement would tell a controlling household member that somebody left, and
possibly why. Do not add one for symmetry. The paired gap is real and is filed rather than
left to be discovered — `addMember` has no consent step either, so an owner can put a departed
member straight back, repeatedly, with no notice and no refusal. That is **BUT-2089**. It
predates this change; what this change does is make it reachable. — 2026-09-12

**Two residuals the commit gates found, named rather than left to be discovered; both are
BUT-2090.**

*The empty roster.* After the OWNER erases their account, the remaining members can each
leave until `memberPermissions` is `{}`. Every limb of this collection gates on
`ownerId == uid || uid in memberPermissions`, and `account-deletion-cascade.ts` deliberately
KEEPS `ownerId` while other members remain — so the surviving owner uid belongs to no
account, and the document becomes unreadable, unwritable and undeletable by every client,
permanently. It is still ERASABLE: the Admin SDK reaches it by `contributorUserIds`, so this
is an orphan shell rather than an Art. 17 gap, and it is the same shape already accepted for
the chat roster (`tryClearRoster`, BUT-1795/BUT-1825, 2026-08-12). It composes from two
decisions that are each correct alone — the cascade keeping `ownerId`, and the new arm
admitting every non-owner — which is why no single-file review could see it; the
`cloud-functions-specialist` gate did. The only rules-level fix is to refuse the LAST
member's departure, which is exactly the trap BUT-1718 exists to remove, so it is a decision
rather than an edit.

*The contributor cap.* A list already past 200 entries in `contributorUserIds` cannot be LEFT:
`keepsContributorTrail()` binds every arm including the new one, and its size bound reads the
post-write array, so a departure that does not touch the trail at all is refused. SSL60 pins
it. The same freeze on an items-only update is the older SSL20; what leaving adds is that the
person it traps is the one trying to get out. Only reachable through the Admin SDK today,
since no client write can push the array past the cap.

*Offline.* A departure declares an access-control base, so `narrowUpdatePayload`'s
cached-base refusal fires and the user sees "du saknar behörighet att redigera denna delade
inköpslista" on a button that says "Lämna listan". The refusal is correct and inherited
deliberately (BUT-1726: a membership change computed against a cached document must never be
replayed). The wording is the BUT-1696 invented-cause class, now reachable from a new
affordance. Raised by the `integration-reviewer` and `firebase-backend-security` gates.

## BUT-1925 — closing a meal poll locks first and plans after (2026-09-12)

**The defect.** `MessagingService.closePoll` wrote the winning recipe into a weekly plan and
flipped `isClosed` afterwards. The only guard against a double fire was a pre-read of the poll
message in the service; the repository re-read the document but tested `creatorId` alone, never
`isClosed` (`grep -n isClosed lib/repositories/` returned one hit, the assignment). A plan write
that succeeded followed by a failed flag flip, plus a user tapping "Stäng omröstning" again,
planted the same recipe in a second slot. The group path has the same shape — its deterministic
`{groupId}_{ISO week}` document id makes the UPSERT idempotent, not the APPEND.

**The decision.** Malin's explicit call, 2026-09-12: close first, write the dish after. She was
shown two alternatives and what each costs — stamping the plan entry with the poll's id (keeps
today's "rather a dish than a closed vote" ordering, but adds a field to both the personal and
the group plan, with the GDPR pass that implies), and leaving it alone (it needs a partial
failure and a retry, and the harm is a duplicate row the user can delete). What she was NOT
shown: any measurement of how often a close half-fails, because the app has no users and the
number does not exist.

**What ships.** `pollVotesRef`, `votePoll` and `closePoll` moved to
`lib/repositories/firebase/modules/message_poll_mutation_module.dart` (the original file was 498
lines with no `ACCEPTED_LARGE_FILES` row). `closePoll` now runs in `runTransaction`, keeps the
`creatorId` check, refuses an already-closed poll, and returns whether this call closed it;
the return type carries through `MessagingRepository` and `FirebaseMessagingRepository`.
`MessagingService.closePoll` resolves and READS everything the plan write needs, closes, and
commits the write only when the transaction says it won.

**The ordering is the control, and it is positional.** BUT-1928's unreadable-week refusal,
BUT-1908's unread tally and the BUT-1909/1917/1922/1926 block-list refusals each leave the poll
OPEN so the user can retry. That guarantee survives only while they precede the close, which is
why both plan-append helpers were split into `_prepareWinnerFor…` (every read and every refusal,
returning the write as a closure, or null when there is nothing to write) and a commit that runs
after the lock. Nothing mechanical holds the invariant: an edit that moves a read inside the
returned closure breaks BUT-1928 with every suite still green. The type is named
`PlanCommit` and its doc comment states the constraint where a future author will be standing.

**The residual.** A refused or failed plan save now costs the dish rather than the retry: the
poll is closed, nothing is planned, and the only recovery is adding the dish by hand.
`PollClosedWithoutPlanException` and the `pollClosedWithoutPlan` string exist so the app says
that instead of the older sentence, which claimed the close itself failed — something the user
can check and find false. Two branches the new sentence cannot reach. A lost race, a
non-creator close or a vanished message all return silently, as they did before — read
directly in this change. And a device that drops between the committed transaction and the
save leaves `save` pending with no exception to carry the sentence: that one rests on
`WeeklyMenuPlanService.save`'s own docstring (BUT-1965/1975, the future never completes
offline), read by the `firebase-backend-security` gate. Nobody ran it.

**BUT-1971's stale-client mitigation is stretched, not false.** That entry answers the
resurrect-an-erased-uid residual with "the poll-close path re-reads first". The re-read still
precedes the write, so the sentence holds — but the group plan's whole-document `set()` is
built from a read that now has the close transaction between it and the write, one server
round trip further away. Named here rather than left for a reviewer to find; no change is
owed to that entry.

**Not a server-side one-way door.** `metadata.poll.isClosed` has no conjunct on the messages
sender limb in `firestore.rules`, so the poll's creator can write it back to false and close
again. The transaction serialises two honest clients — which is what this change set out to do —
and does not bind a hand-rolled one. Pre-existing; filed with the rules test that is owed for
the `metadata`-only sender update (creator-and-sender ALLOW, non-sender participant DENY, and
the creator≠sender case). That third case is the gate's reading of the rule, not an emulator
run; settling what it does today is the owed test's first job.

**Measured, not assumed.** Four mutation probes, each restored byte-identical and each naming
its red case: dropping the already-closed refusal reddens "a second close of the same poll
answers false"; making the lost-race branch unreachable reddens "losing the close race writes NO
plan"; replacing the carrier throw with a rethrow reddens "a failed plan save AFTER the close
raises the closed-without-plan signal"; replacing the ViewModel's new return with
`pollCloseFailed` reddens "closePoll says the vote ENDED when only the plan write failed". The
suites cannot show that two concurrent closers serialise — `fake_cloud_firestore.runTransaction`
is a passthrough with no isolation — and both the module and its tests say so.

Raised by the `code-reviewer` and `firebase-backend-security` gates.

## BUT-1716 — the shared-list item subcollection: erasable, not exportable (2026-09-12)

**What ships.** `removeFromSharedContent` now erases one user's identity from
`shared_content/{id}/items`: the rows under a share they OWN are deleted before the parent, and
their attribution is scrubbed out of rows in shares other people keep. Discovery is four
`collectionGroup("items").where(<uid field>, "==", uid)` queries — the item fields themselves,
not membership. Membership is the wrong handle and the array-shaped twin already pays for that
lesson with `contributorUserIds`: `BaseSharedContentRepository.removeMember` deletes the
`members/{uid}` row and `arrayRemove`s the uid from `sharedToUserIds` in ONE call, so somebody
who LEFT a list is invisible to both handles while their uid and display name stay on every row
they wrote. Rows are scoped by path to a top-level `shared_content` parent, because
`users/{uid}/unified_shopping_lists/{id}/items` shares the collection-group id, is owned by
`deleteShoppingLists`, and runs in the same Tier-1 `Promise.all` — unscoped, the two steps would
race over the same rows.

**Art. 15.** The bundle carries the `shared_content` PARENT rows and
`users/{uid}/unified_shopping_lists/*/items`, and no item rows from the `shared_content`
SUBCOLLECTION. So this
change makes rows erasable that are not exportable. Unlike the BUT-1832/BUT-2057 cases they are
the requester's own content — name, note, price, priority — on a path their own client may read
(`allow read: hasSharedAccess(...)`), so there is no Art. 15(4) argument for withholding them.
**The gap is a property of the code as it ships, not of how many rows exist in production.**
Whether an export SECTION ships is Malin's decision and is asked on the ticket; the production
count decides the build, never whether the gap is real. It is not recorded in `EXPORT_EXEMPT`,
which is scoped to `USER_SUBCOLLECTIONS` and whose guard scenario does not range over
`shared_content` — an entry there would sit under a false header and redden nothing. The
`firebase-backend-security` gate argued for recording it here; the `cloud-functions-specialist`
gate argued the build decision is Malin's rather than a reviewer's. Both are honoured: the fact
is written down, the question is on the ticket.

**The third shape.** `shared_content/{id}.listData` is a whole copy of the sender's list,
written by `shopping_social_share_module.dart`, carrying the same four per-item name fields.
Measured while reviewing this change: the rename propagator's `renameEmbeddedShoppingItems`
queries `unified_shared_shopping_lists` only, and this cascade reaches the subcollection and the
parent array — so the nested copy is maintained by NOTHING, in either direction. The only code
that knows those fields are in there is the export redaction
(`dropOtherMembersNamesInListData`, Malin's 2026-08-01 call). Attribution inside a document
field is unqueryable, so no cascade and no probe can reach it: the BUT-1832 shape. Its own
ticket — a third storage shape does not belong in the commit whose claim is that the other two
now answer the same erasure question identically.

**No probe leg, and that is a decision.** `probeResidualData`'s only `shared_content` leg reads
the parent's `sharedToUserIds`, which this scrub does not write. The step now returns false on
any failure — a failed scrub, a declined cap, or an owned share whose children could not be
deleted — so `runStep` files it in `failedCollections` and the run reports
`gdprCompliant: false`. A probe would buy one more thing the scrub cannot: a row written or
re-written AFTER the scrub passed over it. Both gates named the trap in building one: `count()`
cannot path-scope, so it would count `users/{uid}/…/items` too, and a probe broader than its
deleter is a permanent `gdprCompliant: false` nobody can clear. It must be a `.get()` filtered
by the same `isSharedContentParent` predicate, or nothing.

**Named residuals, none built.** A remaining member whose screen cached a pre-scrub copy
restores the erased uid on their next edit — `FirebaseSharedShoppingRepository.updateItem`
writes the whole item and the `items` update limb pins only `lastModifiedByUserId`; the accepted
stale-client class. A row whose uid field was overwritten while its display NAME survived is
reachable by no query, because discovery is field-keyed. The cap counts rows BEFORE
path-scoping, so personal-list rows spend it too. And a concurrent row delete (the `items` delete limb is `hasSharedAccess`)
poisons a chunk with grpc 5 and flips the run to `gdprCompliant: false`, where the array twin
tolerates exactly that case; the error direction is the safe one.

## BUT-1716 — the shared-list item subcollection API is removed (2026-09-12)

**What ships.** Ten public methods on `FirebaseSharedShoppingRepository` that read and wrote
`shared_content/{id}/items` are deleted, together with `_updateItemCount` and
`validateListAccess`, which only they used; the `match /items/{itemId}` block under
`shared_content` in `firestore.rules`; the dedicated suite
`test/unit/repositories/firebase/firebase_shared_shopping_items_test.dart`; and the item group in
`test/unit/repositories/firebase_shared_shopping_repository_test.dart`. The repository shrinks by the whole
item block.

**Why.** A shared shopping list's rows live in the embedded array on
`unified_shared_shopping_lists/{id}`, which is what the app reads and writes.
Nothing in `lib/` called any of the subcollection's ten methods.

**The premise I first gave Malin was false, and the record should carry that.** The
recommendation to remove rested on "every write on that path is refused by the server". The plan
auditor challenged it and the measurement went the other way: `UnifiedShoppingItem` carries
`addedByUserId` and `lastModifiedByUserId`, and `addItem`/`addItemsBatch`/`updateItem` write
`item.toFirestore()`, so a caller building an item the ordinary way satisfies the create and
update limbs. Only `toggleItemBought` and `uncheckAllItems` hand-build maps without
`lastModifiedByUserId` and were structurally denied. `allow read` and `allow delete` required only
`hasSharedAccess`, so reading and deleting worked. A provenance argument in the same paragraph was
wrong too: `54df5d65a` introduced the rules conjuncts and `addItem` in one commit. The path was
UNUSED, not broken. Malin was shown the correction and the alternatives — keep the path and fix
the two denied methods, or land only the erasure half — and chose removal on the corrected facts.

**The removal was gated on a production count, and the gate was real.** Measured 2026-09-12
against `butlery-app-1`: `shared_content` held zero documents and zero item rows, and is not a
root collection there. The same connection returned `ingredients: 2235`, `users: 2`,
`public_profiles: 2`, `conversations: 1` — the control that makes the zero a measurement rather
than a misdirected query. With rows present, removing the rules block would have put them beyond
every client, and the decision would have gone back to Malin. The count is attributed, not
reproducible from this repo: a one-off Admin-SDK read, committed nowhere.

**What pins the absence.** Cases in `iter102-rules.test.ts` covering every verb the deleted
block granted — read, create, update, delete — plus list and the `collectionGroup("items")`
route, and two controls: the sharer and a seated recipient can both still read the PARENT
document. Each denial cites the terminal catch-all in the emulator's own evaluation trace, which
is visible from a probe rather than from the suite's own output. Probed by putting the block
back, whole and one limb at a time: the denials redden, the controls stay green, and restoring
only the update limb reddens the update case alone.

**The erasure half stays.** BUT-1716 step 1 taught the account-deletion cascade to erase
attribution from these rows and to delete them with an owned share. That code is not removed:
rows can exist on disk in a project this one is not, and a cascade that stops looking is how a
residual becomes permanent.

**Found on the way, and fixed here:** `iter102-rules.test.ts` never cleared its emulator project,
so a second run saw every seeded document already present and turned each `create` into an
`update` — two of its cases were green on the first run and red on every run after. It calls
`clearFirestore()` in setup now. A suite that only passes once cannot grade a mutation probe,
which is how this surfaced.

## BUT-1716 — step 3 supersedes three premises of step 1 (2026-09-12)

The step-1 entry above reasons from the `items` rules block, which step 3 removed on the same
day. Its decisions stand; three of its stated premises do not, and they are quoted from THIS
file because the `.claude/rules` mirror words them differently — a grep for one will not find
the other.

Retired verbatim: "on a path their own client may read
(`allow read: hasSharedAccess(...)`), so there is no Art. 15(4) argument for withholding them."
Measured after the removal, from the emulator's own trace: a sharer's `get` on one of those rows
denies at the terminal catch-all, as does a seated recipient's, and so does the
`collectionGroup("items")` route. The Art. 15 conclusion is unchanged — the rows are the
requester's own content, which is what the argument turns on — but it no longer rests on client
readability. **This matters beyond tidiness: the open question on BUT-2094 was put to Malin with
that premise in it.**

Retired verbatim: "A remaining member whose screen cached a pre-scrub copy
restores the erased uid on their next edit — `FirebaseSharedShoppingRepository.updateItem`
writes the whole item and the `items` update limb pins only `lastModifiedByUserId`; the accepted
stale-client class." Both the method and the limb are deleted. No client can resurrect a scrubbed
row on this path any more.

Retired verbatim: "And a concurrent row delete (the `items` delete limb is `hasSharedAccess`)
poisons a chunk with grpc 5 and flips the run to `gdprCompliant: false`, where the array twin
tolerates exactly that case". There is no client delete limb; only the Admin SDK reaches these
rows, so the concurrent deleter this described cannot exist.

What does NOT change: the cascade still erases these rows, and must. Rows can exist in a project
this one is not, and a cascade that stops looking is how a residual becomes permanent.

Raised by the `code-reviewer` and `firestore-rules-tester` gates, which measured it
independently — the second from an emulator trace rather than from a reading of the rules file.

---

## The Art. 12(4) notice survives a missed dialog, on this device only (2026-09-12)

The BUT-2046 follow-up entry describes the Art. 12(4) retention notice as "ONE-SHOT and
unrecoverable": shown in a dialog after the account is gone and before the sign-out
navigation, with no second channel because email infrastructure does not exist (BUT-417).
That entry is NOT superseded — it still describes correctly what happens in that moment.
What changes is what happens afterwards.

**Three things ship together, and the first is what makes the other two worth having.**

1. The delete-account confirmation warns BEFORE anything is deleted, when the user's own
   `totalReports` is above zero. A notice that is never needed cannot be missed.
2. The notice is written to the device before the dialog is shown, and re-shown on the
   sign-in screen if it was never acknowledged.
3. Three bare counters, all on item 2: the live notice shown, either notice closed, and a
   notice recovered from the device. Nothing counts item 1.

**Device-local was Malin's explicit call, 2026-09-12**, over a server record keyed on the
email address. She was shown that the server route is the only one reaching a new device,
and what it costs: retaining an identifier for a person whose account we had just erased, on
a new legal basis; a hashed email that is not anonymous, because the address space is
guessable; and a disclosure to anyone registering with somebody else's address that that
person had been under moderation review. **What she was NOT shown:** any measurement of how
often a deleted account is re-registered from a new device within the hold window. There are
no users, so it is not measurable.

**Named residual, and the reason this is a reduction rather than a fix:** uninstall, a wiped
device, "clear app data" and a new phone all still lose the notice permanently. The gap is
narrower, not closed.

**Second residual, named rather than left to be discovered (DPO):** the store holds ONE slot
with no key. A second account deleted on the same device before the first notice is read
overwrites it, silently and unrecoverably. Keying it would reintroduce an identifier for an
erased person, which is the objection that sank the server route — so this is the price of
that decision, not an oversight. Pinned by `a second deletion overwrites the first, unread
notice`.

**Third residual:** there is no per-person record that anybody received the notice, and
there must not be one — such a record is new personal data about somebody we just erased.
The counters are consent-gated aggregates and are an undercount by construction. They must
never be described as proof of delivery.

**The re-shown notice opens COLLAPSED; the live one does not. Malin's explicit call,
2026-09-12, option (b)**, over showing it as-is and over requiring the email address to
expand. On a shared family device the next person would otherwise be told that the previous
account holder had content under moderation review — no name travels, but the fact does.
Trust & Safety and Legal recommended (b) independently, Legal placing it in its own lane as
an Art. 5(1)(c) minimisation call rather than product taste, and Trust & Safety noting that
showing it as-is is the one option repeating a pattern this repo has rejected in every prior
analogous decision (BUT-1917's one-directional ballot strip, BUT-2054's readable comments,
BUT-1904's silent duplicate guard). **The asymmetry is the decision:** there is no bystander
in a session that has not ended yet, and an extra tap on the live notice would only make the
original easier to miss. Do not harmonise the two; both halves are pinned.
It is ONE method with a `startCollapsed` flag, never two dialogs — the four Art. 12(4)
elements exist at exactly one place in this codebase, and a second implementation of a legal
notice is how two copies drift apart.
The expansion state is per CALL, never a static: a flag on the class stays set when a dialog
is torn down without completing, which hands the next person the expanded notice. That bug
was written and caught by its own test before it shipped.

**The write sits OUTSIDE the `context.mounted` gate in `handleDeleteAccount`, and that
placement IS the mechanism.** `deleteUserAccount` signs out inside itself before returning,
and `AuthWrapper` rebuilds to the signed-out tree on that, which can dispose the context the
handler holds — that is precisely the run where the live dialog never appears and the
persisted record is the only delivery left. Written inside the gate, the same race that
loses the dialog loses the record, and the feature is a no-op on exactly the runs it exists
for. Found by the `Codebase Archaeologist` seat at plan time; the natural reading of "write
before the dialog" would have put it inside.
The pin for it was VACUOUS when first written — the fake deletion resolved immediately, so
the context was still mounted and the mutant survived. It now gates the deletion on a
`Completer` the test releases only after tearing the tree down, and the mutant is killed.
Do not remove that gate to "simplify" the test.

**`ownReportStatus` returns THREE values, not a bool (ADR-0019).** `user_moderation`'s read
rule is a `hasOnly` allowlist that fails CLOSED, so a field added to that document by any
writer refuses the read for EVERY user rather than narrowing it. Collapsed into `false` that
outage is indistinguishable from "never reported", and the warning would stop firing for
exactly the people with an open case, indefinitely, with nothing reddening. The UI treats
`unknown` exactly as `none` — no row, no moderation-adjacent text, which was Trust & Safety's
condition — but the state is recorded as itself. **Do not "simplify" it back to a bool:** the
two render identically in every state a test is likely to stage.
`ModerationCounters.readableFields` is held against the rule and the Art. 15 projection by
`rules_allowlist_drift_test.dart`, so a third hand-kept copy cannot drift in silence.

**The warning OVER-WARNS, deliberately.** `totalReports` counts reports ever filed and
cannot tell a closed or dismissed case from an open one, so somebody whose case is finished
is warned too. That is the price of adding no new server surface; an exact answer needs a
callable running `hasOpenModerationCase`. The copy is hedged for the same reason, and the
hedge is load-bearing: `profileDeleteAccountMayHaveReview` must never be edited into a
statement of fact. Pinned by a test that reads the rendered string.

**Named residual (Trust & Safety):** the warning is a heads-up that could prompt a reported
person to act outside the app before the hold is placed — contacting the reporter, removing
corroborating material elsewhere. The hold itself is unaffected: it is evaluated server-side
from report status, not from anything the client showed.

**Nothing on the server changes.** `functions/src`, `firestore.rules`, the indexes and the
Cloud Functions are untouched, and no new personal data is stored anywhere — not on the
server, and not in the device record, which carries a date, a boolean and a timestamp and no
identifier of any kind. That key set is pinned.
The device file is plaintext and unauthenticated-writable, so on a rooted device or through
an ADB backup it is a **forgeable trigger for a legal-sounding notice**. Nothing leaves the
device and nothing beyond a Close button acts on it, and secure storage would not stop a
rooted device either. Named because OWASP MASVS-STORAGE scopes at-rest protection by
security relevance rather than by PII alone.

**The moderation read goes to the SERVER (`Source.server`), and that is a control rather
than a preference.** Offline persistence is on, so a plain `.get()` answers
`exists == false` for a document merely absent from the cache — WITHOUT throwing. That would
return zero, resolve to "not reported", and suppress the warning for a reported person with
nothing in the three-state design able to see it: no throw means the catch never runs and
`unknown` is never reached, and a negative cache entry has no expiry. Offline the server read
throws `unavailable`, lands in the catch and answers `unknown`, which is what the caller
wants. Same shape as `FirebaseBlockRepository._blockAlreadyStands` (BUT-1922). The price,
named: offline is now a routine entrant into the error log on this path.

**`PendingRetentionNoticeStore.deliveredLiveInThisProcess` arbitrates between the two readers
of one record, and it is claimed BEFORE the write — not merely before the dialog.** The
record stays on disk while the live dialog is up (it is cleared only once the person closes
it), and the sign-out that dialog follows rebuilds the signed-out branch, so
`PendingNoticeGate` can mount and read a record that is still there. Without the claim it
stacks a second notice on a working one AND logs a recovery — corrupting the one number that
says whether the device copy is worth keeping, in the direction that makes it read near-100%.
The claim's POSITION is load-bearing and was wrong once: `shared_preferences` publishes to its
in-process cache before `setString`'s future completes, and `read` hits that same cache, so a
claim taken after the write leaves a window where the record is readable and unclaimed. The
claim is RELEASED when the context died during the write — no live dialog is coming then, and
the gate is the only delivery left, which is the run the whole feature exists for.
Process-scoped and never persisted, so an app that dies still delivers from disk at next
launch. Both the claim and the release are mutation-probed. A SECOND check sits after the
gate's read, covering the one ordering the position cannot: the gate passing its first check
before the claim exists and resolving its read after. It shipped unpinned — the first probe
SURVIVED — and is now staged by a store subclass that claims inside its own `read()`.

**Named residual, stated as the general property rather than as one race:** the gate makes ONE
attempt per mount and never retries, so any interleaving it loses defers delivery to the next
launch rather than costing it. That covers the window between the claim and the release on a
run whose context died during the write, and equally the gate mounting before the record is
written — and it keeps covering the next such window without a third clause. Nothing is lost
in any of them: the record is untouched, the flag dies with the process, and the expiry is the
hold date or 30 days. The ordering suite's `deliveredLiveInThisProcess == false` assertion is
what keeps the release honest.

**Nothing here satisfies a future DSA Art. 17 statement-of-reasons duty.** An Art. 12(4)
retention notice is a different obligation; the delivery mechanism is a reasonable technical
precedent for that duty, and must not be read as discharging it.

Reviewed by a full stakeholder panel (DPO, Legal Counsel, Trust & Safety, Security
Architect, Software Architect, Codebase Archaeologist): six approve-with-conditions, zero
blocks, one conflict reconciled as ADR-0019, one escalation answered by Malin the same day.

- **Burst guards are stamped in the same request, and messages carry none (ADR-0020,
  2026-09-14).** `rateLimitStamped` in `firestore.rules` accepts a guarded create only when the
  same request stamps `users/{uid}/rate_limits/{type}` with `lastWrite == request.time` and
  `lastDocId` equal to the call site's key (the guarded document's id; `<groupId>/<pingId>` for
  pings), and the previous stamp is older than the
  window. The `rate_limits/{type}` match accepts exactly `lastWrite`, `expireAt` and `lastDocId`
  from the owner and no client delete; `imports` and `friendSearchMigrated` keep plain owner
  writes. The stamp's only writer is `stampRateLimit` (`lib/repositories/firebase/rate_limit_stamp.dart`).
  Guarded: `social_requests` 10 s, `comments` 5 s, `activity_events` 2 s, `shared_content` 3 s,
  `pings` 60 s, `conversations` 3 s, `received_list` 3 s, `received_menu` 3 s, `cook_snaps` 5 s,
  `recipe_ratings` create 5 s. Struck: `messages`, `shared_content_counter`,
  `conversation_membership`, `presence`, `audit_logs`, `friendsCount`, `friend_category_member`,
  `chat_group_rename`, `globalRecipeCache_access`, `deep_link_click`. `globalRecipeCache` create
  keeps the old `rateLimitWrite`, pending BUT-1826.
  **Malin's explicit calls, 2026-09-14:** this mechanism over a Cloud Function; no burst guard on
  messages; comments keep theirs; sharing and new-DM windows at 3 s. She was shown the emulator
  measurement that two stamped writes queued offline lose the second on reconnect (web SDK; the
  Flutter mobile SDK was not measured), and that stranger spam in chat is gated earlier by
  membership, account maturity and the new-DM guard. She was NOT shown any measurement of flooding
  inside an existing conversation, which is now bounded only by blocking. The first framing of
  the comments question wrongly said strangers could not reach comments; it was corrected and
  asked again before she answered.
  Do not re-add a guard to a struck path without its writer's stamp in the same change: without
  one, `rateLimitStamped` denies every write.
  Named residuals: the guard is per account, so a new account starts fresh; one share reaches any
  number of recipients in one request; two guarded actions of one type queued offline still lose
  all but the first; `rate_limits/imports` holds client-writable LLM usage counters.
  Retired verbatim, from the BUT-2038 entry: "afterwards: the helper FAILS OPEN on a missing bucket and the bucket is"
  Retired verbatim, from the BUT-2038 entry: "and no code in `lib/` creates a suggestion — so it would bound nothing and read as a control"
  The BUT-2038 decision itself is unchanged: `ingredient_suggestions` carries no guard.
  Retired verbatim, from the BUT-1838 roster-cap section: "`rateLimitWrite('conversations', 10)` does NOT cap the rate: it reads"

- **A burst stamp's `lastDocId` can hold another person's uid, normally for a few days
  (ADR-0020, 2026-09-14).** For a new direct conversation the key is `direct_<uidA>_<uidB>`, so
  the creator's own `users/{uid}/rate_limits/conversations` names the other participant, and that
  participant's account erasure does not reach it. `stampRateLimit` writes `expireAt` 2 days from
  the device clock; the `rate_limits/{type}` match accepts an `expireAt` after server time and at
  most 4 days ahead of it; the `rate_limits` TTL policy was measured ACTIVE on 2026-09-14, and
  Firebase documents deletion as typically within 24 hours of expiry. Only the stamp's owner can
  read it. Group invitations use random ids, so their stamps carry no uid. The pings stamp is
  keyed on `<groupId>/<pingId>`; `/` cannot occur in a document id, so one stamp matches one ping.
  **Malin's explicit calls, 2026-09-14:** the short lifetime, over erasing such stamps in the
  account deletion cascade and over removing the guard on new conversations; and the Art. 15
  exemption for `rate_limits` STANDS for stamps carrying this key. She was shown that the id stays
  until the stamp expires, that no one else can read it, and that the 2026-09-03 exemption was
  decided when a stamp held only a timestamp; she was NOT shown a measurement of how quickly the
  TTL deletes in practice.

- **Leaving or being removed from a household does NOT delete that member's
  `household_allergen_shares` row (2026-09-15).** Account deletion does
  (`deleteHouseholdAllergenShares`, with a probe leg), and withdrawal does (`revoke`).
  Nothing in the app adds or removes a household member today —
  `HouseholdRepository` has no add/remove/leave method and `Household.addMember` /
  `removeMember` have no caller — so there is no event to attach deletion to. DPIA
  `docs/legal/dpia-household-allergen-sharing.md` §3 R7 names both as gates on
  switching `enable_household_allergen_sharing` on.
  **Tripwire:** the change that first lets a household gain or lose a member must
  delete the departing member's share in the same change, on both the leave and the
  removal path. Until then a departed member's share is invisible to the household
  (`getByHousehold` filters on the current roster) but stays on disk, and its owner
  can still delete it: the rules' delete limb has no membership conjunct.
  **Malin's decisions, 2026-09-15:** build the erasure, export and consent parts
  before the flag, and let every household member read a share. She was NOT shown a
  design for the leave and removal paths, because none exists to show.

- **The feature flag gates the APP, not the server: a hand-rolled client can write a
  `household_allergen_shares` row before `enable_household_allergen_sharing` is on
  (2026-09-15).** Until the rules block landed, the terminal `match /{document=**}` denied
  every write, so the flag was a server gate by accident. The block's create limb now admits
  a household member writing their own valid, consented row, and `firestore.rules` cannot read
  a Remote Config flag.
  **Malin's explicit call, 2026-09-15**, over closing create and update until the flag-flip
  commit. She was shown that the privacy policy's clause for this processing (Annex B,
  ADR-0005) only goes live with the flag, so such a row would be processing described in no
  published text. What she was NOT shown: any estimate of how likely a hand-rolled client is
  pre-launch, because there is none — the app is not released.
  Bounded: the row is the writer's OWN Art. 9 data, only their household can read it, it is
  erased by the account-deletion cascade and carried by the Art. 15 export. No `consent_granted`
  row accompanies it, because that logging lives in the app — so such a row has no Art. 7(1)
  trail, which is the part that is actually lost.
  Raised by the `firebase-backend-security` gate. BUT-1693, 2026-09-15

- **The Art. 15 bundle no longer names Article 30, and the code comments claiming the audit
  log IS an Art. 30 record are struck (2026-09-16).** `data_export_service.dart`'s
  `gdpr_compliance` map lists `article_15`, `article_20` and `article_7` only, and the audit
  section's own line reads `'gdpr_article': 'Article 15 - Right of Access'`. The rows still
  ship, still declared by `includes_audit_logs: true`.
  **Malin's explicit call, 2026-09-16**, taken over rewording the label. Art. 30 is the
  CONTROLLER's register obligation — purposes, categories, retention — and confers no
  data-subject right, so naming it in a copy the subject receives described our paperwork
  rather than their data. The audit rows reach them under Art. 15, which is what both
  surfaces now say.
  **What she was NOT shown**, stated because an attribution is a claim about a person no test
  can hold: no legal advice was taken on whether naming Art. 30 in a bundle is affirmatively
  wrong rather than merely unhelpful, and no measurement of whether any user has ever read the
  metadata block.
  The premise is older than the decision: `firebase_audit_repository.dart`'s header already
  said "**What it is NOT:** an Art. 30 record", `permission_validation_mixin.dart` agreed, and
  BUT-1981 recorded the same measurement on 2026-08-29. What shipped for months were
  comments contradicting the file they described.
  `data_export_service_test.dart` pins the ABSENCE (`containsKey('article_30')` is false), so
  re-adding the key reddens rather than passing quietly.
  **Deliberately untouched:** every `docs/security/*-retention.md`. Those are genuine Art. 30
  records ABOUT the processing; a register about a collection is not the same as the
  collection being the register. `audit-logs-retention.md` additionally derives each field's
  lawful basis from "Art 6(1)(c) — legal obligation (Art 30 record)", which rests on the
  premise BUT-1981 retracted — a legal document to re-derive on its own ticket, not a comment
  to strike. Raised by the `firebase-backend-security` and `integration-reviewer` gates.

### [Sharing/GDPR] SUPERSEDES the BUT-1798 entry's rules COORDINATES and its dual-write MECHANISM — the decisions stand (2026-09-16)

Two classes of aged text in the BUT-1798 material, neither of which changes a decision.

**1. The `firestore.rules` line numbers rotted.** `match /shared_content/{contentId}` does not
begin anywhere near the cited lines any more, so each coordinate now resolves into an unrelated
block — worse than dangling, because it reads as checkable. Retired verbatim, each quoted on one
source line so a grep returns both copies:
"`firestore.rules` :720-728 — they are in `sharedToUserIds`, which is what grants the read. So the"
"`firestore.rules`' recipient branch at :722/:727 recognises) and `sharedWithUserIds` (written"
"`sharedToUserIds` — the field `firestore.rules` grants recipient read on (:722, :727), the"
What the rules do is unchanged and is what those sentences were about: `allow list` admits the
sharer's own uid or `request.auth.uid in resource.data.sharedToUserIds`, and `allow get` admits
those two plus `isSharedMember`. Cite them by path and rule type; the same rot was struck from
every carrier in `lib/` and `test/` in commit 15653d3ef, and from the workflow map here.

**2. The dual write is described as current; it was retired 2026-08-03.** Retired verbatim:
"**Both spellings are named deliberately.** The writers emit the same recipient list twice, as"
"unexportable. All three direct writers now emit both fields; the export reads the rules-sanctioned"
`recipe_sharing_manager.dart`, `social_menu_operations.dart` and `shopping_social_share_module.dart`
write `sharedToUserIds` only. The `.claude/rules/accepted-deviations.md` mirror already records the
removal and needed no entry.
**The DECISION is untouched**, and so is the warning it exists to carry: `sharedToUserIds` is the
sole membership field on `shared_content`, and `sharedWithUserIds` remains the legitimate SOLE field
on `recipe_comments` — scope any change by COLLECTION, never by field name. A sweep keyed on the
field name would strike correct code, which is the mirror image of the inverted comment found in
`social_menu_operations_test.dart` during this sweep.
Rows written before 2026-08-03 under the retired spelling are still unreachable by any client query;
that backfill is unbuilt and unchanged by this entry.

Raised by the `firebase-backend-security` and `integration-reviewer` gates. — 2026-09-16

- **`getByHousehold` DECLINES above its cap; it must never clip or skip a member
  (Malin's explicit call, 2026-09-16).** The read is the one unbounded query in
  `FirebaseHouseholdAllergenShareRepository`, and it feeds menu generation. A clipped
  or skipped roster drops a member's allergens silently and the menu is filtered as if
  they had none; a decline lands on the behaviour BUT-1663 already decided — the
  common-allergen floor, UNKNOWN closed, and `isRosterComplete: false` surfaced to the
  user. Fewer allergens is the failure this whole area exists to prevent; more is
  survivable. It also matches every sibling cap in this domain, which decline rather
  than truncate.
  **NOT BUILT.** The cap is unreachable until a household can hold a second member, so
  it ships with the membership work (the DPIA gate), not before — building it now would
  pin a number against no population.
  **What she was NOT shown:** no measurement of how many shares a real household would
  carry, because there are no users, and no cap number was proposed. BUT-1693, 2026-09-16

- **A failed audit write must not cost the data subject their Art. 15 bundle
  (Malin's explicit call, 2026-09-16).** `DataExportService._logExportAudit` is awaited
  inside `exportUserData`'s try, so a throwing sink would discard a bundle that was
  already produced and tell the person their request failed. Today that cannot happen
  because `FirebaseAuditRepository.logPermissionCheck` swallows its own failures — a
  contract now pinned by `a Firestore failure is swallowed, not thrown to the caller`,
  which reddens if the swallow is removed. The decision is that the service must not
  DEPEND on another file's catch: a lost traceability row is an internal cost, a lost
  bundle is a failed legal right.
  **NOT BUILT, deliberately, and this is the timing she agreed to:** it changes a
  working GDPR path, so it rides with the next change that touches
  `data_export_service.dart` rather than opening that path on its own.
  **What she was NOT shown:** no measurement of how often such a write could fail —
  it cannot today — and no proposed shape for the wrapper. BUT-1693, 2026-09-16

- **`recipe_ratings.review` is bounded at 2000 UTF-16 CODE UNITS and must be a string, on
  BOTH limbs (BUT-2079 follow-up, 2026-09-17).** Before this the field had no check of any
  kind — it appears in the `keys().hasOnly` allowlists, which admit the KEY, and nothing
  constrained the VALUE, so it could be a string of any length, a number, or a map.
  **Malin's explicit call, 2026-09-17: 2000**, matching `recipe_comments.text`, taken over
  1000. She had said 1000 the same day on the recommendation that it was "the number the
  code already uses"; that premise was then measured false and she was told so before
  choosing again — `RecipeRatingSystem.isValidReview` has NO caller and dates to a single
  commit (`f17a4a78a`) alongside a review feature whose UI was never built, so it is
  unbuilt rather than reverted. She was also shown that the DBA seat calls the number
  immaterial to Firestore (the 1 MiB document limit dwarfs both), making it a UX choice.
  **What she was NOT shown**, stated because an attribution is a claim about a person no
  test can hold: no measurement of how long a real review runs. There is none — no review
  has ever been written in this app.
  `size()` counts **UTF-16 code units** on a string, measured on the emulator 2026-09-17:
  2000 'ä' ALLOW (4000 UTF-8 bytes), 1000 emoji ALLOW (2000 units), 2000 emoji DENY (4000
  units), 2001 ASCII DENY as the control. So the bound is 2000 Swedish letters and an
  astral character costs two. Nothing in this repo documented that before; do not restate
  it from memory, it is measured.
  **`is string` is load-bearing, not decoration:** `size()` is polymorphic, so without it a
  map of ≤ 2000 keys satisfies the bound.
  **The update limb is deliberately NOT scoped to `affectedKeys()`.** It re-validates the
  full resulting document, so a row whose STORED `review` fails the bound cannot be updated
  again — not even by a write that only changes the stars. The DBA seat offered scoping as
  the alternative; it was declined because it would let a stored value escape the bound
  permanently, and because the risk is empty in the data: `recipe_ratings` is not even a
  root collection in `butlery-app-1` (measured 2026-09-17 with a control query that did
  return rows from `ingredients`; attributed, not reproducible from this repo). Both
  directions are pinned.
  **This is input validation and storage hygiene. It is NOT any of the following, and three
  panel seats independently asked that this be written rather than implied:** it is not a
  GDPR change — `review` stays in the Art. 15 export allowlist (`_ratingFields`) and the
  cascade still erases by `userId`; it is not an abuse control — `review` never passes
  `ContentFilterService`, and `ContentType` has no `rating` value, so a review cannot be
  reported through any UI path at all (both pre-existing, filed separately); and it does not
  close BUT-2084, the unbounded per-run read in `update-recipe-rating-stats.ts`.
  **Named residuals:** the `recipeRatingDenied` counter (BUT-2073) gains a third possible
  cause, so a future spike in it can no longer be read as evidence for either original cause
  without ruling this out. And two numbers now exist for one concept — the dead
  `isValidReview` says 1000, the rule says 2000; whoever builds a review UI must rewrite the
  validator rather than inherit it. BUT-2079, 2026-09-17

- **`users/{uid}/conversation_memberships` is REMOVED, and its Art. 15 export section with
  it (BUT-1850, 2026-09-17).** The writer, the model, the `firestore.rules` block and the
  export section in all three layers (`firebase_data_export_repository.dart`,
  `social_export_manager.dart`, `data_export_service.dart`) are gone, so the terminal
  `match /{document=**}` now denies every client on that path and no code in `lib/` or
  `functions/src` writes a row.
  **The section is removed because the collection is removed — this is not a decision to
  withhold anything, and it rests on no Art. 15(4) balancing.**
  **Scoped deliberately, with no universal "these rows never existed" claim:** for an
  account still holding rows written before this change, those rows remain ERASABLE — the
  `USER_SUBCOLLECTIONS` entry stays and the cascade still sweeps them.
  **Three things are left in place on purpose, and they are the remaining erasure handle
  rather than a cosmetic residue:** the `USER_SUBCOLLECTIONS` entry, the inventory entry in
  `admin/reset-collection-lists.ts`, and `EXPORT_EXEMPT.conversation_memberships`, which the
  first one forces. `probeResidualData` ENUMERATES via `listCollections()` rather than
  consulting a list, so dropping the `subs` entry while a row survived would stamp
  `residual_data_detected` on every deletion of that account with no deleter able to clear
  it — the shape the cascade already documents for `rateLimits`.
  **The `subs` entry and the `EXPORT_EXEMPT` entry must be removed in the SAME edit**, or
  `account-deletion-cascade.test.ts` reddens in one direction or the other: the stale check
  fails if `subs` goes alone, the gap check fails if the exemption goes alone. BUT-2109
  carries that removal, after a second measured zero.
  **The removal adds ZERO new reads.** `getUnreadConversationsCount` already read the
  conversations themselves under `limit(500)`; no work moved onto that query and no new query
  replaces the deleted one. Re-review the 500 only if measured p95 conversations per user
  approaches 100 — the number `getUnreadMessageCount` uses, which ADR-0006 declined to
  harmonise because the two diverge only above 100 conversations.
  **Nothing is superseded here.** The sentence "Erasure of the user's OWN
  `conversation_memberships` rows is untouched by all of this" is TRUE in this release,
  because the cascade still sweeps them; BUT-2109 supersedes it, not this entry.
  Measured against `butlery-app-1` on 2026-09-17, immediately before the rules block was
  removed: `listCollections()` returns no `conversation_memberships` under either of the two
  accounts. Attributed, not reproducible from this repo — it was a one-off read, committed
  nowhere, and it must be re-measured before the rules deploy. BUT-1850, 2026-09-17

- **SUPERSEDES, 2026-11-12 (BUT-2109):** "Erasure of the user's OWN
  `conversation_memberships` rows is untouched by all of this and already happens in
  `deleteUserSubcollections`", and in the BUT-1850 entry above, "the `USER_SUBCOLLECTIONS`
  entry stays and the cascade still sweeps them" and "Three things are left in place on
  purpose". `USER_SUBCOLLECTIONS`, `EXPORT_EXEMPT` and the reset inventory in
  `admin/reset-collection-lists.ts` no longer name `conversation_memberships`, so the cascade
  does not sweep it and `probeResidualData` would report a surviving row. butlery-prod held 0
  rows (`measure-production.yml` run 43131610396, 2026-11-12). BUT-2109, 2026-11-12

## Art. 15 — the four open withholding questions, answered (2026-09-17)

**Every answer keeps the code as it ships.** The wording below is this file's own; the
mirror in `.claude/rules/accepted-deviations.md` retires its own copies.

Each quote below sits on ONE line here; where the original wraps, the lines are joined.

Retired verbatim (BUT-1838, row 1): `**That redaction was chosen conservatively without asking Malin**; widening it to keep other members' stamps is hers to decide.`
Retired verbatim (BUT-1971, row 2): `Chosen conservatively without asking Malin, the way the `chat_groups` projection was; KEEPING it is hers to decide.`
Retired verbatim (BUT-2028, row 3): `**Chosen conservatively WITHOUT asking Malin, the way the `chat_groups` projection was. KEEPING `reviewedBy`/`reviewNotes` is hers to decide, and it is OPEN.**`
Retired verbatim (BUT-2038, row 3's confirmation): `Still open and unchanged: whether `reviewedBy`/`reviewNotes` stay withheld is Malin's, and a`
Retired verbatim (BUT-1716, row 4): `Whether an export SECTION ships is Malin's decision and is asked on the ticket;`

**What the code does, unchanged by this.** `_redactOtherParticipants` strips other participants'
`memberSince` and keeps the requester's own; `_redactGroupPlan` removes `contributorUserIds`;
`ContentExportManager._ingredientSuggestionFields` omits `reviewedBy` and `reviewNotes`; no export
leg reads `shared_content/{id}/items`.

**Row 2 was asked twice, and she reversed her own first answer.** Her first call was to KEEP
`contributorUserIds` in the bundle. The panel then measured three facts the question had not
carried. The field is CLIENT-written and `firestore.rules` bounds only append-only writes and the
200 cap, so nothing verifies that a uid was ever a participant.
`match /public_profiles/{userId}` is `allow read: if isAuthenticated()`, so any signed-in account
resolves a uid to that profile. And `MessagingService._prepareWinnerForGroupPlan` seeds the plan roster
from `conversation.participantIds`, so a minor in the chat group can be in the
field (BUT-1838). Shown those three and three ways out — stand fast, keep it filtered to her own
uid, or keep stripping — she chose to keep STRIPPING. Recorded as ADR-0021.

**Row 4 was also asked twice.** The first framing offered the section as an ordinary build. BUT-1716
step 3 had removed the `items` rules block five days earlier, so the terminal `match /{document=**}`
denies every client and the Art. 15 export runs on the client SDK: a section needs either a new
rules surface for a path nothing writes, or an Admin-SDK path. She deferred it to BUT-1747, which
now carries two gaps with one solution, and Legal's condition rides with it — BUT-1747 is a
PRE-LAUNCH gate, because the Art. 12(3) deadline starts from the day real rows exist.

**Each decided on its own collection's facts.** None of the four is authority for another, and row 2
is not authority for the identically named field on `unified_shared_shopping_lists` — arguing across
collections by field NAME is the error the BUT-1732 entry exists to document.

**What she was NOT shown**, stated because an attribution is a claim about a person no test can
hold: no count of how many uids a real week's `contributorUserIds` holds, and no count of rows
carrying `reviewedBy` — there are no users, so neither is measurable. And `shared_content` held zero
documents in butlery-app-1 when it was measured 2026-09-12, so row 4's section would export nothing
today whichever way it were built.

**Still open, and NOT answered by row 2:** BUT-2006 question 1 — whether `contributorUserIds` should
union PASSIVE participants at all. Named beside it and unmeasured: whether `email`, which the
`public_profiles` create rule requires, is readable in those rows.

Panel: router `tier: full-panel` on the real file union; seated DPO, Legal Counsel, Security
Architect, UX Writer, Technical Writer and the Codebase Archaeologist. Six of six
`approve-with-conditions`, no blocks. The Archaeologist measured no reverted history — the row-2
strip was introduced once (`6039d86e1`, BUT-1971) and never touched since.
BUT-1838/BUT-1971/BUT-2028/BUT-1716, 2026-09-17

- **ASKED AND ANSWERED 2026-09-18 (BUT-2006, question 1) — `contributorUserIds` on the group
  weekly menu plan records uids that left a trace on the week, not the roster.**
  Each quote below sits on ONE line here; where the original wraps, the lines are joined.
  Retired verbatim (BUT-1971): `` `contributorUserIds` unions every roster member, not only people who wrote something, so a member who never proposed, voted or edited gains a durable uid on the document at the moment they leave — where previously the roster entry was removed and nothing remained. ``
  Retired verbatim (BUT-1971): `It is what makes erasure able to find them, so it is not removable without giving that up.`
  Retired verbatim (BUT-1971): `A minimisation question for Malin rather than a defect, and unasked.`
  Retired verbatim (2026-09-17 section): `` **Still open, and NOT answered by row 2:** BUT-2006 question 1 — whether `contributorUserIds` should union PASSIVE participants at all. ``
  What the code does: `GroupWeeklyMenuPlan.contributorUserIdsForWrite` unions the stored value,
  every `entries[].proposedBy` and `votedInBy`, every `editTrail[].actorId` and `subjectId`, and
  `lastModifiedBy` except the tombstone — and no longer `participants`. `cutGroupMenuPlanAccess`
  unions a departing uid if it left a trace: a trail row as actor or subject, the last
  write, the promotion row the cut itself adds (whose actor is the leaver on a self-leave), or a
  dish. `entries` is read per document with `getAll(ref, { fieldMask: ["entries"] })`, and only
  when the cheaper fields do not settle it; a failed read records every uid it could not settle.
  On a desynced roster the leavers stay in `participants`, which no erasure query reads, so the
  ones that document still names are recorded regardless. The cap is measured on the uids being
  recorded.
  **Malin's explicit calls, 2026-09-18:** narrow the field; then, when the security review
  measured that the server does not read `entries`, read the dishes on demand — chosen over
  narrowing the app alone (a passive member would still be recorded on leaving), accepting the
  gap as a deviation, and leaving it as it was. The read exists because dishes are client-written
  and unvalidated element-wise: without it, a uid a hand-rolled client planted in `entries` would
  be un-erasable once its owner left.
  **Forward-only.** Passive uids already recorded stay until the account is erased — the rules
  let no client remove an entry, and an Admin-SDK sweep is out of scope. **What she was NOT
  shown:** any count of such rows; there are no users, so it is not measurable.
  BUT-2006, 2026-09-18

- **A REPORTER's erasure keeps an OPEN case's report, without their uid and WITH their free
  text, until the case closes or 180 days pass (2026-09-18).** What the code does:
  `deleteUserReports` deletes a report whose `status` is exactly `closed`; any other status,
  including a missing one, is kept with `reporterId: null`, `reporterErasedAt` and
  `reporterRetainUntil` (erasure + `REPORTER_RETENTION_DAYS`), and `description` untouched.
  The reporter legs of `deleteModerationSystemEvents` and `deleteReportHistoryByReporter` read
  each linked `reports/{id}`: open → the row is kept with the reporter's uid nulled; closed or
  missing → deleted; unreadable → kept, and the step reports itself incomplete. Every mutation
  stages an `audit_logs` row. A kept report puts a `RetainedRecord` with `resourceType: "reports"`
  and `legalBasis: "GDPR Art. 17(3)(b)"` in `retained`, and the Art. 12(4) notice names it.
  `sweepRetainedReporterReports` (daily chain, second) deletes the report and both derived rows
  once the case is closed or `reporterRetainUntil` has passed. It selects on
  `reporterId == null`, which only the cascade can produce: the create rule pins `reporterId` to
  the caller and the update rule forbids changing it, while a client may put any other field on
  its own report. `probeResidualData` gains `reports.reporterId`.
  **Malin's explicit calls, 2026-09-18**, over a symmetric erasure hold keeping the reporter's
  uid: (1) keep the report, drop the reporter's identity; (2) keep `description` — Trust &
  Safety's point that it is often all a moderator has beyond `reason`, which `firestore.rules`
  limits to an enum; (3) yes, the REPORTED person can then no longer learn who reported them,
  put to her in those words by Legal Counsel's condition; (4) treat what is left as capable of
  singling the reporter out, so it is retained personal data and the notice is owed; (5) delete
  on close, at the latest after 180 days — asked again after (2) and (4) falsified the premise
  of the earlier "keep it anonymously after close"; (6) when the reported person is under an
  erasure hold, the REPORTER's cap still wins — the rows go on the reporter's date and that hold
  may lift early, since both notices say "at the latest".
  **What she was NOT shown:** any count of reporters who erase with a case open (there are no
  users); and `GDPR Art. 17(3)(b)` as the legal basis was chosen without asking her.
  **Named residuals:** the sweep writes no `audit_logs` row, because the erased reporter's uid
  is gone; and the pre-deletion warning still speaks only of being reported, so a reporter
  learns what was kept only from the notice after the fact; and a deletion retried after
  `auth.deleteUser` failed finds no report still naming the person, so it puts no `reports`
  record in `retained` and the notice for it is not shown — the first run's notice was not shown
  either, because the account still existed.
  Retired verbatim (fragment; the original wraps): "**ONE-DIRECTIONAL, and this is a gap rather than a subtlety.** `deleteUserReports`, the reporter leg of `deleteModerationSystemEvents` and `deleteReportHistoryByReporter` carry no status check, so a REPORTER erasing their account still empties an open case. Out of scope, named rather than left to be discovered."
  Retired for OPEN cases only (fragment; the original wraps): "A `system_events` row about a report the ERASED USER FILED is DELETED," — a closed
  case's row is still deleted, which is what ADR-0016 decided.
  Full panel: DPO, Legal Counsel, Trust & Safety, Security Architect, DBA and the Codebase
  Archaeologist, six of six `approve-with-conditions`. 2026-09-18

- **SUPERSEDES the BUT-2047 tripwire on the Art. 12(4) notice: the server can now keep TWO kinds
  of record, and the client folds them (2026-09-18).** What the code does: `retained` may carry a
  `user_moderation` record (the reported-person hold) and a `reports` record (a report the person
  FILED whose case is open). `RetentionNoticeFacts.from` folds every record: which kinds were
  kept, `provisional` from the review record only, and the LATEST `holdUntil`.
  `AuthActionHandler` uses it for both the device copy and the live dialog. The WHAT line is one of
  five strings; the three new ones say "en eller flera anmälningar", because the server sends one
  `reports` record however many reports it kept — **Malin's explicit call, 2026-09-18**, over
  carrying the count through the pipeline.
  Retired verbatim (fragment; the original wraps): "Question 2 STANDS as it was, deliberately: "En sak" is true today because the server emits at most one record, and the tripwire below is the right size of protection rather than a rewrite of a legal notice for a case that does not exist yet."
  Retired verbatim (fragment; the original wraps): "(2) The copy says "En sak" and `auth_action_handler.dart` renders `retained.first`, while the server is built to be able to hold more than one record. Today it emits at most one, so this is consistency rather than a defect"
  The tripwire fired as written: the change that added the second record changed both the copy
  and the `.first`. 2026-09-18

- **SUPERSEDES one sentence of the 2026-09-18 reporter-retention entry: the legal basis is now
  Malin's call (2026-09-19).** She approved `GDPR Art. 17(3)(b)` for the reporter side
  (`REPORTER_RETENTION_BASIS`) after being told it had been chosen without her.
  Retired verbatim (fragment; the original wraps): "and `GDPR Art. 17(3)(b)` as the legal basis was chosen without asking her."
  Same day, her call to make the notice's text correct: when reports the person FILED were kept,
  the WHAT line no longer opens with a count ("En sak/Två saker har sparats"), and the WHY and
  HOW LONG lines speak of the handling (`profileDeletionNoticeWhyHandling`,
  `profileDeletionNoticeHowLongHandling`, `…HowLongHandlingUnknown`) rather than of a review of
  the person's content. The review-only notice is unchanged. 2026-09-19

## BUT-1903 — a chat message's `sentAt` at most one hour ahead of the server (2026-08-19)

Copied verbatim from `.claude/rules/accepted-deviations.md` on 2026-09-19, when that file was
cut to one line per decision; this file had no entry for it. Full reasoning:
`docs/org/adr/ADR-0008-clock-bound-on-message-timestamps-and-its-error-message.md`.

- **A chat message's `sentAt` may sit at most ONE HOUR ahead of the server, and that number
  ships together with the client-side error message that explains a refusal.** Malin's explicit
  call, 2026-08-19 (BUT-1903), shown against the alternative of 24 hours with no app change.
  Do not propose tightening it to minutes: `Message` stamps the DEVICE clock, there is no field
  skew data, and a bound too tight silently locks a real user out of chat entirely. Do not
  propose loosening it either — the residual it buys is a chat-list preview an attacker can
  freeze, and 24 hours of that on a minor's device is what the panel weighed. The two halves are
  ONE decision: a later change that loosens the bound must revisit the message, and vice versa.
  The number lives in THREE languages — `firestore.rules`, `MessageSendErrorMapper.maxSentAtLead`
  and `clockSkewBucket` — and a tightening that finds only two ships a wrong histogram. Full
  reasoning and the five-seat panel: `docs/org/adr/ADR-0008-clock-bound-on-message-timestamps-and-its-error-message.md`.
  **Not closed by it:** `conversations.lastMessage` is a denormalised copy of `sentAt` whose
  update deny-list does not name it, so the preview can still be frozen without touching this
  rule. Own ticket; a tighter number here is not a substitute for it. BUT-1903, 2026-08-19

## BUT-2072 — the recipe owner's uid on ratings is erased with the owner (2026-09-19)

- **SUPERSEDES the erasure half of the BUT-2057 "NAMED RESIDUAL" entry (BUT-2072,
  2026-09-19).** Malin chose alternative A on 2026-09-19. `scrubRatingRecipeOwner` in
  `functions/src/account/account-deletion-cascade.ts` removes `recipeOwnerId` with
  `FieldValue.delete()` from every `recipe_ratings` row naming the erased uid and keeps the
  row. `request-account-deletion.ts` runs it as step `rating_recipe_owner`, after tier 1.
  Above `MAX_RATING_OWNER_SWEEP_ROWS` it declines and writes nothing. `probeResidualData`
  counts remaining stamps in its own uncapped leg. The Art. 15 strip (BUT-2062) is untouched.
  Retired verbatim: "The ERASURE half is open (BUT-2072)."
  Retired verbatim (fragment; the original wraps): "sitting on other people's rating rows is reached by no cascade leg and no probe leg"

- **A client that read the recipe BEFORE the owner's erasure can write the uid back
  (BUT-2072, 2026-09-19).** `RecipeRatingSystem` derives `recipeOwnerId` from the `Recipe`
  the rater's screen holds, so a re-rate from a cached screen re-stamps an erased owner.
  Accepted, the same shape as BUT-1971's "A client that read the plan BEFORE an erasure can
  write the uid back." No test pins it: the writer is the Dart client, not the cascade.

- **Each scrubbed row fires the rating UPDATE triggers, and they are not filtered
  (BUT-2072, 2026-09-19).** `onRatingUpdated` and `onRecipeRatingWrittenForPool` run once
  per row the scrub updates. Accepted rather than teaching the pool mirror to skip an
  owner-only change.

- **The comments twin is OPEN (BUT-2112, 2026-09-19).** `recipe_comments` carries
  `recipeOwnerId` and `sharedWithUserIds`, and no cascade leg reaches either. There the
  fields drive the READ rule, so it is Malin's own decision, not a copy of this one.

## BUT-2112 — a deleted account's uid on other people's comments, and its comment likes (2026-09-19)

- **SUPERSEDES the BUT-2072 "comments twin is OPEN" entry (BUT-2112, 2026-09-19).** Malin
  chose alternative A on 2026-09-19 and added comment likes to the same ticket. Three steps
  in `request-account-deletion.ts`, after tier 1 and after `rating_recipe_owner`:
  `comment_recipe_owner` (`scrubCommentRecipeOwner`, removes `recipeOwnerId`),
  `comment_shared_with` (`scrubCommentSharedWith`, `arrayRemove` from `sharedWithUserIds`)
  and `comment_likes` (`deleteCommentLikes`, deletes `recipe_comments/{id}/likes/{uid}`
  and decrements the parent's `likesCount`). Each declines above its cap.
  `probeResidualData` has a leg for each.
  Retired verbatim: "**The comments twin is OPEN (BUT-2112, 2026-09-19).**"

- **A comment's `likesCount` can end one off, either way (BUT-2112, 2026-09-19).** The like
  rows are deleted first and the counters decremented in a second pass; a failure in that
  pass is logged and does not fail the step, leaving a counter one too high. Two erasure
  calls for the same account running at once can both read the rows before either deletes
  them, and both decrement, leaving a counter one too low. The personal data is gone after
  the first pass either way.

- **Comment likes are erased but not exported (BUT-2112, 2026-09-19).** The Art. 15 bundle
  has no likes section. Malin put the export in its own ticket, BUT-2114.

- **A client that read the recipe BEFORE an erasure can write the uid back on a NEW
  comment (BUT-2112, 2026-09-19).** `recipeOwnerId` and `sharedWithUserIds` are written by
  the commenting client from the recipe it holds. BUT-1971's shape, accepted the same way.

- **Running `backfillRecipeCommentsDenorm` again would undo the owner scrub (BUT-2112,
  2026-09-19).** It reads comments lacking `recipeOwnerId` as unmigrated and, for a deleted
  recipe, writes `recipeOwnerId = authorId` and `sharedWithUserIds = []`. Accepted because
  the migration was one-shot (BUT-458); its header now says not to run it again.

- **`build-validation.yml` keeps its narrow architecture-test path (BUT-2130,
  2026-09-20).** `architecture-validation.yml` now runs the whole `test/architecture/`
  directory, which is what BUT-2130 was filed for: three guards in there ran in no CI lane
  at all. The second lane deliberately still names `architecture_test.dart` alone.

  The reason is that no in-suite guard can detect its own deletion — a deleted test file
  simply stops running, and nothing reddens. Every anchor that lives inside
  `test/architecture/` is therefore removable by an edit confined to `test/architecture/`,
  including the manifest guard added in the same ticket. A mutual pair was considered and
  refused: having a second file assert the first exists catches a rename of either, but
  deleting the checker leaves no stray for the manifest to find, so it moves the hole one
  file over rather than closing it.

  The explicit path in `build-validation.yml` is the only anchor outside the guarded set.
  Other references to `architecture_test.dart` exist in the repo, but all of them are
  prose — none executes the file, so none fails when it disappears.

  Residual, accepted: this lane catches a rename or deletion of `architecture_test.dart`
  itself. A deletion of any OTHER file in that directory is still silent, and so is
  deleting the manifest group from inside the host file, because the lane proves the file
  runs rather than what it contains.

- **RESOLVED 2026-09-20 — Malin: one save-failure message on the weekly menu
  (BUT-2132, 2026-09-20).** `applyGeneratedMenu` sets `Veckan kunde inte sparas` on every
  path that reaches its error handler, and says nothing about whether the week was rolled
  back.

  BUT-2132 shipped the richer form first: the plain string normally, upgraded to
  `Veckan kunde inte sparas – fördelningen ångrades` on the path where the rollback
  actually ran. That was correct — the rollback is conditional on
  `identical(_plan, result.plan)`, and a synchronous throw from
  `distributeFromGeneratedMenu` reaches the same handler having published nothing — and it
  was built with a test per path. Malin chose the simpler form the same day, when asked
  which wording she wanted.

  The reasoning for the two-message design survives in git and in the reviewers' knowledge
  archive, which is why this entry exists: a future session can read that argument and
  restore it without knowing the question was already put to her and answered.

- **`system_events` gets a retention that covers ONE row type, and every other type is
  kept forever (2026-09-20).** `cleanupOldSystemEvents` deletes rows whose `type` is
  `rate_limit_violation` and whose `timestamp` is more than 90 days old. It names no other
  type, and the scope is the decision rather than a first increment.

  What makes that one type separable is its FIELD SHAPE, not a convention: the row carries
  `userIdHash` and never `details.userId`, `details.reporterId` or
  `details.contentOwnerId`. Those three fields are the entire surface both the legal-hold
  predicate in `moderation/erasure-hold.ts` and the cascade's
  `deleteModerationSystemEvents` sweep match on, so the row is structurally unreachable by
  either. That is why deleting it on a clock, outside the erasure path, is safe — and why
  a future reader must not "harmonise" the moderation types into the same job:
  `content_report` and `moderation_threshold_reached` can sit under an open case's hold,
  and the run receipts are what the admin ops-log tab displays.

  The window is 90 days because `cleanup-rate-limits.ts` already applies 90 days to
  `system_rate_limits`. The bucket state and the violation record describe the same event;
  two windows that agree are one decision to defend.

  A collection-wide TTL was considered and declined on two measurements: the rows have no
  common timestamp field (`executedAt` on five types, `timestamp` on five — including
  `cleanup_expired_social_requests`, a RECEIPT that an age-only prune would delete), and a
  TTL would require `rate_limiter.ts` to start stamping `expireAt`, which works forward
  only and would leave every existing row in place.

  Panel, 2026-09-20 (GDPR, database, DevOps, security, FinOps, plus a codebase
  archaeologist): unanimous approve-with-conditions, no conflict, so no ADR. Two findings
  were filed as their own work rather than folded in — nothing alerts on a repeated
  `userIdHash` before its rows age out, and `hash-uid.ts` is unsalted `sha256` truncated
  to 12 hex characters. Neither is created by this change.

  This does not save money. Cloud Scheduler's three free jobs are long since spent, so the
  job costs a marginal ~1 kr/month; the deletion writes and the index storage are
  fractions of an öre. The motive is capping unbounded growth.

## BUT-2151 — live menus in `realtime_resources` (2026-10-02)

- **A recipe resource is refused until a writer for it exists (BUT-2151, BUT-2213,
  2026-10-02).** `realtimeResourceShapeOk` in `firestore.rules` admits `type == 'menu'`
  only. No production path writes a recipe document to `realtime_resources`: the app's
  recipe sharing runs on `socialData.memberPermissions` on `users/{owner}/recipes/{id}`,
  and the recipe editor's live role reads that document (`watchSharedRecipe`). Malin,
  2026-10-02: "bygg det som är mest robust och modulärt" — one home per fact. Opening
  the recipe type belongs to BUT-2213, together with its writer and an id of the form
  `{ownerId}_{recipeId}`. Do not open the type "for completeness".
- **A client holding a copy read BEFORE an erasure can write the erased uid back through a
  whole-document save (BUT-2151, 2026-10-02).** `ConflictResolutionModule.performUpdate`
  writes the whole resource (`merge: false`) so that "Återställ" drops what only the newer
  version had. A stale copy carries the roster as it was. This
  is the BUT-1971 shape, accepted on the same reasoning.
- **RESOLVED 2026-10-02 — Malin: a live-menu participant with an edit role may write any
  text into `ownerDisplayName` / `lastEditedByDisplayName` (BUT-2151).** The rules pin the
  uid fields (`ownerId` is immutable; `lastEditedBy` is the caller or unchanged) and not the
  cached names beside them; pinning the names would cost a profile read on every save. Same
  class as the forgeable group-menu provenance entry (2026-08-29). Do not re-propose a
  profile-read check without new cause.

## BUT-2214 — dishes inside shared menus (2026-10-03)

- **A dish is scrubbed only on menus the erasure already finds (BUT-2214, 2026-10-03).**
  The app stores a menu dish as the recipe's core without personal tags or the
  social/realtime blocks (`Recipe.toMenuDish`). At erasure, `scrubDishCreator` rewrites every
  dish that mentions the uid as such a dish, with the uid replaced by `"deleted"` as a value
  and removed as a key, on the `realtime_resources` and `realtime_menus` the person was a
  participant of and on `shared_content` shared with them. A uid inside an array element
  cannot be queried, so a dish of theirs on a menu they never joined keeps it, and, if the dish is stored as a
  whole recipe, the display names beside it; no probe leg can see what is left. A conflict copy in `overwritten_versions` is
  not scrubbed either; its TTL on `expiresAt` removes it. Malin approved the plan, option A,
  2026-10-03.
- **A failed dish scrub is logged, not reported (BUT-2214, 2026-10-03).** Each menu is
  rewritten in its own transaction and a failure is a warning, as in `scrubLastEditor`; it
  does not mark the step incomplete.

## BUT-2196 — rendered text under the contrast floor (2026-10-03)

- **RESOLVED 2026-10-03 — Malin: the remaining TEXT_CONTRAST findings are accepted as a
  measurement difference.** The listed texts (the top bar's secondary line, the recipe meta
  line, the selected "Hem" tab, the chat rows) use design tokens whose colour pairs clear
  their WCAG floors (text.secondary on surface.base: 5.28:1 light, 7.25:1 dark); Flutter's
  textContrastGuideline estimates contrast from the rendered glyph pixels and measures them
  under. WCAG computes contrast on the specified colours. The entries stay in
  `known_a11y_findings.dart` so the matrix still reddens on any new or changed finding.

## BUT-2017 — blocking reaches chat, DMs and menu votes (2026-10-05)

- **The BUT-1917 mirror decisions now cover two more surfaces (BUT-2017, 2026-10-05).**
  `notBlockedByAnyOf(participantIds)` is the one implementation of the mirror check;
  `poll_votes` calls it, and so do `messages` create and `realtime_menus/{id}/votes` create
  and update. Everything the two BUT-1917 entries above decide — fail-OPEN on a missing
  mirror, the unread `truncated` flag, one direction only, reads not gated — holds on those
  surfaces unchanged. The vote gate on update also refuses a blocked participant's resolve
  and add-alternative writes, which are updates to the same row; intended.
- **A two-person room is gated EXACTLY, not through the mirror (BUT-2017, 2026-10-05).**
  `conversations` create reads `blocks/{other}_{me}` for the one counterparty
  `directIdBinds` pins, and `messages` create does the same when the room's
  `participantIds.size() == 2`, before the mirror arm. The mirror is written by a trigger
  seconds after the block row, and a DM is where a block is used first; the exact arm closes
  that window at one more document read. Pinned by `a DM message is refused on the block
  row alone, before the mirror exists`. Do not fold the DM arm into the mirror arm for
  uniformity.
- **Cost: more billed reads on every user's writes (BUT-2017, 2026-10-05).** `exists()` on
  an absent document is a read. Counted from the rules: a group message pays one more (the
  mirror), a DM message two more (the block row and the mirror, both arms run), a menu vote
  one more, a DM create one more. Cents at test-group scale.
- **A menu owner edited out of their own `participantIds` is outside the vote gate
  (BUT-2017, 2026-10-05).** `menuRoster()` reads `participantIds` only, while
  `isRealtimeParticipant` also admits `ownerId`, and any participant may rewrite
  `participantIds` on `realtime_menus`. Create puts the owner in the array, so reaching
  the gap takes a hostile edit by another participant first. Named, not closed.
- **A room document without `participantIds` DENIES (BUT-2017, 2026-10-05).** The `hasAny`
  on a missing key is an evaluation error. Do not guard it with `.get('participantIds', [])`:
  that turns a missing roster into a fail-open.

- **SUPERSEDES one clause of the ADR-0020 burst-guard entry (BUT-2244, 2026-10-05).** Retired:
  "`globalRecipeCache` create keeps the old `rateLimitWrite`, pending BUT-1826." The
  `match /globalRecipeCache/{docId}` block is deleted from `firestore.rules`; `rateLimitWrite`
  stays defined there with no caller.

## BUT-2267 — household membership and the share cap (2026-10-06)

- **SUPERSEDES the 2026-09-15 entry "Leaving or being removed from a household does NOT
  delete that member's `household_allergen_shares` row" (BUT-2267, 2026-10-06).** Retired:
  "Nothing in the app adds or removes a household member today —" and "Until then a
  departed member's share is invisible to the household". `joinGroupHousehold` adds a
  member of a household-marked friend group to the owner's household. `onHouseholdGroupWritten`
  removes every member the linked group no longer holds and deletes that member's
  `household_allergen_shares/{householdId}_{uid}` in the same transaction; leaving the
  group, removal, un-marking and deleting the group all reach it. The `households` rules
  refuse a client write to `members`, `memberUserIds`, `memberPermissions` or the link
  fields. Pinned by `functions/src/__tests__/group-household.integration.test.ts`.
- **SUPERSEDES the "NOT BUILT" clause of the 2026-09-16 `getByHousehold` cap entry
  (BUT-2267, 2026-10-06).** Retired: "**NOT BUILT.** The cap is unreachable until a
  household can hold a second member". `getByHousehold` throws
  `HouseholdTooLargeForSharesException` when the roster or the share rows exceed
  `maxHouseholdMembers`; `HouseholdService` reads that as unknown shares.
  `joinGroupHousehold` refuses a join into a household already at
  `MAX_HOUSEHOLD_MEMBERS`. Both constants are 20.

## BUT-2242 — one line classification for the text and URL paths (2026-10-06)

- **SUPERSEDES the "every other allergen keeps colon-wins" half of BUT-1714 (Malin, 2026-10-06,
  decision card "Ingrediens").** Retired: "Every other allergen — dairy, egg, soy, nuts — keeps
  the colon-wins contract." `LineRoles.of` (`lib/services/import/parsers/line_role.dart`) now
  returns an ingredient, colon stripped, for a colon-terminated ONE-word label that
  `RecipeSectionDetector.looksLikeIngredient` accepts ("Mjölk:" → "Mjölk"), on the text path,
  in `SwedishLineClassifier` (both its ingredient and sectionHeader branches), and in the
  schema.org and site-config tiers. "Soja:" stays a heading because `looksLikeIngredient`
  refuses "Soja". The gluten carve-out is unchanged.
  Pinned in `line_classification_conformance_test.dart`.
- **A capitalised bare word opening a paragraph above a quantity row is an ingredient
  (Malin, 2026-10-06, decision card "Ingrediens").** `TextImportStrategy` keeps
  "Parmesanost" above "2 dl grädde" as a row; a real component heading in that shape
  ("Ostsås", "Köttfärssås") is kept as a row too. The import gate's text corpus counts those
  two lasagne headings as heading leaks.
- **D3: a colon-less vocabulary heading ("Till servering") groups the rows below it on the
  URL path only.** The text path drops the line and does not group. Neither path keeps it as
  an ingredient. Pinned in the conformance test.
- **D4: `SwedishLineClassifier` on its own takes a bare first line as the recipe title.** The
  conformance fixtures therefore never put the tested line first. Pinned in the same test.
- **D5: a multi-word colon label that `looksLikeIngredient` accepts ("Till kyckling:") is a
  heading on the URL path and an ingredient, colon kept, on the text path.** The text path's
  `_ingredientSubHeading` vetoes such a label as a heading. Pinned in the conformance test.
- **The text path's sub-heading length limit is now the shared one.** `_ingredientSubHeading`
  defers to `componentSubHeadingLabel` (label ≤ 40 characters, no word cap) instead of its own
  ≤ 30 characters and ≤ 4 words.

## BUT-2162 — recipe writes go through the offline queue (2026-10-07)

- **Recipes carry no server-side duplicate guard (Malin, 2026-10-05, F3-2 = A).**
  produktregler.md:185 says the server rejects a duplicate `opId`. For recipes it does not:
  the queue's sender writes through `FirebaseRecipeRepository`, a create is a whole-document
  `set` on the recipe's own id and an update replaces the same top-level fields, so sending
  one entry twice leaves the same document. No `opId` field on recipes, no rules change. The
  guard is built when a collection where a repeat does harm (an append to a list, a chat
  message) goes into the queue.
- **Only recipes, their tagging and recipe images go through the queue (Malin, 2026-10-05,
  F3-1 = A).** produktregler.md § 2.4 says "alla skrivningar". Shopping lists (BUT-2287),
  pantry (BUT-2288), weekly menu (BUT-2289), profile (BUT-2290) and chat (BUT-2291) still
  write through Firestore's offline cache; each has its own ticket.

## BUT-2287, BUT-2288 — shopping lists and the pantry stay on Firestore's queue (2026-10-10)

- **Firestore's queue, not the app's (default taken 2026-10-10, awaiting Malin's card).**
  A personal shopping-list or pantry save goes through `awaitOrLeaveQueued`
  (`lib/repositories/firebase/queued_write.dart`): it waits for the server at most 2 s, then
  returns and leaves the write in Firestore's offline queue, which sends it on reconnect. The
  app's Drift queue would need a server-side `opId` guard (F3-2), a `firestore.rules` change,
  and BUT-2140 B1 already keeps shopping on Firestore's cache. There is no `opId` on this
  path.
- **A refusal after the 2 s is logged, not shown.** Shared lists keep
  BUT-1683's shape (`_mutateFromCache`). Account deletion (`deleteAll`) still waits for the
  server.
- **RESOLVED 2026-10-10 — Malin chose Firestore's queue on the decision card.** Retires
  "default taken 2026-10-10, awaiting Malin's card" in the first entry above.

## BUT-2289 — the weekly menu stays on Firestore's queue (2026-10-11)

- **Firestore's queue, not the app's (default taken 2026-10-11, awaiting Malin's card).**
  `WeeklyMenuPlanService.save` and `saveRevisionQueued` go through `awaitOrLeaveQueued`:
  they wait for the server at most 2 s, then return with the write left in Firestore's
  queue. Their callers are the one-shot week writers (copy week, bulk move, bulk assign,
  assign from a recipe, the chat, onboarding, the placement view). No `opId`, no rules change.
- **The calendar's own edits still wait for the server in the background.** They publish
  before they save (BUT-1975), so nothing on screen waits, and a conflict keeps BUT-2215's
  rollback and notice.
- **A conflict refused after the 2 s goes to `WeeklyMenuPlanService.lateConflicts`.** While
  the week menu is open it turns it into "Behåll min" for the week that was sent; with no
  listener it is logged. Any other late refusal is logged, not shown, as in BUT-2287.
- **A recipe comment commits the same way (BUT-2363).** `addComment` waits at most 2 s;
  offline the form says `pendingSyncOffline`. While that comment is unsent, the next
  `addComment` throws `CommentAwaitingSendException` and the form says
  `commentWaitingForNetwork`: the create rule allows one comment per 5 s
  (`rateLimitStamped`) and the queue sends back to back, so a second queued comment would be
  refused and lost. A refusal of the first after the 2 s is logged, the comment disappears
  from the device without a notice, and its granted audit row stays, as in BUT-2287.
- **RESOLVED 2026-10-11 — Malin chose Firestore's queue on the decision card.** Retires
  "default taken 2026-10-11, awaiting Malin's card" in the first entry above.

## BUT-2169 — a block hides one-off shares in both directions (2026-10-07)

The first three entries are Malin's decisions. The rest are gaps the build ships with and
await her confirmation on the PR.

- **Both directions, and the blocked person can tell (Malin, 2026-10-07, F1 = a).**
  `holdSharesOnBlock` takes each person off the `shared_content` rows the other shared with
  them and keeps the history on the row (`blockHeldUserIds`, `blockHeld.<uid>`), and an
  unblock puts it back. The blocked person sees a share disappear, so for shares the block is
  visible to them. Chat display stays one-directional (BUT-1917). Do not harmonise the two.
  produktregler.md § 18.5 is rewritten to match.
- **Scope is one-off shares only (Malin, 2026-10-07, F2).** `shared_content` rows and the
  `'direct'` grant the same share wrote on a recipe. Groups, live shared lists and realtime
  menus are untouched by a block, so someone who reads a recipe through a `group:` grant keeps
  reading it while blocked.
- **A blocked person can still share to a group the blocker is in (F3).** The client drops
  the blocker from the recipients without saying so (`BlockedUserFilter.shareRecipients`).
- **The rules gate inherits the BUT-2017 mirror's decisions.** A share is refused through the
  CALLER's block mirror on create, on a recipient list that grows, and on a new member row:
  open when the mirror is missing, and in that direction only. The blocker's own direction is
  the client filter alone, so a hand-rolled client of the blocker can still share to the
  person they blocked, and that row is not held.
- **A co-member can add someone the sharer blocked to the sharer's row.** The update rule
  reads the co-member's mirror, not the sharer's, and no rule can read one `blocks` row per
  added person.
- **A hand-rolled client can write a person into `memberPermissions` on its own recipe across
  a block.** No rule reads `blocks` on a recipe save; that would add a read to every recipe
  write. The recipe then does not appear in the other person's inbox.
- **A recipe share whose row write failed (`RecipeShareResult.partial`) is not held.** The
  hold finds recipe access through the share row, so access granted without one survives a
  block.
- **Co-recipients can read `blockHeldUserIds` and `blockHeld` on the row**, which names the
  two people a block stands between and keeps the held person's old member row and
  permission. The update and member rules need the list on the parent document. The app never
  shows it, and the Art. 15 received sections strip both fields (`sharedRowForExport`),
  without naming the strip in `data_minimisation` (BUT-2018's shape).
- **A held person's Art. 15 bundle does not contain the held rows while the block stands.**
  They cannot read them, and a read limb on `blockHeldUserIds` would undo the block. The rows
  return to the bundle on unblock. BUT-1718's left-list shape.
- **The account cascade clears held state before AND after tier 1** (`shared_content_block_held`
  and `shared_content_block_held_after_tier1`), on shares where the erased user is held and on
  shares they made. Between those passes, tier 1's own `blocks` delete fires a release; each
  row's release reads `erasures_in_progress/{uid}` for both people inside its transaction and
  declines while one is younger than `ERASURE_MARKER_WINDOW_MS`. The cascade writes that marker
  before its first step and never deletes it; a TTL on `expireAt` does, two windows after the
  start, because a release that checked the account before the Auth delete can still be
  working through its rows afterwards. A failed marker write leaves the release free to put
  the erased uid back into another person's `sharedToUserIds` and recipe
  `memberPermissions`/`grants`; it is logged and listed in `errors`, not in
  `failedCollections`, and no probe leg looks there. A release declined by the marker is not
  replayed.
- **A recipe entry with no `grants` record is never held.** A block reads only a `'direct'`
  grant as the share's own; a missing record is not read as direct (BUT-1797's rule).

## BUT-2272 — a recipient's uid on other people's shared recipes (2026-10-07)

- **A recipe whose `grants` holds the uid but whose `memberPermissions` does not is not found
  (BUT-2272, 2026-10-07).** `scrubRecipeMemberPermissions` in
  `functions/src/account/account-deletion-cascade.ts` finds recipes by
  `collectionGroup("recipes")` on `socialData.memberPermissions.<uid> != null` and removes
  both `socialData.memberPermissions.<uid>` and `socialData.grants.<uid>` from each one that
  is not under `users/{uid}/recipes`. `request-account-deletion.ts` runs it as step
  `recipe_member_permissions`, after `comment_likes`. Above `MAX_RECIPE_MEMBER_SWEEP_ROWS`
  it declines and writes nothing, and `probeResidualData` counts the recipes still holding the key in its own
  uncapped leg. `grants` is keyed by uid too, so only the same kind of query on `grants`
  could find such a recipe; there is no such query, no index for one, and no probe leg.
- **A client that read the recipe BEFORE the erasure can write the uid back (BUT-2272,
  2026-10-07).** The owner's app saves `socialData` from the `Recipe` it holds, so a save
  from a screen loaded before the erasure puts the key back. Accepted, the same shape as
  BUT-1971's "A client that read the plan BEFORE an erasure can write the uid back." No test
  pins it: the writer is the Dart client, not the cascade.

## BUT-2246 — blocking reaches the chat-list preview (2026-10-07)

- **The BUT-2017 two-armed gate now also covers a `conversations` update that changes
  `lastMessage`, and a sender's `messages` update that changes `content` (BUT-2246,
  2026-10-07).** The second is the route `syncConversationLastMessage` copies into the
  preview. Every room reads the caller's mirror, with its fail-open and its ignored
  `truncated` flag; a DM also reads `blocks/{other}_{me}` exactly. One-directional. Updates
  that change neither key are not gated, so a blocked person can still rename a group or
  write `participantDisplayNames`. Option 2 in the
  ticket (a server-written preview) was not taken; `lastMessage` stays client-written, so
  BUT-1903's `lastMessage.sentAt` gap is unchanged.

## BUT-2090 — offline departure wording (2026-10-07)

- **SUPERSEDES the wording half of the BUT-1718 *Offline* residual (BUT-2090, 2026-10-07).**
  Retired: "the user sees \"du saknar behörighet att redigera denna delade inköpslista\" on a
  button that says \"Lämna listan\"". `narrowUpdatePayload` now throws
  `OfflineAccessControlChangeException`, a `PermissionDeniedException` subtype, and
  `shoppingFailureMessage` maps it to `errorNetwork`. The refusal itself is unchanged. The
  *empty roster* residual of the same entry is unchanged and stays accepted.

## BUT-2115 — emoji reactions on recipe comments (2026-10-07)

Two `allow update` limbs on `recipe_comments` admit the client's dotted
`reactions.<key>` arrayUnion/arrayRemove: ADD and REMOVE, each limited to the caller's own
uid, the six `reactionKeys()` and comments the caller can read (`canReadComment()`).

- **Art. 15 keeps withholding reactions.** The requester's own comments are exported without
  the `reactions` map (`ActivityExportManager.commentFieldsWithheld`). The requester's own
  reactions on other people's comments are not in the bundle; they go with comment likes in
  BUT-2114.
- **A block stops adding, not removing.** Someone blocked by the recipe owner (gated only when
  `recipeOwnerId` is present, BUT-2057's shape) or by the comment author cannot add a
  reaction, and can always remove their own. The REMOVE limb also skips the age claim and the
  soft-delete check.
- **No `isAccountMatured()` and no rate-limit stamp on the ADD limb.** Both can add document
  reads to a reaction, and a stamp needs a client change in `comment_reactions_system.dart`.
- **Deploy order: functions before rules.** `scrubCommentReactions` (step `comment_reactions`)
  and the six `comment reaction <key>` probe legs must be live before the rules let a
  reaction be written.

## BUT-1747 — lists the requester LEFT, and `shared_content` items, in the Art. 15 bundle (2026-10-07)

- **SUPERSEDES the BUT-1732 "Known gap, deliberate" paragraph and the BUT-1718 "Named residual
  — the export" paragraph (BUT-1747, 2026-10-07).** They read: "lists the requester has LEFT
  are NOT in the export" and "A list a member has LEFT is not in their Art. 15 bundle." The
  callable `exportSharedResidue` (`functions/src/exports/shared-residue.ts`) now finds those
  lists with the Admin SDK by `contributorUserIds` array-contains and `lastActivityByUserId ==`,
  drops lists the requester owns or is still a member of, and the client puts the result in the
  `shared_lists_left` section. The client `contributorUserIds` probe and its notes are removed:
  `firestore.rules` refused that query for every user, including one who had left nothing
  (emulator, 2026-10-07).
- **A left list exports only the requester's own traces (BUT-1747, 2026-10-07).** Only items
  naming the requester in `addedByUserId`, `lastModifiedByUserId`, `purchasedByUserId` or
  `assignedToUserId`; `lastActivityByUserId/At` only when it is the requester;
  `contributorUserIds` becomes `recorded_as_contributor`. Other people's uid fields on those
  rows are removed and display names are kept only beside the requester's own uid; `ownerId`
  is kept. Every item goes through a fail-closed allowlist pinned to
  `UnifiedShoppingItem.toFirestore`. BUT-1732's keep of other members' uids and the full
  `contributorUserIds` rested on the requester being able to read the list, which a leaver
  cannot. Removing other people's uids is a default awaiting Malin's answer.
- **`shared_content/{id}/items` is in the same callable (BUT-1747, 2026-10-07).** Rows naming
  the requester in one of the four uid fields under a top-level `shared_content` parent, plus
  every row under a share the requester made, through the same projection. Personal-list
  `items` rows are filtered out before the cap counts.
- **SUPERSEDES the BUT-1716 "Art. 15." paragraph (BUT-1747, 2026-10-07).** It read: "this
  change makes rows erasable that are not exportable." `exportSharedResidue` now exports
  `shared_content/{id}/items` rows naming the requester and every row under a share the
  requester made, the same rows the cascade erases.
- **Declines, never truncates (BUT-1747, 2026-10-07).** Above 500 left lists, 500 owned shares,
  2000 item rows, a raw query bound, or about 8 MB of response, the callable fails with
  `shared-residue-too-large`. Any callable failure becomes the section's `error_code` and a
  bundle warning; the rest of the bundle still ships.
- **Another account can make the section decline (BUT-1747, 2026-10-07).** Whoever creates a
  shared list may write `contributorUserIds` naming someone else, so enough such lists push that
  person past the left-list cap or the response-size bound, and their `shared_lists_left`
  section fails with `shared-residue-too-large`. The rest of the bundle still ships and the
  section says it failed. Item rows under personal lists cannot cause this: the item queries
  are scoped by document path to `shared_content`.
- **Named gaps the callable reports in `known_gaps` (BUT-1747, 2026-10-07).** A left list whose
  trail never recorded the requester (written before the trail, or by a client that skipped
  it) and where someone else acted last is not found; the `listData` copy on a `shared_content`
  document is not searched. Erasure does not reach either through these queries.
- **RESOLVED 2026-10-08 — Malin: remove other people's uids (BUT-1747, 2026-10-08).** Retires
  "Removing other people's uids is a default awaiting Malin's answer." `exportSharedResidue`
  keeps the requester's uid and the list owner's uid on a left list's rows and removes every
  other uid and display name.

## BUT-2215 — the week plan's revision check (2026-10-08)

Every save of a `weekly_menu_plans` document from a current app writes a new random string
`revId` and, as `baseRevId`, the `revId` of the copy it was built on (the key is left out
when that copy had none). `firestore.rules`' update limb (`weekSaveBuiltOnStored`) accepts an
update that carries `revId` only when `revId` is a string, differs from the stored `revId`,
and `baseRevId` equals the stored `revId`, an absent key on either side counting as null. The
rule reads no other document. Malin answered A1, B1, C1 and D1 on 2026-10-08.

- **An app version from before the check bypasses it (BUT-2215, 2026-10-08).** An update
  without `revId` is allowed, so an older app still overwrites a newer save silently. Its
  whole-document `set()` also drops `revId` and `baseRevId`; a current app that read the week
  before that save, from a copy that had a `revId`, then names a base the stored week no longer has and gets the conflict
  notice.
  An older app's recipe scrub is a batch of `update()` calls that write only `entries`. On a
  week that has a `revId` the updated document still carries the stored `revId`, so that
  update is denied by the `revId` inequality, the batch fails as a whole, and the older app
  scrubs no week; the recipe itself is still deleted.
- **A stored week without a `revId` is not protected against an older app (BUT-2215,
  2026-10-08).** That covers a week that never had one and a week whose `revId` an older
  app's `set()` removed. A current app that read such a week names no base. If an older app saves
  the week in between, the stored week still has no `revId`, the two nulls compare equal, and
  the current app's save is accepted over the older app's without a notice. Two current apps
  are covered from the first save on: the first one that lands writes a `revId`, and the
  other's save naming no base is refused.
- **The recipe scrub can fail, and the deleted recipe then stays on the week (BUT-2215,
  2026-10-08).** `removeRecipeFromAllPlans` updates each week that holds the recipe with a new
  revision built on the copy it read. A refused update is read again from the server and
  retried, three attempts in all, and the third refusal is thrown. The service logs it
  (`executeServiceOperation`), and `personal_recipe_crud` deletes the recipe either way, so
  the week keeps an entry whose recipe is gone. Each week is its own update, so a failure
  leaves weeks already scrubbed as they are.
- **A conflict with the user's own other device keeps no 30-day copy (BUT-2215, D1, Malin
  2026-10-08).** The 30 s "Behåll min" is the only rescue. Nothing is written to the
  overwritten-versions store, the same rule `RealtimeSyncService._keepOverwritten` applies
  when the winning save is the user's own.

## BUT-2213 — a queued recipe write compares the recipe's revision (2026-10-08)

- **A repeat is recognised by its content, and recipes still carry no `opId` (BUT-2162 F3-2,
  BUT-2213, 2026-10-08).** A queued update carries the revision (`rev`) its device copy was
  built on. `RecipeRevisionOperations.writeAtRevision` reads the recipe in a transaction and
  writes only on that revision. When the revision differs but the fields the update would
  write equal the server's (`_sameContent`, both sides through `Recipe.toFirestore`), the
  send counts as done and nothing is written, so an entry whose answer was lost and is sent
  again is not a conflict. F3-2 stands: no `opId` field on recipes, no rules change.
- **SUPERSEDES the last two sentences of the BUT-2151 recipe-resource entry (BUT-2213,
  2026-10-08).** They read: "Opening the recipe type belongs to BUT-2213, together with its
  writer and an id of the form `{ownerId}_{recipeId}`. Do not open the type 'for
  completeness'." BUT-2213 did not open it. A queue conflict is built in memory as a
  `RealtimeRecipe` for the banner and the comparison view, "Behåll min version" writes the
  user's recipe through `UnifiedRecipeService.personal.updateUnifiedRecipe`, and Återställ on
  a kept recipe version reads and writes the recipe document. `realtimeResourceShapeOk`
  still admits `type == 'menu'` only. Do not open the type "for completeness".
- **Writes that do not raise `rev` are missed conflicts, never false ones (BUT-2213,
  2026-10-08).** Only `FirebaseRecipeRepository.update` and `updateAtRevision`
  set `rev`. An app version from before this change, and every field-level writer that
  updates a recipe document directly, leave it as it was, so a queued edit built on the
  revision before such a write is written over it, as every queued edit was before. A
  document without `rev` is revision 0, and a device copy queued before the update has no
  revision and is written without comparing.
- **A base is raised only over revisions this device produced, and an update with no known
  base meets a conflict unless the server already holds the same content (BUT-2213,
  2026-10-08).** The device copy records `{from, to}`: the device's own sends that started
  at revision `from` (null: its own create) brought the server to `to`
  (`RecipeRevisionRecord`, written by `RecipeDao.advanceRev`, dropped when the device takes
  the server's recipe after a conflict). A save from a copy read inside that range is sent
  on `to`; any other base is sent as it is. A save that carries no revision, on a recipe the
  server has seen and the device did not create, is sent with base -1, which equals no
  revision: the server takes it only when it already holds the same content, and otherwise
  the user gets the conflict banner and chooses. The cost is a conflict notice for an edit
  made from a copy cached before revisions existed; the alternative, writing it without
  comparing, could replace another device's version without anyone seeing it.
- **A create the queue sends again does not replace what the server holds by then
  (BUT-2213, 2026-10-08).** `createOnce` writes only when the document does not exist.
  When it does, the create counts as done if the server holds the same content at revision
  0, and is otherwise a conflict carrying the server's recipe; it never resets `rev`.
- **A queue conflict keeps the device's version even when the newer one is the user's own
  (Malin, 2026-10-08, A1).** `QueuedRecipeConflicts._keep` stores the device's version as an
  `OverwrittenVersion` (`recipeOwn`, type `recipe`) for 30 days whoever saved the server's
  version. The realtime path, `RealtimeSyncService._keepOverwritten`, keeps nothing when
  `winner.lastEditedBy == userId`. On the queue path the winner is, by the assumption that
  only the owner edits their recipe, always the user's own other device. The asymmetry is the
  decision; do not harmonise it.
- **SUPERSEDES "a device copy queued before the update has no revision and is written without
  comparing" (BUT-2213, 2026-10-08).** `RecipeRevisionRecord.baseFor` returns no base, and
  the update is written without comparing, for any edit without a `rev` whose device copy
  has no `rev`. That covers a copy cached before the update whether or not it was queued.
  A send that succeeds gives the copy a `rev`.

## BUT-2106 — a rating's review text is closed (2026-10-09)

- **SUPERSEDES "`recipe_ratings.review` is bounded at 2000 UTF-16 CODE UNITS and must be a
  string, on BOTH limbs" (BUT-2079 follow-up, 2026-09-17) (BUT-2106, 2026-10-09).** Both
  limbs of `match /recipe_ratings` now accept `review` only absent or null. The key stays in
  the create `keys().hasOnly` list and the update `affectedKeys().hasOnly` list, and stays in
  the Art. 15 `_ratingFields` allowlist. The update limb still validates the full resulting
  document, so a stored string review refuses every update that does not set it to null;
  the app's `set(merge: true)` re-rate writes `review: null` and so clears one. Retired with
  it: "2000 Swedish letters", the `is string` arm and the `size()` measurement in the rules
  comment. A review surface reopens the field only together with `ContentFilterService` on
  the write and a `ContentType` it can be reported under.
  Malin asked for BUT-2106 to be done on 2026-10-09; closing the field rather than building
  filter and report for it is the ticket's own recommendation, taken as this change's default.
  **What she was NOT shown:** a count of stored rows holding a review; this change was made
  without Firestore credentials.

## BUT-1842 — a report keeps a text copy of what it names (2026-10-09)

- **The server keeps a text copy of reported content after its author edits or deletes it
  (Malin, 2026-10-09, "Spara kopia").** `captureReportEvidence`
  (`functions/src/moderation/report-evidence.ts`), called from `onReportCreated`, writes
  `report_evidence/{reportId}`: the listed text fields of the reported document, inside a
  64 KB budget (`truncated: true` when cut), and an `outcome`. No images, no `reporterId`.
  `firestore.rules`: admin read, no client write.
- **A copy is kept only for content the reporter could read.** The capture mirrors each read
  rule from the reporter's side (recipe `socialData.memberPermissions`, comment
  `recipeOwnerId`/`sharedWithUserIds`, message conversation `participantIds`, matbild
  `friends/{reporter}` plus `visibility == 'sameAsRecipe'`, group `friendUserIds`, profile
  any signed-in account with `contentId == contentOwnerId`), and checks the author field
  where the path does not pin the owner. Otherwise it stores the outcome and no text. A
  message in a GROUP is checked on membership only, not on BUT-1838's `memberSince` cut-off.
- **Deletion is one trigger plus a TTL.** `onReportEvidenceLifecycle` deletes the copy when
  its report is deleted, newly closed, or its `contentOwnerId` changes. The reported
  person's erasure nulls that field (`anonymizeReportsByContentOwnerWithDb`), so the copy
  follows the report's own anonymisation, and a held erasure keeps both. `expireAt` is
  capture + 180 days and is NOT extended by an erasure hold; the TTL deletes asynchronously,
  so "180 days" is a ceiling with up to about a day's lag. A report filed before this change
  has no copy.
- **Not in the reported person's Art. 15 bundle, on Art. 15(4).** The copy together with the
  report names which content was reported, which identifies the reporter for a message in
  a conversation of two. The weaker part: when the author has edited or deleted
  the text, the copy is the only version left and is still withheld. The moderation-counters
  section's `data_minimisation` says a copy may be kept and why it is not included.
  Awaiting Malin's confirmation on the decision card in the BUT-1842 thread.
- **Resolved 2026-10-09 — Malin:** the copy stays out of the reported person's Art. 15
  bundle, and the privacy policy's retention table names it before it is switched on.
  Retires "Awaiting Malin's confirmation on the decision card in the BUT-1842 thread."
- **Known gaps, not built here:** no preserve state that would keep a serious case's copy
  past 180 days; a closed report records no outcome of the moderator's action once its copy
  is gone; report creation has no server-side throttle, so each report now also costs one
  capture.

- **SUPERSEDES "Comment likes are erased but not exported (BUT-2112, 2026-09-19)" and the
  BUT-2115 line "The requester's own reactions on other people's comments are not in the
  bundle; they go with comment likes in BUT-2114" (BUT-2114, 2026-10-09).** The Art. 15
  bundle has a `comment_likes` section: the requester's rows from the `likes` collection
  group whose parent is a top-level `recipe_comments` document, each as the comment id and
  `likedAt`. The read is admitted by `match /{path=**}/likes/{likeId}`, read only and only
  where `userId` is the caller. Reactions on other people's comments are still not
  exported, and the section's note says so; that is BUT-2318.

- **`hashUid` stays unsalted `sha256(uid)` cut to 12 hex characters (BUT-2139, Malin
  2026-10-09).** Anyone holding a list of uids can hash each one and match it to a
  `system_events` row, so the value hides an uid from someone holding only the rows, not
  from someone who also holds the user list. Kept because the rows are admin-read only, no
  client can write them, `rate_limit_violation` rows are deleted after 90 days, and the
  repeat-offender correlation (BUT-2138) needs the same hash across rows. A salt or a
  per-purpose key would break that correlation for every existing row. Never describe the
  value as anonymous: it is a pseudonym.

## BUT-2013 — list admins manage members (2026-10-09)

- **A non-owner `admin` on a shared shopping list may seat any uid, as the owner may
  (BUT-2013, 2026-10-09).** `adminManagesMembers()` checks no friendship and no block on the
  keys it admits, so the admin population now shares the owner's exposure recorded in the
  BUT-2169 line ("a hand-rolled client can write `memberPermissions` across a block"). The
  map is bounded at 200 keys. **Malin's call, 2026-09-05** (in BUT-2013): an admin may do
  everything the owner can with members, more admins included, and nothing to the owner.
  Rules cannot iterate the keys a write adds, which is why no friendship check rides on it.
  Panel record: `docs/org/adr/ADR-0028-list-admins-manage-members.md`.

## BUT-907 — the trash for deleted recipes (2026-10-09)

- **An app older than BUT-907 does not use the trash (R1).** It deletes the recipe's photos
  from the client and writes no copy, so a recipe deleted there cannot be restored. That is
  what every delete did before the trash existed; nothing more is lost.
- **An offline delete reaches the trash when the queue sends it (R3).** The copy is written
  in the same batch as the delete, so until the queue sends it the recipe is in neither
  place on the server. Restore is a transaction and needs a connection; the view says so
  rather than queueing it.
- **TTL removal lags `expireAt`.** Firestore's TTL deletes an expired document some time
  after the timestamp, not at it. `TrashService` filters out and refuses any copy past
  `expireAt`, so the lag is not visible; `onTrashItemDeleted` deletes the photos when the
  copy is actually removed. A scheduled sweep would cost reads to close a gap no user sees.
- **A report on a recipe makes its owner's delete skip the trash.** `onRecipeDeleted` deletes
  the copy and the photos when the recipe has an open report (Trust & Safety, risk R4), and
  anyone who knows a recipe id can file a report. Someone could therefore stop another
  user's delete from being restorable. The outcome is the same delete every recipe had before
  the trash existed, and the moderator can still close the report; see ADR-0026 for the
  admin's delete of a copy.
- **A phone clock more than an hour off makes a recipe delete fail.** The copy's
  `deletedAt` and `expireAt` come from the phone, because a server timestamp cannot be
  combined with the 30-day arithmetic in a rule; the rule allows an hour either way, the
  shape `overwritten_versions` already has. The copy and the delete are one batch, so a
  refused copy refuses the delete, which before BUT-907 did not depend on the clock.

## BUT-2118 — live-menu votes as one document per person (2026-10-09)

- **The vote's timing and settling are app rules.** `realtime_resources/{id}/votes/{uid}` is
  checked by the rules for its keys, `userId`, `updatedAt == request.time`, `expireAt` at most
  91 days ahead, the size of each map, the edit role for `started`, `proposals` and `resolved`,
  and ballots that cannot be changed or withdrawn. The 24-hour window, reopening, that only the
  starter settles, and the shape of each option are not checked there: the rules cannot iterate
  a map's values, and a document is bounded at 1 MiB.
- **SUPERSEDES the scope of the BUT-2017 votes line.** That line names
  `realtime_menus/{id}/votes`; the same gate (the caller's mirror, fail-open on a missing
  mirror, one direction) now also covers `realtime_resources/{id}/votes` on create and update.
  BUT-2169 left live menus untouched, so a blocked person's options and votes are shown like
  the menu's dishes are.
- **Options carry free text with no filter and no report path.** An option is
  `recipe.toMenuDish()` from the proposer's recipes, written only by a participant with an
  edit role and read only by the menu's participants: the same writers and readers as
  `menuSnapshot`, which has neither either. Trust & Safety asked for this to be written down.
- **Ballot secrecy is a view.** Any participant can read every ballot document on the menu.
  The card shows counts and never who voted for what (produktregler 4.8), and no string calls
  the vote anonymous.
- **A leaver's ballot document stays until its TTL or their erasure.** Leaving a live menu
  removes them from `participantIds`, which stops their starts, proposals and ballots counting;
  the document itself goes with the TTL (`expireAt`, set 60 days ahead on each write) or the
  account deletion cascade, which sweeps every menu.
- **A ballot needs a connection.** `updateOwnBallot` reads and writes the person's document in
  one transaction, and Firestore refuses a transaction offline, so nothing is queued; the vote
  card shows the failure and the person tries again. A refused write is logged only:
  `collaboration_module.dart` builds `FirebaseMenuVotingRepository` without an audit
  repository.
- **SUPERSEDES "ballots that cannot be changed or withdrawn" (Malin 2026-10-09).** The rules'
  `ballotKeysKept()` refuses an update that removes a key from `ballots` and allows one
  that changes a key's value; `castVote` moves a ballot to another option while the vote is
  active, and the card no longer says a vote is final. A hand-rolled client can move its ballot
  to `null`, a number or an id that is not an option, which the rules allow and the tally drops;
  the rules cannot read the options, which live in the starter's document.

## BUT-2142 — two-step verification without backup codes (2026-10-09)

- **Only the app requires backup codes before a phone is enrolled (Malin, F3-6 = A,
  2026-10-05).** `MfaSettingsView` creates the codes and waits for the user to acknowledge them
  before it calls `multiFactor.enroll`; the server does not check. A hand-rolled client can
  enroll a phone without codes, and then has no way back in without the phone. Only that
  account's own owner can do it, to their own account.
- **A code set only counts for the enrollment it was made for.** `codesBelongToEnrollment` in
  `functions/src/account/mfa-backup-codes.ts` accepts a set only if some enrolled factor was
  enrolled at most `CODES_BEFORE_ENROLLMENT_MAX_MS` after the set was created. A set left over
  from an earlier enrollment is refused like a wrong code.
- **SUPERSEDES "a phone" in the first entry above (BUT-2340, Malin 2026-10-10).** That entry
  reads: "Only the app requires backup codes before a phone is enrolled". The factor is now an
  authenticator app: `MfaSettingsView` calls `completeMfaEnrollment` with the app's code only
  after the codes are acknowledged, and the server still does not check, so a hand-rolled
  client can enroll an app factor without codes.

## BUT-2082 and BUT-1955 — the comments, ratings and messages export sections (2026-10-09)

- **A comment or rating carries `recipe_title` beside its `data` where the requester can open
  the recipe now.** `ActivityExportManager` reads `recipeOwnerId` and `recipeId` from the stored
  row, and `FirebaseDataExportRepository.exportRecipeTitles` makes one server `get` of
  `users/{recipeOwnerId}/recipes/{recipeId}` as the requester per distinct recipe, across both
  sections, for at most `maxRecipeTitleLookups` (200) recipes. The title is the recipe owner's
  text as it reads today. A refused or missing recipe, a row without `recipeOwnerId`, an id that is
  not a valid path segment, and every recipe past the cap get no title and nothing else. `recipeOwnerId` stays
  stripped. The `data_minimisation` sentence is the same bytes on every path; only our own read
  failing adds `recipe_titles_error_code` (BUT-2056).
- **The requester's own vote on a withheld row is exported.** A row `isOthersBlockedRow` drops
  stays dropped; when it carried `your_poll_vote`, the conversation lists
  `{message_id, your_poll_vote}` under `your_poll_votes_on_withheld_messages`. `message_count`
  and `total_messages` still count rows. Retires the BUT-1955 residual in ADR-0009.

## BUT-1805 — the admin-removal audit row (2026-10-09)

- **An admin removing another member writes one `audit_logs` row that names the removed
  person's uid, and that uid survives the removed person's erasure.**
  `stageAdminRemovalAudit` in `functions/src/groups/remove-chat-group-member.ts` writes
  `userId` (the admin), `resourceId` (the group) and `metadata.{actor, targetUid,
  conversationId}`, nothing else. The account-deletion cascade does not search
  `metadata.targetUid`, so the row stays until `purgeExpiredAuditLogs` removes it after 180
  days. Legitimate interest in a record of a privileged act against another person, bounded
  by the purge; `on-user-deleted.ts` already stages rows naming a third party's uid in
  `metadata.targetUid`. The admin's Art. 15 export (`exports/audit-logs.ts`, actor side
  only) shows the removed uid; the removed person's export does not show the row. Self-leave
  and the child-safety backstop write no row.

## BUT-2221 — the creator's name on dishes in shared menus (2026-10-09)

- **Only the sharer's own dishes carry a name.** `MenuDishCreditViewModel` runs with
  `DishCreditScope.sharerOnly`: a dish is credited only when its `createdBy` equals the
  menu's `sharedByUserId`, which the `shared_content` rules pin to the account that created
  the share. A member can write any `createdBy` into `menuSnapshot`, which the rules do not
  check dish by dish, so `everyCreator` would let a hand-built client put an opted-in adult's
  name and profile link on any dish; there is no report path for a menu dish. Security,
  Trust & Safety and Privacy asked for that path before the wider scope ships.
- **Turning it off is not instant.** Viewers read the profile through
  `UserService.getUserProfiles`, which keeps a profile in memory for
  `_cacheDurationMinutes` (30); offline, Firestore can answer from its own cache for longer.
  The toggle's text says 30 minutes.
- **A block in the other direction hides nothing** (BUT-2018): the line is left out for a
  creator the viewer blocked, and the app does not know who blocked the viewer.
- **The consent record is the flag and the time of its last change, not a history.**
  `public_profiles` rules require `showNameOnSharedDishesChangedAt == request.time` whenever
  either key changes, and `FirebaseUserRepository.setShowNameOnSharedDishes` is their only
  writer; earlier changes are not kept. Both keys are in the Art. 15 bundle with the rest of
  the profile document.
- **Nothing clears a stored `true` if `isMinor` is set later.** The rules only refuse setting
  it to `true` without the `ageCompliant` claim, a `users` document and `isMinor != true`;
  a viewer cannot read `isMinor`.

## BUT-2339 — every creator's name, and "Det här är inte min rätt" (2026-10-10)

- **SUPERSEDES "Only the sharer's own dishes carry a name."** That entry reads: "`MenuDishCreditViewModel`
  runs with `DishCreditScope.sharerOnly` … there is no report path for a menu dish." The
  view model now defaults to `DishCreditScope.everyCreator`: a dish is credited when its
  `createdBy` opted in, whoever shared the menu, and the viewer's own line is shown too.
- **`createdBy` stays forgeable.** A member can still write any uid into `menuSnapshot`, so
  an opted-in adult's name can appear on a dish they did not make until it is reported.
  "Det här är inte min rätt" files a `menu_dish` report with reason `misattribution`, and
  `withdrawReporterCredit` removes `createdBy` from that dish where it equals the reporter's
  own uid. Nothing else is decided on the report (ADR-0029). A client holding the menu from
  before the removal can write the uid back with a whole-menu save, BUT-1971's shape.
- **A misattribution report accuses nobody.** `contentOwnerId` is the sharer, but
  `reportCountsAgainstOwner` keeps it out of the strike, `report_history` and
  `hasOpenModerationCase`. It reads and writes no `report_throttle`. Other reasons on a dish
  count against the sharer as on any shared content.
- **BUT-2331's server cap charges it to its own bucket**, `reportContentMisattribution`.
  Over that cap the moderator work is dropped as for any report, but
  `withdrawReporterCredit` still runs.
- **The text copy for a dish keeps no third uid.** It holds the dish's title and description
  and `claimedCreatorIsReporter`.
- **No re-consent.** No distributed build carried the BUT-2221 toggle text before this
  change; the toggle's text and privacy policy §5.2 now describe the wider scope.
- **A dish's text has no content filter**, as the BUT-2118 line says of `menuSnapshot`.
  A moderator can remove a reported dish: admins may read a shared menu and change
  only its `menuSnapshot`; other shares stay closed to them.

## BUT-2318 and BUT-2093 — own reactions in the export, no names in a shared list copy (2026-10-10)

- **SUPERSEDES "Reactions on other people's comments are still not exported, and the
  section's note says so; that is BUT-2318" (BUT-2318, Malin 2026-10-10).** The Art. 15
  bundle has a `comment_reactions` section filled by the `exportCommentReactions` callable:
  one `recipe_comments where reactions.<key> array-contains <caller>` query per
  `COMMENT_REACTION_KEYS` entry, selecting no field, returning each row as comment id and
  key. Above `MAX_COMMENT_REACTION_SWEEP_ROWS` on any key it declines with
  `comment-reactions-too-large`, and the section carries that `error_code`. The comment read
  rule is unchanged.
- **SUPERSEDES "`shared_content/{id}.listData` is a THIRD storage shape for the same item
  attribution, and NOTHING maintains it" for shares written from now on (BUT-2093, Malin
  2026-10-10).** `ShoppingSocialShareModule.shareWithFriends` stores `listData` without any
  key of `shoppingDisplayNameKeysByUserIdKey`, at every depth; the uid fields stay. A share
  written before this change keeps its names until the list is shared again, and
  `dropOtherMembersNamesInListData` still redacts them from the export.

## BUT-2330 — the moderator's decision record (2026-10-10)

Malin's call, 2026-10-10: when a report closes, `onReportDecision` keeps
`moderation_decisions/{reportId}` with the decision, the rule, the time and the moderator,
without the reported content, and the TTL on `expireAt` removes it 365 days after the
decision.

- **Pseudonymous, not anonymous.** The record holds no reporter uid, no `contentOwnerId`, no
  `contentId` and no text, but its id is the report id, so anyone holding the report can
  link it to both people while the report exists. The account cascade does not reach the
  collection: an erasure anonymises or deletes the report, which breaks the link.
- **The reporter can read `moderatorAction` between the takedown and the close.** The app
  stamps it on the report in the same batch as the takedown, and the `reports` read rule
  lets the reporter read their own report, so their Art. 15 bundle shows it while the case
  is open. `onReportDecision` removes it in the same transaction that writes the record.
  Accepted: telling the notifier the decision is what DSA Art. 16(5) asks for anyway.
- **Not in the reported person's in-app export.** The record is linkable to them only
  through a report they cannot read; an Art. 15 request by email (policy section 9.1) is
  answered from it. `moderatorId` is never given to the reported person.
- **The moderator's uid stays up to 365 days**, also after that moderator's own account is
  deleted. Moderators are Butlery staff, so section 9.3's promise to users does not cover it.
- **Basis: legitimate interest (Art. 6(1)(f)), not legal obligation.** Purposes: consistent
  moderation, handling a complaint about a decision, and defending a legal claim. The DSA
  duties that would oblige such a record (Art. 15, Art. 20) do not apply to a micro or small
  enterprise (Art. 15(2), Art. 19). The record is minimal by construction and carries
  `rule: 'csam'` or `'harassment'` without saying about whom; the reported person may be a
  minor, which is part of why no uid is kept. Policy 1.6.0 names it in sections 4 and 8 and
  the right to object.


## SUPERSEDES the live-dialog arbitration of the Art. 12(4) notice (BUT-950, 2026-10-10)

Retires: "**`PendingRetentionNoticeStore.deliveredLiveInThisProcess` arbitrates between the two
readers of one record, and it is claimed BEFORE the write — not merely before the dialog.**"

What the code does now: account deletion from the app goes through the pending-deletion page,
whose `PendingDeletionViewModel.deleteNow` writes the notice to the store after the deletion
returns. There is no live dialog, so `markDeliveredLive`, `releaseLiveClaim` and
`deliveredLiveInThisProcess` are deleted. `PendingNoticeGate` reads the store after its first
frame and again on every `PendingRetentionNoticeStore.writes` notification. A notice whose
`writtenInThisProcess` is true opens expanded and logs `retention_notice_shown`; any other
opens collapsed and logs `retention_notice_recovered`. Malin's 2026-09-12 option (b), collapsed
on a later launch, is unchanged.


## SUPERSEDES the BUT-2013 seating line, and the BUT-2169 `memberPermissions` gap for shopping lists (BUT-2089, 2026-10-11)

Retires: "**A non-owner `admin` on a shared shopping list may seat any uid, as the owner may
(BUT-2013, 2026-10-09).**" and, for `unified_shared_shopping_lists` only, "a hand-rolled client
can write `memberPermissions` across a block" (BUT-2169).

What the code does now: a client create of a shared shopping list must hold only the creator's
key in `memberPermissions`, and an update by the owner or an admin adds no key except the stored
owner's own (`addsNoMember()`); the owner arm refuses an `ownerId` change. A seat is taken only
through `acceptListInvitation`, which in one transaction requires a pending, unexpired
`listInvitation` row addressed to the caller, the inviter still the owner or an `admin` of the
list, friendship both ways, no block in either direction and fewer than 200 keys.
`sendListInvitations` writes those rows, and the `social_requests` create rule refuses that type
from clients. Removing a member, changing a level and leaving are unchanged.

Accepted with it:
- An invitation to a list that is later deleted stays on the invitee's Inköp tab until it
  expires; accepting it is refused and removes the card.
- The `social_requests` read rule admits only the sender and the recipient, so an admin sees
  the pending invitations they sent and not those another admin sent.
## A household's nutrition food choices carry no author (BUT-643, 2026-10-10)

`households/{hid}.nutritionFoodChoices` maps an ingredient key to a Livsmedelsverket food id.
An admin or edit member may change one key per write (`nutritionChoiceKey`, checked by
`firestore.rules`); a view member may only read. Accepted:

- **No author is stored**, so a member's picks are not removed when they leave or erase their
  account; they go when the household document is deleted. The map holds an ingredient key
  and a public food id, nothing about a person.
- **Last writer wins.** Any admin or edit member can change or clear a pick another member
  made, and every member's recipes then use it.
- **The key is text a member typed**, bounded to `^[a-zåäö0-9_]{1,60}$` and 300 keys; every
  member of the household reads it.


## A household's own nutrition amounts carry no author, and name recipe ids (BUT-643 follow-up, 2026-10-11)

`households/{hid}.nutritionAmountChoices` maps an ingredient key, or `r_<recipeId>_<key>`, to
`{a, u}`: an amount and a unit that weighs out to grams. It follows the BUT-643 food-choice
entry above: an admin or edit member changes one key per write (`nutritionAmountKey`, checked
by `firestore.rules`); the map holds at most 300 keys and the value is exactly `{a, u}` with
`a` above 0 and at most 100000 and `u` from an allow-list. Accepted:

- **No author is stored**, so an amount is not removed when its writer leaves or erases their
  account; it goes with the household document. Last writer wins, and any admin or edit member
  can change or remove another member's amount.
- **A recipe-specific key carries a recipe id**, which can belong to another member's or a
  deleted recipe. It is a weak pseudonymous link, read only by household members and included
  in the export (`nutrition_amount_choices`).
- **Orphan entries:** an entry for a recipe that is later deleted stays and counts toward the 300
  until someone removes it ("Ta bort mängd" on an estimated line only reaches recipes that
  still exist). When the map is full the app says so and saves nothing.
- **Session cache:** the service reads the household once per session, so another member's new
  amount shows after a restart, as food choices do.
- **Negligible spices with no food in the table stay "skipped"**, not estimated, although
  Malin's list names them; only ingredients that match a food can be counted.

## BUT-916 — the terms step for Google and Apple sign-ups (2026-10-11)

- **The terms step is enforced in the app only.** A Google or Apple sign-in without a profile
  and without `termsAcceptedAt` on `users/{uid}` sets `UserService.termsPending`, and
  `AuthWrapper` shows `ProviderTermsView` before anything else is written for the account.
  `firestore.rules` does not check `termsAcceptedAt`, so a hand-rolled client can create the
  profile without accepting the terms. The e-mail form's terms checkbox (`AuthView`) is
  likewise checked in the app only.

## BUT-2290, BUT-2291 — profile and chat writes stay on Firestore's queue (2026-10-18)

- **Firestore's queue, not the app's (Malin chose it on the decision card, 2026-10-19).**
  A profile save, a settings toggle, a chat message, an edit, a delete, a read marker and a
  conversation setting (pin, mute, archive) go through `awaitOrLeaveQueued`: they wait for
  the server at most 2 s, then return with the write left in Firestore's queue. A refusal
  after that is logged, not shown, as in BUT-2287. No `opId`: a message is
  `batch.set(messages/{clientUuid})`, so a repeat writes the same document. The same
  F3-1 call as BUT-2287 to BUT-2289 and BUT-2363.
- **A sent message turns "sent" when the server has answered, not at the timeout.** Offline
  it stays "sending". A message sent offline whose app is closed before the answer stays
  "sending" after the queue flushes: the step that marks it sent lives in the process.
- **A reaction is a read of the local copy plus `arrayUnion`/`arrayRemove`, not a
  transaction.** A transaction cannot run offline. Two quick toggles by one user before the
  first is read can end as one reaction instead of none.
- **Left as they were, deliberately:** a poll vote (transaction, refused offline), a group
  rename (two writes whose order is the gate, BUT-1838), the allergen preferences (their batch also updates household shares, and a late refusal would drop the declaration), a minor's profile save (the searchability callable that follows must land after it, BUT-1629), accepting the terms, the FCM token,
  online status, counters and every delete of a conversation or profile.


## BUT-1918 — the chat list's order and preview stamps at most one hour ahead (2026-10-18)

- **SUPERSEDES the "Not closed by it" clause of the BUT-1903 entry, which reads
  "`conversations.lastMessage` is a denormalised copy of `sentAt` whose update deny-list does
  not name it, so the preview can still be frozen without touching this rule."** Malin chose
  "Samma timgräns" on 2026-10-18. A `conversations` create or update that writes
  `lastMessage` must give it a timestamp `sentAt`, and one that writes `updatedAt` must give
  it a timestamp; each at most one hour ahead of the server (`notAheadOfServer`). The
  `messages` create limb keeps its own inline copy of the hour, so the hour now sits in two
  places in `firestore.rules` besides its Dart and Cloud Functions mirrors. A create may still
  carry `lastMessage: null`; an update that changes `lastMessage` may not. The chat list
  orders on `updatedAt`, so that field is bounded with the preview.
- **Also SUPERSEDES, in the BUT-2246 entry, the clause "so BUT-1903's `lastMessage.sentAt`
  gap is unchanged."** (BUT-1918, 2026-10-18)
- **Cost, accepted:** a phone whose clock runs more than an hour fast, which already cannot
  send a message, now also has its read marker and a chat rename refused; the read marker's
  refusal is logged, not shown (BUT-2291), and a group chat's rename lands on `chat_groups`
  before the refused `conversations` write, so the two names differ until a rename from a
  phone with a correct clock. Within the hour a participant can still hold a chat
  at the top of the list, as BUT-1903 accepts for the message list.

## BUT-2138 — the rate limiter's counters stay out of the Art. 15 export (2026-10-19)

- **Malin chose "Nej, som övriga" on 2026-10-19.** Nothing in `system_rate_limits` is in the
  Art. 15 export: neither the buckets (`{uid}_{operation}`) nor the abuse-alert counter
  (`{uid}_violationCounter`), which holds the day's denial count and the day the account
  reached the alert threshold. Reason: showing an account where the limits sit helps whoever
  wants to stay under them.
- Both are deleted by `cleanupOldRateLimits` once `updatedAt` is more than 90 days old, and by
  the account-deletion cascade's `{uid}_` prefix sweep.

## BUT-2398 — emoji reactions on chat messages (2026-10-19)

Malin chose "Tillåt reaktioner" on 2026-10-19. Two `allow update` limbs on `messages` admit
the client's dotted `reactions.<key>` arrayUnion/arrayRemove: ADD and REMOVE, each limited
to the caller's own uid, the six `reactionKeys()`, at most 500 uids in a key the write
changes, without repeats, and messages the caller can read (`canReadMessage()`, the read rule's predicate:
a participant, and in a group only from their `memberSince`). The reaction helpers are the
service-level ones `recipe_comments` uses.

- **Adding carries the send gates; removing does not.** ADD requires `!isGuest()`,
  `isAgeCompliant()`, a message whose `type` is not `duplicateBlocked`, and the BUT-2017
  gate: in a DM an exact read of `blocks/{other}_{me}`, in every room the caller's own
  mirror (fail-open on a missing mirror, `truncated` ignored, one-directional). REMOVE
  requires read access and nothing else.
- **No `isAccountMatured()` and no rate-limit stamp on ADD**, as on comment reactions
  (BUT-2115).
- **Read access bounds REMOVE.** A member who has left the conversation, or a group member
  looking at a message from before their `memberSince`, cannot remove a reaction there.
  Only the account's erasure removes it.
- **Erasure.** `scrubMessageReactions` (step `message_reactions`, right after
  `comment_reactions`) takes the uid out of each key with `arrayRemove`, at most 2000 rows
  per key (`MAX_MESSAGE_REACTION_SWEEP_ROWS`); a key above the cap is not swept, and a key
  that declines or fails fails the step while the other keys still run.
  `probeResidualData` has one `message reaction <key>` leg per key.
- **Art. 15.** `exportCommentReactions` also returns `messageReactions: {messageId, key}[]`
  (document ids and keys only, sorted), read with `.select()`; above the cap on any key it
  declines with `message-reactions-too-large`. The client shapes it as the
  `message_reactions` section from the same call as `comment_reactions`, so a failed or
  declined call fails both sections.
- **Nobody writes reactions outside these limbs.** The sender limb lists `reactions` in
  `cannotModify`, and the create limb requires `request.resource.data.get('reactions', {})
  == {}`.
- **Deploy order: functions before rules.** The `message_reactions` step, its probe legs and
  the export must be live before the rules let a participant write a reaction.
## BUT-2352 — a server check on dish creators in shared menus (2026-10-19)

- **SUPERSEDES "`createdBy` stays forgeable" in the BUT-2339 entry**, which reads: "A member
  can still write any uid into `menuSnapshot`, so an opted-in adult's name can appear on a dish
  they did not make until it is reported." Malin chose "Serverkontroll" on 2026-10-19. The rules
  are unchanged. `onMenuDishCreatorWrite` runs on every write to `shared_content/{id}` and
  checks those with `contentType: 'menu'` made by a signed-in person (`isPersonAuth`). It
  compares each dish's (`id`, `createdBy`, `title`) with the menu before the write. A
  `createdBy` that is not the writer's own uid and whose triple is new is kept only when
  `users/{createdBy}/recipes/{id}` exists with the same `createdBy` and `title` (in `core`, or
  flat on an older recipe), the writer's uid is a key of its `socialData.memberPermissions`,
  and the named person has no `reports` row with `contentType: 'menu_dish'` and
  `reason: 'misattribution'` on that menu and dish. Otherwise a transaction re-reads the menu
  and removes `createdBy` from every dish that still carries that triple.
- **Also SUPERSEDES, in the same entry, "A client holding the menu from before the removal can
  write the uid back with a whole-menu save, BUT-1971's shape."** Such a save adds the triple
  again, and the reporter's misattribution report makes the trigger remove it.
- **What it leaves open:**
  - The name shows from the write until the trigger has run.
  - A triple already on the menu before the write is not checked, so a name written before
    the trigger was deployed stays until its dish changes.
  - Writes by the Admin SDK are not checked.
  - Above `MAX_CREDIT_CHECKS` (40) new triples in one write, the rest are removed unchecked.
  - Of the dish's text only the title is compared; a changed description, ingredient or
    instruction under a backed name keeps the name.
  - `realtime_resources` and other menu collections are not covered.
- **Cost:** a write that adds no new name reads nothing. Each checked triple is one recipe
  read (batched with `getAll`), plus one `reports` query per named person whose recipe backs
  the name.

## BUT-1997 — an anonymous acquisition tally that outlives the account (2026-10-19)

### [Privacy/GDPR] The acquisition DAILY TALLY keeps an erased user's count; the per-user row is erased (BUT-1997)

Malin chose "Anonym räknare" and "Bara vid ja" on 2026-10-19. The BUT-1789 split, applied to
acquisition attribution.

- **Switched off in code.** `ACQUISITION_COUNTER_ENABLED` is `false`, so the deployed trigger
  counts nothing and logs `{outcome: "disabled"}`. Setting it to `true` is a one-line change, made
  after Malin approves and the privacy-policy sentence is published.
- **What is kept.** While enabled, `onAcquisitionCreated`
  (`functions/src/analytics/acquisition-counter.ts`) runs on the create of
  `users/{uid}/acquisition/current` and adds one to
  `analytics/acquisition/daily/{UTC date of firstSeenAt}`: `total`, `bySource.<key>`,
  `byMedium.<key>` and `unmapped.source` / `unmapped.medium`, beside `date`, `v: 1` and
  `scope: 'consented-signed-in-utm'`. `deleteUserSubcollections` erases the per-user row; nothing
  erases or recomputes the tally, so a deleted user's count stays in it.
- **What the tally cannot hold.** Its map keys come only from `SOURCE_ALLOWLIST` and
  `MEDIUM_ALLOWLIST`; any other value, an empty, non-string or over-100-character one, counts as
  `other`. `unmapped` counts present values that missed the list, never the value. There is no
  campaign map, no uid, no hash of one, no event id and no per-user time.
- **Consent, in two places.** The app writes the row only when `ConsentService` reports analytics
  consent (`AcquisitionMilestone.recordIfFirst`); a skipped write leaves its dedupe flag unset. The
  trigger reads `users/{uid}/consent/current` in its transaction and counts only when
  `purposes.analytics == true`, so a row written without consent (an app from before BUT-1997, or
  a hand-rolled client) is not counted.
- **Accepted residuals:**
  - Consent given after the row was written does not count that row; the trigger runs on create
    only.
  - Consent withdrawn later leaves the count in the tally and the per-user row in place until the
    account is erased.
  - A row erased before the trigger runs is not counted.
  - A hand-rolled client with analytics consent can add one count per account it creates, under
    any allowlisted key.
  - Rows written before the counter is enabled are never counted: no backfill.
  - The series has no TTL. A reset keeps it, as it keeps every `daily` series (BUT-2044).
  - A day with few arrivals can single a person out to someone who knows who joined that day. The
    tally is admin-read only (`analytics/{document=**}`), and any reader built on it must show a
    cell under 5 as "<5".
  - A UTM value over 100 characters makes the row's create fail the rules; the app then sets its
    dedupe flag, so that user's row is not written.
- **What it measures.** First UTM link opened while signed in, by users with analytics consent: a
  floor, not installs and not sign-ups.
- **Doc id.** The create rule admits only the id `current` and only the keys `source`, `medium`,
  `campaign`, `firstSeenAt`; `countedAt` is written by the trigger alone.
- **SUPERSEDES "Switched off in code" (2026-10-19, Malin approved the sentence).** Privacy policy
  1.17.0 names the count and is published on butlery-legal.web.app, and
  `ACQUISITION_COUNTER_ENABLED` is `true`. The constant stays as a kill switch: `false` makes the
  deployed trigger count nothing again. Everything else above is unchanged.

## BUT-2413 — poll votes are exported by the predicate they are erased by (2026-10-19)

- **SUPERSEDES the export half of the BUT-1832 entry** "Poll votes on non-poll messages, and the
  missing `memberSince` cut-off", which reads: "the export probes only messages where
  `metadata['poll'] is Map`, while the cascade erases by collection group regardless of parent
  shape", and its "Second Art. 15 route" paragraph. `SocialExportManager.exportMessages` reads
  `collectionGroup('poll_votes').where('voterId', ==, uid)` once
  (`exportPollVotesByUser`, cap `poll_votes` = 2000, the sweep's `MAX_POLL_VOTE_SWEEP_ROWS`), the
  predicate `deletePollVotes` erases by. A vote whose message is in the section rides beside it as
  `your_poll_vote`; one on a withheld duplicate-guard row stays in
  `your_poll_votes_on_withheld_messages`; every other vote is listed in the section-level
  `your_poll_votes_on_other_messages`. Past the cap the section carries `poll_votes_truncated`; a
  failed read carries `poll_votes_error_code` and the conversations still export. The per-message
  probe and `maxPollVoteLookupsPerConversation` are gone.
- `firestore.rules` gains `match /{path=**}/poll_votes/{voterId}` with
  `allow read: if isAuthenticated() && resource.data.voterId == request.auth.uid`, read only.
- **Unchanged:** the WRITE half of the BUT-1832 entry. A message whose `metadata` is a map
  without `poll` still accepts a vote, and a late joiner can still cast one in a poll from before
  they joined.

## BUT-2414 — Malin's three export choices (2026-10-20)

- The Art. 15 export does not show where the requester's uid sits on other people's documents: a rating's or comment's `recipeOwnerId`, a comment's
  `sharedWithUserIds` and a recipe's `memberPermissions` key naming them. Not the rows and not a
  count (Malin: "Inte alls"). The basis is Art. 15(4): the documents are other people's. Account
  deletion removes the uid there (`rating_recipe_owner`, `comment_recipe_owner`,
  `comment_shared_with`, `recipe_member_permissions`), and `exportErasureResidue`'s known gap
  `others_documents` tells the requester what is left out.
- Household export (`FamilyExportManager`, Malin: "Behåll koden"): the creator gets every diner
  profile of the household, a member who joined gets the ones they entered, and verdicts are the
  requester's own or the ones they entered. It widens in one case:
  a sole remaining member's household section carries every diner profile and family rating
  (`isSoleMember`: `memberUserIds == [uid]`, the condition `deleteFamilyData` tears a household down on when no one
  remains), including those a departed member left, with that member's uid as stored. The
  creator of a group-linked household with joiners left keeps the narrow verdicts although the
  teardown deletes the joiners' too (ADR-0030). `docs/security/family-data-retention.md` and the
  family-rating DPIA R4 say the same.
- `storage_files` (Malin: "Lista filerna") lists the objects under `userStoragePrefix(uid)`, the
  folder `deleteUserStorageFiles` empties: path inside the folder, size, content type, created and
  updated. Not the contents, not a URL and not the custom metadata a download token lives in.
  Above 2000 objects the section declines with `erasure-residue-too-large`, listed in pages that
  stop at 2001. The known gap `stored_file_contents` says the files themselves are not included.

## SUPERSEDES the field list of the BUT-2330 decision record (BUT-1528, 2026-10-20)

Retires: "keeps `moderation_decisions/{reportId}` with the decision, the rule, the time and the
moderator" and "removes it 365 days after the decision", as a complete description of the record.

- `reopenReport` (admin callable) moves a closed report to `actioned`, sets `reviewRound` and
  `reopenedAt`, and puts the recorded action back as `moderatorAction`. It refuses a report with
  any appeal, a report whose `reporterId` or `contentOwnerId` is gone, and one without a record.
- The next close records the round as `revision`. A changed decision moves the previous
  `{decision, rule, motivation, decidedAt, moderatorId}` into `history` (at most 10, so earlier
  moderators' uids stay on the record), sets `revisedAt`, and moves `decidedAt` and `expireAt`;
  an unchanged one sets `reconfirmedAt` and moves neither.
- The reporter can read `moderatorAction`, `reviewRound` and `reopenedAt` on their own report
  again while it is reopened, as BUT-2330 already accepts for the first takedown.
- A strike follows the decision (Malin, K1): a close with no action removes the
  `report_history` row written at filing, and a later action re-adds it only within 180 days of
  the report's `createdAt`, with that expiry. Older no-action closes are not backfilled.
- Close, reopen, decision change and appeal answer each write an `audit_logs` row naming the
  moderator and the report id, kept by the 180-day purge.
- `firestore.rules` adds `reviewRound` and `reopenedAt` to the reports update `cannotModify` list.
- `reopenReport` also writes `reopenedDecision`, the recorded decision under review; the close
  removes it with `moderatorAction` and `motivation`, and the rules refuse it on create and pin it
  on update.

## BUT-2294 — cook-snap albums go through the offline queue, and unsent photos expire after 30 days (2026-10-20)

- **SUPERSEDES the F3-1 clause** "Only recipes, their tagging and recipe images go through the
  queue (Malin, 2026-10-05, F3-1 = A)". `CookSnapService` queues a snap taken offline as a
  group of upload rows (`queueImageGroupForUser`, entity type `cook_snap`), and the queue
  creates the snap once every photo is in Storage. A photo of the album that failed for good
  keeps the snap from being created. Chat images, comment images and profile pictures are NOT
  queued yet: nothing but the recipe-image and the cook-snap callers writes to the upload
  queue. Shopping lists, pantry, weekly menu, profile and chat writes are unchanged.
- **A photo that failed for good ("Väntar på dig") is thrown away automatically 30 days after
  it first failed (Malin, 2026-10-20).** `UploadQueueProcessor.discardExpired` runs at the start
  of every pass, for every kind of upload row (recipe images and cook-snap photos today). The
  30 days count from `firstFailedAt`, or from `queuedAt` for a row with none. A cook-snap album
  goes whole, by the path of the user's "Släng"; the device copies are deleted and an image
  already in Storage is taken back by the same pass. "Väntar på dig" shows "Slängs automatiskt
  om N dagar" before it happens. A device with no connection runs no pass, so a photo that
  expires offline is thrown away at the next pass after it reconnects. Retrying a photo starts
  its 30 days over. The privacy policy (1.18.0) names the 30 days for food photos.

## BUT-2411 — a comment image is read through its download URL, not by path (2026-10-20)

- `users/{authorId}/comment_images/{imageId}` has no read limb any more: only the author reads
  or lists it by path (the user wildcard). Before, any signed-in account could read a known path
  and list an author's folder, which showed images of comments never created or discarded.
- The app stores the download URL (token) of a comment image on the comment and renders that
  URL, which does not go through Storage rules. Anyone who holds the URL can still read the
  image, as with cook-snap photos.

## BUT-2294 — every unsent photo expires after 30 days, not only the ones that failed for good (2026-10-20)

- SUPERSEDES: "A photo that failed for good ("Väntar på dig") is thrown away automatically 30
  days after it first failed". **Malin decided 2026-10-20 ("Ja, alla"):** a photo that is not
  completed or cancelled is thrown away 30 days after `firstFailedAt`, or after `queuedAt` for a
  row that never failed, whether or not it ever failed for good.
- A row still retrying when the 30 days pass is marked failed for good (`expired`) and then goes
  by the same path as before: an album whole, device copies deleted, an image already in Storage
  taken back by the next pass of that user.
- The "Slängs automatiskt om N dagar" notice still shows only on "Väntar på dig" (a photo that
  failed for good), because only those rows carry `unsentSince`. A photo still waiting for a
  connection is thrown away at 30 days without the notice. The privacy policy (sv and en)
  now says "en bild som inte har skickats" instead of "som inte gick att skicka".
- The 30 days restart at "Försök igen" and "Försök mindre" through `retriedAt` (schema 7), apart
  from `firstFailedAt`, which a retry and an upload both clear to start the 24 h limit over. The
  count is `retriedAt ?? firstFailedAt ?? queuedAt`.

## BUT-2294 — comments with photos go through the offline queue (2026-10-20)

- **SUPERSEDES** "Chat images, comment images and profile pictures are NOT queued yet" for
  comment images only. `CommentFormWidget` offline with photos calls
  `SocialCommentsManager.queueCommentOffline`, which queues the photos as a group of upload rows
  (entity type `comment`, id = the comment's id, target `users/{uid}/comment_images`) with the
  text, the reply target and the recipe's name on each row. `CommentUploadCompletion` creates
  the comment under that id once every photo is in Storage. Chat images and profile pictures
  are still NOT queued.
- A comment without photos still goes through Firestore's own queue. A user has one unsent
  comment at a time: while a comment's photos wait on the device, another comment, with or
  without photos, gets `commentWaitingForNetwork` and nothing is queued, because the server
  refuses a second comment within 5 s.
- A comment's photos are one item in "Väntar på synk" ("Kommentar på {recept}"), in the counts
  and in the sign-out warning; "Försök igen" and "Släng" act on all of them, and the 30 days
  throw the comment away whole. The card for a comment that failed for good says "Kommentaren
  kunde inte skickas." whatever the cause. The text of a comment thrown away is not kept.

## BUT-2294 — a sender's update that sets a chat image's picture is gated (2026-10-20)

- **SUPERSEDES**, in the BUT-2246 entry, "Updates that change neither key are not gated": a sender's `messages`
  update that sets or changes `metadata.imageUrl` is allowed only as the fill-in of a placeholder
  (`type: image`, `metadata.pendingImage: true`, no `imageUrl`). It changes only `metadata.imageUrl`
  and `metadata.pendingImage`, the URL must be one of the caller's own
  `users/{uid}/chat_images/` download URLs in this project's bucket (production or staging), and it needs membership of the conversation,
  `isAgeCompliant()` and the BUT-2017 gate (the caller's mirror in a room, plus an exact `blocks`
  read in a DM). A message that already has a picture is never re-pointed. Every other sender
  update, a plain `content` edit included, is gated exactly as before.
- In a group the block gate is the caller's mirror, which fails open when the mirror is missing
  and lags a block by a trigger (the BUT-2017 entry); the plan's wish for an exact read per
  participant is not expressible in rules, because a rule cannot loop over the roster. A DM is
  exact.
- An open report on a placeholder does not stop the fill-in.

## BUT-2294 — chat images sent without a connection wait on the device (2026-10-21)

- **SUPERSEDES** "chat and profile images are still NOT queued" (this file, the comment-image
  entry), for chat images. With no connection, `MessagingMediaService` first creates the message
  through Firestore's own queue (`type: image`, `metadata.pendingImage: true`, empty `content`,
  no picture and no caption), so the image keeps its place among the texts sent after it, then
  queues the picture as one upload row (entity type `chat_image`, `users/{uid}/chat_images/`).
  When the picture is in Storage the sender's update sets `metadata.imageUrl` (see the rules
  entry above). A photo that cannot be uploaded because the connection went during the upload is
  queued the same way.
- The sender sees the message at once with their own copy of the picture and "Skickas när du är
  online"; everyone else sees "Bild på väg …" until the picture is set. Any client shows a
  placeholder older than 48 hours as "Bilden kom aldrig fram", except on the sender's own phone
  while that phone still holds the picture.
- "Släng" on the queued image deletes the message as well as the picture. The 30-day sweep and a
  sign-out discard remove only the row and the copy on the device, so the message stays as an
  empty "Bild på väg …" for the others, shown as "Bilden kom aldrig fram" after 48 hours.
  Nothing on the server removes a stale placeholder yet.
- The card for a chat image that failed for good says "Bilden kunde inte skickas." whatever the
  cause, so a block or a removal is not explained. The row is named "En bild i en chatt".
- Several chat images may be unsent at once. Profile images are still not queued.

## BUT-2294 — a profile picture chosen without a connection waits on the device (2026-10-21)

- **SUPERSEDES** "Profile images are still not queued" (this file, the chat-images entry above),
  and in "a minor's profile save stay strict" (BUT-2290/BUT-2291) the picture only. A picture
  picked with no connection is kept on the device and queued when the form is saved (entity
  type `avatar`, `users/{uid}/avatars/`, `entityId` the uid). A user has one waiting at a time:
  a later pick replaces it, in the same step that queues the new one.
- Once uploaded, one transaction on `public_profiles/{uid}` sets `avatarUrl` only if the profile
  still holds the picture the user was looking at (the row records it), and writes nothing else.
  It uses `update`, so a vanished profile is not recreated, and it never touches `isSearchable`
  or calls the searchability callable, so it is the same for a minor. A different picture on the
  profile means someone changed it since: that newer picture stays and the upload is taken back,
  with no message to the user. Accepted costs: A→B→A elsewhere counts as unchanged, and a device
  whose profile was already stale at the pick discards conservatively.
- The rest of the form saves as before (a minor's stays strict). A save that does not name the
  picture no longer writes `avatarUrl`, so a stale copy cannot revert a newer picture.
- The picture is tried 8 times after it is uploaded, in addition to the 24 h every row gets,
  then waits for the user as "Ny profilbild" with "Profilbilden kunde inte bytas.".
- The previous picture's Storage object is still not removed when it is replaced, online or
  queued. Separate ticket.

## BUT-2452 — the guest list: what the sign-up gate does not stop (2026-10-24)

Decided with the gate (ADR-0034; Malin 2026-10-24, "Lösenord med verifiering"). The gate is
`beforeCreateAllowlist` and `beforeSignInAllowlist` in `functions/src/account/signup-allowlist.ts`.

- **An invite is spent before Firebase confirms the account when the address is already
  verified.** For such a sign-up the function deletes the entry in the same transaction that
  allows it. If Firebase then fails to create the account, the
  invite is gone and an admin adds it again. Accepted: rare, visible to the invitee, and it is
  what keeps two racing sign-ups from both using one invite.
- **Guest upgrade is not gated.** Linking a credential to an anonymous account does not run
  `beforeUserCreated`. Anonymous sign-in is off on butlery-prod, and the deploy read-back checks
  that it still is. If it is ever turned on while the gate is on, this gap opens; re-check it when
  the gate is switched off.
- **Accounts created through the Admin SDK are not gated.** Blocking functions do not run for
  them. Intended: only server code with project credentials can do it.
- **A squatter keeps one session.** Someone who signs up with an invited address they do not own
  (password, unverified) keeps the sign-up session on that one device; every later sign-in is
  refused until the address is verified. The real owner takes the address back with "Glömt
  lösenord" (or with Google for a Gmail address), which ends that session.
- **Superseded 2026-11-03 (BUT-2502), the bullet above:** it retires "keeps the sign-up session
  on that one device; every later sign-in is refused". `signUpSessionOf` lets an unverified
  sign-in through while the account was created less than `SIGN_UP_SESSION_WINDOW_MS` (two
  minutes) ago; after that every unverified sign-in is refused.
- **Superseded 2026-12-21 (BUT-2590), "after that every unverified sign-in is refused":**
  `beforeSignInAllowlist` lets an unverified password sign-in through when `consumeSignInPass`
  finds a valid pass (`system_rate_limits/{uid}_signInPass`, 60 seconds, deleted when read), or
  when the account carries the `deletionScheduledFor` claim (Malin 2026-12-21, "Släpp igenom den
  som redan är inloggad", "Ja, tillåt ångra i 7 dagar"). `issueSignInPass` gives a pass only to a
  password session that is not revoked, on an account that is not disabled. The pass names the
  account and not the session: whoever knows the password can use it within the 60 seconds, so a
  squatter with a live session can admit another device until the owner resets the password.
- **The pass is not in the Art. 15 export (BUT-2138's line for `system_rate_limits`).** It holds
  two timestamps. An unspent pass stays until account erasure or `cleanupOldRateLimits`; one
  written while the account is being erased stays until that cleanup (BUT-2590, 2026-12-21).
- **An erased admin's uid stays on their invites until the invites expire** (BUT-2474, Malin
  2026-10-28). Each `signup_allowlist` document carries the inviting admin's uid in `invitedBy`,
  and the deletion cascade does not reach the collection. The document goes when it is used, when
  an admin removes it, or when the Firestore TTL on `expireAt` removes it; the app sets `expireAt`
  29 days 23 hours after the invite, and the TTL can run later than that.

## BUT-2463 — short links: retention, erasure and what neither reaches (2026-10-28)

Decided by Malin 2026-10-28 (plan `tasks/but-2463-deep-links-gdpr-plan.md`, N = 14 days).

- **Retention is 14 days.** `cleanupExpiredDeepLinks` (`functions/src/cleanup/cleanup-deep-links.ts`)
  runs daily at 03:30 UTC and deletes every `deep_links` document whose `createdAt` is older than
  `DEEP_LINK_RETENTION_DAYS`, with its `clicks`, at most `MAX_DEEP_LINKS_PER_RUN` per run; the
  rest waits for the next run.
- **Erasure.** Tier 1 step `deep_links` (`deleteDeepLinks`) deletes the user's links on
  `createdBy == uid`, with their `clicks`, and the residual probe counts what is left. The
  Art. 15 section `deep_links` reads the same predicate.
- **Clicks are no longer recorded.** The app's click write and its readers are gone, the rules
  refuse every read and write under `clicks` and every update of a link, and rows already written
  go with their link.
- **A link can be read by code, not listed.** Any signed-in account may `get` a link whose code
  it holds; `list` is refused.
- **A link already sent cannot be recalled.** Deleting the document does not reach the copy in
  the recipient's hands.
- **A document whose `createdAt` is not a Timestamp** never matches the retention query; only the
  cascade reaches it, on its creator's erasure.

## ADR-0038 — AI recipe-reading samples outlive account deletion by up to 30 days (2026-10-29)

Decided by Malin 2026-10-29 with the policy 1.25 wording, which says the samples are deleted after
30 days "även om du har raderat kontot".

- **Not erased at account deletion.** `llm_response_samples` rows carry `authUidHash`
  (`hashUid`, a pseudonym, not a uid) and go only through the TTL on `expireAt`
  (`RETENTION_DAYS` in `llm-sample-capture.ts`). The cascade does not reach the collection.
- **Not in the Art. 15 export.** No export section reads the collection.
- **The reset does reach it** (`reset-collection-lists.ts`).
- Writers: `ocr-recipe-image.ts` and `structure-recipe.ts` call `captureLlmSample`; the app sends
  those calls only after `ConsentService.hasConsent(ConsentPurpose.aiProcessing)`
  (`llm_service.dart`), a client-side check.

## ADR-0039 — Firestore's on-device cache is emptied only at a later cold start, and not always (2026-10-30)

Decided by Malin 2026-10-30. After an explicit sign-out, `FirestoreCacheWipe` records a request and
`FirestoreBootstrap.configure` runs `clearPersistence` at a cold start with nobody signed in. The
wipe also deletes writes never sent, so it is only requested once the signing-out user's pending
writes have reached the server, and any other sign-out or any sign-in withdraws it.

- **A second account in the same session can still read the first account's cached documents.**
  The SDK serves cached documents without asking the rules again, `terminate` would leave
  Firestore unusable until restart, and that sign-in withdraws the request, so the cache is
  emptied only after a later explicit sign-out with all writes sent and a cold start with
  nobody signed in.
- **A sign-out with no connection leaves the cache.** `waitForPendingWrites` does not finish
  offline, so the request is not made (2 s limit) rather than risk deleting unsent writes.
- **Not run on a device:** native `clearPersistence` after the settings are applied, and web with
  several tabs open (the flag then stays set for the next start).

## Learned ingredient aliases: a decided candidate outlives its voters' accounts (2026-10-31)

Decided by Malin 2026-10-31 (”1 och 2 ja”).

- **Erasure.** Tier 1 step `learned_aliases` (`cleanUserFromLearnedAliases`,
  `functions/src/account/cascade/learned-aliases.ts`) removes the uid from `userIds` on every
  candidate in `analytics/ingredients/learned_aliases` and deletes a `pending` or
  `held_for_review` candidate the user was the last voter on.
- **An `approved`, `rejected` or `revoked` candidate is kept without voters.** `approved` backs
  the alias on the ingredient; `rejected` and `revoked` stop the same wrong spelling being
  approved again. What stays is the misspelling and the correction, not who wrote it.
- **Art. 15.** Section `learned_aliases` (`functions/src/exports/erasure-residue/account-sections.ts`)
  reads the same predicate and leaves out `userIds`.
- Art. 30 record: `docs/security/correction-log-retention.md`.

## BUT-2033 — ingredient suggestions carry no age gate (2026-11-07)

Decided by Malin 2026-11-07 (decision card, "Nej, förslaget är privat").

`match /ingredient_suggestions/{suggestionId}` in `firestore.rules` has no `isAgeCompliant()`,
unlike `recipe_comments`, `cook_snaps` and the other social collections. A suggestion is read
only by its author and the admin. Revisit if a suggestion is ever shown to other users.

## SUPERSEDES four lines of the BUT-1797 "Deliberately left" list (BUT-1815, BUT-2444, 2026-11-07)

- **The second deserializer.** Retires "The second deserializer in `recipe_serialization.dart`
  is unchanged." `_deserializeSocialData` in `lib/models/realtime/recipe_serialization.dart`
  now returns `RecipeSocialData.fromJson` of the `socialData` map, so `grants` and
  `descriptionCollaborative` are read by the same code as every other path (BUT-1815 S2).
- **The token loop.** Retires "The tokens-loop collapse is still owed." The sharing paths
  build their `grants` through `RecipeShareGrants` (`applyShare`, `fromFlatShare`,
  `mergeCategoryIds`) instead of three hand-written loops (BUT-1815 S3).
- **The dead writers.** Retires "Ticket the deletion." `FirebaseRecipeRepository.addCollaborator`,
  `removeCollaborator` and `RecipeFactory.convertToCollaborative` no longer exist in `lib/`
  (BUT-1815 S1).
- **The discovery row.** Retires "A revoke does not trim `shared_content.sharedToUserIds`."
  `removeMember`, `removeGroup` and `unshareRecipe` now remove the revoked uids from the
  `shared_content` rows where `sharedByUserId` is the caller, and delete their `members/{uid}`
  documents, after the recipe save succeeds (BUT-1815 S5). A row written by another sender is
  not touched by that call.

## "Logga ut från alla enheter": three accepted gaps (BUT-2481, 2026-11-07)

Decided by Malin 2026-11-07 (card "Acceptera, notera som känd avvikelse").

- **A thief with an unlocked phone can press the button.** The server demands a Google or Apple
  sign-in from the last five minutes (and the second factor if the account has one), so the thief
  must pass a fresh provider sign-in; a phone that is already signed in to the provider may allow
  it. The owner is then locked out of her other devices until she signs in again.
- **The notice can be cleared.** `users/{uid}.sessionsRevokedAt` is written only by
  `revokeOtherSessions` and the rules refuse any client change, but the owner may delete
  `users/{uid}` and create it again, which drops the stamp. Pinned by the "KNOWN GAP" case in
  `functions/src/__tests__/session-revoked-at-rules.test.ts`. The notice is a courtesy, not the
  protection.
- **A five-minute window.** The device that pressed the button holds a custom-token session with a
  fresh `auth_time` and no `sign_in_second_factor`; for five minutes it passes the recent-login
  checks of account deletion and backup-code generation. A real sign-in, with the second factor,
  happened seconds earlier, and the session cannot chain another revoke (the callable refuses a
  `custom` token).
- Other devices keep working until their ID token expires, up to an hour; the dialog and the
  snackbar say so.

## [Legal] Kokboksprovet: photos of bought cookbooks stored in the cloud as a parser test (2026-11-07)

Decided by Malin 2026-11-07 on two decision cards: route B "Låst i molnet" (22:53) and, on
copyright, every book included with the risk accepted (23:00), plus "b men vi sparar dem lokalt
när vi är klara".

- **What is accepted.** Photographing books Malin owns and letting the parser read them for
  internal measurement rests on the text-and-data-mining exception (15 b § upphovsrättslagen),
  which does not apply where the rightholder has reserved it. Whether a printed "kopiering
  förbjuden" line is such a reservation is untested. Malin takes that residual risk for all books.
- **Where the material lives.** Photos under `corpus/` in Storage; books, page text, answer keys
  and run summaries in `corpus_books`, `corpus_pages` and `corpus_runs`. Only an admin reads
  them (`storage.rules`, `firestore.rules`; `functions/src/__tests__/corpus-rules.test.ts`),
  and only the Admin SDK writes the Firestore documents.
- **Retention.** When a book has been read and its answer keys reviewed, its photos are moved
  from the cloud to Malin's computer; the cloud keeps text and answer keys. A withdrawn book has
  its text and answer keys deleted.
- **Use.** Internal measurement and improvement only: never shown to users, never used to train
  a model, never shared or exported. The public repo, CI logs and artefacts carry ingredient and
  unit words one at a time and aggregate figures, never photos, text, recipe or book titles, or
  figures per book or per page. A move towards users needs a new legal review.

## SUPERSEDES the folder of the BUT-2414 `storage_files` line (BUT-818, 2026-11-09)

Retires: "lists the objects under `userStoragePrefix(uid)`, the folder `deleteUserStorageFiles`
empties".

- `storage_files` lists the objects under `userStoragePrefixes(uid)`: `users/{uid}/` and
  `quarantine/users/{uid}/`, the two folders `deleteUserStorageFiles` empties. A row from the
  second folder has its path prefixed `quarantine/`. The fields, the 2000-object cap and the
  `stored_file_contents` known gap are unchanged.

## BUT-2406 / BUT-2407 — the acquisition tally counts new accounts, with the channel kept on the account (2026-11-09)

### [Privacy/GDPR] SUPERSEDES the "What is kept" and "What it measures" entries of BUT-1997 for days from `SCOPE_V2_FROM`

- **What is kept.** From `SCOPE_V2_FROM` the day document carries `v: 2` and
  `scope: 'consented-new-account-channel'`; earlier days keep `v: 1` and
  `scope: 'consented-signed-in-utm'`. `runAcquisitionEligibleSnapshot` also writes
  `eligible.analyticsConsented`, a `count()` of consent documents with `purposes.analytics == true`,
  to the day document. Still no uid, hash, event id or per-user time.
- **What it measures.** `countAcquisition` counts a row only when its Auth account has a sign-in
  provider (not a guest) and was created at most `NEW_USER_WINDOW_MS` before the row's
  `firstSeenAt`. The channel reaches the row from a campaign link opened while signed out (held in
  memory until the person is registered and has consented) or, on Android, from the Google Play
  install referrer read once after analytics consent.
- **The per-user row.** It holds the allowlisted source and medium; `campaign` is written as `''`
  by the current app. Policy 1.30 names the row and its retention.
- **Accepted residuals:**
  - The create rule still admits any `campaign`, `source` and `medium` string of up to 100
    characters, so an app from before BUT-2406 or a hand-rolled client can write a raw campaign
    name; the tally never reads it.
  - `eligible.analyticsConsented` counts every account with the consent flag, guests and old
    accounts included, and a client can create consent documents under any id.
  - An existing Android account that consents after updating gets the Play referrer channel on its
    row, and the trigger then returns `not_new_user` for it.
  - Withdrawing consent does not delete the per-user row (unchanged from BUT-1997).
  - Guests and deleted accounts are skipped on every day, including days before `SCOPE_V2_FROM`.
  - The cut-over day is safe only if the functions are deployed before it.
  - The admin tab shows cells under 5 as "<5" after summing the 30-day window, and rounds the total
    to the nearest 5.


## BUT-1805 and BUT-2169 — Malin's two export decisions (2026-11-11)

- **SUPERSEDES "appears in the admin's Art. 15 export only" in the BUT-1805 entry (Malin,
  2026-11-11, decision card "Ja, men inte vem som gjorde det").** `exportAuditLogs` also
  returns, on its first page only, every `group_member_removed` row whose `metadata.targetUid`
  is the caller, as `removedFromGroups`: `{timestamp, groupId}` built field by field, never
  `userId`, `metadata.actor`, `conversationId` or the document id. Equality filters only, so no
  composite index; capped at 200 with `truncated`, and above the cap the kept rows are not chosen
  by time. A failed read returns `error_code` and the actor rows still ship.
  `firestore.rules` now refuses a client `audit_logs` create with this operation, because the
  client create limb pins only `userId` and a planted row could put a fake removal in anyone's
  export or push the real ones past the cap. The export also drops a row whose `timestamp` is
  not a Timestamp or whose `resourceType` is not `chat_groups`, and nulls a `groupId` that is not
  a valid document id. Named residual: a row a client planted before the rule is deployed, with a
  Timestamp and `chat_groups`, still shows.
  `ComplianceExportManager` puts it in the `audit_logs` section as `removed_from_groups`; a
  missing field or a failed read is reported as `error_code` with a retry note, never as an empty
  list. Its `data_minimisation` sentence (`removedFromGroupsMinimisation`) is the same bytes on
  every path (BUT-2056). The basis for withholding the admin is Art. 15(4): the admin is a third
  party, and the removed person's own data is the fact and the time. In a group with one admin
  the removed person can still infer who it was; the field is withheld, the inference is not
  prevented.
- **RESOLVED (BUT-2169, Malin, 2026-11-11, decision card "Ja, behåll som nu").** The Art. 15
  received sections keep stripping `blockHeldUserIds` and `blockHeld`, unnamed in
  `data_minimisation`. Retires "shipped and awaiting Malin's confirmation on the PR" for that
  half of the BUT-2169 known-gaps line.

## SUPERSEDES one BUT-2169 known gap for `shared_content` (BUT-2442, 2026-11-11)

Retired: "**A co-member can add someone the sharer blocked to the sharer's row.**"

The `shared_content` update rule lets only the sharer add people to `sharedToUserIds` or
remove other people from it. Anyone else may leave the list as stored or take their own uid
off it (`recipientsChangedOnlyBySelf`). A recipient whose
member row is already gone may make only that self-removal write.

## SUPERSEDES the BUT-1842 retention cap for frozen copies (BUT-2329, Malin, 2026-11-12)

Retired, for a copy a moderator has frozen: "it goes when the report is deleted, closed or
loses its owner, and at most 180 days after capture, never extended by a hold", and in the
BUT-1842 section the known gap "no preserve state that would keep a serious case's copy past
180 days".

Malin's cards 2026-11-12: "Ett år, kan förlängas", "Ja, finns kvar" (the reported person's
erasure), "Ja, men utan spår av anmälaren" (the reporter's erasure), "Ja, bygg".

- `freezeReportEvidence` (`functions/src/moderation/freeze-report-evidence.ts`, admin only,
  App Check, rate-limited) takes `freeze`, `extend` or `release` and, for the first two, a
  reason from `police`, `threat`, `legal_claim`. A freeze needs a copy with `outcome:
  captured`. It writes `frozen {reason, frozenAt, frozenBy, firstFrozenAt, until, extensions}`
  and sets `expireAt = until`: one year from now, never past three years from
  `firstFrozenAt`. Each action writes an `audit_logs` row; those expire after 180 days, so
  `frozen` on the copy is the lasting record.
- A frozen copy is kept by `onReportEvidenceLifecycle` (close, report deletion, owner
  change) and by `reopenReport`; the delete and the frozen check share a transaction. The
  reported person's uid stays on it after their erasure.
- When the reporter's uid leaves the report, or the report is deleted, a FROZEN copy loses
  `claimedCreatorIsReporter` (`REPORTER_FACTS`). An unfrozen copy keeps it while its case is
  open. This supersedes, for frozen copies, ADR-0016's "the reporter's cap wins".
- `release` deletes the copy when the BUT-1842 rules would already have deleted it (report
  gone, closed, owner changed, or 180 days past capture), and otherwise restores
  `expireAt = capture + 180 days`.
- The reset script (`reset-collection-lists.ts`) still deletes every copy, frozen or not.
- The account-deletion cascade adds one `RetainedRecord` (`resourceType:
  report_evidence`) when a frozen copy names the person, with the latest three-year cap as
  `holdUntil`; `gdprCompliant` is untouched.
- Privacy policy 1.35 names the row and the disclosure to authorities.

## SUPERSEDES the conversation roster entries (BUT-2110, Malin, 2026-11-12)

Retired:
- "The conversation roster's bootstrap branch is GONE, and so is the read fallback"
- "Account deletion erases `conversations/{id}/participants/{uid}` in TWO legs, and one leg
  alone is not enough"
- "`tryClearRoster` refuses an implausibly large roster and leaves the conversation STANDING"

No code writes, deletes, sweeps, probes or exports `conversations/{id}/participants/{uid}`.
`firestore.rules` has no block for the path, so every client read and write is denied.
`deleteMessages`, the emptied-group step of `deleteChatGroupMemberships` and
`removeChatGroupMember` delete the conversation without a roster check. butlery-prod held 0
rows (measure-production.yml, run 43131610396). Rows left in staging are test data and are
not cleaned.

## Weekly-menu lunchboxes (BUT-2486, 2026-11-24)

`WeeklyMenuPlan.lunchboxes` is written with the whole week by `FirebaseWeeklyMenuPlanRepository.save`
(`set(toFirestore)`).
- An app from before BUT-2486 parses the week without the field and its next save drops
  every lunchbox. Accepted: closed test group, no guard.
- `weekLunchboxesBounded()` in `firestore.rules` allows `lunchboxes` only as a map keyed by
  weekday names. A box's contents are not checked, the same decision as `entries`.
- `takerIds` holds roster member ids, the key space of `presenceBySlot`. Nothing removes
  another household member's id from the owner's weeks when that member erases their
  account, as for presence; the weeks are deleted with the owner's account and exported
  whole. Default taken, awaiting Malin.

## Fridge and freezer boxes (BUT-2486 part 5, 2026-11-24)

`users/{uid}/meal_boxes/{id}` holds a cooked dish kept as boxes: `count` (set by the user) and
`takes`, one key per planned lunch date naming how many boxes that lunch takes. A lunch taken
from a box is a lunchbox stored as previous-week leftovers plus `mealBoxId`,
`mealBoxLocation` and `mealBoxStoredOn`.
- The take is written by `WeeklyMenuPlanService.saveRevision` in the same batch as the week,
  only when the caller passes the week it replaced (`previous:`); the week menu's own edits
  and "Behåll min" do. A save that passes no `previous` writes no take.
- An app from before part 5 that saves the week drops those three fields and keeps a plain
  previous-week leftover, which it neither buys nor counts; the box's take for that date
  stands until the date passes and is folded into `count`.
- `withoutLunchboxesOf` keeps a lunchbox from a box when its recipe is deleted; the box keeps
  its own `recipeTitle`, and the allergen mark is "ej bedömd" without the recipe.
- The rules bound `takes` to 60 keys and do not check its entries; `count` may be absent on a
  box a take recreated. Giving a lunch back on a box the user deleted also recreates it, with
  no `count` and no `takes`; `MealBoxService` removes such a box 30 days after its `updatedAt`.
- What is left can differ from what is really in the fridge or freezer; the user corrects it
  with +/−. No server-side reconciliation.
- Part 5b (2026-11-25): the boxes stay on Firestore's queue, like the pantry (BUT-2288).
  `FirebaseMealBoxRepository`'s add, count, fold, delete, restore, date and move wait for the
  server at most 2 s (`awaitOrLeaveQueued`) and then return with the write left queued. A
  refusal after that is logged, not shown. A move is one batch, so a move refused that late
  also takes back the new box whose id was already returned to the app. No `opId`.

## BUT-2494 — allergy reminders on the shopping list (Malin, 2026-11-24)

Decided in ADR-0044 and on two cards to Malin.

- `HouseholdShoppingChoices` deliberately does not use the menu's `resolveHousehold`: no
  common-allergen floor, and a source that cannot be read (own profile not merged, a failed
  share read including `HouseholdTooLargeForSharesException`, a failed diner read)
  contributes nothing. A guessed allergen would put boxes on half the list, and the list
  carries "Påminnelser kan saknas. Läs alltid innehållet." whenever a box shows. Do not
  "harmonise" this with the menu's floor.
- A `household_allergen_shares` row counts only when `coversShoppingList` (valid consent and
  `consentVersion` in `{'v2'}`), and a diner profile only when `allergensCoverShoppingList`
  (guardian consent `v2`). The check is in the app. `firestore.rules` is unchanged: any
  household member can still read a `v1` share, because the menu needs it.
- Which reminders a user ticked away is kept in `SharedPreferences` only
  (`shopping_hint_dismissed_v1_<uid>`, row id and allergen key), never on the list, and is
  cleared at every sign-out, explicit or automatic; account deletion ends with a sign-out.
  It is not in the Art. 15 export: it is on the device, not with us.


## BUT-2490 — a group's fixed days (2026-11-24)

A group admin saves the group's fixed days through the `setGroupRecurringDayRules`
callable (`functions/src/groups/set-group-recurring-day-rules.ts`), which writes
`chat_groups/{groupId}.recurringDayRules` under the Admin SDK and nothing else on the
document.

- **The rows are checked by the callable only.** `checkRecurringDayRules`
  (`functions/src/groups/recurring-day-rules.ts`) refuses the whole list unless it holds
  at most 14 rows, each a plain object with no key outside `id, weekday, meal, kind, value,
  quick, paused`, weekday an integer 1–7, meal `lunch` or `middag`, kind `tag`,
  `proteinCategory`, `dietary` or `quick`, a non-quick kind with one of the six foods of
  `RecurringFood` under its own kind, a quick kind with an empty value and `quick: true`,
  boolean flags, `id` equal to `<weekday>-<meal>`, and no repeated `id`. It stores rows
  rebuilt from the checked fields. `firestore.rules` does not check the rows, because rules
  cannot iterate a list, and its `chat_groups` block is unchanged: the only client update
  limb is the admin rename (`name`, `updatedAt`), so a client write of `recurringDayRules`
  is refused (`chat-groups-rules.test.ts`). The same choice as every other group write: a
  callable, not a widened update rule.
- **A group with no admin left keeps its fixed days.** A departing admin is removed from
  `adminIds` with no promotion, so such a group's rules stay readable by every member and
  changeable by nobody until the group is deleted.
- **Every member can read the fixed days.** The `chat_groups` read rule is membership; the
  rows carry no author, uid or timestamp.
- **`enforceGroupMinorMembership` skips writes that change no membership.**
  `membershipUnchanged` is true when the event has a `before` and `memberIds` (element for
  element) and `memberAddedBy` are equal in `before` and `after`; the trigger then returns
  before any read. Before this, every write to a group document with members read one
  `users/{uid}` document per member (up to 100), so a rules save would have cost a read per
  member. What changes for child safety: a write that changes neither field no longer gives
  a group a second check after a failed run; `retry: true` is what re-runs a failed run.
  Awaiting the child-safety stakeholder's decision.

## Fridge and freezer boxes in the suggested week (BUT-2486 part 6, 2026-11-25)

When the week is suggested, `StockLunchFill` reads the boxes once and `StockLunchPlanner`
places one box per chosen weekday whose lunch is empty, fridge before freezer, oldest first,
skipping fridge boxes more than 5 days old on the lunch day (Malin 2026-11-25).

- **The automatic pick is stricter than a hand pick.** A hand-picked box is checked by
  `confirmManualAdd` only when its recipe resolves, and an unchecked allergen does not ask
  (`ManualAddFinding.needsConfirmation`); the calendar then marks it "Ej bedömd för
  allergier". The automatic pick places a box only when its recipe is loaded, passes
  `filterByPrefs` for allergens and for diets against the household
  (`MenuGenerator.resolveHouseholdPrefs`), and `ManualAddCheck.findingAt` at lunch finds
  nothing (contains, unchecked or disliked). If the boxes or the household cannot be read,
  no box is placed. Do not harmonise the two: the app chooses here without asking.
- **The chosen weekdays live on the device only** (`LunchboxDaysStore`, keyed by the
  account, cleared on sign-out). A new phone starts with none chosen; no cloud field and no
  policy line.


## "Vilka äter?" eater counts (meny-inkop step 3b, 2026-11-30)

`WeeklyMenuPlan.eaterCounts` holds how many eat at a day and meal, 1 to 20, stored only
when it differs from the ticked members. It is written with the whole week by
`FirebaseWeeklyMenuPlanRepository.save` (`set(toFirestore)`).
- An app from before this change parses the week without the field and its next save drops
  every count. The shopping list then scales as before, and a meal with guests is checked
  as before (household minus who is away, with the per-meal choice on). Accepted: closed
  test group, no guard.
- `firestore.rules` does not check the field, as it does not check `presenceBySlot`. The
  app drops a stored value outside 1 to 20 on read.
- SUPERSEDES, for a meal with guests, "lunch and middag follow the household minus who is
  marked away" in the BUT-2362 entry: when the count is larger than the ticked members,
  `allergenAwayIdsFor` returns nobody, so the meal is checked against the whole household.
  A count never narrows the check; a count without ticked names leaves it on the whole
  household. Guests' own allergies are not checked, and the sheet says so (default taken,
  awaiting Malin's card of 2026-11-30).
- RESOLVED 2026-11-30 — Malin chose "Hela hushållet + kort påminnelse": a meal with guests
  is checked against the whole household. Her reason: a guest's allergy is entered in the
  week's wish ("utan nötter"), which `MenuService` applies to every recipe the suggestion
  picks. The sheet's guest note (`menuEatersGuestAllergyNote`) now points there. Retires
  "default taken, awaiting Malin's card of 2026-11-30" above.

## Lunchboxes made from the week's middag (meny-inkop step 3c, 2026-11-30)

A same-week leftovers box (`Lunchbox.followsMiddag`) is rewritten by `LunchboxFollow.apply`
in the personal week's viewmodel whenever a middag is added, moved, removed or the week is
suggested: it follows its middag by entry id, and a box whose middag no longer comes before
the lunch gets the nearest `meal-prep` middag at most three days before, else the middag the
day before, else it is removed. The suggested week also fills chosen lunch days the fridge
and freezer left open with such boxes (`LeftoverLunchFill`).
- **A new source chosen after a hand edit is not allergen-gated.** The edit makes no read,
  so the household's allergens are not at hand; the box is checked as its new middag by
  `MealAllergenScope.lunchboxVerdicts` (`recipeIdIn` reads the middag on `fromDay`) and the
  calendar marks it as it marks any hand-placed lunch. Before this change the box silently
  became leftovers of whatever dish landed on its day, unmarked as a change. Accepted.
- **Leftovers the suggestion places are held to the automatic bar of part 6**:
  `StockLunchFill.isRecipeSafe` against the household read `StockLunchFill.plan` already
  made, the source middag cooked today or later, and none when that read failed. Do not
  harmonise with the hand-edit case above.
- "Rensa veckan" and its undo still touch only dishes, so after a clear a leftovers box
  points at an empty day and shows "Ej bedömd" as before; a suggestion that replaces the
  week treats a box whose day gets a new middag like "Byt rätt".

## The usual week's middag days (meny-inkop step 3d, 2026-11-30)

"Fasta dagar" holds the usual week: the days that get a middag and the days that get a
lunchbox when a week is suggested. This entry covers the middag days only; it does not
supersede the part 6 line on the lunchbox days.
- **The middag days live on the device only**, like the lunchbox days: `LunchboxDaysStore`
  under `menu_dinner_days_v1_<uid>`, nothing saved meaning every day and a saved empty list
  meaning none. `LunchboxDaysStore.clearAll` removes both prefixes, which
  `LocalUserDataRegistry.clearDrafts` calls on an explicit sign-out; an automatic sign-out
  keeps them, as it keeps the lunchbox days. No cloud field, no Art. 15 export section, no
  erasure step and no policy line. A new phone starts with every day; the fixed days for a
  kind of food (`recurringDayRules`, on the profile) do follow the account. Moving either
  set of days off the device needs a SUPERSEDES entry, the export, the erasure and a policy
  line.

## SUPERSEDES the rules clause of "Weekly-menu lunchboxes" (meny-inkop, 2026-11-30)

Retires: "`weekLunchboxesBounded()` in `firestore.rules` allows `lunchboxes` only as a map keyed
by weekday names." `weekLunchboxesBounded()` now allows 21 keys: the bare weekday (that day's
lunch) and `<day>_middag` / `<day>_ovrigt`. A box's contents are still not checked. The list is
pinned to `DayOfWeek` × `MealSlot` by `test/unit/security/week_lunchbox_keys_rules_test.dart`.
Once an app writes the suffixed keys the list cannot be narrowed: a week holding one would be
refused whole on every save.

## SUPERSEDES "one key per planned lunch date" in "Fridge and freezer boxes" (meny-inkop, 2026-11-30)

Retires: "`takes`, one key per planned lunch date naming how many boxes that lunch takes."
`MealBoxTake.between` writes one key per date naming how many boxes every box taken from that
fridge or freezer box on that date takes together, whether it stands at lunch, middag or övrigt.
- An app from before this change reads only the weekday keys of `lunchboxes`, so a week it
  saves loses every box at a middag or övrigt; the take for that date stands until the date
  passes, as for the three fields in the part 5 line.
- Moving a box (`WeeklyMenuPlanService.moveBox`) is not checked for allergens before it lands,
  at any meal; the calendar marks it afterwards through `MealAllergenScope.safeForBox`, which
  at a middag or övrigt also requires that meal's own filter to pass.

## A week-wide "utan X" keeps unlabelled recipes (Malin 2026-12-04, den smarta rutan del 1)

`MenuService._passesGlobals` lets a recipe with no `tagResult` through the week's allergen
filter (`globalAllergenAvoid`: "utan nötter", "nötallergi", or "nötfritt" in a clause with no
count or meal), unless a manual override on it says CONTAINS. A recipe with a `tagResult` must
read a trusted FREE (`_allTrustedFree`).
- A per-dish demand ("5 nötfria middagar", "varav 2 glutenfria") goes through
  `_matchesConstraint`, which needs a trusted FREE also on a recipe with no `tagResult`. The two
  differ on purpose; do not harmonise either way.
- Malin chose this on a card in the thread "Rätta allergiord som appen missar i önskemål":
  "Ta med dem" over the recommended "Ta bort dem".

## SUPERSEDES "lets a recipe with no `tagResult` through" in "A week-wide "utan X" keeps unlabelled recipes", for a dish with a missing part (BUT-2519, 2026-12-05)

Retires, for that dish only: "`MenuService._passesGlobals` lets a recipe with no `tagResult` through the week's allergen filter".
`_passesGlobals` refuses a recipe whose `RecipeCore.embeddedParts` holds a part with status
`missing` for any week-wide allergen or diet demand, with or without a `tagResult`. Every other
unlabelled recipe still passes as before.
- An app from before this change does not know `embeddedParts`; if it re-saves such a dish the
  field is dropped and the dish is re-tagged from the rows it holds. Nothing writes `missing`
  before part 5 of `tasks/lankade-recept-plan.md`, so no stored dish is in that state yet.

## SUPERSEDES "A week-wide \"utan X\" keeps unlabelled recipes" (BUT-2794, Malin 2026-12-29)

Retires verbatim: "`MenuService._passesGlobals` lets a recipe with no `tagResult` through the
week's allergen filter (`globalAllergenAvoid`: "utan nötter", "nötallergi", or "nötfritt" in a
clause with no count or meal), unless a manual override on it says CONTAINS" and "Every other
unlabelled recipe still passes as before" in the BUT-2519 entry above.
- `MenuService._passesGlobals` now enforces `_allTrustedFree` for every week-wide allergen or
  diet demand (`globalAllergenAvoid` and `globalDietaryRequire`) regardless of whether
  `tagResult` is null. Newly imported, not-yet-tagged recipes are therefore held back unless a
  trusted manual FREE override exists, matching `_matchesConstraint`.
- **Why:** an explicit "utan nötter" wish must fail closed on unlabelled recipes so a newly
  imported recipe containing nuts cannot slip into a nut-free week before tagging completes.
  Decided by Malin 2026-12-29 (BUT-2794).

## A suggestion's step headings are accepted without being shown (BUT-2518, 2026-12-05, default taken, awaiting Malin)

- `RecipeSuggestionService.accept` writes the suggestion's `instructionSections` with its steps,
  and a suggestion without headings clears the owner's.
- `contentFields` and the suggestion view's comparison do not list `instructionSections`, so a
  suggestion that changes only step headings shows the owner no changed field, and accepting it
  changes the headings. Ingredient headings already reach the owner the same way, through
  `structuredIngredients`.

## An accepted suggestion keeps the owner's baked-in parts on the owner's own recipe (BUT-2518 del 4, 2026-12-05, default taken)

- Where the owner has their own copy, `RecipeSuggestionService.accept` writes the suggester's
  ingredient lines, steps and step headings, and leaves `embeddedParts` as the owner's recipe
  holds them.
- A part the suggester baked in arrives as plain rows with no link to an original. A ready part
  they removed keeps its record; the editor shows no part menu where no heading carries it.
- Where the suggestion is accepted on a live recipe resource, it replaces the recipe whole,
  `embeddedParts` included.

## SUPERSEDES "default taken, awaiting Malin" in "A suggestion's step headings are accepted without being shown" (BUT-2518, 2026-12-05)

- Malin chose to leave it as it is: a suggestion that changes only step headings shows the
  owner no changed field.

## A line that offers a choice reads as containing what any alternative contains (BUT-2549, 2026-12-05, default taken, awaiting Malin)

`IngredientLineParts.withAlternatives` gives the lookup a name for every alternative a line
offers ("smör eller margarin", "smör/margarin", "alt.", "alternativt", ", t.ex.", "och/eller",
and a parenthesis that starts with "eller", "alt.", "t.ex.", "ev." or "kan bytas mot"), so
`Phase1AllergenCalculator` reads CONTAINS when one of them carries the allergen, and an
alternative the registry does not know holds the line below full coverage (UNKNOWN, never FREE).
Tagging reads `core.ingredients`, not `ingredientsNormalized`, which keeps one name per line.
- The recipe is not shown as "innehåller, men går att byta"; that display is Malin's open card in
  the thread "Intervjua om allergitaggning att lita på". Until she answers, the plain CONTAINS
  stands, as the coordinator's brief set it.
- Stored `tagResult`s are not re-computed by this change; `kTagGeneratorVersion` is unchanged.

## SUPERSEDES "Stored `tagResult`s are not re-computed" in the BUT-2549 entry (Malin 2026-12-05)

`kTagGeneratorVersion` is `2.4.2`. Every stored `tagResult` with an older version needs
retagging, so its FREE reads UNKNOWN until the phone retags the recipe. Retires: "Stored
`tagResult`s are not re-computed by this change; `kTagGeneratorVersion` is unchanged."

## A shopping row's dishes: names every member reads, bounds in the app only, kept after erasure (BUT-2485, 2026-12-06)

- A row the week menu writes carries `origins`: recipe id, recipe name, day, meal, amount and
  unit per dish. "Gör om till delad lista" copies the rows into
  `unified_shared_shopping_lists/{id}.items`, and a one-off share copies the list into
  `shared_content.listData`, so every member or recipient reads the recipe names, a private
  recipe's included. **Malin 2026-12-06** ("Ja, visa namnet"). The name is chosen in one place,
  `ShoppingOriginParts.nameOf`.
- The bounds are applied by `ShoppingItemOrigins` when the origins are built and when they are
  read: at most 8 entries plus a count of the rest (`more`) and of the dishes (`dishes`), names
  cut at 80 UTF-16 code units, recipe ids up to 128 and units up to 24 characters, amounts
  finite from 0 to 100 000, at most 4 extra amounts; an entry outside them is dropped. Rules
  cannot iterate a list of maps, and `firestore.rules` checks no item field, so a hand-rolled
  client can write larger origins, as it can write any note today. The server's bound is
  Firestore's 1 MiB document limit. Measured 2026-12-06 by `shopping_item_origin_test.dart`:
  a shared list of 200 rows with 8 dishes each at every bound is 759 497 B, 586 697 B with
  20-character recipe ids, and 120 297 B for the same rows without dishes; on the emulator 400
  such rows are refused with `invalid-argument` (`shared-shopping-lists-rules.test.ts`, SSL99).
- Account erasure leaves `origins` on the rows of a shared list other members keep: the cascade
  anonymises `addedByUserId` and clears the names beside the uids, and leaves row content, and a
  week row carries no `addedByUserId` to find it by. A recipe name stays until the row is
  removed. Default taken, awaiting Malin.

## Household weeks: who writes (BUT-2561, 2026-12-07)

- `households/{hid}/weeks/{YYYY-Www}` is written only by an adult member: `isAgeCompliant()`,
  `!isGuest()`, membership and `isAccountAdult()`. Adult is read from `users/{uid}.birthYear` by
  the year count `verifySignupAge` uses (`request.time.year() - birthYear >= 18`), so a teen
  becomes an adult on New Year's Day of the year they turn 18, up to 11 months before the
  birthday. Without a `birthYear`, `isMinor == false` decides; with neither, the write is
  refused. The year count is a default taken, awaiting Malin's card.
- A teen member reads every week and writes none.
- Any adult member writes, a `view` member included: `memberPermissions` is not consulted,
  because everyone who joins through a group gets `view` and Malin decided 2026-12-06 that all
  adults in a household are equal.
- **SUPERSEDES the default above (2026-12-07): Malin's call** on the card "När ska en tonåring
  räknas som vuxen i hushållets vecka?", answer "Från nyåret det år hen fyller 18". The code keeps
  the year count above unchanged. Retired verbatim: "The year count is a default taken, awaiting
  Malin's card."
- Each save costs two rule `get()`s, the household and the writer's `users` document.
- `contributorUserIds` is client-written: the rules require the writer in it and that it only
  grows, so a hand-rolled client can leave out another person's uid and make it unfindable for
  erasure, as on the group's weeks (BUT-1971). `proposedBy` and `votedInBy` are forgeable by any
  adult member. `revId` is required, and it is a conflict check, not a security control.
- No block gate and no content filter or report path on dish names, as on the group's weeks.
- `variants` is refused until the health-data review of the row under the dish.

## Household weeks: leaving and erasure (BUT-2561, 2026-12-07)

SUPERSEDES, for household weeks only, "another household member's id in `takerIds` stays in the
owner's weeks after that member's erasure, as in `presenceBySlot`" in the BUT-2486 lunchboxes
entry.

- A member who leaves is taken out of `presenceBySlot`, `awayBySlot` and the lunchboxes'
  `takerIds` in every week of the household by `onHouseholdWritten`. Their `proposedBy`,
  `votedInBy` and `contributorUserIds` stay until their account is erased (BUT-1971).
- Account erasure: a household the user still belongs to is scrubbed of the uid in every week
  and every person field before the membership update; a torn-down household loses its weeks
  before the household document is deleted; a household the user left is found through
  `contributorUserIds` across the `weeks` collection group. A uid only in a role field of a week
  of a household the user left, that `onHouseholdWritten` did not remove, is not found, and the
  probe does not count it.
- Every server rewrite of a week mints a new `revId` with the old one as `baseRevId` and leaves
  `createdAt` and `updatedAt` alone, so an app holding the week from before is refused rather
  than writing the uid back. There is no BUT-1971 re-write.
- The probe counts weeks whose `contributorUserIds` still names the uid. The collection-group
  query needs the `weeks`/`contributorUserIds` field override in `firestore.indexes.json`,
  deployed before the functions.

## Household weeks: Art. 15 and the leaver (BUT-2561, 2026-12-07)

- The family export carries every week of every household the requester is a member of
  (`weeks`), read in pages of 100 and never capped. Other members' `proposedBy`, `votedInBy`,
  `presenceBySlot`, `awayBySlot` and `takerIds` are kept, as the household sees them in the app;
  `contributorUserIds` is withheld, as on the group's weeks (ADR-0021). A week of a household
  the requester left is not exported: the BUT-1971 gap. Default taken, awaiting Malin.
- **SUPERSEDES the default above (2026-12-07): Malin's call** on the card "Ska din dataexport
  visa vilka andra i hushållet som åt och var borta varje vecka?", answer "Ja, som i appen". The
  code exports the fields listed above unchanged. Retired verbatim: "Default taken, awaiting Malin."

## Household weeks: two years (BUT-2561, 2026-12-07)

- **Malin's call** on the card "Hur länge ska hushållets gamla veckor sparas?", answer "Två år".
  `purgeOldHouseholdWeeks`, called for every household by the weekly `purgeDormantFamilyData`
  pass, deletes each week whose ISO week key sorts below the week holding `now` minus 730 days.
  The cut is on the document id, never on a client-written field. A failed deletion fails the
  run (`weeksFailed`).
- A household whose only activity in 730 days is an edit to a week older than that loses its
  dormancy signal when the week is deleted, so the warning and the purge of its diner profiles
  and ratings can come earlier. Accepted: it moves only towards deleting data, and the 30-day
  grace still applies.
- An app holding a deleted week in memory can save it again, since create needs only
  `householdWeekWriteValid()`; the next pass deletes it again.
- The deletion reaches the live database; backups follow their own schedule.

## The household lives on when its group's owner erases their account (villkor 13, 2026-12-07)

SUPERSEDES the BUT-2267 teardown on the owner's erasure, retired from the `family.ts` comment:
"a household linked to the erased user's own group ends the way `onHouseholdGroupWritten` ends
it when that group is deleted — the others removed, their shares deleted — and the erased owner
was its last member, so it is torn down." SUPERSEDES, in the BUT-2414 section, "The creator of a
group-linked household with joiners left keeps the narrow verdicts although the teardown deletes
the joiners' too (ADR-0030)": the export is unchanged, and no erasure deletes the joiners'
verdicts. SUPERSEDES the scope of "a torn-down household loses its weeks" in the BUT-2561
leaving-and-erasure entry: `deleteFamilyData` tears a household down only when the erased user
is its only member. Malin 2026-12-07: "Ja, äldsta vuxna medlemmen tar över", and with no adult
the household is kept without its group.

- Before tier 1, the step `household_group_handover` (`account/cascade/group-handover.ts`) takes
  each household with `createdBy` and `sourceGroupOwnerId` equal to the erased uid and another
  member. The new owner is the member who has been in the household longest (`members[].addedAt`,
  missing last, a tie to the lowest uid) and who is an adult (the `ageCompliant` claim, and
  `users/{uid}.birthYear` 18 or more years back by the year count of `isAccountAdult()` in
  `firestore.rules`, else `isMinor == false`), is in the group, the household and every chat of
  the group, has an Auth account that is not disabled, no pending `account_deletion_requests`
  row, a public profile that is not hidden, `totalReports` under 5, no open report against
  them, no block either way with another household member, and no group of their own under the
  same id. At most five members are checked.
- No handover for a default group, a group that is gone or not a household, or an open report
  on the group or on a message the owner wrote in its chat; a message report whose message
  cannot be read, or more than 50 open message reports, counts as one in the chat.
- With a new owner: the erased uid leaves the chat through `stageMemberRemoval`; a minor they
  seated gets the new owner in `memberAddedBy` when `users/{minor}/friends/{newOwner}` exists,
  other seats keep the erased uid; then their own verdicts are deleted, diner profiles they
  created name the new owner, `enteredByUid` becomes "deleted" and every week is scrubbed, each
  write attempted and any failure thrown; then `handOverGroupWithDeps` runs without its system
  message. The group, its chat link and the household's weeks stay with the household.
- Otherwise, and after any failure: one transaction drops `sourceGroupId`, `sourceGroupOwnerId`,
  `households.conversationId` and `conversations/{cid}.householdId`, and sets `createdBy` to the
  chosen new owner if the cleanup began, else to the longest-standing adult, who is made admin.
  With no adult, `createdBy` is "deleted" and nobody is made admin, so no child gets the other
  children's diner profiles in the export. When the chosen owner is no longer a member, the
  unlink still runs with `createdBy` "deleted" and nobody made admin. When Auth cannot be read,
  the unlink still runs, `createdBy` stays the erased uid and nobody is made admin;
  `deleteFamilyData` then names the successor, and makes an adult one admin, once Auth answers.
  The erased uid stays a member until `family_data`. A failed cleanup or unlink, a successor Auth
  could not decide, and more than 20 such households (the first 20 are handled) put the step in
  `failedCollections`; a refused handover does not.
- `deleteFamilyData` uses the same successor for `createdBy` and for the diner profiles it
  re-homes (the household's `createdBy` when that stays a member), and makes an adult successor
  admin. Its three household steps throw on a failed write. A household still linked to the
  erased user's group loses that link and the chat link first, in a transaction of its own that
  reads no Auth.
- The residual probe counts `households.memberUserIds` and `households.createdBy` naming the uid
  (`residual-probe-family.ts`). Diner profiles and verdicts are not probed by field:
  `deleteFamilyData` finds them only through the households the uid is a member of.
- `guardianConsent.byUid` on a diner profile keeps the erased parent's uid as the record of their
  consent, and the child's allergens stay (Malin 2026-12-07 19:34).

## A link import's page text: readable by the recipe's recipients, bounded in the app only (källtext, 2026-12-09, default taken, awaiting Malin)

- A link import keeps the page text it read on the recipe as `core.sourceText`
  (`UrlImportStrategy.import` through `captureSourceText`). `firestore.rules` lets every uid in
  `socialData.memberPermissions` read the whole recipe document, and rules cannot hide one
  field, so the people the owner shared that recipe with can read the page text, as they can
  already read `sourceArtefact`. Default taken, awaiting Malin.
- The owner-only keys are `RecipeCore.ownerOnlyKeys`. They are removed by
  `RecipeSerialization.toMenuDish` (shared, live and voting menus), `toSharedJson`
  (`shareMenuWithFriends` into `shared_content`) and the realtime `serializeRecipe` (live recipes
  and edit suggestions); `SharedRecipe.createImportRecipe` clears the field, and
  `RecipeFactory.newPersonalFrom` and `ownCopyOfRecipeJson` clear it for a recipe someone else
  created. The profile copy's allowlist (`PUBLIC_COPY_KEYS` in
  `functions/src/recipes/public-recipe-copy.ts`) does not name it, and it is not in
  `COPY_INPUT_FIELDS`.
- The bound lives in `captureSourceText` only: unbroken runs of 300 or more characters are
  dropped, `scrubPii` runs on at most the first 40 000 UTF-16 code units, and the result is cut
  at `kMaxSourceTextChars` (20 000) after the scrub. `firestore.rules` does not check the field,
  as it does not check `sourceArtefact.payload`, so a hand-rolled client can write more, to its
  own recipe only; the server's bound is Firestore's 1 MiB document limit.

## SUPERSEDES: a link import's page text is owner-only (källtext, ADR-0048, Malin 2026-12-09)

Retires, in the entry above and its one-liner: "is readable by everyone the owner shared that
recipe with, as `sourceArtefact` is"; "The owner-only keys are `RecipeCore.ownerOnlyKeys`. They
are removed by `RecipeSerialization.toMenuDish` (shared, live and voting menus), `toSharedJson`
(`shareMenuWithFriends` into `shared_content`) and the realtime `serializeRecipe` (live recipes
and edit suggestions)"; "`RecipeFactory.newPersonalFrom` and `ownCopyOfRecipeJson` clear it for a
recipe someone else created"; "`firestore.rules` does not check the field, as it does not check
`sourceArtefact.payload`, so a hand-rolled client can write more, to its own recipe only; the
server's bound is Firestore's 1 MiB document limit"; and "default taken, awaiting Malin".

- The page text is stored in `users/{uid}/recipe_source_texts/{recipeId}` (id = the recipe's id)
  by `RecipeSourceTextOperations.writeAfterRecipe`
  (`lib/repositories/firebase/modules/recipe_source_text_operations.dart`), called by
  `FirebaseRecipeRepository.create`, `createOnce`, `update` and `updateAtRevision` after the
  recipe's own write succeeded, unawaited. A failed or refused text write is logged and the recipe
  stays saved. A recipe that carries no text leaves a stored one as it is.
- `firestore.rules` (`recipeSourceTextWriteValid`): read and delete `isOwner(userId)`; create and
  update `isOwner(userId)` with exactly `text` and `updatedAt`, `text` a non-empty string of at
  most `kMaxSourceTextChars` UTF-16 units (`string.size()` counts UTF-16 units, measured in
  `recipe-source-texts-rules.test.ts`), `updatedAt == request.time`, and the recipe existing after
  the write. No `isAdmin()` and no collection-group rule. `source_text_rules_bound_test.dart` pins
  the rules number to `kMaxSourceTextChars`.
- `RecipeCore.toJson` and `toFirestore` do not write `sourceText`; `RecipeCore.fromJson` and
  `fromMap` do not read it. The field is set in memory by a link import and read back on request
  with `RecipeRepository.readSourceText` / `UnifiedRecipeService.readSourceText`;
  `RecipeFormState.attachStoredSourceText` shows such a text as the original without saving it.
  `RecipeFactory.newPersonalFrom` and `ownCopyOfRecipeJson` build a recipe without it, own recipe
  or not; `SharedRecipe.createImportRecipe` still sets it to null.
- The offline queue's device row is `Recipe.toDeviceJson` (`toJson` plus `sourceText`), read by the
  sender with `Recipe.fromDeviceJson`. While the row is unsent, a save over it that carries no
  text keeps the row's text (`OfflineUserStorage._withRevisionBase`). `clearUserData` deletes the
  row.
- `onRecipeDeleted` deletes the text in the `reported` and `deleted` branches, after the recipe is
  read again and found gone; `kept-for-trash`, `restored` and `no-data` leave it.
  `onTrashItemDeleted` deletes the text of the copy's `sourceId` in the `deleted` branch. A failed
  text delete is logged and the photos are still deleted. A trash copy older than
  `FRESH_COPY_WINDOW_MS` reads as `deleted`, so the text goes although that copy stays.
- Account erasure deletes the collection (`USER_SUBCOLLECTIONS`), and the account-subcollections
  section of the data export carries it as `recipe_source_texts`, read in pages under the
  `user_recipe_source_texts` cap with a `_truncated` note.
- "Ersätt" on a duplicate with an import that kept no page text saves a recipe without one, so the
  earlier recipe's text stays until the recipe is deleted.
- The owner's own client can still write `core.sourceText` on the recipe document; the rules do
  not deny the key, and recipients read it. That is the owner disclosing their own text.
- Takedown: no admin or moderator read exists. The text goes when the recipe is deleted (a
  moderator's delete with an open report runs the `reported` branch) or the account is. An
  operator removes one directly by deleting `users/{uid}/recipe_source_texts/{recipeId}` with the
  Admin SDK or the Firebase console.

## SUPERSEDES: "Ersätt" without page text deletes the stored text; the owner can delete it (källtext, ADR-0048, 2026-12-09)

Retires, in the owner-only entry above: "\"Ersätt\" on a duplicate with an import that kept no page
text saves a recipe without one, so the earlier recipe's text stays until the recipe is deleted",
and in its one-liner "a duplicate replaced by an import without page text keeps the earlier text".

- `ImportResultHandler` (`lib/views/smart_import/import_result_handler.dart`): on
  `DuplicateMergeChoice.replaceWithNew`, when the replacing recipe's `sourceText` is null or empty,
  `saveMergeAndOpen` calls `UnifiedRecipeService.deleteSourceText` on the recipe's id after
  `updateRecipe` returned true, unawaited, with an error logged. A refused save deletes nothing.
  A replacing import that carries text is written by the save itself.
  `mergeBestFields` does not delete.
- The recipe editor (`EditRecipeView`) reads the stored text through
  `UnifiedRecipeService.readSourceText` when the signed-in user's own saved recipe opens
  (`StoredSourceText.load`; not for an import template, not in suggestion mode) and shows
  `StoredSourceTextRow` while one is held. "Ta bort" opens `DestructiveConfirmationDialog`
  (`irreversible: true`); confirmed, `RecipeSourceTextOperations.delete` deletes
  `users/{uid}/recipe_source_texts/{recipeId}` and the form drops the text, its own `sourceText`
  included, so a later save of the form does not write it again. A failed read hides the row; a
  failed delete keeps the row and shows a failure with "Försök igen". The delete waits for the server at most 2 s (`awaitOrLeaveQueued`), then stays queued; a refusal after that is logged, not shown.
- A recipe write still in the device queue whose row carries the text
  (`OfflineUserStorage._withRevisionBase` keeps it on the row) writes the text again when the queue
  sends it, after either delete.

## SUPERSEDES: the owner's delete also takes the page text off the device queue (källtext, ADR-0048, 2026-12-09)

Retires, in the "Ersätt" entry above: "A recipe write still in the device queue whose row carries
the text (`OfflineUserStorage._withRevisionBase` keeps it on the row) writes the text again when
the queue sends it, after either delete.", and in its one-liner "a recipe write still waiting in
the device queue with the text on its row writes the text again when it is sent".

- `UnifiedRecipeService.deleteSourceText`, which both the editor's "Ta bort" and "Ersätt" call,
  first calls `OfflineUserStorage.clearQueuedSourceText` for the signed-in user when the queue is
  ready (`clearDeviceSourceText`, `lib/services/offline/queued_source_text.dart`): in one
  transaction it removes `RecipeSerialization.deviceSourceTextKey` from that user's device row of
  the recipe and writes nothing else, so `needsSync` and the queue entries stay. A failure there is
  logged; the method's result is still the server delete's, and the row is stripped also when that
  delete then fails.
- A write of the recipe still waiting in the queue reads the row without the text and sends none;
  an edit saved over the row afterwards has no text to keep. A "Spara som kopia" row never carried
  the text (`ownCopyOfRecipeJson` reads through `Recipe.fromJson`).
- A send that had already read the row when the delete was made, and whose recipe write the server
  answers after the delete, still writes the text: `writeAfterRecipe` is issued after that answer,
  so it reaches the server after the delete.

## SUPERSEDES: the owner's text delete also wins over a queued send (källtext, ADR-0048, 2026-12-09)

Retires, in the entry above, "when the queue is ready" and "A send that had already read the row
when the delete was made, and whose recipe write the server answers after the delete, still writes
the text".

- `UnifiedRecipeService.deleteSourceText` strips the device row whenever the device database is
  open (`OfflineService.isInitialized`), not only when the sync manager is ready.
- `RecipeSourceTextOperations` remembers, in the process, when the owner deleted each recipe's text:
  `writeAfterRecipe` writes nothing for a recipe whose text the owner deleted earlier in this process. A send that
  read the row before the delete therefore leaves no text.
- Cost: a recipe whose text the owner deleted does not take a new page text through "Ersätt" in the
  for the rest of the process (the safe direction); the memory is lost when the app closes, but
  so is the send that read the row.

## SUPERSEDES: the deleted-text list lives on the device until the server answers (källtext, ADR-0048, 2026-12-09)

Retires, in the entry above, "for the rest of the process" and the cost "a recipe whose text the
owner deleted does not take a new page text through "Ersätt" for the rest of the process".

- `DeletedSourceTextsStore` (`lib/services/offline/deleted_source_texts_store.dart`,
  shared_preferences, recipe ids per account) gets the id before the delete is issued and loses it
  when the server answers the delete, however late; `RecipeSourceTextOperations.writeAfterRecipe`
  writes nothing for an id on the list, so the list outlives a restart.
- A delete the server refuses keeps its id: that recipe takes no new page text until the list is
  cleared (sign-out, `LocalUserDataRegistry`, or reinstall).
- After the answer a new page text for the recipe ("Ersätt" with text) is stored again.
- Still possible, narrower: a send that read the device row before the strip and whose recipe write
  the server answers after it confirmed the delete writes the text; and a sign-out with an
  unanswered delete clears the list (the row on the device was already stripped).
- Also possible, unlikely: a write whose list check ran a moment before a delete started writes the
  text after it; and deleting the same recipe's text twice before the first answer lets that answer
  take the id off the list while the second delete is still unanswered.

## SUPERSEDES: an id leaves the deleted-texts list only in the process that deleted (källtext, ADR-0048, 2026-12-09)

Retires, in the entry above, "however late" and "a restart included" for the removal of an id.

- The id is taken off the list by the answer to the delete, which only the process that issued it
  sees. If the app is closed while the delete is still unanswered, Firestore sends the delete
  after the restart, but nothing notices the answer: the id stays on the list until an explicit
  sign-out, and until then no page text is written for that recipe, "Ersätt" with a new text
  included. Safe for privacy; the cost is a text that is not stored.
- Dropping such an id after a restart (reading the server's copy of the text and removing the id
  when it is gone) is not built.

## SUPERSEDES: an id left from an earlier process is dropped when the server's copy is gone (källtext, ADR-0048, 2026-12-09)

Retires, in the entry above, "the id stays on the list until an explicit sign-out" and "Dropping such
an id after a restart ... is not built".

- `RecipeSourceTextOperations.writeAfterRecipe` checks an id that was on the device from an
  earlier process (`DeletedSourceTextsStore.heldInProcess` is false) against the server's own copy
  of the text (`Source.server`): when it is gone the id is taken off the list and the write goes
  on; when it is still there, or cannot be read (offline), no text is written and the id stays.
- A recipe whose delete is still unanswered after a restart therefore takes no new text until the
  server's copy is gone and a save is made while online.

## SUPERSEDES: the server check waits for this device's own writes first (källtext, ADR-0048, 2026-12-09)

Retires, in the entry above, "checks ... against the server's own copy of the text (`Source.server`):
when it is gone the id is taken off the list": a read from the server shows this device's queued
writes on top of the server's state, so a delete still queued from the earlier process would make
the text look gone.

- `_stillDeleted` first waits for this device's pending writes (`waitForPendingWrites`, at most
  5 seconds) and only then reads the text from the server. Offline, or while a write still waits,
  the wait or the read fails and the id stays.
- After the read the list is checked again, so a delete asked for during the check keeps its id.
- The id is dropped only when no write waits and the server shows the text gone. A delete the server
  refused leaves the text there, so the id stays.
- `waitForPendingWrites` is a constructor seam; the fake Firestore has no pending writes, so the
  tests stage the wait itself and the server copy, not the SDK's queue. Nothing here has run against
  a real queued delete across a restart.

## BUT-2490 — fixed days as free text, and an allergen demand per cell (2026-12-09)

SUPERSEDES, for an app that sends `fixedDays`, the BUT-2490 entry's "refuses the whole list
unless it holds at most 14 rows, each a plain object with no key outside `id, weekday, meal,
kind, value, quick, paused` … a non-quick kind with one of the six foods of `RecurringFood`
under its own kind". That check (`checkRecurringDayRules`) still runs for a request that sends
`rules`, and stores the list in `recurringDayRules` only.

- **The shape.** `fixedDays` is a map of at most 21 cells keyed `<isoWeekday>-<meal>` (`1-7` ×
  `lunch|middag|ovrigt`). A personal cell is `{text, paused}`; a group cell is `{text, paused}`
  or `{text, paused, need}`. `text` is 1–80 characters matching
  `^[A-Za-zÅÄÖåäöÉéÜü0-9 ,.\-/]+$` with no match for `[A-Za-z0-9]\.[A-Za-z]`; `paused` is
  absent or a boolean. The same constants sit in `FixedDayText`, `recurring-day-rules.ts` and
  `firestore.rules`, held together by `group_recurring_day_rules_drift_test.dart`.
- **A group's map is checked by the callable.** `checkFixedDays(…, {group: true})` refuses the
  whole map on any bad cell and stores cells rebuilt from the checked fields, `need` sorted; the
  update sets `fixedDays` and deletes `recurringDayRules` in one `tx.update`. The log carries the
  group id and a count. `firestore.rules`' `chat_groups` block is unchanged, so a client write of
  `fixedDays` is refused like one of `recurringDayRules` (`chat-groups-rules.test.ts`).
- **A user's map is checked by `firestore.rules`** (`fixedDaysBounded`), no `get()`. An absent
  cell is checked as the valid cell `{text: 'x'}`, and a settings update re-checks `fixedDays`,
  and `savedMenuWishes`/`lastMenuWish` (BUT-2529), only when the write changes them: measured in
  the emulator, a per-key `in` test did not fit 21 full cells into the 1000-expression budget,
  and the full fixed days and the full wishes together did not fit either. A value stored before
  a check existed is therefore not re-checked by a write that leaves it alone.
- **Reading and migration.** The text is read on the phone at each generation, and a text that
  no longer reads adds no dish. The first save from a new app writes `fixedDays` and deletes
  `recurringDayRules`; an older app then shows no fixed days, and its saves go to the old field,
  which newer apps ignore. A v1 `kyckling` no longer takes duck or turkey.
- **An allergen demand per cell.** A cell may carry one ("glutenfritt") for that day and meal
  only, as `allergenFree` on its own constraint, never week-wide. It needs a trusted FREE, and
  automatic placement leaves the place empty rather than break it. A doubt, an unread allergy
  word or an untracked allergen is refused at save.
- **In a group** the label shows "Anpassad kost", never the allergen. The demand is stored as
  allergen key codes in the group's own cell (`need`: a non-empty list of unique keys from
  `ALLERGEN_KEYS`, which the drift test holds to `AllergenPreferenceOptions.allergens`), with no
  author. The callable requires `need` exactly when the text holds "anpassad kost" as whole
  words. Every member can read the codes, minors included, and every member's Art. 15 export
  carries them (`exportChatGroups`, `fixed_days`). That is the owner's decision against the
  privacy recommendation of admin-only reading (Malin, 2026-12-09); Legal confirms before
  launch.
- **Allergy words in a group's text.** The callable refuses a whole word from
  `GROUP_ALLERGEN_WORDS`, which the drift test holds to the code lexicon's allergen-free stems
  ("glutenfritt", "nötfri"). Other wording passes: "nötfritt", "utan gluten", "nötallergi", and
  any word only the Firestore lexicon knows.

## Ångra after Klart: the owner may lower their own cookCount by one (spår E, Malin 2026-12-09)

- Malin chose "change the rule, undo for real" on 2026-12-09. The stakeholder panel (Security
  Architect, Data-layer Engineer, Privacy/DPO, Software Architect, Codebase Archaeologist)
  approved with conditions.
- The recipe update rule (`users/{uid}/recipes/{id}`) accepts `core.cookCount` going from an int
  of at least 1 to that value minus one when the same write sets `core.undoneCookEventId` to the
  id of a `recipe_cook_events/{uid}/events/{eventId}` document that existed before the batch,
  carries this recipe's `recipeId`, and is gone after it (`cookCountUndoBoundToEventDelete`). The
  write may change nothing outside `core`, and in `core` only `cookCount`, `lastCookedAt`,
  `updatedAt` and `undoneCookEventId`. `lastCookedAt` may stay, be removed, or move back to a time
  not after the stored one and not in the future. The owner, `tagResult` and `showOnProfile`
  conjuncts apply as on every update.
- The id of the deleted event stays on the recipe in `core.undoneCookEventId`. It is an opaque
  document id and names no person.
- `cookCount` stays client-written and untrusted, and must not be used for safety or moderation.
  A hand-rolled client can still raise it by one per write. Unchanged by this entry (ad-hoc
  emulator write, 2026-12-09): a write whose `core` has no `cookCount` is accepted, so a
  hand-rolled client can already remove the count.
- Ångra takes back the cook event, one step of `cookCount`, and `lastCookedAt`. Family rating,
  cook details (rating mirror, note, snap id), pantry deductions and analytics are not taken back.
- Residual race: Ångra reads the event and the recipe, then writes. A cook from another device
  that lands between the read and the write keeps its count step, but its `lastCookedAt` can be
  set back to the time before the undone cook.
- Deploy `firestore.rules` before the client that sends the undo: the rules before this change
  refuse the decrement, and with it the whole batch.

## SUPERSEDES "not checked stays visible at the top" on the recipe page head (Malin 2026-12-11)

- Retires the BUT-2549/BUT-2550 "not checked stays visible at the top" behaviour of the recipe
  page head. Malin chose "Bara när något är fel"
  (cmsg_01W2hTjjYtozRHb8qudqGNLJKcuUF6TXWsoAhoSAzFJRnc) and "Ja, bara när allergen finns"
  (cmsg_01W2hTjjYtozRHb8qudqGNLJVRDjW7Sxny85qnQRbAL1UN).
- `RecipeAllergenRow` draws only "Innehåller …" for a tracked allergen whose verdict is CONTAINS,
  with the disclaimer under it, and nothing otherwise.
- "Ej kontrollerat", the degraded tagger, outdated tags, unverified ingredient data and the
  assessment are in the collapsed "Om receptet". The recipe page no longer names the unchecked
  allergens.
- The disclaimer is shown once: at the top when the red row shows, otherwise inside "Om
  receptet". With no red row and the section closed, neither it nor "Ej kontrollerat" is visible.
## SUPERSEDES "reads as containing what any alternative contains" in the BUT-2549 entry, for a household's verdict (BUT-2483, 2026-12-08)

Retires, for a household's verdict only: "`Phase1AllergenCalculator` reads CONTAINS when one of
them carries the allergen" (BUT-2549), and "`kTagGeneratorVersion` is `2.4.2`" (its SUPERSEDES
entry).
- The recipe's stored allergen and diet status is unchanged: CONTAINS when any alternative
  carries the key. `AllergenVerdict.forAllergen` and `forDietary` read it as before.
- `tagResult.lineChoices` (`LineChoices`, `lib/models/tagging/line_choices.dart`) keeps up to 10
  lines that offer their alternatives in place of one another
  (`IngredientAlternatives.choices`), each with its index in `core.ingredients`, a hash of its
  text and up to 4 alternatives, each with the allergen and diet keys it is not free of on its
  own, whether every name in it is known, and `checkPackage`. It also keeps the keys every other
  line is known free of. A line that also adds a food ("+", ", ev.", "(ev. X)") is not a choice,
  nor is one where an alternative reads as more than one food ("vetemjöl eller majsmjöl och
  smör", "ris eller pasta, 1 dl grädde").
- `AllergenVerdict.forHousehold` (`HouseholdChoiceVerdict`) reads a key `freeWithChoice`, never
  `free`, only when the recipe's own verdict is CONTAINS and not from an override, the result is
  current, no baked-in part is missing, every stored line still hashes the same, every other line
  is known free of the key, and every choice line that may carry it has a picked alternative: the
  first fully known one free of everything the household avoids. Anything else is the recipe's
  own verdict.
- A margarine pick counts as milk-free and carries `checkPackage`, so it must be shown with
  "läs förpackningen" (`kPackageCheckPolicy`, Malin 2026-12-08, "Ja, men med varning"). The
  same holds for a sulfite-free pick read as the registry row `frukt`, the row "torkad frukt"
  is looked up as (`kPackageCheckIngredients`).
- No screen reads `forHousehold` yet, so every surface still shows the plain CONTAINS.
- `kTagGeneratorVersion` is `2.4.3`. A recipe stored as `all_unknown` is now stored as
  `all_unknown@<version>` and retagged once when the version changes.


## Household weeks: who changed a dish (BUT-2561, 2026-12-08)

Hushållet del 2a. A household week stores, per dish, `changedBy` and `changedAt`, and on the
week `lastChangedBy` and `lastChangedAt`. Malin decided 2026-12-08 that the app shows "Ändrad av"
only until the week has been seen, at the latest the day after the change.

- **Who writes them.** Only `FirebaseHouseholdWeekPlanRepository.saveWithMealBoxTakes` sets them
  (`HouseholdWeekAttribution`), comparing the save with the revision it was built on: a new dish,
  or one with another recipe, day or meal, is stamped with the saver and the phone's time; any
  other dish keeps the stamp stored on that revision. When that revision is not on the device,
  no dish gets a new stamp. The week's pair is the saver on every save. `_scrubRecipe` keeps the
  stamps it reads; `startHouseholdWeek`, `onHouseholdWritten` and the erasure cascade never add
  one. A personal week and a group's week never store either pair.
- **Forgeable, so a courtesy only.** Any adult member's client can write any uid and time into
  the four fields. They decide no permission and are no audit, moderation or dispute record; the
  privacy policy says they are no proof of who did what.
- **No rules binding.** Requiring `lastChangedBy == request.auth.uid` was weighed and declined:
  `entries` is not checked element by element (the 2026-08-29 group-menu line), so the per-dish
  stamps would stay unbound and the binding would look like a guarantee it is not; it would also
  make `_scrubRecipe` stamp the week, so a recipe deletion would read as "X ändrade veckan", and it
  would refuse every save from an app of del 1, which does not write the field.
  `household-week-dart-payload-rules.test.ts` sends a forged `changedBy` and `lastChangedBy` and
  shows the rules accept it.
- **Phone clock.** `changedAt` and `lastChangedAt` are the saving phone's time:
  `serverTimestamp()` cannot be written inside a list element. The Art. 15 export renders them
  in UTC with a note (`weeks_note`) that they are the phone's clock.
- **Every stamped uid is a contributor.** The save drops a dish stamp naming anyone outside the
  `contributorUserIds` it writes, rather than adding that uid to a list that only grows and is
  capped at 200, so account erasure finds every week naming a person through that list.

## Household weeks: how long a change stamp is kept (BUT-2561, 2026-12-08)

- A dish's stamp is removed by the first save of the week after it is two days old, by the
  saving phone's clock; a week nobody saves keeps it until the week is deleted (two years).
- The week's `lastChangedBy` and `lastChangedAt` are overwritten by every save and otherwise stay
  with the week until it is deleted.
- A member who leaves loses their stamps, dish and week, in every week of the household in the
  same write as their role fields (`onHouseholdWritten`, newest 1000 weeks). This goes further
  than BUT-1971's "the leaver keeps their name", which is about provenance (`proposedBy`,
  `votedInBy`), not change stamps.
- Account erasure removes the uid from every stamp in the weeks of each household the person is
  in, and of each household they left that `contributorUserIds` leads to. In a household they
  left, a stamp naming them that is not in `contributorUserIds` is not found and the probe does
  not count it; only a hand-rolled client can write one, since the app's save keeps every stamped
  uid in the list.
- The Art. 15 export keeps other members' stamps as stored (Malin "Ja, som i appen", 2026-12-07);
  `docs/security/article-15-4-balancing-register.md` row 26.

## Household weeks: "seen" is per device (BUT-2561, 2026-12-08)

- Whether the user has seen another member's change is kept only on the device
  (`SeenChangesStore`, built in del 2c): entry id and change time, nothing else, cleared at
  sign-out. A change seen on one device shows as unseen on another, until the app stops showing
  it.

## Household recipe grants: recipes in the household's week (BUT-2561 del 3a, 2026-12-09)

`recipe_household_access/{ownerId}/household_recipe_grants/{recipeId}`, written only by
`onHouseholdWeekWritten`, `startHouseholdWeek`, `onHouseholdWritten`, the Monday pass
`activateHouseholdRecipeAccess`, `onRecipeDeleted` and the erasure; the recipe rule's `allow get`
reads `readerUntil`. Plan: `tasks/hushallet-del3-plan.md` (utkast 5); window: ADR-0047.

- **Who opens what.** A dish opens its recipe to the household's other members, teens included
  (Malin 2026-12-09), only when the write that added it was the owner's own: `authId` equals the
  dish's `recipeOwnerId` and `authType` is not on `isPersonAuth`'s deny list. A dish another
  member adds, a server write, and a group-week dish someone else proposed (`startHouseholdWeek`
  marks only the caller's own) open nothing. A recipe already open in the household stays open
  when any member copies the dish into another week.
- **`recipeOwnerId` is client-written and forgeable.** It never grants on its own; a forged one
  either names the writer (their own recipe) or grants nothing.
- **Window.** A week opens its recipes until the day after it ends; a week more than eight weeks
  ahead is stored and opened by the Monday pass (Monday 03:00 Stockholm), not by the Sunday
  family sweep, which would open it six days late. Removing a dish from every week removes its
  readers at once.
- **A lost trigger.** If `onHouseholdWritten` fails for good, a member who left stays a reader
  until the Monday pass rechecks the grant against the household (at most a week).
- **Blocking does not reach it.** A block between two household members does not stop one
  opening the other's recipe through a grant.
- **Images.** A recipe photo's download URL, once seen, keeps working after the grant ends, as
  for every shared recipe.
- **Art. 15.** Household recipe grants (`household_recipe_grants`): the owner's export
  (`exportErasureResidue`) lists their own grants with households, weeks and basis, without the
  readers (other people's uids); a reader's export does not show the grants naming them, and the
  household weeks' export leaves out every dish's `recipeOwnerId` (BUT-2414's shape); erasure deletes the owner's grants, removes the uid as a reader and from every dish's
  `recipeOwnerId` in the households the erasure finds (BUT-2561).

## A dish's chosen alternatives on a person's own week (BUT-2483, 2026-12-09)

`WeeklyMenuPlanEntry.variants` (`EntryVariant`, `lib/models/menu/entry_variant.dart`) is stored
as a list `variants` on the week document, a row per choice with its `entryId`.
- **Who sets it.** `EntryChoiceWriter` (`lib/services/menu/entry_choice_writer.dart`) picks the
  alternative `AllergenVerdict.forHousehold` picks, on a dish that is new since the week it
  replaces or has a new recipe there, and carries no variants. The view-model runs it where it shows a
  week before saving it (`WeekEntryChoices`): `_publishThenSave`, `applyGeneratedMenu` and
  `placeOverflowInNextWeek`. What a meal avoids comes from the allergen scope already in memory
  (`WeeklyAllergenMarks.scopeFor`): no read, no AI. A dish that stood with the same recipe keeps
  its variants as they are, so "byt tillbaka" (`useOriginalLine`) holds. A week copied with
  `copyWeek` goes through the service, not these paths, and the dishes it adds get none.
- **Who reads it.** The shopping list (`MenuShoppingAggregator`, through `EntryChoices`) writes the
  chosen alternative of a recipe line that offers a choice, else the first. No allergen verdict
  reads the field: the calendar, search and filters work from the recipe. A row counts only while
  the recipe's `lineChoices` has a line at its index with the same hash, the recipe's line still
  hashes the same, and `chosen` is one of that line's alternatives.
- **Older apps.** An app from before this change parses the week without the field and its next
  save drops it; the list then writes the first alternative. No schema version, as for
  `lunchboxes` and `eaterCounts`.
- **Bounds.** `weekVariantsBounded()` in `firestore.rules` allows at most 12 rows and checks a
  row's type, its keys (`hasOnly`) and the length of `chosen`. The other fields are checked by
  `EntryVariant.fromFirestore`, which drops a row outside its bounds.
- **Other members.** `reasonKey` is the allergen or diet a choice was made for, and can be one
  only another household member avoids; `personId` can name a member (the app writes null so
  far). Both stay in the owner's weeks after that member's erasure, as `takerIds` does; the weeks
  are exported whole and deleted with the owner's account (`deleteWeeklyMenuPlans`).
- **Household weeks.** The household week's rule refuses the key, its serialisation never writes
  it and its reader drops it. Malin: a choice shows with a name in the household's week only once
  the person's allergies are shared under the consent in BUT-2494, built in the household thread.

## SUPERSEDES "`kTagGeneratorVersion` is 2.4.3" in the BUT-2483 entry of 2026-12-08 (BUT-2572, 2026-12-11)

- `kTagGeneratorVersion` is 2.4.4.
- `Phase1AllergenCalculator` turns FREE into UNKNOWN, never touching CONTAINS, when a matched
  row is a bought product of unknown make (`_unknownMakeProperties`): a bouillon, fond, sausage
  or sauce row (soy sauce and fish sauce excepted) for gluten, mjölk, laktos, soja and selleri;
  a chocolate row for gluten, mjölk, laktos and soja; a mayonnaise or remoulade row for senap.
  It goes by the row's name and id, whatever properties the row carries. Malin decided the
  bouillon, sausage and sauce half on 2026-12-07; chocolate and mayonnaise are defaults taken.
- `Phase1DietaryCalculator` turns FREE into UNKNOWN on every diet that excludes `meat` when a
  matched row is named only buljong, buljongtärning, buljongpulver, fond or sås and has no
  `meat`; and makes `kosheranpassad` CONTAINS when one matched row has `meat` and another
  `dairy`.
- Measured on facit 0d (100 recipes): allergens falsely FREE where the key says unknown 65 → 21,
  where it says contains 7 → 4. Across the 379 corpus recipes 62 recipes change, every change
  FREE → UNKNOWN or → CONTAINS.

## SUPERSEDES "No allergen verdict reads the field" in the BUT-2483 week-choices entry, and "No screen reads `forHousehold` yet" in the BUT-2483 2026-12-08 entry, for the calendar (BUT-2483 del C, 2026-12-11)

`MealAllergenScope.entryVerdicts` reads a dish's `variants` through `AllergenVerdict.forEntry`
(`HouseholdChoiceVerdict.forEntry`): an allergen the meal avoids stops marking the dish when every
choice line that may carry it has a stored row for that line as written now (same index and hash)
naming a fully known alternative that does not carry it, the recipe's own verdict is the tagger's
CONTAINS, and the rest of the recipe is known free of it. Every other allergen is judged as before.
Search, filters, the recipe view, menu generation and lunchbox verdicts (a box that follows a middag
included) still read the recipe without choices.

## SUPERSEDES "menu generation … still read the recipe without choices" in the BUT-2483 del C calendar entry (BUT-2483 del C D2, 2026-12-11)

- The suggested week (`MenuGenerator.generateMenuFromPrompt` with `admitByChoice`, which only the
  placement flow sets, from `WeeklyMenuPlanViewModel.acceptsChoiceAdmission`: the person's own
  week, the per-meal choice off, the allergen scope loaded, and a `MenuWeekScope`) admits a recipe
  the strict allergen pass refuses when its tracked allergens read `freeWithChoice`
  (`MenuPoolPrefs.admittedByChoice`), and a week wish's `globalAllergenAvoid` admits one when one
  `forHousehold` call over the household's allergens and the wish reads `freeWithChoice` for every
  wish allergen not trusted free and `contains` for none (`MenuService._wishFreeWithChoice`).
  Diets, a per-dish demand ("5 nötfria middagar") and untagged recipes are judged as before.
- `WeeklyMenuPlanViewModel.applyGeneratedMenu` chooses against the meal's set and the wish, then
  keeps such a dish only where `WeekEntryChoices.keepChosen` finds that the saved choice frees it at
  its own meal; otherwise (no room under the 12-row cap, no scope at placement) it is dropped, and a
  dish admitted this way never goes to the tray, so the week gets fewer dishes than were suggested.
- On a household week or with the per-meal choice on, generation admits nothing by choice. Hand
  placement and ÄNDRA do not offer admitted dishes.
- Swap, re-roll, search, filters, the recipe view and lunchbox verdicts still read the recipe
  without choices.

## SUPERSEDES "on the paths that show the week before saving it" in the BUT-2483 week-choices entry (BUT-2483 del C D3, 2026-12-11)

- The placement guide (`MenuPlacementViewModel.confirm`) sets choices on every dish placed in the
  session, by hand or by "Placera resten automatiskt", against the allergen scope it read with the
  week; it reads that scope only with the per-meal choice on, so with it off no dish gets a choice
  there.
- Putting a template on a week (`WeekTemplateViewModel.apply`) sets them against the scope its
  preview read for that week.
- "Lägg i menyn" from a recipe (`assignRecipeToTargets`), the multi-select (`bulkAssignRecipes`)
  and "Kopiera veckan" (`copyWeek`) set them against the signed-in person's own allergens and diets
  (`HouseholdService.ownMenuPreferences` of `currentUserProfile`, which is the common-allergen
  floor when the profile's settings were not read), from memory with no Firestore read
  (`OwnWeekChoices`). A copied dish gets a new choice, not the one it had on the week it was copied
  from. A meal with guests or another member's allergens can get a choice that does not free it;
  the calendar judges the dish against that meal.

## SUPERSEDES "`kTagGeneratorVersion` is 2.4.4" in the BUT-2572 entry above (BUT-2572, 2026-12-11)

- `kTagGeneratorVersion` is 2.4.5.
- `_unknownMakeProperties` also withholds FREE on mjölk and laktos for a breadcrumb row
  (ströbröd, panko) and on sulfiter for a pickled row (name contains `ättiks` or starts with
  `inlagd` or `picklad`; id contains `pickle` or `relish`). Default taken, asked for after
  the eller-val measurement.
- Facit 0d: one mjölk verdict the key calls free now reads unknown (a ströbröd line); the
  pickled rows change no facit verdict.

## SUPERSEDES "`kTagGeneratorVersion` is 2.4.5" in the entry above (BUT-2573, 2026-12-11)

- `kTagGeneratorVersion` is 2.4.6.
- `FirebaseIngredientRepository._fuzzyMatch` counts a registry name found inside the line's name
  only as that word's head (`CompoundHead.keyIsHeadOfInput`: a stem of none or at least three
  letters before it, an inflection after it, or a part word such as `pulver` or `skivor`), and the
  line's name inside a longer registry name only as that name's last word
  (`CompoundHead.inputNamesKeyHead`). With no candidate it tries the line's last word alone, unless
  a word of the line matches `CompoundHead._freeOf` ("laktosfri", "vegansk"). A row that matches
  nothing reads UNKNOWN, as any unmatched row does.
- A head match is dropped when an earlier part of the line names a registry food
  (`CompoundHead.leadingFoodForms`) whose properties, beyond the head's and the diet-neutral ones,
  are not empty, so "jordnötsglaserad kyckling" is not matched to kyckling.
- `scripts/crf/data/firebase_ingredients.json` is rebuilt from
  `docs/tagging/data/Butlery_Ingredients_INGREDIENTS.csv` by `tools/ingredient_snapshot.dart`, and
  `test/tools/ingredient_snapshot_test.dart` fails when the two differ.

- SUPERSEDES "`kTagGeneratorVersion` is 2.4.6" in the BUT-2573 entry above: it is 2.4.7; a known food after a comma on an ingredient line ("vatten, mjölk", "olja, smör, margarin") is read as a name of the line, and an alternative that holds a comma is no choice ("vatten, mjölk eller grädde" stays CONTAINS, no `lineChoices`); a piece after a comma that is no known food adds nothing (BUT-2571, Malin 2026-12-08, 2026-12-14)


## SUPERSEDES "filters, the recipe view" in the BUT-2483 del C D2 entry and in the BUT-2483 del C calendar entry (BUT-2483 del C D4–D5, 2026-12-11)

Retires "Swap, re-roll, search, filters, the recipe view and lunchbox verdicts still read the recipe
without choices" (del C D2) and "Search, filters, the recipe view, menu generation and lunchbox
verdicts (a box that follows a middag included) still read the recipe without choices" (del C
calendar) for the recipe view and the recipe list's filters.

- The recipe page (`RecipeChoiceReading`) reads the allergens and diets the person tracks on it
  (`UserService.allergenPreferences`: the profile's, or the app's defaults before a profile is
  loaded; nothing when "show on the recipe" is off or nothing is tracked). Opened from the person's
  week (`RecipeDetailRouteArgs.weekVariants` is a list: the calendar's meal sheet, the who-eats
  sheet, the övrigt list and the week's detail pane pass the dish's `variants`; the household
  recipe flow and a teen's read-only household week pass an empty list) it reads
  `AllergenVerdict.forEntry` with those variants and never the recipe's own choice lines. Opened
  anywhere else (`weekVariants` null) it reads `AllergenVerdict.forHousehold`. A page the week
  pushes, rather than shows beside itself, reads the dish's choices as they were when it opened.
- A key read `freeWithChoice` replaces its badge with a row: the key, "Fritt med {val}", and
  "Receptet säger ”{rad}”. Appen väljer {val} när någon hemma undviker {allergen}." (a diet:
  "… så att rätten blir {kost}."), followed by "Läs förpackningen." when a pick has
  `checkPackage`. Opened from the week, the ingredient line a shown choice rests on says
  "Valt för veckan: {val}". The ingredient rows' "innehåller {allergen}" hint skips an allergen
  read `freeWithChoice`.
- The recipe list (`RecipeListViewModel`, `RecipeChoiceFilter`) treats the active allergen filters
  and the status-backed diet filters as one set. A recipe passes when it is plainly free of every
  key, or when one `forHousehold` call over the set reads every key free or `freeWithChoice` and
  at least one `freeWithChoice`; its tile (list and grid) then has one line "Fritt med {val}"
  ("… och …" for more picks) and nothing about the package. The tag-backed diet filter
  (barnvänlig) and seeded recipes without a tag result are judged as before.
- The free-text search (`RecipeSearchMatcher`) still reads the recipe without choices.
## The diet `aip-vänlig` is hidden from users (BUT-2576, Malin 2026-12-11)

- Malin chose "Dölj AIP tills vidare": the registry cannot tell grains, legumes, seeds, sugar,
  cocoa or coffee, so a FREE on this diet can be a false "passar".
- `DietaryConfig.hiddenFromUsers` holds the key. The tagger still computes it and stored
  statuses still validate against `DietaryConfig.allKeys`.
- `TagResultDisplay` and `RecipeSearchMatcher` walk `DietaryConfig.userVisible`;
  `AllergenPreferenceOptions.dietary` does not offer it; `migrateLegacyDietary` drops it from a
  profile's and a household share's tracked diets on read, so it filters nothing and the next
  save writes the list without it.
- No notice to users who had it ticked (ADR-0048). If it returns, those users tick it again.

## SUPERSEDES the auth type in "Household recipe grants" (BUT-2561 del 3a, 2026-12-11)

Retires "`authType` is not on `isPersonAuth`'s deny list" in the del 3a entry. `writerUid` in
`functions/src/family/on-household-week-written.ts` refuses only `service_account`, `system`,
`unauthenticated` and `unknown`; any other type, `api_key` included, passes with a non-empty
`authId`, and the grant still needs `authId` to equal the dish's `recipeOwnerId`. Staging run
48871972539 reported an adult's own signed-in write as `api_key`.

## SUPERSEDES the recipe page head for an allergen read "free with choice" (BUT-2483 D4, 2026-12-14)

Retires, for a tracked allergen read `freeWithChoice`, "`RecipeAllergenRow` draws only
'Innehåller …' for a tracked allergen whose verdict is CONTAINS" (Malin 2026-12-11). The head
draws the allergen's "Fritt med {val}" row (`ChoiceKeyRow`) under the red row, with the
disclaimer under both, because the recipe contains that allergen unless the choice is made and
a closed "Om receptet" would otherwise hide both facts. The row is also in "Om receptet"; the
disclaimer moves there only when neither the red row nor a choice row shows. A default taken
while merging main into the redesign branch, awaiting Malin.

## Household allergen shares under consent `v3` show the member's name (samtycke-namn, Malin 2026-12-12)

Decided on three cards to Malin; DPIA addendum `docs/legal/dpia-household-allergen-sharing.md`
§9, decision 7, and R10–R12.

- New grants are written under consent `v3` only (`HouseholdAllergenShare.currentConsentVersion`).
  A share whose `consentVersion` is in `HouseholdAllergenShare.namedConsentVersions` (`{'v3'}`)
  is shown with the member's name: "Vilka äter?" names the person whose allergy a dish clashes
  with (`MealEaterAllergenReader.namedShareConsentVersions` points at the same set), and the
  shopping-list reminder names other members who shared under `v3`
  (`HouseholdShoppingChoices`, names from `ProfileDirectory.getUserProfiles`, never a uid).
- `v1` and `v2` shares keep counting as before (menu for `v1`, menu and list for `v2`) and are
  shown without a name until the member approves `v3`. The settings row offers that renewal; it
  is neutral and optional, and the old consent never stops counting on its own.
- The no-name display is enforced in the app, not in `firestore.rules`. The read rule lets every
  household member read every share in the household with its `userId`, and the document id is
  `<household>_<uid>`, so a household member's hand-rolled client could always attribute a share.
  `firestore.rules` cannot hide single fields from a reader.
- An app from before `v3` counts no `v3` share on the shopping list
  (`shoppingListConsentVersions` was `{'v2'}` there), and offers a `v3` sharer a renewal that would
  replace `v3` with `v2`. Both show less, never more. There is no version gate.
- Account holders aged 15–17 may grant `v3` themselves; no guardian consent is asked. A lawyer
  confirms before launch (DPIA R11, V10).
- Children's and guests' diner profiles, the viewer's own choices and `v1`/`v2` shares are never
  named on the shopping list.

## SUPERSEDES "a household share counts only under consent `v2`" in the BUT-2494 entry (samtycke-namn, 2026-12-12)

- `coversShoppingList` admits a share whose `consentVersion` is in
  `shoppingListConsentVersions`, which is `{'v2', 'v3'}`. Retires "`consentVersion` in `{'v2'}`" in
  the BUT-2494 long form. The rest of that entry stands.
## Shared recipe collections: an adult shares their recipes with the household (BUT-2561 del 3b, 2026-12-14)

`recipe_household_share/{ownerId}` and `recipe_household_index/{ownerId}`, written only by
`setHouseholdRecipeShare`, `syncPublicRecipe` and `onRecipeDeleted` (the marks),
`drainAggregations` (every minute), `onHouseholdWritten`, the Monday pass
`activateHouseholdRecipeAccess` and the erasure; the households' `recipeSharerIds` are
server-written. The recipe rule's second `allow get` and the index's `allow get` read the
share's `readerIds`. Plan: `tasks/hushallet-del3-plan.md` (utkast 5 and "Tillägg 14 dec").

- **Delay.** A recipe write marks the recipe on the owner's share; the minute pass writes the
  row, so an edit reaches the other adults' suggestions up to about a minute later; when the
  index must be rebuilt and the pass is short of time, the rebuild waits for a later pass. An owner
  who does not share has no share document: the mark fails with NOT_FOUND and nothing is
  written or read. A write that leaves the recipe's index row as it was marks nothing.
- **Cap.** The index holds the most recently updated recipes up to 1000, or fewer when the
  rows pass about 700 kB, and then says `truncated`. While it is truncated, a new recipe or the
  removal of one in the index rebuilds the whole index (one read per recipe). A recipe edited outside the
  row's fields is not re-ordered.
- **Teens.** Readers of a share are the adult members other than the owner (`isAccountAdult`:
  the year count, else `isMinor == false`, else not adult). A teen or a member of unknown age
  never reads a share or its index; they open a dish in the week through its grant, as in del 3a.
- **Turning off.** Weeks further ahead than the window that only the share let in lose their
  basis; dishes in weeks already inside the window stay open until each week ends. A failure of
  that step is logged and not retried. A `share` basis is passed on to a new week only while
  the owner shares. Dishes already in the week when sharing is turned on get their grant the
  next time that week is saved.
- **Other households.** The index stays while the owner shares with another household; only
  the readers change.
- **The row.** A row is the recipe's `core` with the keys in `INDEX_ROW_CORE_KEYS` only,
  including the owner's own rating, favourite flag and last cooked date, which suggestions
  read; every reader may already get the whole recipe through the share. A recipe in the
  trash leaves the index and comes back when restored.
- **A lost trigger.** If `onHouseholdWritten` fails for good, a member who left stays a reader
  of a share until the Monday pass rechecks it (at most a week). Blocking between members
  does not stop one reading the other's share.
- **Consent.** Each choice is an `audit_logs` row (`consent_granted` / `consent_revoked`,
  `resourceType: household_recipe_share`), one per user and household, holding the latest
  choice under `userIdHash`, kept under the consent retention and not removed by erasure.
- **Art. 15.** The owner's export (`exportErasureResidue`, `household_recipe_share`) lists the
  households they share with and the ids of the recipes in the index, without the readers
  (other people's uids) and without the rows; a reader's export does not show the shares
  naming them (BUT-2414's shape). Erasure stops the user sharing, deletes their share and
  index, and removes them as a reader of every other share.

## Shared recipes in the app: suggestions, the shopping list and Mitt hushåll (BUT-2561 del 3b, 2026-12-14)

- **Where they are drawn.** `MenuGenerator.includeHouseholdShared` is set on the person's own
  week generation (`MenuViewModel`), the one-day suggestion (`StrictSafePool`) and the overflow
  restore (`readHouseholdSafePool`); a group's vote suggestions (`GroupMealVoteManager`) leave
  it off. With the flag off or no household week, `HouseholdWeekScope` answers null and nothing
  is read. Nothing is shared in for a minor, or when the person has the household allergen
  filter off or no household to union (`HouseholdService.hasHousehold`).
- **Stricter than the own pool, on purpose.** `SharedHouseholdPool.admit` takes a row only when
  its `tagResult` is current (`needsRetagging` false), coverage is 1.0, no baked-in part is
  missing, and every allergen and diet the whole household tracks reads FREE through
  `MenuAllergenTrust`; `includeUnknownInMenu` does not apply. A shared dish is judged against
  the whole household even when the own pool was narrowed to who is eating, and never enters
  the per-meal scope or the choice admission.
- **Owner stamp.** An index row carries no owner; the app sets `core.createdBy` to the index
  owner, so a placed dish writes that owner as `recipeOwnerId`.
- **Shopping list.** A household-week dish whose recipe is not in the person's own cache is
  read from its owner (`fetchFriendRecipe`, one attempt per distinct dish per generation); a failed
  read leaves that dish out of the list and the rest is generated.
- **Mitt hushåll.** The switch changes the household of the week scope, shown to adults only;
  the count line reads the other sharers' indexes through the same five-minute cache and counts
  what `admit` takes.
- **Cache.** The household and each sharer's index are kept five minutes on the reading
  device (`HouseholdRecipePoolService.cacheFor`), on top of the server's minute: an owner's
  edit, a stop or a leave reaches the other adults' suggestions up to about six minutes later.
  The allergen gate still runs on every suggestion, over the cached rows.
- **Saved and sent menus.** "Spara menyn" with or without sending it to friends leaves out every
  dish the household pool handed out this session, by owner and id
  (`HouseholdRecipePoolService.handedOut`, `SharedHouseholdPool.withoutShared`); every other
  dish is kept, also one not in the person's recipes. Default taken (2026-12-14).

## SUPERSEDES "Fritt med {val}" in the BUT-2483 D4–D5 lines (Malin 2026-12-15)

The row reads "Blir {adjective} om du väljer {val}" (en "Becomes {adjective} if you choose
{val}"), the adjective from the row's allergen or diet key (`choiceAdjectiveIds`,
`choiceBecomes`); on a recipe-list tile with several keys the adjectives are joined
("Blir glutenfritt och mjölkfritt om du väljer …"). A key with no adjective reads "Väljer du
{val} går det bra", with no claim about what the recipe becomes.

## Household list and pantry (BUT-2561, BUT-2491, del 4, 2026-12-16)

`households/{hid}/lists/main` with its rows in `household_list_items`, and
`households/{hid}/household_pantry`. Plan: `tasks/hushallet-del4-plan.md` (utkast 5); panel:
ADR-0049. PR 1 holds the rules, the server steps and the callable; the app (the check-off
transaction, the pantry router, the merge row) ships in PR 2 behind the app's flag.

- **Reached through membership.** Every member reads; a member who is signed in, not a guest
  and age-compliant writes, teens included (a decision: the list and pantry are the whole
  household's). The rules read `isHouseholdMember(householdId)`, one `get()` per write;
  household membership is written only by the server (BUT-2267), so there is no invitation and
  no `memberPermissions`. This does not reopen BUT-2089: a shared shopping list still seats a
  person only through `acceptListInvitation`.
- **Firestore's queue.** List and pantry writes wait for the server at most 2 s and then stay
  queued, as the own list and pantry do (BUT-2287, BUT-2288; Malin 2026-10-10). Only two paths
  use a transaction: a check-off made online, where the phone whose transaction moved `bought`
  from false to true is the only one that fills the pantry, and the merge. Two check-offs of
  the same item made offline both fill the pantry.
- **Names and uids on the rows.** `addedByUserId` is the creator and never changes;
  `purchasedByUserId` and `lastModifiedByUserId` change only to null or the writer; a pantry
  row's `updatedBy` is the writer on every write. The display names beside them are
  client-written, bounded only in length, and may name the wrong person. A member who leaves
  keeps their names and uids on the rows until their account is erased, as on the household
  weeks (BUT-1971's shape); erasure removes each uid that names them and the name beside it,
  in households they are in and households they left, and keeps the row.
- **A summed amount.** A pantry row that two people filled, or that the merge added to, holds
  one amount and names only its last writer. It cannot be split per person, and erasure does
  not lower it.
- **Deleting.** Any member who may write may delete any list or pantry row. The list head
  `lists/main` has no client delete; it goes with the household.
- **No assignment.** `assignedToUserId` and `assignedToDisplayName` must be null on a list row.
- **Size.** The rules bound each text field and leave `origins` and `previous` as unchecked
  maps, so a row is bounded by the 1 MiB document limit; the number of rows is not bounded.
- **Two switches.** The app's flag decides whether the app shows and writes the household list
  and pantry; `firestore.rules` consults no flag, so a member's hand-rolled client can write rows
  with it off (the BUT-1693 shape). `mergeOwnPantryIntoHousehold` reads its own switch,
  `system/config.householdListEnabled`, and answers `disabled` without a change when it is not
  `true`.
- **The merge.** It moves the caller's own pantry into their active household's, one
  transaction per own row, and cannot be undone. A write to an own row while it moves is
  either carried with the row or refused as not found, never half-applied
  (`merge-own-pantry.test.ts`, emulator); a refusal the app hears after its 2 s wait is logged,
  not shown. Two members merging at once can each create a row for the same product, since each
  run matches against the household rows it read at its start; the totals are exact.
- **Art. 15.** The family section carries `household_list_items` and `household_pantry` for
  every household the requester is a current member of, paged with a truncation flag, never
  silently capped. Other members' names and uids stay as stored, as the household sees them
  in the app (Malin's 2026-12-07 call for the weeks, applied here). A household the requester
  left is not exported, as for the weeks: a default taken and put to Malin as a card;
  `docs/security/article-15-4-balancing-register.md` rows 29 and 30.
- **RESOLVED 2026-12-16 — Malin chose "Nej, som veckorna" on the decision card.**
  Retires "a default taken and put to Malin as a card" in the Art. 15 entry above; register
  row 30.
- **SUPERSEDES "Only two paths use a transaction" in the Firestore's queue entry above
  (2026-12-16, app side).** A third path uses one: Återställ in a household's pantry
  (`FirebasePantryRepository.updateFields(requireOwnLastChange: true)`) reads the row and
  writes it in a transaction, and refuses with `PantryRowChangedByOtherException` when another
  member wrote the row last or it is gone; offline it fails and the row says so.
- **The household list in the app (2026-12-16, PR 2b).** The list's listener loads the rows not
  ticked and the rows ticked in the last 14 days (`purchasedAt`), two single-field queries; an
  older ticked row stays stored and is not shown. Återställ varor, "Tar jag", rename, delete
  and sharing are not offered on it (no list document, `assignedTo*` null). A week's sync gives
  a new row the id `hh-` + a hash of week, source and ingredient, so two phones syncing the same
  week write one row; when both create it at once, the second create is refused by the rules
  (it names its own writer as creator) and only logged, and the row exists once. The sync and
  its Ångra never write `bought` or `purchasedBy*`, and take off only rows the last snapshot
  shows unticked. A personal list named "Inköpslista" is shown as "Egna saker" while the
  household list is there; its stored name is unchanged (BUT-2561, 2026-12-16).
- **The last member to send the week decides its untouched rows (2026-12-16, PR 2b, default
  taken, awaiting Malin).** A week's "till inköpslistan" or follow on the household list hands
  the reconciler every row of that week and source, so it takes off or rewrites an untouched,
  unticked row whichever member wrote it. The amounts follow the sending phone's own options
  (pantry deduction, staples). A row someone ticked or edited is kept. The plan's one list per
  home reconciles on the week, not per member; the alternative, adding only, would leave a
  replaced menu's rows on the list (BUT-2561, 2026-12-16).
- **RESOLVED 2026-12-18 — Malin ("Ja, sist skickad gäller").** The last member to send the
  week decides its untouched rows on the household list. Retires "default taken, awaiting
  Malin" in the entry above (BUT-2561).

## Household meal boxes (BUT-2561, BUT-2486, del 4 matlådor, 2026-12-18)

`households/{hid}/household_meal_boxes/{boxId}`, the household's fridge and freezer. Plan:
`tasks/hushallet-matlador-plan.md`; the panel's conditions are its "Acceptanskriterier från
panelen". PR A holds the rules, the index, the server steps, the callable and the export; the
app ships in PR B behind the app's flags.

- **Reached through membership, as the household pantry.** Every member reads; a member who is
  signed in, not a guest and age-compliant writes and deletes, teens included
  (`householdShareWriter()`, one `get()` per write). The keys and bounds are the own box's
  (`mealBoxWriteValid`) plus `updatedBy`, which every write binds to the writer: a write that
  leaves it out keeps the stored uid and passes only when that uid is the writer's own. No owner
  or `addedBy` is stored; a box is the household's.
- **No bound on how many.** The rules do not bound the number of boxes, as for the pantry.
  `mergeOwnMealBoxesIntoHousehold` refuses
  (`household-meal-boxes-too-large`) before the first move when the household's and the
  caller's boxes together are more than 300.
- **`takes` and `recipeId` are bounded, not checked.** `takes` holds at most 60 keys and its
  values are not checked; `recipeId` is a string of at most 128 characters that is not checked
  to name a recipe. This is the own box's call in the BUT-2486 part 5 line ("`takes` entries are
  bounded, not checked") applied to the household's boxes; it does not supersede that line.
- **No rate stamp.** Household box writes carry no `rateLimitWrite` stamp, as the household
  pantry's writes carry none.
- **The dish's name is read by the household.** `recipeTitle` and `recipeId` are read by every
  member, teens included, also when the recipe is private to the member who put the box in.
- **`updatedAt` is activity, not housekeeping.** A client create sets the server time; a client
  update sets the server time or leaves the stored value, so a tidy that folds past lunches need
  not move it. Erasure takes `updatedBy` off a box without touching `updatedAt`; the merge
  carries the moved box's own `updatedAt` (the later of the two when it joins a box with the
  same id), so an old box moved in does not make a dormant household look in use. The dormant
  purge reads the newest box's `updatedAt` beside the list and pantry rows, and deletes the
  boxes with them.
- **The merge.** `mergeOwnMealBoxesIntoHousehold` moves the caller's own boxes
  (`users/{uid}/meal_boxes`) into their active household's under the same id, one transaction
  per box, and cannot be undone. A box with the same id already there is joined: counts summed
  up to 99, the larger take per date, the household's name, recipe, place and date kept; above
  60 dates the oldest are dropped and only their number is logged. A box outside the rule's
  bounds stays and is counted as skipped. It has the pantry merge's server switch
  (`system/config.householdListEnabled`), App Check, and its own rate-limit bucket (10 a minute,
  50 a day). Its logs carry counts only: no uid, household id, dish name or recipe id. A write
  to an own box while it moves is carried with the box or refused as not found, never
  half-applied (`merge-own-meal-boxes.test.ts`, emulator). `mealBoxesMergedBy.{uid}` on the
  household is written by the server only, once no box is left to move and the caller is still
  a member. Own boxes written after that (an older app, another phone offline) stay own boxes:
  the daily check that would move them is deferred to a follow-up (panel condition 7).
- **Leaving and erasure.** A member who leaves keeps their `updatedBy` on the boxes until their
  account is erased; the leave trigger does not touch the boxes. Erasure (step
  `household_list_pantry`) removes `updatedBy` where it names them, in households they are in
  and households they left, and keeps the box; the residual probe counts what is left. A
  household's deletion takes its boxes.
- **Merge stamps (2026-12-18, default taken, awaiting Malin).** `pantryMergedBy.{uid}` and
  `mealBoxesMergedBy.{uid}` on `households/{hid}` hold the server time of that member's merge.
  A member who leaves loses both keys in `onHouseholdWritten`, in one update planned from a
  fresh read of the household, so a retry writes nothing and a member who has rejoined keeps
  their new key. Erasure removes both keys in the update that takes the user out of
  `memberUserIds`, so a household where that update did not run is still counted by the
  probe's `memberUserIds` leg. A household the user left before the leave trigger removed the
  keys (a pantry key from before this change, or a leave whose trigger never succeeded) keeps
  them until the household is deleted: erasure removes the keys only in households the user is
  in, and the probe has no leg for the keys, since a leg would count keys no erasure step clears.
- **Art. 15.** The family section carries `household_meal_boxes` for every household the
  requester is a current member of, at most 300 per household with `household_meal_boxes_truncated`
  when more exist. Other members' `updatedBy` stays as stored, as for the pantry. A household
  the requester left is not exported, as for the weeks and the list (Malin, "Nej, som veckorna",
  2026-12-16); `docs/security/article-15-4-balancing-register.md` rows 31 and 32.
- **Two switches.** The app's flags decide whether the app shows and writes the household's
  boxes; `firestore.rules` consults no flag, so a member's hand-rolled client can write boxes
  with them off (the BUT-1693 shape).
- **A week's takes in one batch.** A teen's household-week save with a take is refused whole,
  since the week needs an adult. An adult's save with 25 takes, and one with 499, went through
  in the Firestore emulator (`household-meal-boxes-rules.test.ts`); the limit on document reads
  in one batch has not been measured against a deployed project.

### Household list: ticked rows deleted 30 days after the tick (BUT-2561, Malin 2026-12-19)

- **Decision.** Malin chose "Ja, efter 30 dagar" (card 2026-12-19): the app loads a ticked row for
  14 days only, so after that no member can clear it, yet it keeps who added and bought it.
  `purgeBoughtHouseholdListRows` runs inside the weekly family sweep (`runHouseholdRetention`,
  `purgeDormantFamilyData`), no new scheduled job.
- **What it deletes.** Rows of `households/{hid}/lists/main/household_list_items` found by
  `purchasedAt < now − 30 days` (the ticking phone's clock, single-field index) and deleted only when
  `bought == true` and the server's `updatedAt` is also before that cut, so a phone clock that runs
  behind cannot get a fresh tick deleted. A ticked row whose `purchasedAt` is not a Timestamp is not
  found and stays until the household is deleted or dormant.
- **When.** At the first sweep that reaches the household after the 30 days; a pass that spans
  several runs (`SWEEP_DEADLINE_MS`) reaches it later. A failure is counted (`boughtRowsFailed`),
  logged and fails the run, and the other step and the pass go on.
- **Dormancy.** The dormancy signal reads the newest list row's `updatedAt`, so deleting old ticked
  rows that were a household's newest activity brings its dormancy warning forward, as for old weeks.

### Household week handed over as own weeks when it stops applying (BUT-2561 del 5a, Malin 2026-12-19)

- **Decision.** Malin chose "Hushållets rätter gäller" (card 2026-12-19): when the household week
  stops applying to a member, they keep its dishes as their own weeks, and the household's dish wins
  over an own plan for the same week written before they joined or the week was started.
- **What is copied.** `handOverHouseholdWeek` (`household-week-handover.ts`, called from
  `onHouseholdWritten`, also for a deleted household) copies this week and later weeks, at most 26,
  keeping per dish only `id, day, slot, recipeId, recipeTitle, recipeImageUrl` (`COPIED_ENTRY_KEYS`);
  no presence, away, takers, change stamps, variants or other uids. Another member's dish name and
  recipe id, a private recipe's included, become the receiver's own data, exported and erased with
  their weeks. The recipe grant is not copied, so the recipe does not open.
- **Overwrite.** An own week is replaced only when its `updatedAt` is more than 10 minutes before the
  later of the member's `addedAt` and `householdWeekStartedAt`; a missing date keeps it.
- **Not run.** During the member's erasure (`erasures_in_progress`), without `users/{uid}`, when
  another household week applies to them after the change, or when the week applies again on re-read.

### "Mitt hem" chooses the active household (BUT-2561 del 5c, 2026-12-19)

- **What is stored.** `homeHouseholdId` in `users/{uid}/settings/preferences`, read by the owner
  only; erasure deletes the settings collection and the Art. 15 export takes the whole document.
  `homeHouseholdIdOf` reads anything but a usable id as no choice.
- **Who picks by it.** `pickActiveHousehold` (functions) and `Household.pickActive` (app) take the
  home first while the person is a member of it, otherwise the ranking as before. A stale id after
  leaving or a deleted household is not cleared; it reads as no choice until the next switch or
  erasure.
- **Write path.** The app writes the field only through `setHomeHousehold` (App Check, not a guest,
  valid id, `ageCompliant`, bucket 5/min and 20/day). The same value again is answered after one read.
  One transaction re-reads the settings, the erasure marker, `users/{uid}` and the households the
  decision rests on, refuses a household that does not exist and one the caller is not in with the
  same error, and, when the household week that applied under the old choice does not under the new
  one, copies that household's weeks through `copyHouseholdWeeksInTx` with del 5a's allowlist and
  overwrite rule (`appliedSinceMs` without the time of the choice, so an own week written after
  joining is kept). Nothing is copied when the new choice has a household week of its own.
- **Not stopped.** `firestore.rules` lets the owner's client write the field (no rules change), so a
  hand-rolled client skips its own copy. A 15–17-year-old may switch and receive a copy, as in 5a.
- **Older apps.** Until 5c-ii, and later on an app from before it, the app picks by ranking while
  the server's pantry and meal-box merges and the 5a handover pick the home.
- **Cost.** The 5a handover reads the settings document once per member who may have lost the week;
  the two merge callables read it once per call; the app reads nothing new.

## Household weeks accept allergy choices without a person (H-56/H-57, 2026-12-20)

SUPERSEDES "`variants` refused" in the BUT-2561 household-weeks writer entry, and "a household
week refuses the key, and choices there wait for BUT-2494's sharing consent" in the BUT-2483
week-choices entry.

- `firestore.rules` (`householdWeekVariantsOk`, `_householdVariantRowOk`) accepts `variants` on
  `households/{hid}/weeks/{weekKey}`: a list of at most 8 rows (`kMaxHouseholdWeekVariants`), each a map with only the eight
  `EntryVariant` keys, `chosen` at most 60 characters, `personId` absent or null, and `reasonKey`
  one of the keys in `AllergenConfig.all` and `DietaryConfig.all`.
  `household_variant_reason_keys_test.dart` keeps the rule's list equal to the configs.
- Not checked in the rule: `entryId`, `lineHash`, `kind`, `ingredientIndex`, `auto`. With them,
  and with twelve rows, the week's update rule hit the 1000-expression cap in the emulator; the
  model reader drops a malformed row, so the bound is storage hygiene as on a person's own week.
  A person's own week keeps 12 rows; the app keeps at most 8 on a household week.
- Every household member reads the rows, teens included. A row names an allergen or diet, never a
  person, and stays after a member leaves or is erased; nothing on the server removes it.
- Decided: Malin 2026-12-06 (with name in the household's week), sketch approved 2026-12-19;
  DPIA `docs/legal/dpia-household-allergen-sharing.md` R13 and decision 8.

### Household week choices in the app (H-56/H-57, 2026-12-20)

SUPERSEDES "(a household week passes none)" in the BUT-2483 D4–D5 entry: the recipe page opened
from a household week's dish reads that dish's `variants`.

- The app makes a household week's choices only against its diner profiles and valid shares
  (`HouseholdChoiceSources`: one diner query and one share query, a roster read only when a share
  names someone, kept five minutes per household, read in the background so a save never waits).
  Never the common-allergen floor, the week's wish or a member's unshared own profile (H-82, Malin's
  card 2026-12-20 "Nej, bara delade allergier"). `OwnWeekChoices` never sets them there.
- No person is stored. The row "åt …" is worked out on the phone: the signed-in person's own share
  is "dig", a diner profile its name, a `v3` share the roster's display name, anything else
  "en i hushållet".
- A choice no current source explains shows no row and is removed at the next calendar save made
  while the sources are fresh (`HouseholdChoiceSnapshot.isFresh`), never on a failed or stale read,
  so a leaver's or a non-sharer's swap stays on the week until then.
- A dish saved before the sources were first read gets no choice, then or later.
- An app from before this change drops a household week's choices on save; they come back only when
  the dish changes. Pre-production (Malin 2026-12-11), no migration.
- A change to a dish's choices alone counts as a change in the conflict merge
  (`HouseholdWeekMerge.sameEntry`).

### Household week cooks (BUT-2561 del 7, 2026-12-20)

- `entries[].cookId` on `households/{hid}/weeks/{week}` names who cooks a dish: a member's uid or a
  diner profile id. The app writes it only on a household week (`WeeklyMenuPlanSerialization`, with
  the change stamps) and only an adult sets it; any adult member can set any value, so it is a
  courtesy, never a permission, audit or dispute record. `firestore.rules` does not check it,
  because `entries` is not checked per element.
- Leaving removes the leaver's uid as cook in every week of the household (`onHouseholdWritten`,
  `withoutDepartedMarksOf`); erasure does the same in the households `scrubEntries` reaches. A
  diner profile id stays with the week until the week is deleted (policy 1.55: "Ett barn som anges
  som den som lagar står kvar på rätten så länge veckan finns").
- In a household the person left, a cook mark naming them that another member set after they left
  is not found when the person is not in `contributorUserIds`, by neither erasure nor the probe,
  the same blind spot as the change stamps.
- The Art. 15 export of household weeks keeps `cookId` as stored, as it keeps the other members'
  fields (BUT-2561 export line).
- When a child cooks, the swap suggestions for that dish keep only recipes of at most 30 minutes
  (`cookQuickPool`), falling back to the whole pool when none is that quick; a teen account is not
  detected and a new week suggestion knows no cooks (H-85 DELVIS).
- Decided: Malin's card 2026-12-20 on policy text 1.55 ("Ja, som den står").

### Household dish wishes (BUT-2561 del 6, 2026-12-20)

`households/{hid}/dish_wishes/{recipeOwnerId}_{recipeId}`: dishes members wish for the
household's next week. Plan: `tasks/hushallet-del6-7-plan.md`, "Del 6 Önskningar". Part 6a holds
the rules, the indexes, the server steps and the export; the app ships in 6b. The read access a
wish of one's own recipe gives is not part of this entry.

- **Who writes.** Every member reads (`isHouseholdMember`). A member who is signed in, not a
  guest and age-compliant creates a wish and adds or removes their own heart
  (`householdShareWriter()`), teens included. `proposedBy` and the first `contributorUserIds`
  are the writer; every later write adds the writer to `contributorUserIds` and removes no one,
  so erasure finds every writer through it.
- **A child's heart is not checked against the household.** `forProfileIds` holds diner profile
  ids that an adult (`isAccountAdult`) adds or removes, at most 10 and one per write. The rules
  check that each is a string of 1 to 128 characters, not that it names a profile of this
  household, so an adult member can write any id, as with `presenceBySlot` on the weeks.
- **An adult deletes other people's wishes.** The delete rule lets an adult member delete any
  wish; anyone else may delete a wish only when its sole heart is their own (`votedInBy` is
  exactly them and `forProfileIds` is empty), which is how the last heart is taken off, since an
  update may not leave a wish without hearts. The app is to delete others' wishes only when a
  saved suggestion took them (6b).
- **No image.** The keys are `recipeId`, `recipeOwnerId`, `recipeTitle`, `proposedBy`,
  `votedInBy`, `forProfileIds`, `contributorUserIds`, `createdAt` and `updatedAt` (`hasOnly`); a
  wish shows its title.
- **At most 30 per household, after the write.** Rules cannot count documents.
  `onHouseholdDishWishCreated` (on creation only, retried) counts the household's wishes with one
  aggregate read and deletes the new wish when they are more than 30. Two wishes created at the
  same moment at the boundary can both see more than 30 and both be deleted, and a wish over the
  cap stands until the trigger has run.
- **Deleted after four weeks.** Malin chose "Ja, efter fyra veckor" (2026-12-20).
  `purgeOldHouseholdDishWishes` runs inside the weekly family sweep (`runHouseholdRetention`,
  `purgeDormantFamilyData`) and deletes the wishes whose `createdAt` is more than 28 days old;
  `createdAt` is the server's time at creation and no later write may change it. A failure is
  logged (`family-retention.dish_wishes_failed`) and counted in the sweep's log, and does not
  fail the run, unlike the weeks' and the list's steps: `purgeRunFailure` does not read it.
  Wishes are not a dormancy signal.
- **A child's profile id has no erasure path of its own.** It goes when the wish goes: when a
  saved suggestion takes the wish (6b), when its last heart is removed, at the four-week purge, or
  with the household.
- **Leaving and erasure.** Erasure (step `household_dish_wishes`, with a residual-probe leg)
  queries the collection group by `contributorUserIds` and by `recipeOwnerId`, so households the
  person is in and households they left are reached the same way. Leaving (`onHouseholdWritten`)
  does the same in that household. The person comes off `votedInBy` and `contributorUserIds`; a
  `proposedBy` naming them becomes null and the wish stays for the others, shown without a
  proposer; a wish left without hearts is deleted; every wish of their own recipe is deleted,
  whoever wished it. Each wish is rewritten in a transaction from a fresh read, and `updatedAt`
  is never written. A household week's `proposedBy` stays after a leave (H-16, BUT-1971); the
  wish's is nulled. Do not harmonise. A household's deletion takes its wishes
  (`HOUSEHOLD_SUBCOLLECTIONS`).
- **Art. 15.** The family section carries `dish_wishes` for every household the requester is a
  current member of: `recipe_title`, `recipe_id`, `proposed_by`, `voted_in_by` (other members'
  uids kept, as on the weeks), `for_profile_ids` and `created_at` in UTC, with
  `dish_wishes_truncated` above the export's cap. Left out: the document id, which carries the
  recipe owner's uid, `recipeOwnerId`, as on the weeks' dishes (BUT-2414), and
  `contributorUserIds`, as on the weeks. A household the requester left is not exported, as for
  the weeks, the list and the boxes. Leaving took the requester off its wishes and deleted the
  wishes of their recipes; a wish of their recipe written there after they left is not shown, and
  erasure deletes it. `docs/security/article-15-4-balancing-register.md` rows 33 and 34.

## SUPERSEDES "only when the owner's own write added it" in "Household recipe grants" (BUT-2561 del 6, 2026-12-20)

Retires "A dish opens its recipe to the household's other members, teens included (Malin
2026-12-09), only when the write that added it was the owner's own" in the del 3a entry, and
"a dish opens its recipe to the household's other members (teens included) only when the
owner's own write added it" in its verdict line. Policy 1.55; Malin "Ja, hela den veckan"
(2026-12-20).

- **An own wish opens the recipe.** `onHouseholdDishWishCreated`, after the cap has kept the
  wish, calls `grantFromWish` when the writer (`writerUid`, as for the weeks) is both
  `proposedBy` and `recipeOwnerId`, the id is `{owner}_{recipeId}`, the recipe exists under the
  owner and the owner is a member. It stores `byHousehold.{hid}.wishUntil`, the wish document's
  create time plus 14 days, and the household's other members, teens included, read the recipe
  until then, whether or not a week holds it. Only creation wakes the trigger, so a heart does
  not extend the time; a later wish for the same recipe in the same household replaces it with
  the later time. Deleting the wish does not shorten it.
- **The week the wished dish is cooked.** A week that takes the dish while `wishUntil` lasts
  gets the basis `wish` (`applyWeekChange`), whoever saves it, and its readers keep the recipe to
  the day after that week; a week further ahead than the window opens when the Monday pass finds
  it within the window, as a del 3a week does. A dish already in a week before the
  wish gets the basis at that week's next save while the wish lasts.
- **What stays closed.** `wish` is not in `BASIS_ORDER`, so a week the dish is copied on to does
  not inherit it. A week that takes it after `wishUntil` gets no basis from the wish.
- **Ends.** The Monday pass (`pruneEnded`) removes a passed `wishUntil` and the grant when
  nothing else is left. The owner leaving takes the household out of the grant, a reader leaving
  or being erased comes off it, and the owner's erasure deletes their grants, as in del 3a.
- **Art. 15.** The owner's `household_recipe_grants` section lists weeks per household and, in
  `wishUntilByHousehold`, the wish time per household as an ISO string in UTC.

## Dish wishes in the household suggestion (BUT-2561 del 6b, 2026-12-20)

- **When wishes are placed.** Only when an adult asks for a suggestion on a household week with
  the household allergen filter on and a household to union, as for the shared pool (del 3b). A
  wish is placed only when its recipe passes the same check as a shared-pool row
  (`SharedHouseholdPool.admit`: current tagging, coverage 1.0, every allergen and diet the
  household tracks FREE). A wish whose recipe cannot be read, fails that check, names another
  owner or is already in the week is skipped and stays. With the filter off no wish is placed.
- **Another member's recipe.** A wished recipe of another member is marked handed out
  (`HouseholdRecipePoolService.markHandedOut`), so a saved or sent menu leaves it out as it leaves
  out the pool's dishes; without the pool service, another member's recipe is never placed.
- **Deletion after the save.** Wishes whose dish still stands in the saved week are deleted after
  a household week's `saveRevision` returns (`savedHouseholdWeeks`), only those this app session
  has read or written; a queued save (`saveRevisionQueued`) deletes none. What is missed goes at
  the next suggestion, which deletes wishes whose dish stands in a saved household week from this
  week on, otherwise at 28 days. A heart added between the read and the delete goes with the wish.
- **Provenance.** The placed dish gets `proposedBy` from the wish and `votedInBy` from the account
  hearts. A cancelled run puts back the earlier suggestion with that suggestion's own placement;
  another member's recipe the cancelled run read stays marked handed out, so a later saved or
  sent menu leaves that dish out.

## SUPERSEDES the collapsed "Om receptet" on the recipe page (Malin 2026-12-20)

- Retires, in the recipe-page head entry (Malin 2026-12-11), "the assessment are in the collapsed
  "Om receptet"" and "otherwise inside "Om receptet"", and, in the BUT-2483 D4 entry (2026-12-14),
  "the disclaimer moves there only when neither the red row nor a choice row shows".
- "Om receptet" is a row that opens a sheet (`RecipeAboutSheet`, `showButlerySheet`), and the red
  row at the head opens the same sheet (`RecipeAboutScope.reveal`), on the wide layout too.
- The sheet shows the assessment first, with "Ej kontrollerat", the degraded tagger, outdated
  tags and unverified ingredient data at its top, then the description and the tags. With
  allergens hidden on recipe pages it shows only the description and the tags.
- The sheet always carries the disclaimer; the page carries it only under the head rows. With no
  head row and the sheet closed, neither the disclaimer nor "Ej kontrollerat" is visible on the
  page. The disclaimer's place is a default taken.

## SUPERSEDES "the recipe page no longer names the unchecked allergens" on the recipe page head (2026-12-21)

- Retires, in the recipe-page head entry (Malin 2026-12-11), "The recipe page no longer names the
  unchecked allergens" and "With no red row and the section closed, neither it nor "Ej
  kontrollerat" is visible", and, in the "Om receptet" sheet entry (Malin 2026-12-20), "With no
  head row and the sheet closed, neither the disclaimer nor "Ej kontrollerat" is visible on the
  page".
- Source: Malin's decision 4 of 2026-12-20 ("Ej kontrollerat" may never be hidden), relayed by the
  coordinator 2026-12-21.
- `RecipeAllergenRow` also draws a neutral row, "Ej kontrollerat: {allergener}"
  (`RecipeAllergenRow.uncheckedKey`), under the fact row: below the red row and any choice row,
  never in place of them. It names, by `allergenLabel`, each tracked allergen whose
  `AllergenVerdict.forAllergen(...).effective` is UNKNOWN (`uncheckedTrackedAllergens`), through
  the same test the sheet's "Ej kontrollerat" uses (`uncheckedAllergenKeys`, called by
  `hasUncheckedAllergens`), with the same status source (`recipeAllergenStatusOf`). It opens the
  same sheet (`RecipeAboutScope.reveal`).
- Nothing is drawn with allergens hidden on recipe pages (`showOnDetail` false) or with no tracked
  allergen.
- A degraded tagger or unverified ingredient data over a known verdict draws no row, as the sheet
  then shows no "Ej kontrollerat"; the sheet says them in their own lines. A recipe without a tag
  result whose every tracked allergen has a manual answer draws no row, while the sheet still says
  "Ej kontrollerat".
- The page carries the disclaimer once, under whichever head rows show; the sheet always carries
  it.
## Household trips (BUT-2561 del 5b, 2026-12-20)

`households/{hid}/household_away/{uid}`: a member's own trip ("Jag är bortrest"). Plan:
`tasks/hushallet-5b-plan.md`. Malin's cards: "När veckan planeras" (when the others see a
trip), "Upp till fyra veckor" (length) and "Ja, som när en vuxen kryssar ur" (a teen's trip).

- **Who reads and writes.** Every member reads every member's trip (`isHouseholdMember`), teens
  included, so a trip's dates are personal data every member of the household can read. Only
  the person writes and deletes their own: the document id must be the writer's uid, and the
  writer must be signed in, not a guest, age-compliant and a member (`householdShareWriter()`),
  teens included. No adult sets or removes another member's trip. One `get()` per write: the
  household.
- **Shape.** Keys `uid, from, to, updatedAt` and no other; `uid` equals the document id, which is
  what lets erasure find a trip by a collection-group query. `from` and `to` are calendar days
  (`^[0-9]{4}-[0-9]{2}-[0-9]{2}$`, read with `timestamp.date`, so an impossible day such as
  February 30 is refused), `to` not before `from`, at most 28 days counting both ends.
  `updatedAt` is the server's time. One trip per person and household.
- **The floor.** `from` may not lie before yesterday by the server's UTC date. It is checked on
  create and when `from` changes, not when only `to` changes, so an ongoing trip can be
  extended; the 28 days still count from the stored `from`. A phone west of UTC can see its
  today as the server's yesterday; the one day's margin covers it.
- **Never written into the week.** A trip is not written into the household week's
  `presenceBySlot` or `awayBySlot`. The app is to read trips when the trip sheet opens, at Få
  förslag and when "Vilka äter?" opens, and lay them over the week in memory. It also reads
  them once per press of "Till inköpslista" and keeps that overlay for the week's later
  follows, so the shopping list buys for a traveller's days without them (default taken,
  awaiting Malin's card "Ska inköpslistan räkna bort den som är bortrest?").
- **RESOLVED 2026-12-24 — Malin chose "Ja, räkna bort resenären" on that card.** The list
  buys for a traveller's days without them. Retires "default taken, awaiting Malin's card" in
  "Never written into the week" above.
- **Leaving, erasure, retention, deletion.** Leaving (`onHouseholdWritten`) deletes the leaver's
  trip in that household. Erasure (step `household_away`, with a residual-probe leg) queries the
  collection group by `uid` and deletes every trip it finds, in households the person is in and
  ones they left. The weekly family sweep (`runHouseholdRetention`) deletes a trip whose `to` is
  before yesterday by the Stockholm calendar; a failure is logged and counted in the sweep's log
  and does not fail the run. A household's deletion takes its trips (`HOUSEHOLD_SUBCOLLECTIONS`).
- **Art. 15.** The family section carries `household_away`, the requester's own trip (`from`,
  `to`) for each household they are a current member of, read by id, with
  `household_away_error_code` on a failed read. Other members' trips are their data, not the
  requester's, so they are not exported; this withholds none of the requester's own data. A household the requester left is not exported, as
  for the weeks, the list, the boxes and the wishes; leaving deleted the trip there.

## SUPERSEDES "lunch and middag follow the household minus who is marked away" in BUT-2362, for a trip (BUT-2561 del 5b, 2026-12-20)

Quotes what it retires, for a member with a trip: "lunch and middag follow the household minus
who is marked away (`awayBySlot`)" (BUT-2362, Malin 2026-10-10). With Malin's "Ja, som när en
vuxen kryssar ur" (2026-12-20), a member's own trip (`household_away`), a teen's included,
counts that member away for lunch and middag on its days, as an adult's untick in "Vilka äter?"
does. The trip is laid over the week in the app's memory and is never stored in `awayBySlot`.

## Scheduled runs start on a Pub/Sub message (scheduler-tick plan, 2026-12-21)

The 19 scheduled tasks, the retention and erasure runs among them (`runDueAccountDeletions`,
`purgeExpiredAuditLogs`, `purgeDormantFamilyData`, `cleanupInactiveGuests`), run as
`<task>Task` subscribers of a `sched-*` topic; their own Cloud Scheduler jobs are gone and
`schedulerTick` is each environment's one job (Malin "Ett klockjobb per miljö", 2026-12-19).
A handler takes nothing from the message, so whoever may publish to a `sched-*` topic can start
that run at any time, never steer it. `schedulerTick` publishes as `scheduler-tick@`, which
holds `roles/pubsub.publisher` on those topics only; the default functions runtime account
holds Editor, which includes publish. Only `dailyAnalytics` and `weeklyReports` claim their
day (`scheduled_task_claims`); every other task runs once per delivered message.
- "Byt e-postadress" on the e-mail confirmation reuses the account sheet (`verifyBeforeUpdateEmail`) and has no guest-list check: Firebase has no blocking function for an address change, and checking at the next sign-in could lock a user out, so an invited account can move to an address that is not invited; the gate is still checked at creation and at unverified sign-in (ADR-0034, Malin 2026-12-21 "Bygg bytet utan gästlistekontroll")

## Household weeks: "Hur gick veckan" writes (BUT-2561 del 8, 2026-12-21)

**SUPERSEDES, in "Household weeks: who writes" (BUT-2561, 2026-12-07), "A teen member reads
every week and writes none."** Retired verbatim: "A teen member reads every week and writes none."
The code does this:

- Any member who is signed in, not a guest and age-compliant, a teen included, may update a
  household week when the write changes only `review`, `cooked`, `revId`, `baseRevId` and
  `updatedAt` (`affectedKeys().hasOnly`), with a new `revId` built on the stored one. Every other
  field stays adult-only. That write's `updatedAt` must be the server's time, as the household's
  dormancy reads it. A new week is created with neither `review` nor `cooked`.
- `review` is created only by an update, as `{at, auto}` with `at == request.time` and `auto` a
  bool; it then may only gain `undone: true` and is never changed back or removed, by an adult's
  whole-week save too (`weekReviewLocked`). It names no person (Malin P1, "Nej, bara att veckan är
  klar", 2026-12-21). A person's own `weekly_menu_plans` week carries the same rule for its owner.
- Writing `undone: true` again leaves the stored map equal, so the rules see no change: a second
  Ångra is stopped by the app (the undo record on the phone that deducted is cleared) and by the
  revision check, not by the rules. Ångra is offered only on that phone, for three days (P3,
  default taken, awaiting Malin).
- `cooked` ("Lagat idag" on a household week, P4 default taken, awaiting Malin) holds at most 21
  entry ids with a time; a stored mark is never changed, it may be removed. Any member can set or
  remove any mark: a courtesy that keeps the week from being deducted twice, never a permission,
  audit or moderation record.
- The pantry deduction, the cook events and the recipe count are written in the same batch as
  `review`; the rules do not tie the pantry rows to the week, so a hand-rolled member client can
  change the household pantry as it already could (del 4).
- The cross on the card only hides it on that phone and deducts nothing; from Thursday the week is
  deducted silently as if nobody answered (Malin P2, "Bara dölja kortet", 2026-12-21). Whether the
  card was answered, hidden or undone lives on the device (`WeekReviewStore`), cleared on an
  explicit sign-out, so another phone of the same person can show the card again until it reads
  the week's `review`.
- `onHouseholdWeekWritten` returns without reading when a write changed only those five keys, so
  such a write is not the week's "next save" that gives a dish already in the week a `wish` or
  `share` basis; the next save of any other field still does.
- A week edited on a phone while its own settling is still unsent reads `review.at` as pending and
  saves the week without `review`; that save is refused and shows as a conflict ("Behåll min").
- A member who leaves gets their own copy of the household's weeks without `review` or `cooked`
  (`personalWeekCopy`), so their own week can show the card once and take from their own pantry.
- Known and not built: Ångra sets a recipe's `lastCookedAt` back to what it was before the
  settling, also past a cook made after the settling (spår E covers only the window between
  Ångra's read and its write); a silent settling the server refuses late makes Hem ask again, so
  it can be tried again at each Hem check; the phone's refused and settling marks are kept per week,
  not per account; Ångra on a pantry row that still exists writes back its name, unit and place as
  they were; the cook-count write repeats the recipe repository's own increment and decrement
  instead of calling it.

**RESOLVED 2026-12-21 — Malin:** Ångra only on the phone that deducted ("Bara på telefonen som
drog av") and "Lagat idag" marks the dish cooked on the household week, teens included ("Ja, även
när en tonåring trycker"). Retires "P3, default taken, awaiting Malin" and "P4 default taken,
awaiting Malin" in the del 8 entry above (BUT-2561 del 8).

**RESOLVED 2026-12-21 — Malin:** recipe names (`origins`) on shopping rows that others keep stay after the account is erased ("Ja, de står kvar"). Retires "that half default taken, awaiting Malin" in the BUT-2485 origins entry (BUT-2485, V-111).

### When a teen account's limits end (BUT-2600, 2026-12-21)

- `isMinor` is true through the calendar year the person turns 18 and false from the next New Year,
  because the app asks only for the birth year (Malin, card "Nyåret efter 18-årsåret"). The verdict
  is `ageVerdict` in `verify-signup-age.ts`; `releaseGrownUpMinors` re-decides stored accounts
  weekly and never touches `isSearchable`. The household-week adult count (`isAccountAdult` in
  `firestore.rules` and the app, `start-household-week.ts`) still starts at the New Year of the year
  the person turns 18 (Malin 2026-12-07). Someone whose `isMinor` is true can still opt in to
  search (BUT-1454).

### Household pantry check-off on from the start, and teens' meal votes (H-39, H-23, 2026-12-21)

- A pantry check-off fills the pantry from the start (H-39; plan for BUT-2491, Malin
  2026-12-06): `UserProfile.addsBoughtToPantry` is true unless the person turned the switch off
  (`pantryAutoAddPrompted` set and `autoAddBoughtToPantry` false). The first-check-off question is
  gone. A check-off that fills the pantry shows "Lagt i skafferiet" or "Lagt i hushållets
  skafferi" with Ångra, which unticks the row if it is still ticked and takes back what that
  check-off did: a created row is deleted, an added amount decremented, a filled amount removed
  (`PantryCheckoffReceipt`). In a household pantry the take-back runs in a transaction and refuses
  when another member wrote the row last or it is gone (`PantryRowChangedByOtherException`, shown
  as "Någon har redan ändrat skafferiet.", Malin 2026-12-21), so offline it fails, as Återställ
  does (BUT-2561 del 4 line).
- Any member of a household chat, teens included, may start and close a "Vad ska vi äta?" vote.
  Malin 2026-12-21: "jag vill bara att det som enligt lag/polcies på google/apple krävs som
  begränsningar för tonåringar faktiskt ska vara begränsningar". A teen's close locks the poll and
  writes no week, since household weeks are adult-written (BUT-2561 writer line), and says
  "Omröstningen är stängd. En vuxen lägger in vinnaren i veckan." (Malin "Nej, en vuxen lägger in
  den"). Adulthood is read from the loaded profile (`isAccountAdult`); no loaded profile counts as
  not adult.

## What an account erasure rewrites on other people's documents (BUT-2514, BUT-2527, BUT-2564, 2026-12-21)

**SUPERSEDES** "Nothing removes another household member's id from the owner's weeks when that
member erases their account, as for presence" and "Default taken, awaiting Malin" in the
weekly-menu lunchboxes entry (BUT-2486), and "as in `scrubLastEditor`" in the BUT-2214 entry's
account of a failed dish scrub.

- The step `others_weekly_menu_plans` finds a person's own weeks that name the erased user in
  `presenceBySlot`, `awayBySlot` or a lunchbox's `takerIds` with one `array-contains` query per
  weekday, meal and field, and takes the uid out of each in its own transaction with a new
  `revId`. The probe counts the same list of fields. Leaving a household does not run it.
- `variants[].personId` is not covered: it sits in a list of maps, which cannot be queried, and
  no code in the app sets it.
- An app that sends no `revId` can write the uid back from a copy it read before the erasure:
  BUT-1971's shape.
- In households the user left, `family_data` deletes their own verdicts, sets `enteredByUid` on
  verdicts they entered for others to "deleted", and hands diner profiles they created to the
  household's owner, or to nobody ("deleted") when the household is gone or its owner is no
  member. These rows are not in the Art. 15 export of a left household. A family average already
  stored on a recipe is not recomputed for a verdict deleted this way, as for a verdict deleted in
  a household the user is still in.
- The step `conversation_identity` sets `metadata.creatorId` to "deleted" and tombstones
  `lastMessage` in chats the user founded or wrote last in, left chats included. A chat message
  another phone queued offline before that, on a conversation write carrying the old `creatorId`,
  is refused.
- `chat_groups.createdBy` on a group the user founded and left goes to an admin, else a member,
  else "deleted". `chat_groups.memberAddedBy` values still name the erased user as the one who
  added a member: the minor-membership check reads them.
- A rewrite that fails is reported as a failed step. The dish-creator scrub is still logged only
  (BUT-2214), and so is a comment's `likesCount` (BUT-2112).
- A scheduled erasure counts an attempt when it starts, keeps its request until it is done, and
  gives up with the alert after three attempts, a run that threw or timed out included.
  "Radera nu" has no automatic retry; it raises the alert when a run it finished was incomplete.
### SUPERSEDES the row fields and the size figure in the BUT-2485 origins entry (V-104, 2026-12-21)

- A dish in `origins` may also carry `insteadOf`: what the recipe names first, when the dish's
  chosen alternative is another. At most 60 UTF-16 code units; a longer value is dropped and the
  dish kept. It travels with the row as the dish's name does, and holds no reason and no person.
  Retires: "recipe id, recipe name, day, meal, amount and unit per dish".
- Measured 2026-12-21 by `shopping_item_origin_test.dart`: a shared list of 200 rows with 8 dishes
  each at every bound, `insteadOf` included, is 969 097 B. Retires: "a shared list of 200 rows with
  8 dishes each at every bound is 759 497 B".

**2026-12-21 — the user's own allergy list needs a consent record (BUT-2569, Malin "Ja, bygg allt i rekommendationen").** The list in `users/{uid}/settings/preferences.allergenPreferences` is stored only together with `consentVersion` and `consentGrantedAt` in the same map. The app asks before the first choice, in onboarding and on Allergener & kost, and `FirebaseUserRepository.updateAllergenPreferences` and `completeOnboardingWithPreferences` refuse a list without the record. `firestore.rules` does not check it: only the owner reads or writes the document, so a hand-rolled client can only skip its owner's own question. A list stored without the record reads as nothing chosen (`UserAllergenPreferences.fromOwnSettings`) and filters nothing until its owner chooses again; there are no users before the test group (Malin 2026-12-21). Withdrawal deletes every household share first, since an emptied share reads as "no allergies", then the list and the record. A week's already chosen alternatives keep their `reasonKey` until the week is deleted (Malin 2026-12-21, "Ja, godkänn alla tre"). A save on Allergener & kost is a transaction that throws `AllergenConsentChangedException` when the stored consent is neither the one the edit was built on nor the one being written, so an old copy on another device cannot undo a withdrawal; it needs the server and fails offline. Two devices under the same consent still overwrite each other's list, last writer wins. The event `menu_recipes_hidden_by_household` and `allergen_count` on `onboarding_completed` are gone. Assessment: `docs/legal/dpia-own-allergens.md`.

**2026-12-21 — imported recipes keep the whole page text and may be shown on the profile (BUT-2575, Malin "Hela sidan, som i dag" and "Allt, som i dag").** Offered: storing only the recipe's part of the page, and hiding the site's picture and steps on the profile. Malin kept both as built (ADR-0048 for the text). The policy names legitimate interest as the basis for the text and how long it is kept.

## BUT-2566 — a closed report expires with its decision record (2026-12-21)

- **Malin's call, 2026-12-21, "12 månader efter beslutet".** `recordDecision` gives the closed
  report the `expireAt` of `moderation_decisions/{reportId}`, in the same transaction, and a
  Firestore TTL on `reports.expireAt` deletes it. An unchanged re-close keeps the record's date.
  `reopenReport` removes the date. The rules refuse `expireAt` from a client.
- **A misattribution report gets no date.** `onMenuDishCreatorWrite` reads it to keep a disowned
  name off the dish (BUT-2352). It stays until the reporter erases their account.
- **SUPERSEDES, for a report deleted while closed only, "It names no other type, and the scope
  is the decision rather than a first increment" (2026-09-20).** `onReportEvidenceLifecycle`
  deletes `system_events/content_report_{reportId}` with such a report. No clock was added to
  `cleanupOldSystemEvents`, and the row of an open report is left.
- **A frozen text copy (BUT-2329) outlives the report.** Who reported it and what they wrote go
  with the report.
- **A hide older than its report is no longer seen by `anotherHideStands`.** Once report A and its
  record have expired, reversing a later `profile_hidden` decision on the same person shows the
  profile again, although A's decision was never changed.
- **The first half of the ticket needed no change.** A reported group's name and description are
  already copied (BUT-1842); its member list is not, and `handOverGroup` refuses while a report on
  the group is open.

**2026-12-22 — an empty household share is not an answer (BUT-2606, Malin "Fråga om hen saknar allergier").** Offered: refusing to share an empty list, or leaving it as it was. `household_allergen_shares` has the optional bool `noAllergies`, which the app writes as `true` only after a yes to "Har du inga allergier?", asked after the consent text when the list has no allergens, before a renewal removes the old share, and from the row "Jag har inga allergier" for a member whose shared list became empty. A no shares nothing and leaves an old share as it is. Without the yes, `HouseholdService` keeps the common-allergen floor for that member and `MealEaterAllergenReader` answers `unknown`; their diets still count. An edit that adds an allergen writes `false`, so unticking it later does not revive an old yes. Consent version `v3` is unchanged: it names the purposes and who sees the list, and the question is an act of its own.
`firestore.rules` refuses `noAllergies: true` beside a listed allergen. That refuses the whole settings save when an app from before the field adds an allergen for someone who answered yes. Such an app also still reads an unanswered share as "no allergies". Both accepted: there are no users before the test group. The rules must be in production before an app that writes the field.
SUPERSEDES, in the BUT-2569 entry above, "since an emptied share reads as "no allergies"": the order (shares first) stands.

**2026-12-22 — pings are between friends (BUT-2616, default taken; the message text awaits Malin).** The group page's ping stream was refused by the rules, and sending failed on a missing index, so no ping had ever been delivered. Making it work would have opened a new way to reach strangers and children, since the create rule checked neither friendship, blocks nor age. A ping now needs `users/{to}/friends/{sender}`, which only the recipient's side can hold, and no block in either direction. Ping to a whole group (`toUserId: null`) is gone from the service and refused by the rules: no screen sent one, and anybody who knew the group id could read it. Not checked by the rules: that the two are in the group, since a group lives under its owner and a ping does not name the owner; `PingService` checks the sender. The stream asks for `toUserId == me`, so a sender does not see their own pings. The sender's delete is gone because it reset the hourly cap, and `pingSweeperTask` leaves a ping an hour after it expires for the same reason: both counts read stored pings, which used to be swept within twenty minutes. The expiry comes from the phone's clock and must lie within the next hour by the server's, so a phone more than ten minutes slow or fifty fast cannot send. The three ping pushes moved from the category `social` to `friends`: the sender's phone filters recipients by settings it may not read, so the defaults decide, and `social` is off in them, which stopped every ping push. That the recipient's own category choice is not honoured by the server for app-sent pushes is as before; the master switch and quiet hours are. A ping's text (100 characters) cannot be reported by itself; the sender's profile can be reported and blocked.

**2026-12-22 — ten friends per query (BUT-2617).** The read rules for `activity_events` and `cook_snaps` look up one friendship per author named in the query, whatever its limit and however few rows match, and Firestore allows ten document lookups per query request (firebase.google.com/docs/firestore/quotas). The emulator refuses only above twenty, so no emulator test shows it. `kFriendGatedWhereInLimit` is therefore ten. The cost is more queries for a person with many friends, each reading at most the limit. On a group's page the reader's friends are asked for, not all members: the rules let only friends read an event, and one unreadable event refuses the query. When the two sides' friend lists disagree, that activity query is refused and logged, and the others are shown; a refused cook-snap query still fails the whole read.

**2026-12-22 — who may push to whom (BUT-2616).** Both callables looked for the target in the CALLER's friend list, which the caller can write, and never read a block, so any account could push any text to any other. `mayNotify` reads the target's list and both block documents. A request the target sent still counts whatever its status, since the answer to a share request is itself a push; a request from the caller counts only while pending. Left as it was: the title and body come from the caller's app and are not filtered, so somebody who may send a friend request can push text with it until it is answered. That includes a stranger to a minor who chose to be findable. An answered request row outlives the friendship, so a former friend the target once sent a request can still push until the target blocks them. Both are narrower than before; default taken, awaiting Malin.

**2026-12-22 — a friend request is consent once (BUT-2623).** Removing a friend deletes the two friend rows and leaves the accepted request. `acceptFriendRequest` let an accepted request through and created whichever rows were missing, so the removed person could restore the friendship alone. Repairing only when exactly one row is missing was considered and refused: the recipient may write the row in their own list, and could supply that half. The function writes both rows in one transaction, so it leaves no half state to repair. It now also requires `type == "friend"`, refuses across a block either way with the same answer as a spent request, and closes the pair's other pending friend requests, which would otherwise stay valid after a removal. The app looked its request up by sender and recipient only; it now names the request itself, and a rejection or cancel touches pending friend requests only.
SUPERSEDES, in "who may push to whom (BUT-2616)" above, "A request the target sent still counts whatever its status, since the answer to a share request is itself a push" and "a former friend the target once sent a request can still push until the target blocks them": a request counts only while pending. A share request is made from a friend's activity, so the friend row covers its answer.

**2026-12-22 — RESOLVED: the text in a ping (BUT-2616).** Asked whether a ping may hold the sender's own text although a ping cannot be reported, Malin chose "Behåll texten mellan vänner". This retires "the message text awaits Malin" in "pings are between friends (BUT-2616)" above. It does not answer the default in "who may push to whom (BUT-2616)", which was not on the card.

**2026-12-22 — the owner's allergen corrections follow a shared recipe (BUT-2607, Malin "Alla rättningar").** The decision card asked "Ska dina allergirättningar följa med när ett recept delas?", and the chosen option read "Även det du markerat som fritt från något följer med, så andra ser din bedömning." `TagOverrides.splitForSharing` therefore leaves every `allergenOverrides` entry, CONTAINS, FREE and UNKNOWN, on the recipe when "Samarbete" is turned on. Sharing a personal recipe with a group makes a new recipe, and it gets the same corrections (`SocialRecipeCreationService`).
Consequence: where the owner marked an allergen as free, members see "free from" even when the tagger found the allergen, and everything that reads `AllergenVerdict.effective` for them, menu suggestions included, uses the owner's judgement. A missing baked-in part still reads UNKNOWN (`MissingPartGuard`).
A copy another user saves (`RecipeFactory.newPersonalFrom`) carries the allergen corrections, without `lastEditedBy` and `lastEditedAt`. Their judgement then decides the verdict on that user's own recipe until the user changes it.
Not covered by the card, and unchanged: diet corrections, which the app has no way to make (the tag editor offers "Allergener" only), stay with members when they say CONTAINS and are otherwise kept for the owner; added and removed tags are kept for the owner. A correction taken off while the recipe is shared does not come back when sharing stops.

**2026-12-22 — another person's "free from" counts only after a yes (BUT-2607, Malin "Först när de bekräftat").** The decision card asked "Ska ditt ”fritt från” räknas som säkert för dem du delar med?", and the chosen option read "De ser att du markerat det, men menyförslagen litar på det först när de själva tryckt ja. Kräver en ny knapp." The reason on the card: a mistake can give someone else an allergic reaction.
SUPERSEDES, in the BUT-2607 entry above, "members see "free from" even when the tagger found the allergen, and everything that reads `AllergenVerdict.effective` for them, menu suggestions included, uses the owner's judgement" and "Their judgement then decides the verdict on that user's own recipe until the user changes it". What follows a shared recipe or a copy is unchanged; what it counts for is not.
- `CorrectionTrust`, which `AllergenVerdict` asks, lets a FREE or UNKNOWN count only for a reader who made it (they own the recipe and `TagOverrides.allergenEditedAt` has a time for that allergen) or has confirmed it. With no known reader nothing but CONTAINS counts.
- For anyone else a correction can only make the verdict more cautious: CONTAINS counts, FREE leaves the app's own answer, UNKNOWN takes away a FREE and never a CONTAINS. A diet correction other than CONTAINS counts only for the recipe's owner and cannot be confirmed.
- The time says whose the correction is, and no uid is stored for it. Every copy made for another person loses it. A correction without a time therefore reads as someone else's, also on one's own recipe when it was made before this change: it is shown as "Den du fick receptet av har markerat …" and needs one confirmation. No migration, there being no users before the test group.
- A confirmation is one person's, for one recipe and one allergen, stored in `users/{uid}/settings/allergen_confirmations` as a fingerprint of the correction, its time, the ingredient lines and whether the app finds the allergen. When any of them changes the confirmation no longer counts. `settings` was already owner-only in `firestore.rules`, erased with the account and exported under `other_settings`, so none of those changed. A confirmation of a recipe that has since been deleted or unshared stays until account erasure. It is kept in Firestore's queue when offline and counts on the phone at once.
- A recipe read from another person's collection gets that person as `createdBy`, whatever the document says, so a hand-rolled client cannot make its own "free from" pass as the reader's. A dish inside a shared menu, and the recipe stored inside a share from before the snapshot was dropped, keep the `createdBy` the sharer's client wrote, which is forgeable as before (BUT-2339, BUT-2352).
- An app from before this change does not know the rule and still trusts a shared "free from".
- The household's shared recipes (BUT-2561 del 3b) and the household week follow the same rule: a dish the owner marked as free joins another adult's suggestions only when that adult has confirmed it.

**2026-12-22 — a colon heading like "Räkor:" stays a heading (BUT-2626, Malin "Nej, låt den vara rubrik").** Asked: "Ska en kolonrubrik som 'Räkor:' stå kvar som ingrediens för allergikontrollen?" In pasted text, "Räkor:" over "1 citron" and "2 msk dill" becomes the heading of those rows and no ingredient, so a food named only in the heading is not read by the allergen check. Accepted. The one-word labels BUT-1714 and BUT-2242 keep as ingredients ("Mjölk:") stand.

## BUT-2618 — a saved copy of a shared recipe keeps its photos (2026-12-22)

- **Malin's call, 2026-12-22, "Ja, de behålls"**, to "Ska en väns sparade kopia behålla bilderna
  när du raderar ditt recept?". The card said that it also applies when she deletes the account,
  and that the policy gets a sentence about it (1.63, section 8).
- When a recipe is saved as the user's own, `RecipePhotoCopier` copies the photos that lie in
  another user's `users/{uid}/recipes/` into the saver's folder. Erasing the owner's recipe or
  account deletes the owner's files and leaves the copy, text and photos. Refused: the server
  looking for copies before it deletes, since the owner's own files would then stay.
- **A moderator's delete of the original leaves the copies too.** `ReportTakedowns` removes the
  reported recipe and its trash copy; nothing looks for saved copies.
  This part was not asked on the card; it is the default taken.
- **A photo that could not be copied keeps the old link.** Offline, an error, a file over the
  upload limit or more than 20 seconds for the recipe: the recipe is saved anyway, there is no
  later attempt, and the photo disappears when the original's file is deleted.
- **A photo copied from another user never enters the saver's public profile copy**, as before. Its
  file is named `shared_*`, also when that copy is copied again, and `isOwnStorageImage` drops the
  name. A copy of the user's own photo is named `copy_*` and may be shown.
- Recipes saved before this change are not rewritten.

## SUPERSEDES "it is 2.4.7" in the BUT-2571 entry and extends the BUT-2573 one: a match that does not account for the whole name proves nothing free (BUT-2483, Malin 2026-12-21)

- `kTagGeneratorVersion` is 2.4.8.
- `MatchCertainty.unexplained` judges each registry match against the recipe line. A match that
  leaves part of the name unread ("kexchoklad" as "kex", "geisha choklad" as "choklad", "chili
  cheese" as "chili") adds what it contains, and the name counts as unmatched, as a BUT-2234 dish
  row does.
- Malin approved the correction (card "Ja, rätta märkesvarorna"). The word lists in the class are a
  default taken.
- A shopping row matched in part still gives its allergy reminder.
- The saved name (`ingredientsNormalized`) is unchanged. Tagging drops it when it was cut out of a
  describing word or a brand ("mal" from "mald spiskummin", "ris" from "Risenta müsli").
- An exact registry name keeps full verdict authority, so an entry that lacks a property still
  reads free ("blodpudding" of gluten, "potatismos" of milk).

## SUPERSEDES "`kTagGeneratorVersion` is 2.4.8" in the BUT-2483 entry above: plant drinks, "free of" claims and rows run together (BUT-2608, BUT-2612, 2026-12-22, default taken)

- `kTagGeneratorVersion` is 2.4.9.
- A row that says its food is made without what the match is made of ("vegansk mjölk", "dairy-free
  milk", "äggfri majonnäs") loses what the claim rules out and keeps the rest (`FreeOfClaim`):
  "vegansk smördeg" still contains gluten. The row is unknown, not free: the app does not know what
  the product holds instead. "Mjölk eller vegansk mjölk" is milk and unknown for the rest. An entry the registry itself names so ("vegokorv") is read as it stands. "Laktosfri" is no such word, since
  lactose-free milk still holds milk protein.
- A row in which several ingredients ran together ("1 kg potatis 2 dl mjölk 1 klick smör") is read
  piece by piece (`MergedRow`), adds what each piece contains and is never fully known.
- `FirebaseIngredientRepository` tries the longest ending of the line's name, never under two
  words, that is itself a registry name ("almond milk" in "unsweetened almond milk") before the
  fuzzy match, and the last word as an exact name before it is matched fuzzily. The registry's
  English names count as a food before the last word. Aliases that only describe ("fryst",
  "färdig", "mix") are not indexed.
- A shopping row that names a plant version beside the food still gives the food's allergy reminder.
- A row whose words are also the name of another registry food with an allergen the match lacks
  ("pannkaka", matched to the pancake mix) is unknown (`RivalName`), unless they are the match's own
  name. Kinds of meat are left out: "köttfärs" is read as beef mince and stays free of pork. So
  are sulfites: "torkad frukt" is read as fruit, with the package warning of the BUT-2483 entry.
- "or" splits a choice and "and" splits an addition, as "eller" and "och" do.
- The shopping list's own word forms (`swedish_pluralization.dart`) are not changed: saved rows and
  the server's pantry keys are built from them, so a change would split rows people already have.
- An exact registry name keeps full verdict authority, as in the entry above. A plant product whose
  registry entry lacks soy, gluten or nuts still reads free of them until the registry is corrected.

## SUPERSEDES "`kTagGeneratorVersion` is 2.4.9" in the entry above: described English rows, parentheses and brand-made foods (BUT-2483, 2026-12-22, default taken)

- `kTagGeneratorVersion` is 2.4.10.
- An English row is read without what follows its first comma, semicolon or parenthesis when every
  word there is a known English describing word ("1 egg, lightly beaten"). Any other word leaves the
  row as written, since it may be a food.
- A match found only after the comma or parenthesis, with the food before it unread, adds what it
  contains and proves nothing free ("soy sauce (low salt)" read as salt).
- A known food in a parenthesis is a food of the row ("mjöl (med mjölk)"), except
  what follows till, för, se, utan, ej or inte in that part. After a part that opens with utan,
  ej or inte the rest of the parenthesis is left out too. A row that offers a choice and holds such a
  food is no choice. This can mark an allergen the food lacks, never free it.
- Ready-made foods whose recipe the brand decides never prove these free (`_brandDecides`): miso
  (gluten), falafel, meatless mince, balls and sausage, vegan dairy, nuggets, dressings, ice cream,
  fish balls, potato gratin, mash, lasagne, shellfish stock, streusel. Tamari is not among them: it
  is read free of gluten, as it is sold in Sweden.
- The registry gained crustacean on cocktailsås, whose alias "räksås" is, and soy, crustacean,
  gluten or egg on the usual product where the row lacked it (vegofärs, nutella, biscoff, surimi,
  blodpudding, quorn, oat fraiche). Those rows read CONTAINS also for a brand without the allergen.

**2026-12-22 — the week's wish lives on the phone that made the week (BUT-2628, default taken, awaiting Malin).** `WeekWishStore` keeps, per account and week in SharedPreferences, the wishes a saved week was built from, at most seven, cleared on an explicit sign-out. The swap suggestions and the default picks for an empty day read them through `WeekWish.fits`. Another device, and another member of a household week, has no wish to read and suggests by the household's allergens and diets only. The alternative, a field on the week document, would put a free-text wish, which can name an allergy, where every household member reads it.
A suggestion offered after the week was made needs a trusted FREE for the wish's "utan X", also on a recipe with no `tagResult`. That is stricter than `_passesGlobals`, which lets an unlabelled recipe into the generated week (2026-12-04) and stands. A dish the person names (typed search in an empty day, "byt tisdag till pasta") follows only what the wish was to be without, allergens and single ingredients, not its diet or time.
"Fyll i resten av veckan" draws only recipes the week's wish lets in (`WeekWish.joins`): with something typed only what the wish was to be without binds, with an empty field its diet and time too. An unlabelled recipe passes "utan X" there as in generation, never a diet.

**2026-12-22 — a typed no is a demand (BUT-2628, default taken, awaiting Malin).** `TypedWish` reads the text of an empty day and of every box that uses `RecipeSearchMatcher`. Diet, time and "utan X" typed in the empty day bind there; the week's diet and time only put the dishes that follow them first. An allergen needs a trusted FREE, so a recipe with an unknown verdict does not show for "utan nötter". One exception in the search boxes: a recipe whose own title holds the typed text ("Bullar utan nötter") is found while its verdict is UNKNOWN, never when it is CONTAINS. A search box without a no word searches as before, so "nötfri" there still looks for the text. The search over shared content looks for the whole typed phrase and is unchanged: "utan nötter" there finds only text that says so. A no is read in fixed forms only (`RefusalReader`: "utan/inga/inte X, Y och Z", "tål inte X", "X nej tack", "nötallergi"). A no in any other form is not guessed at: the empty day and the search boxes find nothing, except in a box a recipe with that very name, and say which words they are unsure of and how to write it. The accepted cost is a needless question now and then ("utan nötter pasta"); a refusal with no no word in it ("räkor ger utslag") is not recognised as one.

## BUT-2635 — a photo two of the owner's recipes show, and an open report (2026-12-22, default taken, awaiting Malin)

- `deleteUnsharedRecipePhotos` keeps a file that another of the owner's recipes, trash copies or
  parked owner fields shows. The last of them to go takes the file along.
- **An open report on the recipe skips the check, in `onRecipeDeleted` and `onTrashItemDeleted`.**
  The file is deleted although another of the owner's recipes shows it, as before the check
  existed. Keeping it would leave a photo a moderator removed readable through its old link.
  Cost: anyone who knows a recipe id can file a report (BUT-907, risk R4), and the owner's other
  recipe then loses the photo.
- Copies of the deleted recipe in shares, menus, week plans, polls and the feed do not keep the
  file. They lose the picture with the recipe, as before.

**RESOLVED 2026-12-22 — Malin:** a reported photo is deleted even if another of the owner's recipes shows it (card "Ska en anmäld bild raderas även om ett annat av dina recept visar den?", answer "Ja, radera den"). Retires "default taken, awaiting Malin" in the BUT-2635 heading above. The code already did this.

## BUT-2640 — the server deletes a photo the user removed from a recipe (2026-12-22, Malin)

Card "Får servern sköta raderingen när du tar bort ett foto ur ett recept?", answer "Ja, servern kollar
först": at least 14 reads per removed photo, and photos removed offline are deleted too.

- The recipe form names the saved photos the user removed in the recipe's top-level
  `removedPhotoUrls`, in the same write as the save. `syncPublicRecipe` runs BUT-2635's check, deletes
  what nothing of the owner's shows and takes the links out of the field.
- **Do not replace the field with a before/after comparison.** Links also vanish from a save made on
  an old copy, a chosen conflict version, a restored version, "Ersätt" and a re-read of the recipe.
  None of them is the user removing a photo. Cost: those leave the file behind, as before.
- A check that fails twice, or a failed delete, leaves the field, and the recipe's next write tries
  again.
- The app deletes only photos the form uploaded that no save has carried.
- Accepted: a photo removed offline on a recipe trashed before the save was sent stays until account
  erasure; a conflict version kept 30 days does not count as showing the photo, so restoring it can
  show an empty picture; an app from before this change still deletes without a check.
- Deploy the functions before the app.

## BUT-2609 — foods named in a video's text are not added (2026-12-22, decided by Malin)

**2026-12-22 — only the recipe's own ingredient rows count (BUT-2609, Malin, decision card "Ska appen lägga till mat som videotexten varnar för bland ingredienserna?", answer "Nej, bara receptets egna rader").** What the text under a video or a post says is in the food ("Innehåller jordnötter", "Allergener: mjölk", "Kan inte garanteras nötfri") adds no row, whether the recipe was read by the rules, from the page the text links to, or by the AI. The ordinary rules reader still takes such a line as a row when it stands in the ingredient list, and "Allergener: mjölk" also right above it, as in pasted text.

**Cost:** an allergen named only in the text, and in no ingredient row, is not seen by the allergen check. The recipe can then read as free from it, as it does for pasted text and web pages.

**Tried and removed before release:** a reader that picked such foods out of the sentences. It needed a growing set of rules for negations, questions and mentions of other recipes, and each round of review found new sentences that got past them.

## BUT-2609 — TikTok captions are read from the video's public page (2026-12-22, decided by Malin)

**2026-12-22 — the phone fetches the public video page and reads the caption from its embedded JSON (BUT-2609, Malin, decision card "Ska appen läsa TikToks bildtext direkt från videons öppna sida?", answer "Ja, TikTok nu, Instagram efter prov").** TikTok's oEmbed answer has carried no text since October 2026. For the test group; TikTok's terms are taken up again before open launch, and `enable_tiktok_caption` turns the fetch off. A page without a caption gives the screenshot request.

**Run-together captions go to the AI.** All 22 captions measured had lost their line breaks, and the rules, which read a row per line, returned recipes with foods missing (an egg, a salmon fillet, cream cheese). `CaptionRulesReader.isRunTogether` refuses such a text for every caption and description, and at a re-read. Cost: one AI call per such import, and a user without AI consent or quota marks up the text by hand (TikTok) or takes a screenshot (YouTube).

**The caption is kept as `sourceArtefact`,** as before, so people the recipe is shared with can read it; policy 1.65 says so.

**2026-12-22 — SUPERSEDES the waiting half of "TikTok nu, Instagram efter prov": Instagram is read too (BUT-2609, Malin's answer on that card).** The test ran on Malin's phone with three posts (a picture, a carousel, a reel), not signed in. The page showed at most the first line; its `og:description` tag held the whole caption inside Instagram's own words (`N likes, N comments - name date: "caption". `). `InstagramPostPage` takes the text between the quotes, and reads nothing when the closing quote is missing, since a cut text would lose ingredients. `enable_instagram_caption` turns it off.

- Instagram's terms and its robots.txt speak against automated reading. For the test group, taken up again before open launch together with TikTok's.
- The link kept with the recipe is the post's address without the query, which names the person who shared it.
- Links in an Instagram text are not followed: the privacy policy says that only of YouTube and TikTok.
- Not measured: more than three posts, and how the page answers a phone that has opened many.

**2026-12-22 — the ping is gone (BUT-2648, Malin "ta bort den helt detta är lite dumt").** SUPERSEDES "pings are between friends (BUT-2616)" and "RESOLVED: the text in a ping (BUT-2616)" above for the app: it no longer sends, shows or exports a ping, and has no ping push. The server half still runs until the app versions that send pings are gone: the rules block, `onPingCreated`, `pingSweeperTask` and the erasure step. They are removed in that order, rules first, since the hourly cap and the sweep must stand while a ping can be created (`tasks/but-2648-plan.md`).
- Until then a stored ping is erased with the account but not exported (default taken, not asked). The sweep deletes a ping about an hour after it expires, so a row lives at most about two hours. Whether production holds any has not been counted.
- A friend's activity stays on the group's page. An activity event stored as `pinged` reads as `cooked`.

## BUT-2642 — an import mark names the copy it made, and the share's members can read it (2026-12-22, default taken, awaiting Malin)

**2026-12-22 — `targetId` on `shared_content/{id}/engagements/{uid}` holds the id of the recipe copy that person saved (BUT-2642).** Without it the app could not find the copy after a restart, and saving the same share again gave a second one.

**Who can read it.** `firestore.rules` lets the sharer and everyone in the share read the marks. The app shows the id to nobody.

**What the id allows.** Not reading the recipe: that needs the owner, a member permission or a household grant. A hand-rolled client can file a report (BUT-907), a comment or a rating on the copy, because those create rules do not check that the writer can read the recipe.

**Not done:** narrowing the marks' read rule to the person themselves, which first needs a check of what lists the marks for menus and shopping lists.

**Rejected:** a fixed recipe id made from the user and the share. `users/{uid}/trash` refuses a second row under the same id, so a copy saved again after a delete could not be deleted until the first row was gone.

## BUT-2644 — the notification list shows what a person received (2026-12-22, default taken, awaiting Malin)

**2026-12-22 — the server writes the row (BUT-2644).** The app wrote each row under the SENDER's uid, because the rules let a client write only its own rows, so the list showed what a person had sent. `dispatchNotification` now writes it for the recipient, with `senderId` from the verified token, and `firestore.rules` refuses every client create; the owner may change only `delivered`, `deliveredAt`, `opened` and `openedAt`. The row is written whatever happens to the push (muted category, master switch, quiet hours, fatigue cap, no phone), as the settings screen promises, except when the type is switched off remotely.

- No row for chat messages: the chat holds them, and a copy would outlive a deleted message.
- The sender's name and text stay about 90 days. The recipient can remove the row; a block removes the blocked person's rows; erasure of either account removes them (`senderId` leg in `deleteNotificationAnalytics`, its own probe leg), and `onUserDeleted` also removes held pushes by `senderId`. There is no report path on the row; the content it points at has one.
- At most 20 rows per sender and recipient in 24 hours, counted with one aggregate read. Sends running at the same moment can pass the count by a few. Above it neither row nor push goes; a failed count lets it through, since a missed limit is better than a lost notice.
- `correlate-notifications` reads the rows as sent notifications, so its open rate now also counts notices no push was sent for.
- Art. 15: the recipient's export carries `senderId` as stored, on the reasoning of BUT-1450. The sender's export does not list the rows they caused in others' lists.
- A push held for quiet hours is checked again when it is due, so a block or an ended friendship stops it.

**2026-12-22 — SUPERSEDES the text half of "who may push to whom (BUT-2616)" and "whichever of the two sent it" (BUT-2623).** Somebody who is not a friend may send only the notification their own pending request belongs to, and the server writes its text in the recipient's language from the sender's public profile name and, for a recipe request, the title of the recipient's own recipe. `mayNotify` takes the request type; a group or list invitation opens nothing. The same fixed text is used between friends for those two types. Any other type needs the target's friend row. What stays: the display name is the sender's own and is not filtered, and between friends the text is the caller's. The callables refuse a type, route or silent flag outside `client-notification-types.ts`, so a client can no longer send a moderation, digest or win-back notice.

## BUT-2646 — one phone, one push token (2026-12-22, default taken)

**2026-12-22 — the token carries its owner's mark (BUT-2646).** Sign-out deletes the phone's push token at Google, but offline that call fails and the token went on receiving the old account's notices. `PushTokenOwnership` keeps the owner's uid on the device; the token is deleted when the app next runs online, at the next sign-in, or before another account claims one.

- Accepted: with no connection and the app closed after sign-out, the old account's notices still arrive until the app is opened online.
- Accepted: iOS gives the app no way through the plugin in use to remove remote notices already shown, so they stay until swiped away. Android removes the shown ones, never a running cooking timer.

**2026-12-27 — the person is told (BUT-2672, Malin).** A sign-out from the account area or the e-mail confirmation whose token deletion failed shows one line, "Notiser kan fortsätta komma tills du öppnar appen med nät.", on the sign-in screen until closed. Nothing is said online, at a guest sign-out or at account deletion. The token handling above is unchanged.

## A recipe shared from a friend's or a group's page takes the ordinary share path (BUT-2649, 2026-12-22, default taken, awaiting Malin)

SUPERSEDES, in the BUT-1797 entry, `_grantAccessOnReshare` and its "Members already present keep the permission they hold", and, for recipes shared from a friend's or a group's page, BUT-1812's "one row per share" (Malin 2026-08-16).

`RecipeSharingManager` no longer writes `shared_content`; the coordinator does, as from the ordinary share dialog. Its row had no `members/{uid}` rows, so the recipient could neither list nor open the share.

**What follows.** Sharing the same recipe again reuses the sharer's own row. New recipients read the recipe where this path made them editors; an existing editor who gets the recipe again as "read" stays an editor (`SocialRecipeSharingService`). Any other existing permission is replaced by the new share's.

**Cost.** `firestore.rules` wants 3 s between two new rows, so several new recipes shared at once take about 3 s each. The old path was refused there too and reported success.

**Not accepted, open as BUT-2651.** The ordinary share turns the owner's own recipe document into a shared one, so its readers can read the owner's rating, own tag names, heirloom note and the corrections BUT-2607 keeps for the owner. That was so from the ordinary dialog before this change, and now also from these two pages. "Samarbete" moves those fields away, but the owner's own view does not read them back meanwhile, so doing the same here would hide them from the owner.

## BUT-2642 — only the person reads their own import mark (2026-12-23)

SUPERSEDES, in the BUT-2642 entry of 2026-12-22, "Who can read it", "Not done" and "default taken, awaiting Malin". `firestore.rules` now allows a read of `shared_content/{id}/engagements/{uid}` to `uid` alone, for recipes, menus and shopping lists. No app code lists the marks of others. Views and dismissals keep their rule; they hold no recipe id.

**What stands.** The create rules for reports, comments and ratings do not check that the writer can read the recipe, whatever the id's source.

## BUT-2651 — the members' copy of a shared recipe (2026-12-23, default taken, awaiting Malin)

`syncPublicRecipe` keeps `users/{uid}/member_recipes/{id}` beside a shared recipe: the same shape without the owner's rating, family average, tags, related recipes, heirloom note, source artefact, cook history, favourite mark and profile choice, and with the corrections cut as `TagOverrides.splitForSharing` cuts them. `MemberRecipeReader` reads it for everyone but the owner.

**Not in the Art. 15 export.** Every value comes from the owner's own recipe, which the export holds whole. The `data_minimisation` line names the collection.

**Erasure.** The owner's copies go with the other subcollections. A member's uid is taken out of other people's copies by the step `member_recipe_copies`, with a probe leg, whether or not the trigger has rewritten them.

**Not closed yet.** `firestore.rules` still lets a member read the recipe itself, because the app that is out reads nothing else. That limb goes after the next app version, so BUT-2651 stays open.

**Household readers** of a dish or a shared collection read the recipe whole, as the del 3a and 3b lines say.
## SUPERSEDES the full disclaimer on the recipe page head (Malin 2026-12-22, R-61 and R-62)

- Retires, in the "Om receptet" sheet entry (Malin 2026-12-20), "the page carries it only under the
  head rows", and, in the entry after it (2026-12-21), "The page carries the disclaimer once, under
  whichever head rows show".
- Source: Malin 2026-12-22 23.21 on the picture `designglidning/svar-recept-topp-klar.png`, rows R-61
  and R-62 in `docs/loften/receptsidan.md`.
- Where the head rows can open the sheet (`RecipeAllergenRow.onOpenAssessment`; both recipe page
  layouts pass `RecipeAboutScope.reveal`), the page shows "Automatiskt bedömt, läs förpackningen" once
  in place of the full disclaimer: in the red row, else in the "Ej kontrollerat" row, else, with choice
  rows only, in a line of its own (`RecipeAllergenRow.noteKey`). The row that holds it opens the sheet.
- The sheet always carries the full disclaimer while allergens are shown on recipe pages, so it is one
  tap away wherever a head row shows. Without `onOpenAssessment` the full disclaimer stays on the page.
- "Innehåller …", "Ej kontrollerat: …" and "Blir … om du väljer …" are shown under the same conditions
  as before. The picture shows a red row only; the note's place without one is a default taken.

## BUT-2660 — recipe invitations, the server half (2026-12-23)

Malin approved the sketch 2026-12-23. The app has no screen for it yet.

**A copy is the access.** The invited person reads `users/{uid}/invited_recipes/{ownerId}_{recipeId}`, which only the server writes, apart from the holder's own `mine`. The owner's recipe document gets no `memberPermissions` key and no other change, because a member can still read that document whole (BUT-2651). `buildInvitedCore` cuts the content: what `buildMemberCore` gives, without ratings (with one rater the average is the owner's rating) and without a photo scan's pictures, plus the owner's added and removed tags. A tag that names an allergen or a diet is left out, so a judgement travels only as a correction, where `CorrectionTrust` decides what it counts for.

**How it ends.** `endSeat` is the one place. Withdrawn, unfriended or recipe deleted for good: the invited person gets an ordinary private recipe with their own additions, and a notice. A block, any open report on the recipe, a report decided `content_removed`, or the owner's erasure: no recipe left behind. A block says nothing, since a notice would reveal it. Leaving keeps nothing, and the app is to offer a copy first. The kept recipe names neither the owner nor their uid, since no erasure would reach it; it has `invitedFromId`, the recipe id. A photo whose copying fails twice is left out for the same reason, unlike a saved copy (BUT-2618), which keeps the old link. Taking back one person by name leaves a waiting group row alone and says nothing about it.

**Unblocking restores nothing.** `holdSharesOnBlock` brings a held share back; an invitation has to be sent again. The copy is gone, and keeping it in reserve would keep the other person's content across a block.

**A report blocks a kept copy.** Anyone who knows a recipe id can file one, so a report can cost an invited person the copy. The other way round the owner could hand out copies of a reported recipe by withdrawing.

**A group invitation is a number to the owner** (Malin, card "Bara antalet"). The rows it writes have no `fromUserId`, so the rules give the owner no way to list them; the answer and `recipe_invite_members` hold the count. Minors the owner is not a friend of, blocks and an earlier no are left out without a word. An owner who knows the group well can narrow a low number down.

**Art. 15** (default taken, awaiting Malin, except the number). `invited_recipes`: title, recipe id, the owner's uid and name, the date and `mine`; not the content, which is the owner's and readable in the app. `recipe_invitations_sent`: who accepted, when and through which group, and the numbers. Register row 36.

**Erasure.** `recipe_invite_seats` and `recipe_invitations_owned` run before tier 1 and first in `onUserDeleted`, so no trigger the erasure fires finds a seat to turn into a recipe; each has a probe leg.

## BUT-2660 — whom a kept recipe came from (2026-12-23)

SUPERSEDES, in the section above, "The kept recipe names neither the owner nor their uid, since no erasure
would reach it": Malin chose on 2026-12-06 (BUT-2525) that a copy says "Från {namn}", and approved it on the
sketch 2026-12-23. An erasure now reaches the uid.

- The kept recipe has the owner's uid in the top-level field `copiedFromUserId`. Never the name: the app is to look it
  up when it shows it, so a rename needs no writes. No screen shows it yet.
- **Erasing the owner takes the uid off** and leaves the recipe: step `recipe_copied_from`, after the invitation
  steps and again in `onUserDeleted`, on the recipes and on `payload` of the recipes in the trash, with two probe
  legs. Each query needs its collection-group index built before the functions are deployed.
- **Who can read it.** The field lies on the recipe document. If the holder shares that recipe, or a household grant
  opens it, whoever may read the raw document can read the uid. The copies made for others (`member_recipes`,
  `public_recipes`, `invited_recipes`) are built from `core` and leave it out.
- **A phone that read the recipe before the erasure** and writes the whole document back (a restore from the trash)
  can put the uid back. Accepted, BUT-1971's shape.
- **Art. 15** (default taken, awaiting Malin). The holder's own recipes are exported as stored, the uid included. The
  owner's export does not say whose recipes name them, as BUT-2414. Register row 37.
- A photo that could not be copied is still left out: its link carries the owner's uid inside a URL, where the step
  does not look.

**A seat the erasure could not end** keeps its `recipe_invite_members` row, the step reports incomplete and
`onUserDeleted` tries it again. The reading copy goes at once, so that person loses the recipe before the notice.

**Server switch.** `sendRecipeInvitations` and `acceptRecipeInvitation` refuse unless
`system/config.recipeInvitationsEnabled` is true; a missing value is off. `endRecipeInvitation` and every automatic
ending work regardless.

### The recipe search reads what is meant, and says when it widens (BUT-2628, Malin 2026-12-23)

Malin: "ja, och tänk mycket vidare så att så många saker som kan tänkas skrivas får matchningar som
möjligt". The recipe search boxes used to need every typed word to stand in the recipe.

- `SearchTerms` reads the text into terms by rules only (no AI, no reads). A term is met by the word
  itself or by what it means: tags, meal, time, number of ingredients, portions, rating, history, foods.
- When no recipe meets every term, `RecipeSearchMatcher.filter` corrects a slip of the keys, parts a
  compound, leaves out words no recipe has and then shows the recipes that meet the most.
  `SearchNoteRow` says so above the hits. It names what was corrected and what was left out.
- Never left out or widened: a diet, a "-fri" word, a no. A misspelled diet or "-fri" word is read as
  that demand. They need a trusted FREE. At
  UNKNOWN a diet or a "-fri" word is also met by the recipe's own title, author or cookbook name, never
  at CONTAINS. That is the rule a typed no already had.
- A word that names an allergen in a list with a "-fri" word ("mandel och glutenfritt", "celery, egg
  and gluten free", "räkor/glutenfritt") may be refused too, so the search shows nothing and asks.
  One dish beside one "-fri" word ("räkor och glutenfritt") is that dish without gluten, and that
  search is not widened. A no in no fixed form still finds nothing and says so.
- A way of eating the app cannot judge ("lchf", "keto") finds only recipes that say it themselves.
- `DeniedFood.isIn` no longer reads beef mince ("nötfärs") as nuts, or a row's "äggfria" as eggs. The
  allergen verdict is asked as before and still decides for an allergen.
- `matches`, asked of one recipe at a time, neither corrects nor widens.

**RESOLVED 2026-12-23 — Malin (BUT-2660):** the Art. 15 export gives an invited recipe's title, its
owner and what the requester added, not the recipe's content (card "Vad ska dataexporten visa om ett
recept någon bjudit in dig till?", answer "Titel, ägare och egna tillägg", cmsg_01F5P6nMEdkertEC5ocVYr7SMiie1vwpYHEjAt47N5JGak). The uids in the
owner's own list of invited people were not part of the question and stay a default taken.

## BUT-2660 — a group invitation goes through the social group (2026-12-23)

SUPERSEDES "`friend_categories` duger inte" in the approved plan of the server half, and the reach of a group invitation
in the section "recipe invitations, the server half" above. The groups the app shows are `friend_categories`, and most
have no chat. `ensureCategoryChat` is no way round it: it opens a chat everyone sees, and its refusal names a teenager.

- **What is sent.** `sendRecipeInvitations` takes `groups: [{ownerId, groupId}]`, each group id once. The owner is read
  from the document's path. The sender must be on the list, else the same refusal as for a group that does not exist. A
  `chat_groups` id is no longer taken. The row carries `viaGroupId`, `viaGroupOwnerId` and `viaGroupName`.
- **What counts as being in the group.** The list is the group owner's to write, so for someone who is not the sender's
  friend it proves nothing, and neither does a seat in the group's chat, which follows the list. What counts is a
  `groupInvitation` with status `accepted`, that `groupId`, that `toUserId` and the present owner as `fromUserId`: only
  the invited person can turn a row `accepted`. A friend of the sender needs none. All of it is read again at the yes.
- **When the proof ends.** Leaving, being removed and the group being deleted set the row to `expired`
  (`spendGroupInvitations`, called by `onHouseholdGroupWritten` for every group). Put back on the list by the owner
  alone, the person is not reached until they accept again. `firestore.rules` lets the person themselves, and nobody
  else, turn such a row back to `accepted`, which is a yes of their own. In the seconds before the trigger has run the old yes still
  counts for sending, and it is asked again at the yes.
- **Handover.** The delete a handover makes is not leaving, except for the old owner. The proof names the old owner,
  though, so under the new one members who are not the sender's friends are skipped until the new owner invites them,
  and an invitation still waiting through the old owner's group is refused. It fails closed; recorded on R-70.
- **The group's owner** has no invitation to their own group. A member who is not their friend (they have stopped being
  friends since) reaches them on the member's own accepted invitation, which the present owner sent (`proofHolder`).
  Malin 2026-12-23: everyone in a group gets the invitation, non-friends included. Blocks and the minor's rules apply.
- **A minor who sends** reaches only those the minor is friends with, grown-ups included (Malin 2026-12-23, card
  cmsg_01F5P6nMEdkertEC5ocVYr7S2v116xYn61XbDBLqhtT4GB). The answer is still only a number.
- **What a seat rests on.** `viaGroupId` is set on a seat only where the group alone would have let the person in. A
  minor's seat, a seat from a minor and the seat of a friend with no accepted invitation to the group rest on the
  friendship and end with it.
- **Erasure and Art. 15.** The group's owner may be neither the sender nor the invited person, so
  `recipe_invitations_owned` also clears `viaGroupOwnerId`, with a probe leg. The invited person's export of received
  requests carries it as stored; they can read the group and its owner in the app. Register row 38.
- **Reads.** Five per member as before, one per group, one for the sender's account, and one per accepted invitation of
  the members who are not friends. A group write that nobody left by reads nothing.

Default taken, except the minor's rule and the group owner's, which are Malin's.

## BUT-2660 — suggestions to a recipe: notices and photos (2026-12-23)

`onRecipeSuggestionWritten` follows every write to `recipe_suggestions/{id}`.

- **Who is told.** The owner of a new or replaced suggestion, the suggester that it was used or dismissed. The words are
  fixed on the server and the recipe's title is the owner's, from the reading copy, never the suggester's. Only while the
  suggester holds a live reading copy: a member of a shared recipe (`memberPermissions`) gets none, as before. An
  invitation that ends dismisses its suggestions in the transaction that takes the copy, so only its own notice is sent.
  No notice across a block or during either person's erasure. The BUT-2644 cap of 20 a day per pair applies.
- **How long a suggested photo lives.** As long as a version of a suggestion shows it: it goes when a newer version
  leaves it out and when the row is deleted. Using or dismissing a suggestion does not delete it, because the app lists a
  decided suggestion to the person who made it until its seven days are over.
- **Which files.** Only `suggestion_*` among the suggester's own recipe photos in the app's bucket, and never one that
  another of their suggestions, recipes or trash copies shows. The links are client-written.
- **What stays behind.** Nothing is deleted while a report on the suggestion is open, and no later event asks again if
  the row goes in that time. Such a photo, and one kept because the suggester has 50 rows or more to check, stays until
  the suggester's account is erased.
- **Reports.** `report-evidence.ts` copies the text of a reported suggestion (`contentType: recipe_suggestion`,
  `contentOwnerId` the suggester, readable by the recipe's owner). `firestore.rules` does not admit the type yet, so no
  client can file one until the screen for it is built.

Default taken.

## BUT-2661, BUT-2605, BUT-2659, BUT-2650 — erasure from friends' lists and chat seats, the export of sent shares, and one consent at a time (2026-12-23)

SUPERSEDES, in the BUT-2527/BUT-2564 entry, "`chat_groups.memberAddedBy` values still name the erased user as the one who
added a member: the minor-membership check reads them", and, in the villkor 13 entry, "other seats keep the erased uid".

- **Who added whom.** `eraseSeatedBy` (step `chat_group_seats`, before tier 1, also in `onUserDeleted`) rewrites every
  `memberAddedBy` value naming the user: "deleted" (`ERASED_ADDER`) when that member had them as a friend at that moment,
  otherwise the value is removed. The child check counts "deleted" as a friend, so a child a friend added stays in the
  chat, and a child nobody vouches for is removed, as before. `chat_groups.seatedByUserIds` holds the values as a list so
  that erasure and probe can find them; it may keep the uid of someone whose added members have all left, until erasure.
  The child staying is Malin's decision, 2026-12-23: "Ja, barnet stannar" (cmsg_01F5P6nMEdkertEC5ocVYr7S4PxeyhHHpD4CeG3xcWyAgo).
- **Friends' lists.** `eraseFriendships` (step `friendships`, before tier 2, also in `onUserDeleted`) removes the user from
  each friend's list and lowers the friend's count in one transaction per 90 friends. It does not run when a seat could
  not be rewritten: the rows then stand on both sides and `onUserDeleted` tries both steps again.
- **What is not found.** A friend's row holds no uid but its document id. The user is found in the lists of the people in
  their own list and in their friend requests. Someone who still lists the user, while the user's list lacks them and no
  request is left, keeps the row, and the probe does not see it.
- **During an erasure** `acceptFriendRequest` refuses, with the answer a spent request gets.
- **Earlier erasures** left such rows in production. Nothing cleans them; that deletes data and is Malin's to decide.
- **Art. 15.** `shares_sent` carries every field the app writes on a share except the embedded `menuSnapshot` and
  `listData` copies, held by `shares-sent-keys.test.ts`. That a user's id sits in others' friend lists and on chat seats is
  named in the `others_documents` gap, not listed.
- **Consent.** A yes to one purpose changes that purpose only, in a transaction, and leaves the accepted version: the
  renewal question still comes. A consent that cannot be read reads as no, and nothing is saved over it. Taking all
  optional consents back works without reading them, also from the page that could not load them. Accepting a new version
  in the renewal changes the version only. "Spara" on Samtycken still writes every switch it shows.

## Notification leftovers (BUT-2624, BUT-2655, BUT-2656, 2026-12-23)

- **Cook snaps.** SUPERSEDES "while one refused cook-snap query fails them all" in the BUT-2617 entry. A refused query
  is logged and the others are shown; the read fails only when every query is refused. Activity reads the same way,
  through the same `readableQueries`.
- **Daily caps.** A chat message, a friend request, a recipe-share request and a recipe invitation are pushes somebody
  waits for an answer to. `priorityOfType` counts them in `personalCount`, with a cap of 50 a day that only stops a
  flood. The caps of 5 and 10 neither stop them nor count them. The kind comes from the push's `notificationType`, so a
  push held for quiet hours is counted the same. RESOLVED 2026-12-23: Malin chose that they always arrive.
- **Phone id.** `user_fcm_tokens` rows were named by `Build.ID`, which phones of one model share. Android now keeps a
  random id in secure storage. When secure storage cannot be read the phone uses `Build.ID`: a new random id at every
  start would leave a row, and a push, each time.

**2026-12-23 — the rules for pings are gone (BUT-2648).** SUPERSEDES "the rules block" among what still runs in the
2026-12-22 BUT-2648 entry: `firestore.rules` has no block for `pings`, so a client can neither send, read, acknowledge
nor delete one (`pings-rules.test.ts`). App 0.9.0+31 no longer asks for them; an older app gets a refusal.
`onPingCreated`, `pingSweeperTask` and the erasure step stay until no ping is stored in production.

## BUT-2651 — a member reads the copy only, a household reader the whole recipe (2026-12-23)

SUPERSEDES, in the BUT-2651 entry of the same day, "Not closed yet": the read limb for `socialData.memberPermissions` on `users/{uid}/recipes/{id}` is gone from `firestore.rules`. It retires "it is open as BUT-2651" in the BUT-2649 entry and, in the BUT-2660 entries, "because a member can still read that document whole" and the member among those who may read `copiedFromUserId`.

**Household readers are left as they were.** Someone who reads through a household grant or a shared collection opens the whole recipe, the owner's rating and heirloom note included. Source: Malin 2026-12-23, card "Ska hushållet få läsa ditt betyg och din anteckning på dina recept?", answer "Ja, som i dag". No copy is made for the household. Someone who is both a member and a household reader has the household's right.

**A missing copy.** Members of recipes shared before the copies existed get theirs from `backfill-member-recipes.yml`. A copy that is missing all the same reads as a recipe that is gone, until the owner's next save writes it.

**An older app.** An app from before the members' copy reads the recipe itself and is refused.

**The Art. 15 titles.** SUPERSEDES "makes one server `get` of `users/{recipeOwnerId}/recipes/{recipeId}`" in the BUT-2082 entry: for someone else's recipe `exportRecipeTitles` asks for `member_recipes/{recipeId}` first and for the recipe when the copy is missing or refused, so a member keeps the title and a household reader gets it as before.

## BUT-2660 — a suggestion from someone invited lists what it changes (2026-12-24)

SUPERSEDES, in the entry on `onRecipeSuggestionWritten`, that `firestore.rules` does not yet admit the report type
`recipe_suggestion`: it does (`reports-rules.test.ts`), and the owner can report or block a suggester who is not a friend.

- **What is written.** With invitations on, a suggestion carries `changedFields` and `tagChanges` beside the recipe in its
  own map, so the rules need no new key on the row. Accepting writes those fields and tags to the owner's recipe and
  leaves the rest. A suggestion without the list, from an older app or a member, takes its text whole, as in the BUT-2518
  entries, and touches no photo, tag or source.
  Of the ingredient lines the text and the headings are taken, never the suggester's stored amount or name, and a tag
  change the comparison would not show is not stored. The comparison shows each line under its heading. A changed source clears `sourceAuthor`.
- **Allergens and diets.** `isAllergenOrDietTag` in the app holds the server's words and pattern;
  `allergen_diet_tag_test.dart` compares the two files. Such a tag is refused when sent, and dropped when a row is read,
  so a hand-written row neither shows nor writes one. The rules do not check it: only the owner's own app writes the recipe.
- **The photo.** Only a `suggestion_*` file in the suggester's own folder counts as a suggested photo. It is copied to the
  owner's folder first; if that fails nothing is written and the suggestion still waits. A photo picked in the form is not
  in the autosaved draft, nor in the copy offered when the invitation ends.
- **Moderation.** The report's copy holds the suggested text, the added and removed tags as written, and the source when
  the suggestion changes it. The photo is not copied, as for other reported content (Malin 2026-10-09, text only); the copy
  says only that there was one (`suggestedPhoto`). The moderator's view has no button that deletes a suggestion; the row
  goes after seven days.

With the gate off none of this runs. All of it is a default taken.

**2026-12-24 — the server half of the ping is gone (BUT-2648).** SUPERSEDES "`onPingCreated`, `pingSweeperTask` and the
erasure step stay until no ping is stored in production" in the 2026-12-23 entry, and "a stored ping is erased with the
account but not exported" in the 2026-12-22 one. A read-only count of `pings` in production gave 0 (run 51506021149, 2026-12-24 04:06 UTC),
after the rules that refuse new ones went out at 01:50 UTC. Both functions are in `scripts/retired_functions.txt`. The
live indexes and the topic `sched-ping-sweeper` are not deleted.

## BUT-2660 — a recipe shared as a copy is frozen (2026-12-24)

"Dela en kopia" says that later changes do not follow. The older path gave the recipient read access to the owner's live
recipe, so they did. With invitations on (`system/config.recipeInvitationsEnabled` and the app's gate) the app calls
`shareRecipeCopies` instead; with them off nothing here runs.

- **What the recipient reads.** One `shared_content` row each, with the recipe as it was sent in `recipeCopy`, built as an
  invited copy is (`buildInvitedCore`: no rating, notes or personal tags). The owner's recipe document is not touched.
  Saving it makes an ordinary recipe of the recipient's own, with the sender's id for "Från {namn}".
- **What the sender learns.** Numbers only, one per group. The row names the sender in `copySenderId` and has no
  `sharedByUserId`, the field that would let them list the rows and compare. Everything that acts on a person's shares
  (block, erasure and its probe, a changed name, a deleted recipe) reads both fields. "Nobody reached" gives no reason.
- **Whom a group reaches** is decided as for an invitation: friends, and those who accepted a place in the group. A minor
  who is not a friend is left out (R-74), and a minor's own share reaches friends only. A stranger in the group gets the
  copy without the sender's own words.
- **One notice.** The row's id is made from sender, recipe, recipient, message and content, so a retry or a second tap
  finds the row and tells nobody again. A changed recipe sent again is a new row. The sender can work the id out, so
  `firestore.rules` lets no client create a row whose id starts with `rc_`: a refusal would show whom a copy reached.
- **How long it lies.** Until the sender deletes the recipe, or either account is erased; a copy the recipient takes off
  their list stays stored without them. An unsaved copy shows the sender's photo files by link.
- **Art. 15.** The recipient's export leaves out `recipeCopy`, the recipe itself, and says so; the card fields beside it go
  out (title, description, time, portions, picture link, group id). The sender's lists title, message and time
  and says nothing of who got it, not even that someone was left out.
- **Moderation.** The recipient cannot read the recipe, so a report freezes the text of the copy they were sent.
- **Live collaboration on recipes.** It can no longer be turned on; one that is on keeps its readers until its owner turns
  it off. Menus and shopping lists are untouched. Accepting "Be om recept" still opens the live recipe, as before.

All of it is a default taken except R-74 and that live sharing of recipes goes; the export half awaits Malin.

**2026-12-24 — a yes to "vill se ditt recept" sends a copy (BUT-2660).** SUPERSEDES "Accepting "Be om recept" still opens
the live recipe, as before" above. Malin's card the same day, "Skicka en kopia": the one who asks gets a copy of their own
and can never read the original or later changes. `acceptRecipeShareRequest` uses the coordinator's `copies`, the same
condition as "Dela en kopia"; with invitations off it grants read access to the original, as before.

- **No fallback.** A copy that does not arrive gives no access instead. The request stays pending and can be answered
  again: the copy's id is made from its content, so a retry after a failed status write sends nothing twice.
- **Who can be reached.** The server sends to a named person only when both have the other as a friend and neither has
  blocked the other. The app offers "Be om recept" from the friends' feed only, so that covers those who ask there. A
  friendship that ended, or a request written by a hand-rolled client, is not reached; such a request expires after
  7 days. The owner is told that the recipe could not be shared, never why.
- **Not undone.** Read access given by an earlier yes, or by an app without this change, stays until the owner takes it
  back.
## BUT-2649 and BUT-2651 — two defaults confirmed by Malin (2026-12-24)

SUPERSEDES "default taken, awaiting Malin" in the BUT-2649 entry of 2026-12-22 and in the BUT-2651 members' copy entry of 2026-12-23. No behaviour changes.

- **Sharing again keeps an editor (BUT-2649).** Card "Ska en vän som får ändra ett recept behålla det när du delar om det?", answer "Ja, som i dag".
- **Friends' copies stay out of the owner's export (BUT-2651).** Card "Ska vännernas kopior av dina delade recept vara med i din dataexport?", answer "Nej, bara originalet".

## BUT-2660 — the group's number counts a person once (2026-12-24)

Asked by the coordinator, not a new Malin decision. Her "Bara antalet" (2026-12-23) stands: the owner sees a number, never whom the group reached.

- A yes takes the person off the group's number, since they are then shown by name. A no never changes it, and sending to the group again adds nobody whose invitation through it is still on file.
- A block replaces a group's waiting invitation with a trace neither person can read. It holds no `toUserId`, names or recipe content. After an unblock, a group round skips the person until the old invitation would have expired (at most 7 days), so that "1 sent" with an unchanged number cannot tell the owner that someone had blocked them.
- Left as it is: someone waiting through a group whom the owner also picks by name stays in the number after their yes. Removing them would show the owner whom the group reached.
- If the blocked person erases their account, the trace stays until the owner's account is erased. It holds no uid of theirs; its document id is a hash built partly from it.
- Deleting the recipe or taking the group back does not remove the trace.
- When someone's expired invitation is renewed through another group, one number goes down and the other up, which the owner can see.

## SUPERSEDES "`kTagGeneratorVersion` is 2.4.10" in the BUT-2483 entry of 2026-12-22: the household says what an unknown ingredient is (BUT-2483 PR 1, 2026-12-24)

Malin approved the plan (`tasks/but-2483-b-plan.md`) on 2026-12-24. No screen uses it yet.

- **Version.** `kTagGeneratorVersion` is 2.4.12.
- **What is stored.** `households/{hid}.ingredientMeanings`, an ingredient line's key to an id in `ingredients`, at most
  300. One write changes one key, named in `ingredientMeaningKey`; the id must be a live registry row.
- **Who writes.** Every adult member, `view` included, since all adults in a household are equal and a member who joins
  gets `view`. A teen, a guest and an account without a readable birth year or `isMinor: false` are refused. The admin's
  ordinary household update is refused the fields, so there is one way in.
- **No author.** Neither who gave an answer nor when each was given is stored, as for the nutrition food choices
  (BUT-643). The last writer wins. An answer stays after the member who gave it leaves or erases their account, until
  someone changes it or the household is deleted. The Art. 15 export gives the whole map to a member of the household.
- **Two readings.** The recipe's ordinary `tagResult` keeps the line unknown, with coverage and unknown names as before,
  and gains what the chosen ingredient contains. That CONTAINS is for everyone who reads the recipe. What becomes free
  is in `tagResult.household` only.
- **When the second reading counts.** Over an UNKNOWN, never over a CONTAINS; while the reader's own household gives every
  one of the answers it rests on, with the same ingredient and the same properties; with every name in the recipe known;
  and not on tags that need redoing or with a baked-in part missing. Corrections by people stand as before. A shared
  text is written without it.
- **Lines without an answer.** A line that gives several parts, a choice, a run-together row, a line with a comma, a
  parenthesis, "+" or "/", one with a function word in its name (`HouseholdMeaningKey`: "och", "eller", "med", "i",
  "för", "istället", "respektive", "with"), since the text then says more than one food's name, a line that says vegan,
  plant-based, optional or free of something, one whose key would lose letters or pass 60 characters, and any line the
  registry knows. Compounds the lookup reads as two foods
  ("kexchoklad" as "kex" and the whole word) are among them. The cost is a line the household cannot explain.
- **Never free by an answer.** A food made of several others (`CompositeFood`): dishes, sauces, mixtures, spice mixes,
  stock, breaded, filled and marinated food, in any inflection ("räksalladen", "skagenröror"). It gains what the
  ingredient contains and stays unknown. Read from the line's key alone, so two lines under one key are always treated
  alike. A line that names a registry food neither the lookup nor the answer holds ("nötter mandel cashew") stays
  unknown too, and so does what an ingredient in `kPackageCheckIngredients` may carry by brand. The cost is an unknown
  sauce the household cannot settle. Not in the class: a dish known only by a proper name the list lacks, and bread,
  sausage and cheese, which are bought as one food and have registry rows of their own.
- **In no copy made for someone else.** The block is taken off the member, invited and sent copies on the server
  (`member-recipe-copy.ts`), and off menu dishes, live recipes, suggestions and copies someone else saves in the app. The
  public copy never held tags. The household recipe index (`recipe_household_index`) is one document per owner, and its
  readers can be in two households, so its rows never hold the block: a dish there that rests on an answer reads as not
  checked.
- **Where it can be read.** In the recipe document. The owner reads it, and so does whoever a household week lets open
  the whole recipe, who can be a member of another household of the owner's. It shows them which ingredient a line was
  said to be. It counts for a reader only when their own household gives the same answers. The user's own backup file
  keeps it under the same condition.
- **Nothing stored rests on it.** A personal tag rule reads a diet without the household's answers, since the tag is
  stored on the recipe and follows it to other people.
- **Freshness.** The app listens to the user's own household documents while signed in, one read per household at start
  and one per change. Another adult's change retags the user's own recipes at most a hundred times in a session, beside
  the hundred for each answer the user saves and the scheduler's own hundred.
- **Rules cost.** `_isValidLineChoices` was rewritten to spend less without checking less: with ten choice lines and the
  household block, undoing a cook passed the 1000-expression limit (emulator test).

## BUT-2674 — the week remembers a food taken away, beside its seven wishes (2026-12-24, default taken, awaiting Malin)

SUPERSEDES "at most seven" in the BUT-2628 entry of 2026-12-22 ("the week's wish lives on the phone that made the week"),
for a food taken away in "Vad vill du ändra?". That a dish the person names follows what the week is to be without stands.

- **What is kept.** A food that may be an allergy but is no allergen the app follows: "ta bort laxen", ansjovis, tahini,
  hummus, bread. Two lists say what is left out: the harmless foods a named day may narrow (`_noAllergen`: lök, potatis,
  kyckling) and the dishes (`_dishes`: tacos, pasta, pizza, soppa, köttbullar), both in `week_edit_refusal.dart`. A food on
  neither list is kept. When the sentence says someone cannot eat it, or is allergic, all it names is kept, lök and pasta included.
- **Where.** `WeekWishStore.writeFoods`, a list of its own under the week's key with the suffix `_foods`, so that ten foods
  cannot push out "utan nötter". The same phone, the same account key and the same cleanup as the wishes: earlier weeks are
  dropped at a write, all of it goes on an explicit sign-out, and a week made anew starts empty (Ångra puts it back).
- **It holds for what the person types too.** After "ta bort laxen", "byt fredag till laxpasta" finds no salmon that week, and
  neither does "lax" on an empty day. The app cannot know whether salmon went for taste or for an allergy. The recipe
  picker shows every recipe and is the way around, as is making the week anew.
- **Not shown.** No screen says what a week remembers, as none shows the week's wishes. That needs a design of its own.
- **A swap that says more.** "Byt tisdag till pasta, vi tål inte nötter" is read as two sentences: the no holds for the whole
  week, and Tuesday's swap comes last. A no after a comma may be meant for the dish alone; the cost is a few extra cards,
  where the other reading could miss an allergy. A sentence that cannot be parted safely is asked about.
- **A recipe with no ingredient rows** is held out only if its title or tags name the food.

## BUT-2609 — a caption without line breaks may be read by the app's own splitter (2026-12-24)

SUPERSEDES, in the TikTok caption entry of 2026-12-22, the rule that such a text is never answered by the rules.

- **What it does.** With the Remote Config flag `enable_own_text_split` on, `RunTogetherSplitter` cuts the caption into rows. The recipe is used without AI only when the split shows no sign of doubt, every food named in the list is among the ingredients, and the text parser reads as many ingredients as the split has rows. Everything else goes to the AI, as before. When the AI could not read (quota used, unavailable), the check of the named foods is not made.
- **Cost.** A split that is wrong without showing it would give a wrong row. Seven real captions gave three whole recipes, four handed to the AI and none wrong.
- **Whose choice.** The coordinator's, not Malin's; she asked for the splitter to be improved first (2026-12-23). It is measured again in the next phone trial, and the flag turns it off without a new app version.

## A leaver's choices leave the household's week at once (H-84, 2026-12-24)

SUPERSEDES, in "Household week choices in the app (H-56/H-57, 2026-12-20)", "so a leaver's or a non-sharer's swap
stays on the week until then", and, in "Household weeks accept allergy choices without a person (H-56/H-57,
2026-12-20)", that the rows stay after a member leaves or is erased. For household weeks it also
retires BUT-2569's "until the week is deleted"; a person's own week is unchanged. Malin decided on 2026-12-06 that the swaps go
when someone leaves or stops sharing.

- **What.** `onHouseholdAllergenShareWritten` runs on every write to `household_allergen_shares`. A write that takes no
  key away reads nothing. Every way out of a household deletes the share, so one trigger covers leaving too.
- **Whose key counts.** A key is kept when a current member's share or a diner profile holds it, whatever consent
  version the share carries: a choice kept too long is a smaller fault than another person's choice taken away.
- **One choice, several people.** A row stores the first key it was made for. When that key goes and the same
  alternative still serves another held key, the row stays under that key: the server reads the dish's recipe, only
  when its stated owner is a current member; the app (`EntryChoiceWriter.withoutUnexplained`) uses the recipe in memory.
  When the recipe cannot show it the row goes, and the calendar marks the dish as it does without a choice.
- **Ten seconds.** A renewed consent is `revoke()` followed by `create()`, so a deleted share is given ten seconds.
- **What stays possible.** A phone whose sources are up to five minutes old, or a dish edited on two phones at once
  (`HouseholdWeekMerge` keeps the whole dish), can write a removed choice back until the next calendar save. A deleted
  or changed diner profile starts no server run; the next calendar save takes those choices, as before.
- **Cost.** Three queries per removal, and the household's weeks only when a key is gone. `onHouseholdWeekWritten` runs
  for each week changed.

## BUT-2598 — the original's web page inside the app (2026-12-24)

"Från {sajt}" opens the original's own page inside the app (`OriginalWebPage`). Only ordinary https sites with a name are
opened (`OriginalPagePolicy`); social sites, local addresses and other apps are refused, and the browser keeps nothing.
Four things are left as they are:

- **The plugin's script bridge.** `flutter_inappwebview` puts its own object in every page and has no switch for it. The
  app registers no handler, so a page that calls it gets no answer.
- **The file chooser.** A page with an upload button can open the phone's chooser when the user taps it. The user picks
  the file; the page cannot.
- **What is not a page change.** Pictures, scripts and, on Android, POSTs do not pass the navigation check. Mixed content
  is refused by the browser.
- **An app killed with a page open.** Its cookies stay until the next original is opened, which empties the store first.
  The privacy policy says so (section 3.3, version 1.74, text approved by Malin 2026-12-24).

Default taken after the security review of the plan; none of it reaches the recipe or the account.

## BUT-2537 — safe cards: whose cooking and whose stars reach the owner's recipe (2026-12-24)

SUPERSEDES, in the BUT-2561 del 8 entry, the `cooked` marks as a note on the week alone. Malin approved the plan and the sketch
("Ja, bygg", 2026-12-24); the details below are defaults taken.

- **Why.** A safe card is a dish cooked at least once that nobody in the family gave under three stars. Both facts live on the
  owner's recipe, and neither reached it when another member cooked or rated.
- **Cooking.** `onHouseholdWeekWritten` counts a dish newly marked on the owner's recipe (`countCookedForOwners`),
  once per write even if it stands on two days. Checked: the
  owner is a member now, the recipe is the owner's, the dish stands in the week, its day has begun by Swedish time, and the owner
  has no cooking that day or later. The writer's own dishes are counted by the phone, as before.
- **What a member can fake.** Marks and `recipeOwnerId` are client-written, so a member can give another member's recipe a date and a
  count it did not earn. Neither value is used for allergens, permissions or moderation, and both people share a household.
- **Ångra** removes the marks its own answer added, and not the owner's date and count. Taking them back would need to know what
  was there before, and another cooking may have come in between. The cost is a dish that reads as cooked once too many.
- **Stars.** `syncFamilyCard` writes average, count and lowest on every member's own recipe with that id, from the household's
  ratings; a rating removed by erasure takes the same way, and the triggers retry. A recipe holds one verdict, so someone in two
  households gets it from the one the app uses for them ("Mitt hem"); after a switch the old one stands until the dish is rated
  again. `core.ownLatestStars` is the owner's last verdict after cooking. Ångra
  leaves it, because the rules' undo list does not name it, and a dish without `lastCookedAt` is new whatever its stars.
- **Privacy.** `familyLowest` and `ownLatestStars` are the owner's alone and are left out of the member, shared, public and invited
  copies. The household index row carries `familyLowest: 2` when either is under three, and nothing otherwise: that someone did
  not like the dish, never who or how much. In a household of two the other can work out who.
- **No backfill.** Ratings given before this change reach the recipe at the next rating of the dish.
- **Two weeks.** The suggestion treats a dish on a passed day in this week or the last as probably cooked. It reads no further
  back, to save reads, so a dish nobody marks as cooked is new again after that.

## SUPERSEDES "`kTagGeneratorVersion` is 2.4.12" in the BUT-2483 PR 1 entry: two-word dishes, "med", "i", "på" and ready-made mixed foods (BUT-2483, 2026-12-24)

Found while the household answers were reviewed. "200 g räk sallad" was read as lettuce with every allergen free, and
"räkröra" as prawns free of egg and milk; "räk risotto" and "ris med räkor" were read as rice. Default taken, by the rule Malin decided on 2026-12-21: a match that leaves part
of a name unread proves nothing free.

- **Version.** `kTagGeneratorVersion` is 2.4.13.
- **Two words.** `MatchCertainty._splitDish` treats a word directly before one of the words in `_dishHeads` (sallad, röra,
  soppa, gryta, risotto, lasagne …) as "räksallad" is treated, unless one of the matched row's own names is the two
  together. Other rows of the registry are not asked, and a dish word outside the list is not covered. Leaves ("krispig
  sallad") and describing words ("färsk sallad") are left out; a kitchen ("grekisk sallad") is not.
- **First parts.** `FoodsBeside` lists the ones spelled another way than their food: räk, kräft, krabb, mussel, skaldjurs,
  jordnöts, hasselnöts, valnöts, grädd, senaps. As its own word before another ("räk ost", "räk-risotto") the row
  contains what that food, the other word and, when the registry has it, the two as one name contain: "räk pasta" holds
  crustaceans and gluten. The cost is a warning too many on a name written apart ("jordnöts smör" says milk). Written together with a match that
  lacks its allergen ("räkcurry") the row is unknown. The registry has no "skaldjur", so "skaldjurs risotto" is unknown
  and not "contains".
- **"Med", "i", "på".** The known foods after them (and after "with") are read as those in a parenthesis are: "kyckling i
  gräddsås" contains milk. A dish (`CompositeFood`) or a flavour ("räksmak") there that is no known food makes the row
  unknown. So does the last word there when the registry does not know it and `WordsBeside` does not list it ("ris med
  zhoug"); that list holds cuts, packaging, tools, states and what the food lies in. After "med" a cut, a pack
  or "smak" that says no food ("yoghurt med bitar", "chips med smak") makes the row unknown as well. So does a food before the word that
  the lookup dropped ("nudelwok med räkor", "artiskockor i vatten"). Parts of the food itself ("med skinn och ben", "med
  spad") are dropped, since the registry reads "skinn" as chicken skin, but only when `OwnParts` lists the part for the
  food before it: "oliver med kärnor" is olives, "knäckebröd med kärnor" and "bröd med oliver med kärnor" are unknown. After "i" and "på" nothing is read when the row
  says what the food is for ("smör att steka i"). A line where this adds a food is no choice line.
- **How it is made.** A food written before "stekt", "kokt", "bakad", "penslad", "friterad" or "toppad" is read ("smörstekt" holds butter).
  "Fylld", "stuvad", "panerad", "gratinerad", "inbakad" and "inlindad" are made with more than their first part, so the row is unknown
  as well, also without a first part ("stuvad spenat") unless the registry has it as one name ("stuvade makaroner").
  "Marinerad", "glaserad" and "smaksatt" count only with a first part. Without a first part, none of them count before "med", "av" or "i", which say with what.
- **Risotto.** The registry has it as a name of rice. A row that says "risotto" and names no rice is unknown.
- **Ready-made mixed foods.** `_readyDish` in `tag_phase1_allergen.dart` withholds gluten, mjölk, laktos, ägg, soja, senap
  and selleri for the names it lists. What the registry row contains still counts as contained, and the other allergens
  read as the row says.
- **Cost.** Those rows show "ej kontrollerat" more often, a flavoured food ("olivolja med citronsmak") among them. A mixed food the list does not name still reads as its row says.

## SUPERSEDES "`kTagGeneratorVersion` is 2.4.13" in the entry above: a misspelled or unread food proves nothing free (BUT-2678, 2026-12-24)

"2 msk jordnltssmör" was read as butter, and the recipe as free of peanut. Default taken, by the rule Malin decided on
2026-12-21: a match that leaves part of a name unread proves nothing free.

- **Version.** `kTagGeneratorVersion` is 2.4.14.
- **The rule.** `UnshownFood` splits a row at commas, parentheses and the like. The words that are registry names, brands,
  describing words, measures or in `_plain` are settled. Of what is left, each run of one to four words written as one, and
  the part of a word before the matched food, is compared with the registry names whose food has an allergen or an animal in
  it (`IngredientRepository.idsNear`, from memory, no read). Equal or one slip away (`isOneSlip`) from a food that holds more
  than the match makes the row unknown. It never adds a "contains" and never a free.
- **A known food nothing was read from** makes the row unknown too, when every food of that name holds more than the match;
  sulfites, and kinds of meat beside meat, do not count there, as in `RivalName`.
- **A registry name is that food.** "Mjöl" is not taken for "mjölk".
- **Measured** on the committed registry. Of 1 519 slips of 32 common allergy foods, 224 read free before and 1 after ("soba"
  for "soja", a noodle). Of 49 320 slips over the whole registry, 2 824 before and 62 after, most of them other real words.
  Of 150 misspelled rows written by someone who had not seen the rule, two slips and English among them, 19 before and 3
  after. Of 3 343 real rows, 21 of the 2 864 with something free lost it, some of them because they do name another food.
- **Not covered.** Two slips in one word, a slip that makes another real word ("lax" as "max"), the words in `_plain`, and
  what follows "till", "för", "att", "se", "utan", "ej" and "inte".
- **The household's answer** for such a row counts for that household as for any unknown row: they say what the food is.

## Stavfel i sökrutorna (BUT-2679, 2026-12-24)

- SUPERSEDES "The shared-content search, which matches the whole typed phrase, is left alone" in the BUT-2628 typed-no line: every list search box that finds nothing as typed, shared content included, shows the names fewest slips away (`TypoSearch`; shared content by title and sender only), never for a query holding "utan" or a "-fri" word; recipe search keeps its own correction (BUT-2679, the shared-content half chosen by the coordinator 2026-12-24, not by Malin)

Why: Malin asked (2026-12-24) that the app tolerate misspellings. Exact hits are unchanged; the guess runs only on an empty result, over items the box already holds, so it reads nothing more and lists nobody the box could not list before.

## SUPERSEDES "`kTagGeneratorVersion` is 2.4.14" in the BUT-2678 entry: a row that leaves open what is in it proves nothing free (BUT-2683, 2026-12-24, default taken)

It also supersedes, in the BUT-2483 entry of 2026-12-24, that "marinerad", "glaserad" and "smaksatt"
make a row unknown only with a first part.

- **Version.** `kTagGeneratorVersion` is 2.4.15.
- **The rule.** What a row leaves open only takes a FREE away. It never adds CONTAINS.
- **Prepared with something.** "Marinerad", "glaserad", "smaksatt" and "kryddad" make the row unknown on their
  own, unless the row goes on with what ("marinerad i olja").
- **Any sauce, spice mix, marinade or filled food.** "Sås", "currysås", "kryddmix", "kryddor",
  "marinad", "glaze", "dumplings", "vårrullar" and "piroger" are unknown.
- **A word nobody knows.** Alone after a comma or in a parenthesis ("ris, zhoug") it is one more
  food, and the row is unknown. Words that say how the food is handled, or a wish ("gärna",
  "efter smak"), are not. An unknown word elsewhere on a row is still not seen.
- **A cut without its animal.** "Bog", "stek", "färs", "bringa", "filé" and the like
  (`UnsaidAnimal`) are never free of fläsk or nötkött, nor of the diets that rule them out. Neither is any other
  meat whose registry row names neither pork, beef nor poultry when the text names no animal
  ("grytkött", "skav" read as reindeer, "paté"). "Köttfärs" is still beef and so free of
  fläsk (BUT-2608).
- **Bought foods.** Breaded fish and nuggets never prove ägg, mjölk, soja, selleri or senap free.
  Vegetable mixes never prove selleri free. Wok mixes never prove gluten, soja, sesam, senap or
  selleri free. Curry, garam masala, taco, grill and kebab spice never prove selleri or senap free.
  A list by registry id (`UnknownMake.someMakersAdd`) and curry pastes withhold what the usual recipe or many
  makers have and the registry row leaves out: za'atar sesam, tapenade and ponzu fisk, kimchi
  kräftdjur, blötdjur, soja and gluten, "nötter" jordnötter, müsli, krutonger and others.
- **Pantry matching.** A recipe asks neither for the water a food lies in nor for a name that stands
  for what the row leaves unsaid.
- **Substitutes.** `SubstitutionSafetyFilter` gives no clear answer on fläsk or nötkött for such a
  cut. It does not read what makers add (`UnknownMake`).
- **"Samt"** is read as "och".
- **Not covered.** Meatballs, gnocchi and pesto without a
  maker are read as before.

## SUPERSEDES the sulfite exception in the BUT-2608 entry and the "torkad frukt" pick in the BUT-2483 entry of 2026-12-08: dried fruit is never free of sulfites (BUT-2683, Malin 2026-12-24)

The parser drops "torkade" before the registry is asked, so "torkade aprikoser" was read as fresh
apricots and free of sulfites. Malin chose "Ja, visa Ej kontrollerat" on the decision card.

- **The rule.** A row that says a fruit is dried, and the registry's own dried fruit without the
  sulfite property (korinter, mjuka katrinplommon, bananchips), is unknown for sulfites
  (`DriedFruit`). Its other allergens read as before, so the row is not unknown as a whole.
- **Choices and substitutes.** Dried fruit is no pick for a household that avoids sulfites, and
  `SubstitutionSafetyFilter` gives no clear answer on it. "Frukt" is still picked with "läs förpackningen".
- **Contains stands.** "Russin" and the other rows the registry gives sulfites still contain them.
- **Read as before.** Freeze-dried fruit, fruit said to be unsulphured, dates and coconut
  without "torkad", candied fruit and "bakaprikoser".

## Pinterest links are followed to the source page (BUT-2484, 2026-12-24)

A Pinterest link is followed on the phone: the app reads the pin's public page and imports the source page its `og:see_also` or `pinterestapp:source` tag names, otherwise reads the link as before; Pinterest's terms forbid automated reading and are taken up again before open launch; no remote flag (BUT-2484, Malin 2026-12-24, card "Ja, för testgruppen"; not tried against a real pin)

Asked because Pinterest's terms (read 2026-12-24) forbid automated access without permission. Malin chose to build it for the test group, as for TikTok and Instagram. Policy 1.77 names it.

## SUPERSEDES "`kTagGeneratorVersion` is 2.4.15" in the BUT-2683 entry: "budgetvänlig" means at most 100 kr per kilo (BUT-2495 del 0, Malin 2026-12-24)

- **Version.** `kTagGeneratorVersion` is 2.4.16.
- **The rule.** Every main ingredient is known, at least one of them has a price that counts, and none of those
  costs over 100 kr per kilo (`TaggingThresholds.cheapPricePerKilo`) or is in the premium class. It replaces "none is
  premium" (Malin 2026-10-30). The menu wish "billig" and the recipe search read the same tag.
- **What does not count.** Spices, fats, butter, sauces, baking goods, sweeteners and drinks
  (`TaggingThresholds.groupsWithoutPrice`), a default taken: so little is used that a price per kilo misleads.
- **An unknown price withholds the tag.** Too few cheap dishes is better than a wrong one, so a food a user added
  without a price never gives it.
- **The prices are estimates.** 596 rows of the ingredient registry got a new price or class, set by judgement and
  spot-checked against PRO's price survey of November 2025 and Coop's unit prices of December 2026. No list was copied,
  and no price is shown in the app.
- **Cost.** On 88 measured dinners the tag went from 64 to 33. Until the cheap week is built (BUT-2495 del 2) "billig"
  is still a demand in the menu, so more places can stay empty. Lax, torsk, räkor and many cheeses are now premium, so
  a title word such as "festlig" can give such a dish "lyxig".
- **Order.** The registry prices must be in production before an app with 2.4.16 is released: a recipe tagged on the
  old prices is not tagged again until the next version.

Malin chose "Bara det billigaste" on the decision card.

## The feed row for a published recipe, and "Sparat av" (BUT-2525, 2026-12-24)

Malin approved the plan on 2026-12-24. The choices a reviewer is likely to question:

- **One row per person and day.** Twelve recipes put on the profile the same day are one row, not twelve. The id is
  `published_{uid}_{Stockholm day}`, so a repeated or late trigger writes the same row again.
- **The server writes it alone.** `firestore.rules` refuses a client row of the type and a client row under such an id.
- **Off until the apps know it.** `ActivityEventType.fromString` reads an unknown type as a cooked recipe, so new rows are
  written only while `system/config.publishedFeedEnabled` is true. A row already written is still updated and removed when
  it is off. The counts and `publishedAt` do not wait for the switch.
- **No backfill.** Recipes already on the profile when the switch goes on give no row. There are no users before the test group.
- **The choice and a hidden profile** stop new rows. Rows already written stay until they are erased with the account.
- **The count is approximate by choice.** It counts accounts holding a copy of the public recipe and stops at 100 copies
  read, so a popular recipe does not cost a read per saver. `copiedFromRecipeId` is written by the saver's client, and the
  rules do not check it against the public recipe: the harm is a wrong number the owner alone sees, and up to
  200 reads for each write that moves the id from one recipe to another. The number must not be
  used for safety, ranking or moderation.
- **Erasure.** The row and the counts go with the account, and `eraseCopiedFrom` takes the recipe id off other people's
  copies together with the person.

## SUPERSEDES "`kTagGeneratorVersion` is 2.4.16" in the BUT-2495 entry, and "not covered: meatballs" in the BUT-2683 entry: ready-made seasoning and margarine (BUT-2688, Malin 2026-12-24)

- **Version.** `kTagGeneratorVersion` is 2.4.17.
- **Malin's choice.** On the card "Vilka fler varor ska visa 'Ej kontrollerat' i stället för 'fri'?" she chose
  "Färdigkryddor och margarin": neither shows as free of gluten, mjölk or soja. Laktos follows mjölk. She was offered curry
  and garam masala, and "eller annan X", and did not choose them.
- **Margarine and gluten.** Margarine seldom holds gluten. It is withheld because the card named all three for both.
- **"Smör eller margarin" is still a choice.** Malin's "Ja, men med varning" (2026-12-08, BUT-2483) stands: beside another
  food, margarine is picked for a household that avoids mjölk, and the choice says "läs förpackningen"
  (`kPackageCheckedProperty`). That holds for mjölk and laktos, not for gluten or soja. The recipe's own status follows the card of 2026-12-24.
  So a household that avoids mjölk together with gluten or soja gets no margarine pick, and reads the line as containing mjölk.
- **Seasoning is listed by id** (`UnknownMake._readySeasoning`), since whole spices for baking and pickling also end in "krydda".
- **Bought foods, default taken.** Chilli oil: jordnötter, sesam, soja. "Dressing": sesam. Ganache, which "chokladkräm" is a
  name of, and truffles of it: trädnötter, gluten, soja. Hamburgers: gluten, soja. Meatballs: gluten, mjölk, laktos, ägg, soja.
- **Pig read as something else.** "Pluma" was read as plum and "ibericogris" as "ris". Such a word matched to a food that is
  no pork makes the row unknown.
- **"Grill krydda" in two words** was read as pepparkakskrydda. "Krydda" beside or without another word is now unknown,
  unless the registry has the whole as a name.
- **Diets are not touched.** Margarine still reads as vegan although its milk is not checked, as "dressing" already did.
- **Not covered.** Sulfites in bought sauces and pastes, selleri in falafel, soja and lupin in vegetable mixes.

## SUPERSEDES the allergen rows on the recipe page head: small tags, "Hantera taggar" and "Säg vad varan är" (BUT-2483 PR 2, Malin 2026-12-24)

Source: Malin 2026-12-24 12:23 to 12:29 ("alla tre"), 12:57 (card "För alla") and 15:18 (card "Ja, ta in texten"), and the
approved sketch 3. Ledger rows R-83, R-84, R-85, N-02 and N-60.

- **Retires**, in the recipe-page head entry (Malin 2026-12-11) and the entries of 2026-12-21 and 2026-12-22, the red row
  "Innehåller …", the row "Ej kontrollerat: {allergener}" with `RecipeAllergenRow.uncheckedKey`, and the short note inside
  the red row. Also R-61's shared card: the card holds the waiting row alone.
- **The tags.** Each tracked allergen has a tag of its own under the fact row (`RecipeAllergenRow.tagKey`): red with the
  allergen's name when it is contained, neutral "Mjölk ej kontrollerat" when it is not checked. "Blir … om du väljer …" stays
  as rows, and the note "Automatiskt bedömt, läs förpackningen" stands under them. The whole area is one button that opens
  "Om receptet". The status source, the conditions for being shown and the full disclaimer are as before.
- **"Om receptet"** shows allergens and diets as rows, the warnings first. A row says when it rests on the household's answer
  ("Enligt hushållets svar om …") or on the reader's own correction. A contained allergen that rests on the household's
  answer has no such note: that status is in the recipe's ordinary result, which does not say where it came from.
- **"Hantera taggar"** corrects tags, allergens and diets. Taking away a warning asks first and names what it was found in.
  "Innehåller inte" on an allergen that is not checked asks first too, without saying it was found.
  "Passar" for a diet the app itself does not call suitable asks on its own. The reader takes back their own corrections here
  ("Appen avgör") and no longer with a button in "Om receptet".
- **The log.** Diet corrections are not logged yet. Ångra after a save puts the old corrections back but leaves the row
  in `tag_overrides_log`. Default taken: the log is a record of what was pressed.
- **"Säg vad varan är"** stands on an unknown food in "Om receptet" and "Näringsvärden". SUPERSEDES "No screen uses it yet"
  in the PR 1 entry above. A teenager and a reader of someone else's recipe see the names and no button. A food on a line
  that cannot have an answer is listed without one.
- **What it does not reach.** Once the registry learns a food, its line no longer asks, so an answer stored for it cannot be
  taken away in the app. The next time the recipe is marked the line is read without it. On a recipe someone else owns, the
  status follows when the owner's phone marks the recipe again.
- **Nutrition.** A line the table does not know, or knows only as a relative, is counted as the food the household says it
  is, after the household's own pick for that line (`NutritionMeaning`). The answers are asked for only when a line leaves
  room for one.
- **The strip setting is gone** (N-02). The app neither reads nor writes `showNutritionStrip`. The rules never named the
  field, so an older app can still write it. A value already stored is left as it is, and the Art. 15 export still gives it
  with the rest of the settings document.

## BUT-2689 — the import's hidden browser (2026-12-25)

The browser an import reads a page with (`WebScraper`) is held to `PublicHosts` and the
YouTube rule: for each page change, for the address the markup is read at, and by site once
the text has been read. Left as they are, like the visible browser's in BUT-2598: pictures,
scripts and, on Android, POSTs inside a page are not judged as they load, and a frame is held
to its literal address only, with no name lookup. What
stands in a frame from another site is not read into the recipe.

**Why:** the import only takes what stands at an address it has judged; judging every request
inside a page would mean fetching ordinary recipe sites another way. Default taken after the
security review.

## SUPERSEDES "`kTagGeneratorVersion` is 2.4.17", "Diets are not touched" and "Not covered" in the BUT-2688 entry of 2026-12-24: the bought foods that were still shown as free (BUT-2688, 2026-12-25)

- **Version.** `kTagGeneratorVersion` is 2.4.18.
- **Two questions to Malin (cards 2026-12-25), built as proposed.** Margarine and cooking fat ("matfett") prove no dish
  vegan; bouillon, breadcrumbs and chilli sauce, whose milk is not checked either, still do. Harissa, gochujang, kimchi,
  tapenade, ajvar, worcestershire, hoisin, "dressing" and the unnamed "fond" are not free of sulfiter; ketchup, mustard,
  soy sauce, mayonnaise, pesto, sriracha, sambal and the named stocks still are.
- **"Smör eller margarin" is still a choice** for a vegan as for a household that avoids mjölk, with "läs förpackningen".
  "Matfett" now follows the same rule (`kPackageCheckIngredients`); before, it was picked without the warning.
- **Default taken, by registry id.** Örtsalt, which "kryddsalt" is a name of: gluten, mjölk, laktos, soja. Maggi: mjölk,
  laktos, soja, selleri. Matfett: mjölk, laktos, soja. Vitlökssås, which "kebabsås" is a name of: senap. Falafel of every
  kind: selleri. Vegetable mixes: soja.
- **"Hamburgare" with no animal** is not free of fläsk. "Hamburgare av nötkött" is. "Köttfärs" stays beef (BUT-2608).
- **"Krispig chili (i olja)"** is unknown: it was read as chilli and oil. "Ibericogrisen" is pig like "ibericogris".
- **Left as they were.** Garam masala and trädnötter, chocolate and trädnötter, vegetable mixes and lupin, harissa with
  senap or selleri, dressing and fisk: not what the usual recipe holds.

## SUPERSEDES "`kTagGeneratorVersion` is 2.4.18" in the entry above: rows read as the wrong food (BUT-2692, 2026-12-25)

- **Version.** `kTagGeneratorVersion` is 2.4.19.
- **A food written as two words.** "Kebab krydda" was read as garlic sauce and "kyckling färs" as chicken. Two words the
  registry has as one name are now read as that food. Left as before: a first word that only describes ("färsk ost" is
  not "färskost"), a first part `FoodsBeside` reads ("räk ost"), and two words that are a registry name themselves.
  A row that still names a food the match lacks stays unknown ("mandel mjölk" names milk).
- **A food name inside another word.** "Grönsaker" held "sake" and "vegetariska" held "riska". A name that ends another
  registry name or a describing word is not read.
- **What a row says it is not.** The words after utan/ej/inte do not say which animal a cut or a hamburger is, so
  "hamburgare utan nöt" is not free of fläsk. It still reads as containing nötkött, which is the registry's hamburger;
  a needless warning is the accepted cost.
- **Vegetarian hamburgers are unknown.** The registry's burger is vegan, and a vegetarian one may hold egg or milk.
  "Vegansk hamburgare" is a name of it; its soy, gluten, milk and egg stay open as before.
- Default taken, not asked.

## "Har du hemma?": what counts as at home, and the answer (BUT-2491, Malin 2026-12-24)

- **Decided.** Malin approved the plan with the card "Ja, men utan 'Kanske hemma'": no mark on uncertain rows, and a house
  on every unbought row instead, since people have food at home that is not in the pantry.
- **`addedAt`** is reused as "last bought or confirmed" rather than adding a field, so no rule, export or erasure changes.
  Rows from before keep their date; a missing one is an unknown age. Unknown fresh food is bought again.
- **The table** is generated because the registry lookup is asynchronous and the list may cost no extra reads. A new ingredient is judged by its words and its aisle until the table is rebuilt.
- **The need, not the row.** A partly covered row shows only the difference, so the answer raises the pantry to what the
  row's dishes ask for; otherwise the row returns at the week's next follow.
- **Undo** compares `addedAt` with what the write set. Without that, a later purchase by the same person would be erased,
  since the household guard only checks who wrote last and the own pantry had no check.
- **"Slut"** removes a row only if its `addedAt` is still the one the sheet showed, so a purchase made meanwhile stays.
  The row is read just before the delete, not in a transaction, so that it works offline.
- **Accepted races.** Two people on the same household row, and writes queued offline, as the household list lines of
  2026-12-16 already accept for check-offs.
- SUPERSEDES the take-back description in the H-39 entry; the rest of that entry stands.

## SUPERSEDES "It does not read what makers add (`UnknownMake`)" in the BUT-2683 entry: substitutes and answers follow the allergen label (BUT-2692, 2026-12-25)

- **Substitutes.** `SubstitutionSafetyFilter` gives no clear answer on an allergen `UnknownMake` leaves open for a
  matched row. It vouches for a food only where the tagger reads the same food as free, measured over every registry row.
- **Margarine is not suggested for butter** to a household that avoids mjölk, default taken. The pick of 2026-12-08
  ("Ja, men med varning") is for a choice the recipe itself states, with "läs förpackningen"; the substitute row on the
  recipe page has no place for that warning.
- **"Säg vad varan är".** A food with something left open says "Läs förpackningen" where it is chosen (`FoodAllergens.readPackage`).
- **Not covered.** The shopping list's reminders say only what the registry says a food holds, and the lists of
  substitutes that claim no safety (cooking mode) are not filtered by allergens.

## Misspelled words in the week's wish (wish slips, 2026-12-24)

- **Decision.** Malin 2026-12-24: put clear slips right and show what was read ("Ja, och visa vad som lästes"), shown as
  one row under the field ("A: En rad under rutan"). Diets and allergies always ask first.
- **One word can be meant.** A word is put right only when the parser could not read it (or only guessed), it is a likely
  slip of words that all mean the same thing, and it is not a real word near one (`wordsNearWish`).
- **No demand gets weaker.** The wish is read again with the word put right, and the reading is used only when every
  allergen, diet, no and per-dish demand it had is still there.
- **Diets ask.** The parser used to take "vegetarsk" for "vegetarisk" by its Levenshtein fallback. In the week's wish, the
  change field and fixed days it now asks; the recipe search still guesses, since a wrong guess there only hides recipes.
- **"-fri" words ask.** "mjölfri" can mean flour or milk, and was read as milk-free.
- **Cost.** A misspelled diet takes one tap more than before. A slip that is itself a word is not seen.
- **Nothing is stored.** The slips live in memory with the reading. The typed wish is kept as before, as typed; a personal
  fixed day is saved with the word put right.

## SUPERSEDES "Margarine and cooking fat ("matfett") prove no dish vegan" in the BUT-2688 entry of 2026-12-25: margarine is vegan again (BUT-2688, Malin 2026-12-25)

- **Decision.** Malin 2026-12-25, card on margarine: "Ja, låt det vara veganskt". A dish with margarine or matfett can read
  as vegan while its mjölk is "Ej kontrollerat". Matfett follows margarine, which the card named.
- **Unchanged.** Mjölk, laktos and soja stay open for both, gluten for margarine, and "smör eller margarin" is still a
  choice with "läs förpackningen".
- **Sulfiter.** Malin 2026-12-25, card on bought sauces: "Bara de som ofta har sulfiter", which is what 2.4.18 built.
- **Version.** `kTagGeneratorVersion` is 2.4.20.

## SUPERSEDES "`kTagGeneratorVersion` is 2.4.20" in the entry above: wild boar, corn tortillas and gluten-free bread (BUT-2695, 2026-12-25)

- **Version.** `kTagGeneratorVersion` is 2.4.21. All of it is a default taken, reported to Malin.
- **Wild boar is pork.** The registry's vildsvin rows have the property, so fläsk, halal and kosher read "innehåller".
- **"Vilt" names no animal** (`UnsaidAnimal`), so "viltkött", "viltfärs", "viltkorv" and "viltfond" are not free of fläsk.
  Nötkött is open for them too, as for every cut with no animal, although game is not beef. "Hjort (vilt)" and "vilthare"
  are read the same way, more careful than they need to be.
- **Majstortilla** is not free of gluten: many are baked with wheat flour. "Glutenfri tortilla" is, and so are tacoskal.
- **Glutenfritt bröd, kex and ströbröd** are not free of ägg, mjölk, laktos or soja. The two rows of lasagne sheets that
  had no ägg are not free of it.
- **Diets otherwise as before.** "Vegetariska köttbullar" and "glutenfritt bröd" still read as vegan while ägg is
  "Ej kontrollerat", as Malin's answer on margarine of 2026-12-25. Glutenfri pasta is not open for ägg, like other pasta.

## SUPERSEDES "`kTagGeneratorVersion` is 2.4.21" and "Glutenfri pasta is not open for ägg" in the BUT-2695 entry above: the other gluten-free foods (BUT-2695, 2026-12-25)

- **Version.** `kTagGeneratorVersion` is 2.4.22. Default taken, reported to Malin.
- **Glutenfri tortilla** is not free of ägg, mjölk, laktos or soja, like glutenfritt bröd.
- **Glutenfri mjölmix and glutenfritt mjöl** are not free of mjölk or laktos: Semper Mix, Schär Mix and Finax Original
  list skimmed milk powder. Ägg and soja stay free: none of the six mixes read on 2026-12-25 lists them.
- **Glutenfri pasta** is not free of ägg, since tagliatelle and fresh pasta are sold with it. **Glutenfri spaghetti** stays
  free: it is maize and rice.
- "Majspasta" and "rispasta" are names of the pasta row and follow it.
- **Diets unchanged.** These foods can still read as vegan while ägg or mjölk is "Ej kontrollerat", as in the entry above.

## Unknown foods and corrections without a name (BUT-2483 del D, 2026-12-25)

- **What is stored.** `analytics/ingredients/food_corrections/{sha256}`: a food's name, the kind of correction, its target,
  a count and two dates. No account, recipe or raw line, so there is no erasure step, no Art. 15 section and no way to
  withdraw one. The older tally `unmatched` follows the same gate and the same year from now on.
- **Basis.** Legitimate interest, `docs/legal/food-corrections-lia.md`. Malin approved the policy text on 2026-12-25
  ("Ja, publicera texten"); the assessment itself has not been put to her.
- **Gate.** `system/config.foodCorrectionsEnabled` must be `true`, the account an adult's and not a guest's, and
  `shareFoodCorrections` not `false`. The server decides; the app checks the same things to spare the call.
- **Which food was meant.** The app reads each line of the recipe on its own with the ordinary tagger. A correction is sent
  only when exactly one line gives the verdict that was corrected. Otherwise nothing is sent.
- **Halal and kosher are never sent**, since a correction can hint at a religion. The plan said "kost" without
  exception; the exclusion is stated in the policy text Malin approved.
- **Counts are submissions.** A device sends the same correction once, but two devices, or a cleared list after sign-out,
  count twice. The admin list shows a correction from three.
- **Undo and offline.** "Ångra" does not take a sent correction back. Without a connection it is dropped (N-66).
- **A hand-rolled client** with a real adult account can send invented corrections, 40 a day, 300 new ones a day in all.
  Nothing is changed by the list itself: an admin reads it and changes the registry by hand.

## A week's dish is judged with its swaps made (BUT-2488 part 1, 2026-12-25)

- **Why reading comes before writing.** A swap can make a safe dish unsafe: oat cream holds gluten. An app that does not
  read swaps would call that dish free, so no swap is written until the lowest allowed app version reads them.
- **One way in.** `SwappedDish.asCooked` gives the dish to judge. The calendar, leftover lunchboxes, fixed days,
  "Vilka äter?", "Vad vill du ändra?" and the recipe page opened from the week ask it before they judge.
- **Not known is said.** While the reading is missing, or a substitute is not read whole as one known food, nothing reads
  free, and the calendar marks the dish whatever the person chose for unknown dishes. That setting is about recipes the
  registry cannot read, not about a change the app has not read yet.
- **Corrections.** A person corrected the recipe as written, so their FREE does not follow to the swapped dish; CONTAINS
  does, and UNKNOWN takes a FREE away.
- **Rows from later versions** are kept as stored and never dropped, since a dish that lost its swap would be judged as
  the recipe is written. They do not count against the cap when read.
- **Removed table rows.** An automatic swap lapses with its row; a person's own choice is theirs and stands.
- **Known limits.** The verdict is only as good as the registry: a food whose row leaves out what some makers add reads
  free here as it does in any recipe.

## SUPERSEDES "the lists of substitutes that claim no safety (cooking mode) are not filtered by allergens" in the BUT-2692 entry: one substitution table (BUT-2488 part 1, 2026-12-25)

- **The source** is `docs/tagging/data/Butlery_Substitutions.csv`, built into the app by `tools/substitution_build.dart`;
  nothing is read from Firestore. The collection `ingredient_substitutions` has no reader left in the app.
- **Safety** is read from the registry each time. The column "passar när" says what a row was written for and is never
  shown as a promise.
- **Review.** The rows were written by Claude and read by a separate Claude run; only rows with a reviewer are built.

## Swaps are carried everywhere before one is written (BUT-2488 part 2, 2026-12-25)

- **SUPERSEDES** "written by no app yet" and "no swap is written until the lowest allowed app version reads them" in the
  part 1 entry. There are no users before the test group, so no older version is waited for (Malin 2026-12-25). The flag
  `enable_dish_swaps` holds back new swaps until the views, the rules and the functions are in. It gates `WeeklyMenuPlanViewModel.swapRows` and the views, not `firestore.rules`.
- **Carrying ignores the flag.** Ångra, a box, a move, a merge and the server's copies keep an existing swap whatever the
  flag says; dropping one would make the dish read as the recipe is written, and oat cream would pass as free of gluten.
- **An app from part 1** keeps the row on the week, but its shopping list buys what the recipe says and its box saves drop
  `swaps`. Accepted: nobody but Malin has such an app.
- **Rows.** `SwappedRows` is the one reading of which rows are replaced; the shopping list, the pantry, "Hur gick veckan",
  the thaw reminder, cooking mode and boxes all ask it. The recipe itself is never changed.
- **Cooked food** (`alreadyCooked`): a swap that no longer fits the recipe lapses for a dish still to be cooked, but makes
  a box "Ej kontrollerat", since the food was made with it. Same-week leftovers are read that way too.
- **Boxes** store `ingredientIndex`, `lineHash` and `chosen` and nothing about who or why. The rules bound the list to 12
  and check no element. When two boxes with the same id are merged and their swaps differ, the box is marked unreadable.
- **SUPERSEDES** "and `reasonKey` one of the allergen and diet keys" in the household-week `variants` entry (H-56/H-57) for
  a row that is no choice, "keeping only `id, day, slot, recipeId, recipeTitle, recipeImageUrl` per dish" in the del 5a
  entry (the copy also carries those rows, reason and person removed), and H-84's removal for a swap: it stays and loses
  its reason (`onHouseholdAllergenShareWritten`).
- **The household week's cap** of eight is shared by two savers. The later one's swapped dishes go back (a new one goes out) and are named in
  "Din ändring kom inte med", instead of being cut in silence when the week is written.
- **The tray** for dishes without a place holds recipes only, so a swapped dish that lands there loses its swaps and is
  placed, and judged, as the recipe is written.

## SUPERSEDES "nearest `meal-prep` middag" in the meny-inkop 3c entry: what makes lunchboxes and leftovers (BUT-2540, 2026-12-25)

- **Decision.** Malin approved the plan 2026-12-25: the same rule decides leftovers for dinner and lunchboxes. `ReheatRule`
  reads the recipe's name, rows and tags. The tag missed köttfärssås, chili and lasagne, and took carbonara and prawn soup.
- **Not a tag.** Nothing is stored, so no recipe is retagged. The user's own correction of the tag still wins.
- **When unsure it says no.** Fish and shellfish are always no.
- **Not safety.** It is about quality. Allergens are judged beside it, by the checks that were there.
- **Cost.** Some dishes that would do are not used. The rule reached lunchboxes with no switch to turn it off.

## Leftover evenings are judged again after an edit, a hand-made box is not (BUT-2540, 2026-12-25, default taken)

- **What.** An evening the app made of leftovers is a box at middag marked `dinner`. The mark is what separates it from a
  box someone put there by hand, which keeps the meny-inkop 3c behaviour. Do not harmonise.
- **Safety.** Placed only when everyone eating that evening passes the bar the suggested lunches use. After an edit that
  touches it, it is judged again; one that no longer holds becomes a safe dish or an empty evening. That also runs with
  `enable_leftover_dinners` off, since such weeks may exist.
- **Merge.** Two members' saves of a household week are merged with nobody to judge: an evening that stands otherwise than
  either saved it is removed and the evening left empty. "Lägg i menyn", a copied
  week and a template put on a week do the same.
- **Older app.** It drops `dinner` on save. The box is then an ordinary one: the calendar marks it, nothing re-judges it.
- **Unknown eaters.** With neither "Vilka äter?" nor the household size filled in there are no leftovers.
- **Rules.** `firestore.rules` bounds the box keys as before and does not check `dinner`, which the reader does.

## SUPERSEDES "a matched bouillon, fond, sausage or sauce row never proves gluten, mjölk, laktos, soja or selleri FREE" (BUT-2572), the seasoning and margarine halves of BUT-2688, and "`kTagGeneratorVersion` is 2.4.22" (BUT-2695): usually free reads as free (Malin 2026-12-25)

- **The rule.** Malin, 25 December: "Om varor "vanligen" är utan en viss sak så säger vi det också. Men med en info om
  detta när man sätter upp allergier första gången." The line is hers too: "vi kör 1 av 5". A food where at most one
  Swedish product in five has the substance reads FREE of it. One where more have it reads UNKNOWN, also where the
  registry calls it free: hamburgerbröd (mjölk, ägg, sesam), knäckebröd (sesam), ketchup (selleri).
- **The cost is known and accepted.** Up to one product in five has what the app says it is free of. The sheet at the
  first stored allergy, the note on the allergy page and the disclaimer all say so, and tell the reader to read the package.
- **Counted, not guessed.** `UsualMake` holds the count for each food: 7 690 Swedish products with an ingredient list in
  Open Food Facts, sorted by hand, 2026-12-25. Traces do not count. Nuts and peanuts are never freed. A row without a count is as `UnknownMake` has it. The test lists every freed pair.
- **Pooled counts.** Falukorv, varmkorv, prinskorv, kycklingkorv and ölkorv are one count (0 of 35), broth and fond one
  except for sulfiter, and so are vegetarian mince, balls and schnitzel, and five ready-made soups.
  Matfett follows the margarine count. Quorn, vegetarian burgers and sausages are not in it.
- **Every older "never proves … free" line** for a food with a count gives way to the count, soups, patés, potato salad,
  ice cream, breaded fish and chocolate (gluten) included. The exact list is in `usual_make_test.dart`.
- **No least number of products.** Malin, 26 December: "vi får jobba med det vi har. Finns färre än 10 så är detför att de
  inte finns fler och då kommer ju användarna inte möta andra. I alla fall inte troligen". A count may rest on one product.
  So taco, fajita, tandoori, curry and garam masala, chilisås, söt chilisås, ströbröd and some forty more follow the same
  line, and chorizo (mjölk), bratwurst (gluten, senap), inlagd gurka (senap), filodeg and glutenfri pasta (soja), aioli
  (senap) and kex (sulfiter) are no longer free.
- **Where her premise does not hold**, the food stays open. Mae Ploy's red curry paste, sold at ICA, has shrimp paste and
  is not in the data, so currypasta is not free of kräftdjur. Vegansk yoghurt, grädde and fraiche stay open for soja:
  the ones read are oat or coconut, and the soy ones go by another name. Default taken, reported to Malin.
- **Seasonings not read** (cajun, jerk, kebab, shawarma, pizza, fish, chicken, steak) and falafelmix,
  quornfärs and quornbitar have no count and stay as they were. The one miso read is white, and others have barley, so
  miso is not counted.
- **Meatballs are untouched**, although 23 of 27 bought kinds have no breadcrumbs: home-made ones do.
- **Mörk choklad** is a food of its own, free of mjölk (3 of 25), gluten and soja: "håller mörk choklad som fri från
  mjölk". The normalizer keeps "mörk choklad" as written; it used to fall to "choklad", which contains milk. Lines that
  offer another chocolate beside it, "mörkchoklad" and "70% choklad" still read as chocolate with milk. Mörk choklad now
  reads as vegan too, as margarine does.
- **Advice is stricter than the label.** `SubstitutionSafetyFilter` and `FoodAllergens.readPackage` use
  `UsualMake.mayHold`, so margarine is not suggested to someone who avoids mjölk, though a recipe with it is free. A
  choice ("halloumi eller falukorv") says "läs förpackningen" when the picked food is only usually free of something.
- **Margarine with less than 60 % fat** on the row is read as lättmargarin, which contains mjölk.
- **A household's answer** ("it is margarine") follows the same rule as the row itself.
- **Diets are not counted.** "Dressing" and "hamburgerbröd" still read as vegan while ägg is "Ej kontrollerat", as before.
- **Version.** `kTagGeneratorVersion` is 2.4.23.

## An import keeps a row it is unsure of, and what a merge can still lose (BUT-2699, 2026-12-26, default taken)

- **Why.** A row left out at import is never read for allergens, so its food is neither "contains" nor "not checked".
  A row too many is seen in the form and removed by the person.
- **Unknown unit from the AI.** "2 kopp mjölk" keeps its text and its food and gets no amount. BUT-516 dropped such a row
  to keep a misread amount out of the shopping list and the scaling; an empty amount keeps it out too. Between two rows
  of one food, the one with a known amount is kept. Two known units ("3 dl", "2 msk") keep the first.
- **Two readings of one page.** When one list wins whole, foods only the other has are added if the two share at least
  half of the shorter list, and more than half for a food without an amount. Below that it is taken for another list: the
  page's menu, or the recipe in another language. A food in such a list can still be lost.
- **The AI's whole list** is still rejected when one name in it is unusable. The other readings of the page then stand.
- **Left out on purpose.** Whole lines that are never food: "Glutenfri", "Laktosfri", "Vegetariskt", "Dessert"
  (`NeverFoodRows.isLabel`). "Glutenfri pasta" is a row.
- **A row too many, on purpose.** A pasted text whose first line is food in lower case, right over an amount
  ("pannkakor", "senap"), gives the word as title and as a row, since it can be the first ingredient. A line between two
  foods in a list ("visste du att") stays too.
- **Still lost.** In a pasted text with no "Ingredienser" over the list, a long line that does not open on food ("En stor
  klick smör eller en skvätt olja till stekning …") above the first amount, or a blank line below the last one.

## Malt, rye, stout and krill were read as other foods (BUT-2700, 2026-12-25)

- **What was wrong.** "malt" was read as the fish "mal" and so free of gluten, "rye" as whisky, "krill" as cured mackerel,
  "räksmörgås" as goose; stout, porter and cornflakes had no gluten in the registry.
- **The rule.** A Swedish neuter noun takes "-t" after a vowel, so a bare "t" after a consonant makes another word. "mal",
  "ale" and "rye" end or open too many other words to be found inside one.
- **Counted on Open Food Facts, 2026-12-25,** against Malin's limit of one in five, on the Swedish products that exist, however
  few. Cornflakes: six of six with an ingredient list have barley malt. Julmust: three of three. Both contain gluten. Rice
  Krispies have it and plain puffed rice does not, so puffed rice is unknown. Hazelnut cream: none, so it stays free.
- **Defaults taken.** Påskmust, the same drink as julmust but with no list found, is unknown for gluten. Rye grain is unknown
  for alcohol, because "6 cl rye" is a drink.
- **Existing rows.** The CI sync refuses a new id, so malt is an alias of barley, rye grain, wheat berries and malt sugar.
- **Not covered (BUT-2702; malt powder solved 2026-12-27, see the end of this file).** "maltpulver" reads free of milk though some is malted milk powder. "asparagus" is still said to contain
  fish ("asp"): a false warning, not a false free.

## SUPERSEDES the writer half of the `listData` entries (BUT-1716, BUT-2093) and "and a one-off share" (BUT-2485): the one-off shopping-list share is removed (Malin 2026-12-25)

Malin, 2026-12-25, decision card "Ta bort den gamla listdelningen under 'Delat med mig'?": "Ta bort den".

- **What went.** `ShoppingSocialShareModule`, `ShoppingShareViewModel`, the "Listor" tab under Delat med mig and the read
  chain only that tab used. No screen started such a share before the removal. Retires, as descriptions of current code:
  "`ShoppingSocialShareModule.shareWithFriends` stores `listData` without any key of" (BUT-2093), "written by
  `shopping_social_share_module.dart`, carrying the same four per-item name fields" (BUT-1716) and "and a one-off share
  copies the list into `shared_content.listData`" (BUT-2485).
- **What stands.** No app code writes a `shared_content` row with `contentType: shopping_list`. Rows already written stay
  as they are: `firestore.rules`, the erasure cascade, the block hold and the Art. 15 export (its `listData` redaction
  included) are unchanged, and none of them may be removed as dead code while such rows can exist.
- **Accepted cost.** A list shared the old way can no longer be opened, hidden or unshared in the app. It goes with the
  sharer's account.
- **Kept.** The group page's count of shared lists (MS-15) still reads `shared_content`, so it counts old rows only.
- **How a list is shared.** By invitation to the live list (BUT-2089, BUT-2399); unchanged.

## The group page no longer counts shared lists (2026-12-26)

SUPERSEDES the bullet "**Kept.** The group page's count of shared lists (MS-15) still reads `shared_content`". Malin chose "Ta bort rutan" on the card "Ta bort gruppsidans listruta, så att två rutor blir kvar?". The box and the service's list reads are removed. `firestore.rules` is unchanged, and no stored row is deleted.

## "Anpassa", the views (BUT-2488 part 2, 2026-12-26, default taken)

- **What a card promises.** "Mjölkfri" on a card is the recipe read again with the swaps made (`DishAdaptations` through
  `SwappedDish`), never what the substitution table says of the food. Where that reading does not say free there is no card.
- **Any food for any food.** Under "Fler" the person may put any food on any row (Malin 2026-12-25, V-211), one they avoid
  included. The app does not stop it; the calendar and the recipe page mark the dish as they mark any other.
- **An own recipe is read anew.** "Spara som eget recept" and "Justera stegen" carry no tags, no rating, no "free from"
  correction and not the site's nutrition over, since all of them describe the original. Until it is tagged it reads
  "Ej kontrollerat". A correction that says CONTAINS is kept, and one that says "unknown" is kept undated, so it takes
  away a "free" and hides nothing the swap holds. The name says "mjölkfri" only from the swaps, never from the week's
  pick in "smör eller margarin", since the copy still offers both.
- **Outside a week.** A swap made from a recipe page that belongs to no week goes with that one cooking and is stored
  nowhere, so "Fortsätt laga" opens the recipe as it is written.
- **"Justera stegen"** puts the saved recipe on the week's dish and has no Ångra of its own; the dish sheet offers
  "Byt tillbaka till" the original.

### 2026-12-26: a suggested week may take a dish that fits after a swap (BUT-2488 del 3)

**Supersedes** the clause "on a household week or with the per-meal choice on nothing is admitted" of the BUT-2483 del C D2
entry (2026-12-11) and its `acceptsChoiceAdmission`. Malin approved the plan 2026-12-25 (rules 10, 11, 14, 21-23); the
scope limits below are defaults taken. Swaps are behind `enable_dish_swaps`; the household week's choices are not.

- **Free, not probably free.** The app swaps by itself only when every row to change has a substitute in the table, at most
  three, and the dish then reads free of everything the pool avoids and the wish asks for. "Visa okontrollerade" does not
  loosen this: a person may accept an unknown, the app may not choose one for them. The dish is judged again as the week is
  saved, on the recipe as it then stands, and dropped if it no longer holds.
- **The household's week.** What may cause a choice or a swap is what diner profiles and valid shares avoid (H-82), since
  every member sees the row. The dish must still fit everything the pool avoids, so an unshared need can keep a dish out but
  never bring one in. When the sources cannot be read nothing is admitted.
- **Where a swap cannot follow, neither does the dish.** The tray, a saved or shared menu, hand placement and the draft kept
  for the next start store no swap, so a dish that rests on one is left out of all four. A dish a choice frees is now left
  out of the draft too: a restore checks the household, not the week's wish.
- **Not covered, on purpose:** re-roll of a section, swapping one dish, day suggestions, Hem, a group's vote, another
  member's recipe, a demand on some of the dishes ("två glutenfria middagar") and a week with the per-meal choice on. They
  stay strict. So does a dish that needs both a swap and a choice in the recipe.
- **The recipe page opened from the unsaved list** shows the recipe as written; the swap line stands in the list.
- **An own ingredient** that shares its name with a substitute is read on its owner's phone only, so two phones in a
  household can judge the same dish differently. Each marks it by its own reading.

## The week's choice is said to whoever cooks (BUT-2712, 2026-12-26)

- **What.** The recipe page opened from a week and cooking mode write "Valt för veckan: margarin" under each line with a stored
  choice that still holds, also for a reader who avoids nothing. Before, the page said it only for what the reader tracked and
  cooking mode never did.
- **Why.** The choice may be for a guest, through the week's wish, or for another household member. The one who cooks must know.
- **Privacy.** Neither the person nor the allergy is named. On a household week a choice whose source is gone can be seen here
  until the next calendar save removes it; the shopping list already bought by it.
- **Unchanged.** The row in the week still needs a current source on a household week (H-56/H-57), and a household week's
  suggestion still never makes a choice for the wish (H-82).
- Default taken by the coordinator, not decided by Malin.

### 2026-12-26: which tagging of a recipe stands when apps differ (BUT-2709, BUT-2710)

Defaults taken, not asked. The rule is one function, `keptTagResult`, asked on every path that saves a recipe.

- **A newer tagger's result stands** over an older app's for the same ingredient rows. Changed rows let the older app's
  result through: tags for other food are worse than tags by an older rule, and the newer app tags the recipe again.
- **An older app may only take a "free" away.** With newer ingredients than the stored result was made from, it withdraws
  a "free" its own run contradicts by marking the result, never by writing its own.
- **A mark keeps the version and the time of the change.** `staleAt` is cleared only by a result whose `ingredientsAt` is at
  least as new, so a phone with an old registry cannot clear it.
- **The phone does not rely on the server's mark.** The server finds recipes by name, which misses compounds and removed
  aliases. The phone runs the tagger in memory when the registry has changed and writes only a different answer, so
  an ingredient change costs no writes for recipes it does not touch.
- **Accepted gaps.** An older app that finds an allergen a newer result calls unknown leaves it unknown until the newer app
  tags again. A shared copy waits for the owner's app or the server's mark. Two phones saving at the same moment can
  leave the older answer until the next try, and the second can show the "changed on another device" notice. An app from before this change follows none of this. A change in the remote
  `tag_configs` retags nothing, as before.

### 2026-12-26: swaps are switched on (BUT-2488)

**Supersedes** "holds back new swaps until the views, the rules and the functions are in" (part 2, 2026-12-25) and "Swaps are
behind `enable_dish_swaps`" (del 3, 2026-12-26) as far as they mean off. The flag is on in code and Remote Config can switch it
off. Malin approved the policy paragraph on 2026-12-26 (card "Ja, lägg in det") and
the two sentences on swaps the app makes itself (card "Ja, lägg till dem"); it is in policy 1.84, and DPIA R13 and the
meal-box row of `dpia-household-list-pantry.md` describe what is stored.
On a household's week the app now also picks the substitute by the shared needs alone, as the policy says. A dish whose first
substitute then breaks an unshared need is left out, rather than given another food that would hint at it. Tried in the running app on the web, not on a phone.

## Headings without a colon group the rows on the text path too (FO-76, Malin 2026-12-25)

- **SUPERSEDES D3 in the BUT-2242 section** ("a colon-less vocabulary heading ("Till servering") groups the rows below it on
  the URL path only"). Malin chose "Ja, behåll rubrikerna": pasted text and the phone's own reading of a photo now stamp
  "Deg", "Fyllning" and "Till servering" on the rows below as `section`. D4 and D5 stand.
- **What is read as an ingredient is unchanged.** `_IngredientRow.shown` carries the heading to the recipe; `section` and
  `part`, which decide what is a repeat, are untouched, so the flat list the allergen check reads is the same.
- **A heading the path keeps as a row stays a row** ("Kolasås", "Till såsen" or "Kanelfyllning" under "Ingredienser"), as
  the BUT-2242 capitalised-word decision has it. Over a measured row it is the heading of the rows below as well: the recipe form
  has no way to end a group, so they would otherwise stand under the heading above. Foods bought ready-made ("Sojasås",
  "Smördeg") are rows only.
- **"Till ..." groups only when food stands right under it**, since page text and steps open the same way.
- **What reads the heading afterwards treats it as from a link:** nutrition leaves out rows under "Till servering"
  (`NutritionLineState.isServed`), and a page reference there counts as a side dish (`PageReferenceClassifier`), not
  a missing part. A missing part withholds every FREE; a side dish does not, and its row is judged by its own words.
- Pinned in `colonless_headings_test.dart` and `line_classification_conformance_test.dart`.

## The English "asparagus" is not the fish "asp" (BUT-2702, 2026-12-26)

- **What.** The compound splitter no longer reads "asparagus" as "asp" plus a rest. `kTagGeneratorVersion` is 2.4.25, so saved
  recipes are judged again. "Asp" and "aspfilé" are still fish, and so is a row that names a fish beside the asparagus.
- **Why only this word.** Taking a warning away is Malin's decision, and she decided this one ("Ta bort varning om asparagus").
  Over every English name in the registry only the asparagus rows changed. Other English words have the same fault, such as
  "ginger" (gin) and "mackerel" (macaroni); they are listed in their own ticket and keep their warning until she decides.

## Rows read as a food that lacks what they hold (BUT-2719, 2026-12-26)

- **What.** `kTagGeneratorVersion` is 2.4.26. A row now proves nothing free when it goes by a second name of the match that
  another registry food shares and that food holds more ("Indonesian soy" is both tempeh and sweet soy sauce), when it says
  breaded, battered, coated or stuffed and the match has no such name, and for "monterey jack" (read as the mushroom slippery
  jack) and "gingersnaps" (read as snaps). "Rom" leaves fish open unless the row says cl or a kind of rum, since it is also roe.
  Fresh pasta leaves egg open, bone broth and patties meat. Ägghalvor, tartarsås, speculoos, cookie butter, wonton wrappers and
  fiskfrikadeller leave open what many makers add.
- **Left as it was.** What a count of products calls usual still reads as free, also over a shared name.
- **Why.** Found by reading every registry name and a list of English foods. Compared before and after over all of them: no row
  became free of anything it was not free of, and no warning was lost.
- Default taken by the coordinator, not decided by Malin.

## Fresh pasta leaves egg open (BUT-2720, 2026-12-26)

- **What.** `kTagGeneratorVersion` is 2.4.27. A row that calls a pasta fresh ("färsk fusilli", "fusilli, färsk", "färskpasta")
  leaves egg open for every shape the registry has as dried. How a row was written wins over a count of the food, so fresh
  gluten-free pasta leaves egg open too. Dried pasta reads as before. Gnocchi leaves milk and lactose open.
- **Why.** Malin's limit is that at most one product in five may have it (2026-12-25). Read 2026-12-26: ICA's fettuccine and
  fusilloni, Garant's lasagna sheets and Rana's tagliatelle, all four with egg (Rana's sheet is from 2013). Few, but one-sided.
  Of plain potato gnocchi, Eldorado's and ICA's have milk and Nonna Elide's has not; none has egg.
- Default taken by the coordinator, not decided by Malin.

## Open recipe links (BUT-681, 2026-12-26)

- People aged 15 to 17 may open a recipe to anyone with the link, although they may not show a
  recipe on their profile. Malin chose it on a card 2026-12-26, against the recommendation. It
  holds on these terms, checked before the switch goes on: the app says "Alla som har länken kan se
  receptet" before the first tap, the page shows no name and is kept out of search engines, own
  photos carry no location, the link can be closed at once, and the policy and the DPIA say so.
- A closed or stopped `recipe_links` document has no end date while its recipe exists. It holds
  no recipe text. The owner's row is what makes Ångra give the same link and what keeps a
  moderator's stop in force; a stopped one also stays while the recipe lies in the trash, or
  delete and restore would lift the stop.
- `closeRecipeLink` asks for neither age, account age nor the switch: taking a link back must
  always work. App Check, sign-in and a rate limit remain.
- A moderator who closes a reported recipe link (`closeReportedRecipeLink`, 2026-12-26, default taken) files a
  closed case with no reporter. It counts as a strike like any other decision, since the owner can appeal it like
  any other. `reopenReport` normally needs both people on the case; it accepts this one without a reporter, because
  reopening is the moderator's way to undo a link closed by mistake. The person who wrote the mail is answered by
  hand and stored nowhere. The case is deleted 12 months after the decision like any other, but the stop stays on
  the link: from then on it can be neither appealed nor reopened, and that recipe gets no open link again.

## English words are not split as a Swedish food (BUT-2717, 2026-12-26)

- **What.** `kTagGeneratorVersion` is 2.4.28. `CompoundSplitter` no longer splits inside the English words listed in
  `_englishOpener` (ginger, mackerel, herring, portobello, ostrich, roma, romaine, vine, vinegar, mulled wine, fillet steak
  and a few more), so they no longer warn for gin, macaroni, cheese, rum or wine. What the food itself holds still warns.
- **Kept with a warning on purpose.** "rennet" can come from an animal; "aspen" alone is the fish in Swedish;
  "gingerbread" is often baked with egg and milk; "fillet" alone would be read as fish and free of meat.
- **Still wrong, too strict.** "1 blood orange" (pork), "herring roe", "yellowtail fillet" and "roman cauliflower".
- Decided by Malin 2026-12-26, card "Ja, ta bort de säkra": the words that were tried and are safe stop warning, unsure ones keep it.

### 2026-12-26: a diet on a diner profile rides on the allergen consent (BUT-2488 del 4)

The form for a child or a guest now offers the same diets as Allergener & kost. Malin approved that with the plan
(2026-12-25, rule 26: "Samma samtycke: texten nämner redan "allergi- och kostuppgifter"").

- Both stored wordings, `v1` and `v2`, name "allergi- och kostuppgifter", so a diet added to a profile with a consent asks
  no new question, and the consent keeps its date and version. Raising the version would ask again for something already given.
- The wording says "(hälsouppgifter)". Halal and kosher can also hint at a belief, which Art. 9 covers as well. The note above
  the tick and the policy name it; the consent sentence is left as it was. Default taken; it goes with the other questions
  for the lawyer before open launch (BUT-2575).
- An app from before this change writes an empty diet list whenever it saves a profile, so the diet is lost there.
  There are no users before launch, so nothing guards against it.
- "Vilka äter?" and the calendar's mark judge allergens only, as they do for account holders. The diet steers the suggested
  week, the swap suggestions and the household week's choices.
- SUPERSEDES "wishes still standing in a saved week are deleted after `saveRevision` only" in the BUT-2561 del 6b line: they are also deleted after any other save that puts a wished dish on the household week, 30 seconds later so that Ångra keeps them (`HouseholdDishWishService.followSavedWeeks`); the rest of that line stands (BUT-2541, 2026-12-26)

### The last false warnings on English names (BUT-2722, 2026-12-26)

- **What.** `kTagGeneratorVersion` is 2.4.29. "blood orange" and "navel orange" keep the word orange in `IngredientNormalizer`
  and are the fruit; "herring roe" is fish roe, "yellowtail fillet" the fish and "roman cauliflower" romanesco. This retires the
  "Still wrong, too strict" line of BUT-2717. "blood orange juice" is not checked, where it warned for pork before.
- **Not done.** Stopping "ring" from being found inside "herring" for every English name also took true warnings away
  ("crayfish roe" lost fish), so the names were added to the registry instead.
- Under Malin's yes 2026-12-26 for safe words, card "Ja, ta bort de säkra".
- A household week holds at most 10 `variants` rows, not 8: measured against the rules' 1000-expression cap with every row filled, 10 passes in each kind of save and 11 does not (`household-weeks-rules.test.ts`). A full week takes no further choice or swap. SUPERSEDES "at most 8 rows" in the household-week `variants` line (BUT-2488 del 5, 2026-12-26)
- A swap on one person's portion (`EntryVariantKind.portionSwap`) stores the allergen or diet it is for, also when a person makes it by hand, where a swap for the whole dish stores none: the phone needs the key to work out whose portion it is. It names no person; every member of the household reads it, teens included; DPIA R13. Whose portion it is, how many and the name are worked out on the phone and never stored (BUT-2488 del 5, plan approved by Malin 2026-12-25)
- A portion is judged with every need of the person who eats it, whatever the "ta hänsyn till hushållets allergier" switch says, and a dish with a portion swap is safe only when both the dish the others eat and the portion are. A household that cannot be read makes the dish unknown, never safe. A lunchbox or a box in the freezer from such a dish reads "Ej kontrollerat", since nobody knows which portion went into it (BUT-2488 del 5, 2026-12-26, default taken)
- When the week holds a portion swap and the household cannot be read, the shopping list is refused with its ordinary error rather than made without the swap, so a list already made loses no rows (BUT-2488 del 5, 2026-12-26, default taken)
- The app offers a portion swap only where a written rule finds that the food is laid on, folded in or served beside in the recipe's own steps (`DivisibleDish`); unsure is no. In 285 everyday recipes that lets about seven through, and none of 124 one-pot dishes. Do not loosen it to get more: a wrong yes is food cooked in the same pot (BUT-2488 del 5, rule 17, Malin 2026-12-25 "Ja")
- "Välj själv" on a row that is already swapped for one person stays on that person's portion, also when the new food is one the table does not cook apart, or none it knows. The dish is judged with the food chosen, so a food that holds the need still warns. Built as "always the whole dish" first, changing the amount silently made one person's swap everyone's. A swap from the cards is still offered for one person only while every picked food is cooked apart (BUT-2488 del 5, 2026-12-26, default taken, awaiting Malin)

### 2026-12-26: two rows for one fresh food (BUT-2545)

A week's fresh food that does not keep for all its dishes becomes one row per purchase on the week's own list and the
household's (`FreshRowSplit`). Built under the product plan Malin approved 2026-12-26 ("Ja, bygg så"); the three choices
below are defaults taken in the build plan.

- **`origins.part`.** 1 to 14, stored only above 1, and a missing or impossible number reads as 1. Nothing is migrated: a row
  ticked in full before this change can get a part 2 beside it once. It is not in `WeekListReconciler.fingerprint`, since
  that is stored on every row and would read as the user's edit. `firestore.rules` checks only that `origins` is a map. The
  number is in the household row's id above 1, so two phones write the same row, and in `ORIGINS_EXPORT_KEYS`.
- **Fixed windows.** The part comes from the dish's day and the days the food keeps, never from which other dishes there are.
  Counting from the first uncovered day would renumber a row when another dish moves. The cost: food that keeps one day
  (mussels, oysters) can get one row more.
- **The pantry's order.** Counted once on the whole food, then given to the ticked parts whose purchase reached the pantry,
  and then to the earliest part still to buy. A purchase has reached it when a pantry row of the food is at least as new as
  the tick, since the ticking phone stamps both; with "Lägg köpta varor i skafferiet" off nothing is taken for it. "Har hemma" also
  renews the row, so after such a tick it can read as the purchase and the other row can come back. After "Har hemma" on Sunday's 800 g, with Tuesday's 600 g open, the next
  change of the week takes Tuesday's row off and brings Sunday's back at 600 g: the right amount, on the other row. Food at
  home without a countable amount counts as the purchase when such a part is ticked, and otherwise covers every part, as before.
- **Another list.** Rows sent to another own list are not split: that list does not carry the week, so it could not say why
  there are two.

Amendment (code review, same day): food at home without a countable amount covers every part only while every part is open on the list. With one part ticked and no countable amount on the answered one, the answered row returns: a row too many, never a missing one. "Har hemma" with no pantry row also records the ticked part's amount.
- A guest stuck in onboarding, or on the screen where the profile could not be loaded (`AuthWrapper`), may sign out even when the server has not confirmed that the guest account is erased, because it gave no answer within 30 seconds or refused. The app asks a second time first (`guestLogoutAnywayBody`), and Avbryt keeps the guest signed in. The account and what was saved in it may then remain, out of the guest's reach, until `cleanupInactiveGuests` erases it after 30 days unused (`GUEST_INACTIVE_DAYS`). Privacy policy 1.88, section 3.4 and the retention table, says so. Without this neither screen had a way out for a guest while the server was silent. Sign-out from Mer is not changed: a failed erasure there keeps the guest signed in, so do not make the two alike (BUT-2727, Malin 2026-12-26, decision card "Får en gäst logga ut även när kontot inte går att radera direkt?", answer "Ja, radera efter 30 dagar")

### A party in the week: what the rules do not check (BUT-2546, 2026-12-26)
- **What.** `parties` and `partyNeeds` on `weekly_menu_plans` and `households/{hid}/weeks` are two texts, so that one `matches` each bounds them under the 1000-expression cap that a full household week is close to. The rules accept weekdays and `PartyNeeds.keys` only and refuse a save that drops a stored `parties` (an app that does not know the field would). They do not check a dish's `course`, how many dishes a party has or that a need's day is still to come: rules cannot loop over `entries`. The model reader turns a stray `course` into an ordinary dish.
- **Who sees it.** Every member of the household, teens and members who join later included. No name can be written.
- **How long.** The phone stops counting a need when its day is over. It is stored for two days more, so that a phone with the wrong date does not take tonight's needs from the whole household. `purgePassedPartyNeeds` deletes it on the first Monday after, with a new `revId` and `updatedAt` left as it was.
- **How strict.** A guest's need holds for the whole dish, since the app does not know which portion is the guest's. The setting that lets unchecked recipes into the menu does not loosen it.
- Plan approved by Malin 2026-12-26 ("Ja, bygg så"); the two days are a default taken.

### 2026-12-26: weeks sent to the shopping list together (BUT-2548)

Extends the BUT-2545 entry above. The rules and the storage are built; nothing in the app sends two weeks yet. The choices
are defaults taken in the build plan, and the second one is the project coordinator's, not Malin's.

- **The week fields.** `origins.week` and `origins.lastWeek` are the first and last week a row is for, `origins.sent`
  (`from`, `to`) the weeks sent together, and a dish has its own `week` only where it differs from the row's. A row for one
  week sent on its own is stored as before. At most 8 weeks; a range that is backwards, unreal or longer reads as none
  (`ShoppingWeeks`). `firestore.rules` checks only that `origins` is a map, so a household member's hand-rolled client can
  write a wider `sent`, and the next sync then reads up to 8 weeks.
- **Sent together until they have passed.** A sync of one week takes along every week the list's rows say it was sent with
  (`SentWeeks`). Otherwise sending one of them would take the other's food off the list. Ended weeks are left out, and their
  rows are neither changed nor removed. The rule is in that one file.
- **What a tick answers for.** A ticked row, or one changed by hand, answers only for the weeks it is for, the ticked one
  first; the rest is bought beside it (`WeekBuckets`). Food at home without a countable amount covers every week of food that
  keeps, so a jar ticked for one week is not bought again for the next.
- **Computed from the rows the write reads.** What is left to buy is computed again from the list's rows at the write
  (`WeekListSync`), for one week too, so a tick made while the sheet was open counts.
- **Other lists.** Rows put on another own list, or on a list made shared, lose the week fields, since those lists follow no
  week.
- **Two lists written one after the other (BUT-2732, 2026-12-26, default taken).** When a row on the person's other week list
  was ticked or changed by hand after the first write was computed, that write is made once more beside it. If the second try
  fails, the food is on both lists until the next sync. A row that counted as bought stays on the other list also when its
  tick was taken back in between, so the food is never on neither (`OtherWeekLists`).
- **A tick on the other list with "Slå samman dubbletter" off (BUT-2732, 2026-12-26, default taken).** It answers for its own
  dish: recipe, week, day, meal and amount. When that dish is no longer on the menu, it answers for one other of the same
  recipe that needs no more than was bought. A dish that grew after the tick is therefore bought again in full: too much is
  the lesser error (`FreshRowSplit`).

### 2026-12-26: several usual weeks leave the device (BUT-2539)

SUPERSEDES, in "The usual week's middag days (meny-inkop step 3d, 2026-11-30)": "**The middag days live on the device only**"
and "No cloud field, no Art. 15 export section, no erasure step and no policy line", for the named usual weeks. The
one unnamed usual week of today stays on the device. Nothing in the app saves a named one yet, and `enable_usual_weeks`
is off; the policy sentence goes to Malin on a card before it is turned on.

- **Where.** `usualWeeks` on `users/{uid}/settings/preferences`, or on `households/{hid}` when the household's week
  applies to the person and two or more are saved there. Bringing a household's down to one ends the sharing; the last
  one goes to the person's own account unless they have some there.
- **Who.** Every member reads a household's, teens and members who join later included; an adult member writes, `view`
  included. No author is stored. The last save wins, except that a pick for one calendar week is written alone.
- **What the rules do not check.** They join values and match them as one text, because a check per value does not fit
  the 1000-expression budget. A hand-rolled client can store a number where a text belongs, and the model reader then
  drops that week. A household week has 21 expressions left, so `usualEaters` has no check, as `presenceBySlot`,
  `awayBySlot` and `eaterCounts` have none. No allergen check reads `usualWeeks` or `usualEaters`.
- **Leaving and erasure.** The person comes out of `away`, `people` and `usualEaters`, and the server raises
  `usualWeeksEpoch` beside the field. A save names the epoch its copy was read with and is refused when that is older.
- **What stays open.** A save queued on another account whose weeks did not name the person when they were erased can
  bring the id in (BUT-1971's shape). A deleted diner profile's id stays until the next whole save, which keeps only ids
  in the household. `usualEaters` naming a leaver outside `contributorUserIds` is found by neither erasure nor the probe,
  as `presenceBySlot`.
- **Art. 15.** The whole field, other members' ids included, for every household the requester is a member of; none for a
  household they left, as for the weeks (default taken). The account's own comes with its settings.
- Malin 2026-12-26: "Ja, bygg så" and "Ja, hushållet delar".

### The page behind an open recipe link (BUT-681 part 2, 2026-12-26)

Plan approved by Malin 2026-12-26 ("Ja, bygg så"); the read count is a default taken.

- **Public by design.** `recipePage` answers a plain browser and a chat's preview robot, so it has no App Check, no sign-in
  and no rate limit. A code is 22 random characters, a wrong form costs no read and an unknown code one. The instance
  ceiling is the shared one. "Anmäl" is a mail to support, so a stranger can write nothing to the database.
- **Five reads, not two.** The plan said two per visit outside the cache. The review of part 1 asked for the page to check a
  hidden profile and a waiting or running erasure itself, since the link's own `blockedBy` depends on triggers that can be
  late. The switch is read besides, at most once a minute per instance.
- **A few minutes after closing.** Page and photo are cached for five minutes in Google's network and for five in the
  browser, so at worst about ten for someone who already had the page open. Nothing empties the cache early.
- **Photos an instance cannot unpack safely** (over 25 million pixels or 150 MB unpacked), and any
  file that is not JPEG, PNG or WebP (HEIC and SVG included), are left out; the app scales photos down before upload.
- **One answer for every closed door.** Closed, stopped, deleted, made up and mistyped give the same status, headers and
  page, so the page never says that a recipe once existed.
- **Photos.** Only a file directly in the owner's `users/{uid}/recipes/`, never `shared_*`, a scanned page or an heirloom,
  written anew without what the camera stored. A site's photo that the owner saved and uploaded cannot be recognised.

### 2026-12-26: a portion swap while the household cannot be read (BUT-2725)

Extends the BUT-2488 del 5 entries. Defaults taken by the project coordinator, not Malin's decisions.

- **The week's deduction waits, and may never be made.** `WeekReviewService._settle` throws when a dish it is to take
  carries a swap on one portion that still stands (`SwappedRows.portionsIn`) and the household is null, whether it could
  not be read or no reader is wired. Nothing is written and the week stays open, so the next check tries again. If it is
  still unread when the next week's card takes over on Sunday evening, the week is never deducted. Taking the recipe's own
  food would remove what was not used and leave what was. A week without such a swap closes as before.
- **"Lagad" counts one portion.** The box after cooking (`CookedPantryPlan.of`) takes the swap as one portion and the rest
  as the recipe says (`SwappedRows.unreadAsOne`), as the recipe page does. There the person sees each row and decides.
- **Hem says less.** Such a dish is never "allt i skafferiet" (`HemDishRead`).
- **Two people without a name.** Groups are ordered by the rows of the dish they swap, never by person, and the second
  nameless one is "en annan i hushållet" (`PortionShare.nth`, worked out on the phone, never stored or logged). The cost:
  two rows of one dish can be seen to belong to the same nameless person.

### People removed from a household leave its weeks (BUT-2729, 2026-12-27)

SUPERSEDES, for a person who leaves or a diner profile that is deleted: "another household member's id in `takerIds` stays
in the owner's weeks" (BUT-2486, already narrowed for erasure by BUT-2514), "Leaving a household does not run it"
(BUT-2514), and "A deleted diner profile's id stays until the next whole save" (BUT-2539).

- **What runs.** `onHouseholdWritten` on a leave and `onDinerProfileDeleted` take the ids out of `presenceBySlot`,
  `awayBySlot`, `usualEaters` and `takerIds` in the household's weeks and in members' own weeks, and out of the usual weeks
  on the household and on the accounts, where the epoch is raised. A leave runs both ways: the leaver out of the others',
  the others and the diners out of the leaver's. People who still share a household are left alone. Only ids the event
  names are removed, never "everyone not on the list". `updatedAt` is not touched. A deleted diner stays as cook (H-86).
- **Two defaults, the project coordinator's choice 2026-12-27, not Malin's approval.** A count falls by one for each removed
  person who was ticked at that meal; a number typed without names stays. A lunchbox only the removed person would have
  taken goes; one from the fridge or freezer (`mealBoxId`) and a leftover evening (`dinner`) stay with their number, so
  the shopping list can buy one portion too much on a leftover evening.
- **The merge on the phone.** A name in the week my edit was built on and nowhere in the server's is only maybe removed:
  "alla äter" empties a meal's list too. It counts as removed when a roster read then lacks it as well. Unread, empty or
  not answering within two seconds removes nobody, so an id may come back but nobody who lives there disappears.
- **What can still write an id back into a week.** "Behåll min" on a person's own week, which has no stored base to compare
  with (BUT-2738); a week save queued before the removal; a merge whose roster could not be read, or whose base did not
  name the person (only my own unsent edit did). For usual weeks the epoch refuses it.
- **What is left behind.** A diner deleted at the same moment as a member leaves can stay in the leaver's own weeks: the leave
  reads the household's diners after the diner is gone, and the diner's trigger reads the members after the member is
  gone. The new steps give up after an hour of retries, with an error in the log. Ids stay in old cookings
  (`attendeeMemberIds`, BUT-2739), and a deleted diner's allergy as the reason in `variants` until the next save (BUT-2740).
- **Hem.** `readHouseholdRoster` answers null as soon as one of two households is unread. "Byt rätt" for a child cook then
  offers the whole safe pool, not only quick dishes. It is about cooking time; the allergen filter is the same.
- **Allergens.** No check starts from who is ticked: a meal is judged for the household minus those away, so an id nobody has
  any longer takes nobody's allergies away (`meal_allergen_scope_test.dart`).
### 2026-12-27: the app's read of an open recipe link (BUT-681 part 3)

Default taken, not Malin's decision.

- `getLinkedRecipe` (the app's read of an open recipe link) asks for sign-in, App Check and a rate limit but neither age nor account age, and guests may call it: the public page shows the same fields to anyone (BUT-681 part 3, 2026-12-27, default taken)

### A deleted diner's allergy is no longer a dish's reason (BUT-2740, 2026-12-27)

SUPERSEDES "A deleted or changed diner profile starts no server run; the next calendar save takes those choices, as before."
(H-84); "and a deleted diner's allergy as the reason in `variants` until the next save (BUT-2740)" (BUT-2729); and, for a
diner who is deleted or loses a need, that `reasonKey` stays in the owner's weeks (BUT-2483 week choices). Defaults taken by the project coordinator
after a privacy review, not Malin's decisions.

- **Why own weeks too.** The household's week applies only in a household linked to a group with two or more accounts that has
  started it. Everyone else plans in their own week, where choices are made against the whole household, and nothing took
  the reason off a choice there.
- **What runs.** `onDinerProfileDeleted`, and `onDinerProfileUpdated` for a profile that loses an allergen or a diet, as when
  the consent is withdrawn. The second is needed for the first: a profile deleted after its consent was withdrawn no longer
  holds the keys. Only keys the event names are judged, since a share under renewal is gone for some seconds.
- **Who still has a need.** Current members' shares and the diner profiles; for an own week also the owner's own list, even
  without its consent record, and every household they are in. A source that cannot be read stops the removal; the people
  are taken out all the same, and the run is tried again for an hour.
- **What happens to the food.** Own week: a choice or a swap stays without its reason, a swap on one person's portion goes.
  Household's week: as H-84, because `firestore.rules` and the app refuse a choice without a reason there.
- **A party's guests**, in the share trigger too. A need in `partyNeeds` counts as held for that day's middag while the day
  is not over, on the server (`guestNeeds`) and in the app's own cleanup at the next save (`EntryChoiceWriter.withoutUnexplained`,
  `withoutGonePortions`, on the household's week and for portions on an own week). An app from before this change still takes the
  row, and the party's dish is then marked. New automatic choices on a household week still come from its members alone (H-82).
- **A choice kept for guests alone is quiet.** The dish reads as free for them and is not marked, since the choice makes it so.
  On a household week the row under it (`WeekEntryChoices.noteFor`) names who at home a choice is for and shows nothing when
  that is nobody; the recipe page, cooking mode and the shopping list follow the choice.
- **A dish with a swap**, in the share trigger too. The server reads the recipe as written, so a swapped cream made it say
  the dish was not free of milk and dropped the margarine a remaining person needed. On such a dish the choice stays under
  a key somebody holds, which can be one the dish does not meet, until the app judges it as cooked at its next save.
- **What is left.** Own weeks, the others' and the leaver's, when an adult leaves, stops sharing or erases their account, and
  members' own weeks when a dormant household is purged: both to be solved before public launch. Rows stored before this
  for a diner already gone: not counted, no cleanup. A phone that writes back: "Behåll min" on an own week (BUT-2738), a queued
  save, or a dish added on household data some minutes old; the household's week loses it at a later save, an own week does not.

### Export, child consent and dormant shares (BUT-2789, decision 2026-12-29)

Malin confirmed the defaults of rows 35–39 and 41 in the Art. 15(4) register.
For reports people filed, return their submission and withhold the other
account's id, erasure timing and moderation history. See [row 42](../security/article-15-4-balancing-register.md) and the short verdict in the project rules.
[The regulation, Articles 7 and 15](https://www.imy.se/verksamhet/dataskydd/det-har-galler-enligt-gdpr/introduktion-till-gdpr/dataskyddsforordningen-i-fulltext/)
provides the context. The retention intervals below are product decisions.

A child's profile and its consent receipt are written together. Grants,
withdrawals, changes of scope and replacement of a guardian's record use
the existing 730-day consent class. Receipts omit names and food choices.
A routine profile edit does not renew the consent.

The two-year household sweep now includes allergy shares. The warning
mentions them in both languages and must give members 30 full days to return,
including members whose first warning used the old text. A recent share or
opening the app stops deletion. This supersedes the exclusion in BUT-2748.

### An adult who leaves, stops sharing or erases their account is no dish's reason in anyone's own weeks (BUT-2748, 2026-12-27)

SUPERSEDES, in the BUT-2740 entry, "Own weeks, the others' and the leaver's, when an adult leaves, stops sharing or erases
their account, and members' own weeks when a dormant household is purged: both to be solved before public launch", and its
guest rule for own weeks; and, in the BUT-2483 week-choices entry (2026-12-09), that `reasonKey` stays in the owner's weeks
after a member's erasure. `personId` is unchanged: no app code sets it. Defaults taken by the project coordinator after a
privacy review, not Malin's decisions.

- **A premise that was wrong.** A dormant purge deletes the diner profiles but never the household document, so
  `onDinerProfileDeleted` finds the members and takes a diner's need out of their weeks. Measured in the emulator before and
  after this change; a test holds it. The original exclusion of adult shares was superseded by BUT-2789.
- **The others' weeks.** Every way out deletes or shrinks the share, and the event still holds its keys, so
  `onHouseholdAllergenShareWritten` cleans the other current members' own weeks after the household's. It never touches the
  sharer's own weeks (BUT-2569).
- **The leaver's weeks.** Every reason in them is judged by the leaver's own list, all their current households and, for a
  portion swap, a coming party. When two leave together the other one's share is gone before its keys could be read, so the
  keys an event names are not enough. Ten seconds are waited first for a consent being renewed.
- **Someone who stops sharing but still lives there** is treated as one who has left: swaps made for their portion go at once
  from the others' own weeks, as H-118 and the published policy say. Keeping them until the week was over was built first
  and dropped the same day: on the others' phones such a swap reads "används inte" (V-280), as nobody the phone knows of has
  the need, so keeping it changed no food and only kept the health data.
- **A party's guests.** In an own week a choice or a whole swap loses its reason at once and keeps its food. A portion swap,
  and a choice in the household's week, keeps it while the day is not over. `purgePassedPartyNeeds` takes the needs and those
  reasons in one revision on Monday; when who has the need cannot be read it leaves both. The phone keeps a passed day's need
  as long as a dish at that party names it (`storableParties`), so the server finds it.
- **Which need names a choice.** The household's before the guests', on the server (`keyStillServed`) and the phone. One
  household week that always fails no longer stops the older ones.
- **LAUNCH BLOCKER, BUT-2753.** The own-weeks step gives up after an hour of retries and logs `cascade.abandoned`. Nothing
  alerts on that and nothing runs it again, so the reasons stay: a portion swap until the phone saves the week again, the
  rest until the week is deleted.
- **The erasure receipt** does not wait for the others' weeks. Neither the app's texts nor the server's answer mentions
  them, so it claims nothing wrong; it does not tell of them either.
- **What is left.** A consent renewal slower than ten seconds looks like someone who stopped sharing. It can cost a portion
  swap in the household's weeks (H-84, as before), in the others' own weeks, and in a leaver's own weeks when the renewal is
  in another household of theirs; choices and whole swaps keep their food in an own week. A phone that writes an older week
  back, as BUT-2740. A person in more than 50 households keeps every reason. Rows from people already gone: not counted, no
  cleanup.
- **The guard.** `week-reason-wiring.test.ts` fails on new server code that touches a household's people and writes, on a
  source of needs without triggers, and on a week field nobody has classified. A new way out inside a file already listed is
  not noticed.

### 2026-12-27: an adult's diner profile holds no allergies or diets (BUT-2724)

SUPERSEDES, for adults, the 2026-12-26 entry "a diet on a diner profile rides on the allergen consent" (BUT-2488 del 4).
Malin 2026-12-27, card "Hur ska allergier fungera för en vuxen utan eget konto?": "Bara barn kan ha allergier i matprofil".

- The only consent was the host's tick. Nobody can consent for another adult (GDPR Art. 4(11), 9(2)(a)); a guardian can for a child.
- **The field is refused, not just its contents.** The app reads an empty `allergenPreferences` map as its default allergens,
  so an adult with `{}` would steer the menu by needs nobody entered.
- **An adult keeps no consent record either.** Kept, it would be pre-ticked and reused if the profile were made a child's.
- **Child to adult asks first**, since the menu stops keeping the food safe for that person. Adult to child asks for a new consent.
- **Stored ones** are deleted once by `strip-adult-diner-health-data` (dry run first); `onDinerProfileUpdated` clears the weeks.
- **Not caught:** an adult entered as "tonåring", health data under another key from a hand-rolled client, and a minor
  account holder ticking as the guardian (BUT-2751).

### A cleanup that gives up is heard, and can be run again (BUT-2753, 2026-12-27)

SUPERSEDES, in the BUT-2748 entry, "**LAUNCH BLOCKER, BUT-2753.** ... Nothing alerts on that and nothing runs it again" and
"it does not tell of them either" about the erasure receipt. Defaults taken while building, not Malin's decisions.

- **One line, one alert.** All six places that give up after an hour log through `logCascadeAbandoned`: the four household and
  diner triggers and the two ingredient cascades, where recipes keep allergens worked out from the ingredient as it was. The
  policy "Cleanup gave up" matches the line and mails at most once an hour. The line is written with `logger.write`, because
  `logger.error` puts a stack trace in the message and an exact match then never finds it. "Account erasure incomplete" (BUT-2512) had that fault and is written the same way now; a test
  refuses `logger.error` for any text a policy matches. **The policy must still be created
  in the project; until then nobody is told.**
- **`onHouseholdWritten`** also logs it when a step before the own weeks fails for over an hour. Before, that ended without a word.
- **Nothing is stored about what was left.** A record with the ids and the keys would make an exact repeat possible, but it is
  new health data about somebody who has just been removed, with its own erasure, export and retention. The line therefore
  names the cascade and the time only (for an ingredient, its id in the registry).
- **So the clean-up judges everything.** `rerun-week-reason-cleanup` looks at every reason in every week and takes those nobody
  has the need for now, by the triggers' own functions. It counts only, unless `apply` is ticked, and before it writes it waits
  ten seconds and reads the needs again for each week. A source that cannot be read takes nothing and makes the run fail.
- **What it takes that the triggers do not**, in people's own weeks: a reason the week's owner has withdrawn from their own
  list, one from the week's wish ("utan nötter"), one from the common-allergen floor, and one a coming party's guests need
  (not on a portion). They cannot be told from a removed person's. So `found` above 0 does not by itself show a failed cleanup.
- **The first of those breaks a published promise.** BUT-2569 leaves it, and the privacy policy says it stays until the week or
  the account is deleted. A ticked run cannot be undone either, so it needs Malin's yes each time.
- **The food.** In an own week it stays, except a swap on a portion nobody needs. In a household's week a choice nobody needs goes
  whole and the dish follows the recipe as written, which is H-84's outcome on any day.
- **Weeks under a deleted household** are counted apart (`orphanedWeeks`) and deleted with `apply`, as `onHouseholdWritten` does
  when it succeeds. Nobody gets the dishes as a copy first, since who lived there is no longer known.
- **What it does not take.** People in who eats: only an event says which id is gone (BUT-2729). A deleted household's list,
  pantry and boxes.
- **The erasure receipt.** The app's texts say nothing of other people's weeks. The row in `deletion_audit_logs` listed the step
  `others_weekly_menu_plans` beside `gdprCompliant: true`, which could be read as covering the reasons there. It now carries
  `notCovered: ["allergy_reasons_in_others_weeks"]`. `gdprCompliant` still follows `failedCollections` alone.
### Dried lasagne sheets are not meat (BUT-2743, 2026-12-27)

Malin's decision, card "Får jag ta bort köttvarningen på torkade lasagneplattor?", answer "Ja, ta bort den". The card said
that the milk warning stays.

- **What.** `kTagGeneratorVersion` is 2.4.30. `IngredientNormalizer` shortens "torkade lasagneplattor" to "lasagne", and the
  lookup then finds the ready-made dish `lasagne-ready` (meat, milk, gluten). `DriedLasagneSheets` takes `meat` off that match
  when the row names dried sheets and nothing else. The row can then read as free of kött, fläsk and nötkött and as
  vegetarian, as "9 lasagneplattor" does.
- **The milk warning stays on purpose.** Dried sheets hold no milk as a rule, and "9 lasagneplattor" does not warn for it.
  Mending the normalizer would take that warning away too, which she has not said yes to. Do not do it as a cleanup.
- **A closed list of words.** Amounts, "gröna", "glutenfria", "okokta" and the like. Any other word keeps the meat warning.
- **Unchanged.** Ready-made lasagne, "torkad lasagne", and the rows that are sheets but do not say dried and still warn for
  meat: "färska lasagneplattor", "gröna lasagneplattor", "lasagneark", "lasagne sheets".

### A cuisine needs two different foods, one of its own (BUT-2745, 2026-12-27)

Defaults taken while mending the bug, not Malin's decisions. Her points rule (2026-10-30) stands: the title counts most, a
word that does not belong rules a cuisine out, at most two cuisines.

- **What.** `kTagGeneratorVersion` is 2.4.31. `CuisineScoring` counts different reasons among the ingredients, not
  ingredients, and one reason must be a word outside `commonKeywords`. Title and schema.org cuisine work as before.
- **In the code, not in the config.** The cuisine config also lives in Firestore, so `commonKeywords` and the list of
  Italian pasta and bread are in `cuisine_scoring.dart` and hold for both copies.
- **The broad cuisines are exempt.** `medelhavsmat` and `asiatisk` need three different foods but none of their own, so
  olive oil, lemon and garlic still make a dish `medelhavsmat`, and it can stand before a specific cuisine with two.
- **Left as it is.** A dish with one food of a cuisine's own and one shared one is still named: jalapeño and coriander
  read as `mexikansk` whatever the dish is. Asking for two of its own would lose fish sauce and coriander for Thai.
- **Fewer tags on purpose.** Of 171 real recipes, 96 had a cuisine before and 77 after. No cuisine is the lesser error.

### Malt powder and sandwiches with shellfish (BUT-2702, 2026-12-27, default taken)

SUPERSEDES "Not covered (BUT-2702)" for "maltpulver" and, for the shellfish sandwiches, that they are unknown, both in the BUT-2700
entry (2026-12-25). `kTagGeneratorVersion` is 2.4.33.

- **Malt powder.** Some of it is malted milk. The name alone does not say, so the row is unknown for mjölk and laktos and for
  the diets that rule them out, never free and never "contains". Gluten stays contained (malt is read as barley).
- **What is left as it was.** A powder that names its grain, malt flour, syrup, extract and diastatic malt powder:
  baker's malt. "icke-diastatiskt", "ej diastatiskt" and "non-diastatic" say it is not, so those are unknown too.
- **Sandwiches.** "räksmörgås", "räkmacka" and "krabbsmörgås" name a registry food and are bread, so they contain kräftdjur and
  gluten. "skaldjurssmörgås" contains gluten; its shellfish stays unknown, since the registry has no food by that name.
- **Not read as a sandwich:** one that says it is free of something ("glutenfri räksmörgås"), or that follows "till" or "med".
- **Measured** on a list of names before and after: no name went to FREE.

### A server's clean-up meets an unsent edit, and who ate what was cooked (BUT-2738, BUT-2739, 2026-12-27, default taken)

SUPERSEDES, in the BUT-2729 entry, ""Behåll min" on a person's own week, which has no stored base to compare with (BUT-2738)" and
"Ids stay in old cookings (`attendeeMemberIds`, BUT-2739)", and, in the BUT-2740 entry, "Behåll min" for people.

- **An own week only the server wrote.** The phone keeps, in memory, what each unsent save was built on (`OwnWeekBases`). The
  server's clean-ups leave `updatedAt` and the phone's writes move it, so an unchanged `updatedAt` means nobody else
  edited. A deleted recipe's clean-up of the weeks (`_scrubRecipe`, on the phone) moves it by one millisecond only: today's time
  would make an old own week count as saved after the household's when somebody leaves (`mayWriteOver`). The edit is then laid on the server's week (`HouseholdWeekMerge`) and saved, and the people gone from it stay gone.
  No notice, since nothing was lost.
- **Another device saved too.** The notice and "Behåll min" stay (BUT-2215). "Behåll min" leaves out a person the server's week
  no longer names when a roster read then lacks them. Unread, empty or slower than two seconds removes nobody.
- **Left.** "Rensa veckan", its Ångra, a save made outside the week menu and one sent after a restart have no base, so the notice
  shows. An allergy as the reason for a dish's choice can still come back with "Behåll min" (BUT-2740).
- **Who ate.** `onHouseholdWritten` on a leave and `onDinerProfileDeleted` take the ids out of `attendeeMemberIds` in the accounts'
  own cook events, with the same people as for own weeks. Cleaned rather than kept with a period, because nothing reads the id once the
  person is gone and no client can change the field. The dish, the day, the rating and the note stay.
- **Left there.** A cooking saved offline before the removal is sent with the id. The step gives up after an hour like the others,
  and the alert fires (BUT-2753); the clean-up run by hand does not take these ids, since only an event says whose is gone.
- **Erasure.** The account cascade has no step or probe for these ids: the household triggers take them. `notCovered` in
  `deletion_audit_logs` therefore names `attendee_ids_in_others_cook_events` too, which SUPERSEDES the list in the BUT-2753 entry.
- **Before this change.** Cookings from before this change: not cleaned, no users.

### Removed and renamed personal tags stay so (BUT-2715, 2026-12-27, default taken)

- **What.** A recipe save, a restore from the trash, an imported backup and an invited person's own tags take a tag's name from
  its document on the server and drop a tag whose document is confirmed gone. A merged tag's target is checked, and a
  tag a rule set stays set by the rule. No answer keeps the tag: a lost tag is worse than an old one.
- **Left.** An offline save on an invited recipe whose cache still holds the deleted tag. A backup imported into an account without
  the tag documents loses the tags on its recipes; the file carries the recipes only. A rename whose update of the recipes
  failed keeps the old name there until the next rename.
- Own weeks, BUT-2738: the silent merge is by whole dish, so an unsent edit of a dish can write back without a notice an allergy reason the server took off it, as household weeks already do; placing the overflow tray passes no earlier week, so after a server clean-up it can show the "Behåll min" notice instead of merging (BUT-2738, 2026-12-27, default taken)
### 2026-12-27: only an adult manages a child's diner profile (BUT-2751)

SUPERSEDES, in "an adult's diner profile holds no allergies or diets" (BUT-2724), "a minor account holder ticking as the
guardian (BUT-2751)" under "Not caught". Malin 2026-12-27, card "Vem ska få godkänna ett barns allergier i matprofil?":
"Bara vuxna i hushållet".

- **What.** Create, update and delete of a profile whose stored or new `ageBand` is not `adult` needs `isAccountAdult()`.
  Every member reads. One extra read per such write.
- **Delete is included**, as Malin was told: a deleted profile silently ends the allergy filter for that child.
- **An adult guest without allergies stays open to teenagers.** Malin 2026-12-21: they are limited only where the law asks.
- **The repository checks membership only.** The rule is the authority; the viewmodel explains it.
- **The giver is the writer (BUT-2765).** `createdBy` and a new or widened consent must name the signed-in person. Another
  adult's edit keeps the stored giver and may withdraw, not widen.
- **Not caught:** an adult who is not the guardian, a self-declared birth year, someone who turns 18 later
  this year (only the year is stored), a child entered as an adult guest, and a
  household where only minors remain (BUT-2764).

### 2026-12-27: a party's needs hold for the whole day (BUT-2546, BUT-2761)

Extends "A party in the week: what the rules do not check (BUT-2546, 2026-12-26)". The project coordinator's decisions, not
Malin's; the sketch she approved says "Gäller alla rätter på lördag".

- **What.** `PartyNeedsVerdict.needsAt` answers the same for every meal of a party day, so its lunch and övrigt are marked,
  asked about and kept out of suggestions as the party's own dishes are. `guestNeeds` in `week-reason-scrub.ts` counts the
  same way and has to be deployed before `enable_party_dinner` is turned on.
- **The price.** A lunch only the household eats warns too.
- **A lunch that was there first is marked, not asked about**, when a party moves to its day.
- **Boxes are not judged against the guests.** They are for the household member who takes them. With a box on the day, the
  party's page never says that the food is free.
- **A recipe opened outside the week asks the server for the week** (`readWeekFromServer`). An answer from the phone's copy
  may warn, but never says that there is no party. Offline every such page therefore says that the week could not be read.
- **Not caught:** "Laga" straight from the cooking history, and a chat poll that places a dish on the day; the week marks
  the dish.
### A bottle is not pork, and English metric units (prov 14, 2026-12-27)

Defaults taken while mending small faults from a chain test, not Malin's decisions. There is no Linear issue.

- **What.** `kTagGeneratorVersion` is 2.4.32, so every recipe is tagged once more.
- **A bottle is neither pork nor a soft drink.** Without its dots, "fläsk" with the ending "a" is spelled as "flaska", and
  "läsk" lies in it too. `CompoundHead` no longer finds either in a word that ends in "flaska" or "flaskor". "Rapsolja i
  sprayflaska" goes from containing pork to unknown. It does not become free, since "sprayflaska" is no known food.
- **Not covered.** "Sprayflaskor" still reads as pork: the lookup also tries the word without its plural ending. That is a
  needless warning, not a missed one.
- **English metric units read as the Swedish ones.** "500 milliliters vegetable stock" gets the verdict of "500 ml vegetable
  stock". That can be FREE where the row was unknown, because the unit was read as part of the food's name. The line is
  rewritten before it is read (`UnitDefinitions.withMetric`), since the server mirrors the table of short forms.

### A changed allergy list refuses an old copy (2026-12-27)

SUPERSEDES "refused when the stored consent changed on another device" in the BUT-2569 entry. Default taken, not
Malin's decision. There is no Linear issue.

- **What.** `updateAllergenPreferences` compares the stored allergens, diets and consent with the list the edit was
  built on (`isSameListAs`). If the stored list is neither that one nor the new one, nothing is written and the
  profile shows the stored list.
- **Why.** Each save replaces the whole list. A phone that had been open a while could drop an allergy added on
  another device, in the household shares too. Keeping an allergy from the week's wish made that easier to hit,
  since the list is not on screen there.
- **Not compared.** The display switches and "visa okända i menyn": the later save wins, as before.

### 2026-12-27: boxes, the cooking history and the chat poll follow a party's needs (BUT-2546, BUT-2761)

SUPERSEDES "Boxes are not judged against the guests" and "Not caught: "Laga" straight from the cooking history, and a chat
poll that places a dish on the day" in "a party's needs hold for the whole day". The project coordinator's decisions, not
Malin's. Behind `enable_party_dinner`, which is off.

- **Boxes are judged as the day's dishes are**, whoever takes them (`PartyNeedsVerdict.ofBox`, `boxMarks`). A box without a
  readable recipe is not checked, never free. The price is a warning for a box only the household eats.
- **What the app chooses must be known to be free.** That holds for boxes from the fridge and freezer, new leftovers, and the
  middag a box is made from after an edit (`LunchboxFollow.sourceFor`). With no such middag the box is removed, as a box
  without a source already was.
- **What a person chooses is asked about.** A box moved or put on the day, and a middag changed so that a box eaten on the
  day becomes another dish. A dish or box whose recipe is not loaded is asked about by its stored title, only where the
  guests need something.
- **Marked and not asked about:** a box that was there when the party came to its day, a dish swapped inside the recipe a box
  is made from, and what Ångra puts back.
- **The cooking history asks the server for the week** before "Laga igen" opens cooking mode, at the recipe page's cost: one
  read, two on a Sunday, none with the flag off.
- **A poll's winner** goes to the first empty middag from today whose guests it is known to suit, then to övrigt on such a
  day, else nowhere, with the existing text about adding it by hand. BUT-1925's order (close first, write after) and H-23 (a
  teenager's close writes no week) stand. Only the one who closes is told which day it became: no client writes a message in
  the chat about it.
- **Not caught:** a party made on another phone while the poll closes. The week marks the dish.
### The answers to the allergy question are counted (2026-12-27)

SUPERSEDES "no analytics event carries an allergen count" in the BUT-2569 entry, for this tally only. Malin's decision
2026-12-27, card "Får appen räkna hur ofta allergifrågan får ja eller nej?": "Ja, räkna och publicera texten". There is no
Linear issue.

- **What.** When the question about an unread allergy or diet in the week's wish closes, the app calls `countUsage`. The
  server adds one to `asked`, and one to `yes` or `no`, in `analytics/allergyQuestions/daily/{UTC date}`.
- **Why.** Many no answers mean that the app reads wishes wrongly. Nothing else tells us.
- **What is never sent or stored.** The words, the allergen, the diet, the week, a uid or a hash of one, a time of day. The
  callable refuses any field or value outside its fixed ones.
- **Consent.** The app asks for consent to analytics before it calls, and the server reads it again before it writes. The reply
  is the same whether or not anything was counted.
- **Neutral name.** The request log holds an IP address and a time, so the callable does not name the subject.
- **No stored rate limit.** `enforceRateLimit` keeps the uid and the time of the call for up to 90 days. On a day with one
  question that would tie the answer to the account, and the policy says that the totals cannot be linked to anyone. The cap
  (`DAILY_CAP`, 40 a day per account and server instance) is kept in memory. Do not move it to `enforceRateLimit`.
- **Kept.** An erased user's counts stay, as in BUT-1997. There is no TTL, and the Art. 15 export does not name them, since
  nothing links them to a person. The policy says so from 1.94.
- **Residuals.** On a day with one question, someone with access to the whole project could put the request log's IP address
  beside the day's totals. A consenting hand-rolled client can inflate the counts within the cap. An offline answer is not counted.

### "White" and "unsweetened" as descriptions (BUT-2758, 2026-12-27)

Malin's decision, card "Får jag ta bort felvarningen för ägg och mjölk i engelska recept?", answer "Ja, ta bort den". Her
yes covers the words "white" and "unsweetened" alone as descriptions. Egg whites and evaporated milk warn as before.

- **What.** `kTagGeneratorVersion` is 2.4.34. "1 Medium Onion (White, Yellow or Brown, Chopped)" no longer warns for egg, and
  "14 ounces Canned Coconut Milk ((1 can, 400ml) Full Fat, Unsweetened)" no longer for milk and lactose.
- **Why they warned.** "White" is a registry name of egg white. "Unsweetened" was already left out of the lookup (BUT-2608),
  but the parenthesis it stands in was kept, and the search then found "milk" in the whole text.
- **When.** Everything after the first comma or parenthesis is in the closed list in `LoneDescription`, the food before it is
  a name of the registry's own, and that food holds no egg, or no milk or lactose. A number beside "white", or "beaten",
  leaves the warning: "sugar, 1 white" is an egg white.
- **Narrows the BUT-2483 entry of 2026-12-22 (2.4.10).** There, a word in the description that is no known describing word
  leaves the row as written, since it may be a food. For the rows above, "white", "unsweetened" and the rest of the closed
  list no longer do.
- **Unknown, never free.** A default taken, not part of the card: a mistake here can cost a warning but never call a row safe.
  "Sugar, white", if it means an egg white, now reads as unknown instead of egg.
- **The other "free" verdicts go too.** The whole row is unknown, so "coconut milk (unsweetened)" is no longer free of gluten
  either, and a recipe can lose its gluten-free mark. That is the safe direction.
- **Only egg, or only milk and lactose, is lost.** With them goes what they alone decide, such as "not vegan". A row that
  would lose any other warning a user can see reads as before, every warning kept: "vegetarian meatballs, white" (gluten,
  meat), "instant noodles (unsweetened)" (sulfites) and "pizza seasoning, white" (milk).
- **The registry is unchanged,** so "3 whites" is still found, and the rule works with the registry already in Firestore.
- **Not covered, since the yes does not reach them:** "coconut milk (400ml)" and "soy milk, plain" still warn for milk, and "1
  white or yellow onion" for egg.

### A food is not read from its packing, its shape or "plus" (BUT-2773, 2026-12-27)

A fix within Malin's brief of 2026-12-27 (never free of something the app has not read, no needless warnings), no
decision card. `kTagGeneratorVersion` is 2.4.36.

- **Packing and shape.** The registry has rows named with their packing or shape ("bruna bönor burk", "falukorv ring",
  "squid tubes"). A match counts only when the row holds a word of the name that says which food it is, so "zhoug ur
  burken" and "zhoug from a tube" are unknown. A name that is only such a word is judged as
  before, so "zhoug filet" still reads as the registry's "filet".
- **"Plus".** Before a named food it is read as "och", so "senap plus zhoug" is unknown and "senap plus grädde" holds both.
  Before an amount, a wish for more or a purpose ("smör plus 1 msk till stekning") the row reads as before.
- **"Servering" is no sausage.** "Ring" inside a word is a sausage only after "korv". This replaces the BUT-2722 choice
  to leave the rule that found "ring" in "herring" as it was. A meat the lookup cannot read before "till servering"
  ("sidfläsk skivor till servering") showed pork only by that accident and is now unknown. Rows such as "krossat vete till
  servering" were read as pork; the food itself was not read there before either, and the row is now unknown.
- **The shape a food is cut to is no food.** "Cut into 4 slices" and the choice "i skivor / bitar" were matched to lime
  wedges and quorn pieces, which showed egg for a halloumi row. They are left out.
- **Not covered.** An unknown word right before a food the app knows ("zhoug mjölk") is still read as describing it. BUT-2779
  holds that and "zhoug filet"; neither is accepted, only left out of this change.

### No adult left: the children's diner profiles are deleted (BUT-2764, 2026-12-27)

SUPERSEDES, for a household with no adult member left, "the child's allergens stay" in the villkor 13 entry
(2026-12-07) and "a household where only minors remain (BUT-2764)" as not caught in the BUT-2751 entry.
Malin 2026-12-27: "Ja" to "ska barnens matprofiler raderas när sista vuxna lämnar hushållet?". The rest is default taken.

- **What.** When somebody has left a household, `onHouseholdWritten` deletes every diner profile whose band is not
  `adult`, if every member's stored `birthYear` says minor by the year count the rules use
  (`children-without-adult.ts`). The weekly family sweep does the same, for an event that was lost.
- **At once, with no days to regret it.** The app says so before the adult leaves. It cannot see whether another member
  is an adult, and telling members would disclose who is a minor, so the sentence is conditional ("Är du den sista vuxna").
- **A member of unknown age keeps the profiles**, `isMinor` without a birth year included, since nothing clears that flag
  without one. So does a household that lists no members. The log warns. The profiles then stay until the age is known.
- **A minor who owns the group cannot cause it**: see the next entry.
- **Somebody who turns 18 later this year counts as an adult**, as in the rules, so the profiles stay.
- **Adult guests' profiles stay.** They hold no allergies or diets.
- **What outlives the profile:** the child's ratings until the next sweep (at most 28 days), the child as cook on a week
  (H-86) and on a dish wish for 28 days, all by id only. Also the child's id in a departed adult's own private weeks and cooked dishes, when
  two adults leave in separate writes and the later event runs first, or the run that deleted fails after the delete.
- **An erasure can report done before the profiles are gone**, since the trigger runs after it.

### A teenager never takes an adult out of the household (BUT-2764, 2026-12-27)

Malin 2026-12-27, decision card "Får en tonåring ta bort den sista vuxna om barns matprofiler då raderas?": "Nej,
tonåringar tar aldrig bort vuxna", with or without children's profiles. The rest is default taken.

- **What.** In a group marked as the household, an owner who is not an adult by the rules' year count takes out one person
  at a time, and only a known minor who has them as a friend, or an account that no longer exists. They unmark or delete
  the group only when nobody else is in it. Ordinary groups are as before, and a member always leaves by themself.
- **The refusal tells something:** the member is an adult, of unknown age, or a minor without the friendship. The app says
  only "Bara en vuxen kan ta bort ...". The friend row is required because an owner may add any account id: without it, adding a
  stranger and taking them out again would tell whether the account belongs to a child.
- **Who is in the group counts, not who joined the household.** An adult who was added but never pressed "Gå med" stops the
  teenager from ending it, and cannot receive the group either (`new-owner-not-in-household`). That adult leaves the group
  or joins.
- **Blocking an adult does not take them out.** The teenager leaves by handing the group over, if need be to that adult,
  or erases the account.
- **An open report on the group stops a handover,** so until a moderator has handled it the teenager cannot leave.
- **An owner whose account has neither a birth year nor `isMinor`** counts as an adult in the app and not in the rules
  (`UserProfile.isAccountAdult`), and learns of the limit from the refusal.
- **An app from before this change** shows the refusal without a reason.

### "Coconut milk (400ml)", "soy milk, plain" and "white or yellow onion" (BUT-2758, 2026-12-27)

SUPERSEDES the last point of the earlier BUT-2758 entry on "white" and "unsweetened", "Not covered, since the yes does not
reach them". Malin's decision 2026-12-27, card "Får jag ta bort felvarningen även på de tre raderna som finns kvar?", answer
"Ja, ta bort dem". Her yes covers the false warning on rows of these three shapes. Reading them as unknown, not free, was a
condition of the task.

- **What.** `kTagGeneratorVersion` is 2.4.37. "Coconut milk (400ml)" and "soy milk, plain" no longer warn for milk and lactose,
  and "1 white or yellow onion" no longer for egg. Each row is unknown for every allergen and diet the food itself does not
  hold, as in that entry, so "coconut milk (400ml)" loses the "free from gluten" it had.
- **A warning comes back.** "Soy milk, plain" now warns for soy and "oat milk, plain" for gluten. Before, "milk" was read in
  their place and both allergens showed as unknown.
- **"Plain", "vanilla" or an amount:** after the first comma or parenthesis, alone or with words of the closed list, and when the row's
  whole food is a registry name that ends in "milk" and holds no milk. "Dill sauce or soy milk, plain", "soy milk, vanilla yogurt" and "fish balls (400g)"
  warn as before, since the sauce, yogurt and fish balls may hold real milk.
- **"White or" / "white, yellow or":** followed by "yellow", "brown" or "red" and one word for the food, with an amount or words of the closed list
  before it. The shape decides, not the food, so "1 white or yellow cheese" and "white or brown sugar" no longer warn for egg
  either. The cheese still warns for milk. "1 white or brown egg", "1 white or 2 yolks", "1 egg white or yellow onion", "1 egg white, yellow or red onion" and "1
  white or yellow onion, 1 egg" warn for egg as before. "White or dark chocolate" (and "white or milk chocolate", "white / dark chocolate", without egg-white words before "white") is read as white chocolate and dark/milk chocolate, so it warns for milk and lactose instead of egg and loses the false free-from milk/lactose it had before; "1 egg white and/or dark chocolate" and "1 beaten white and/or dark chocolate" still warn for egg.
- **The cost.** Someone who means an egg white or a yellow onion gets unknown instead of egg.
- **The name shown as unknown** on these rows, and on those of that entry, is the food ("onion"), not the describing word
  ("white").
- **Not covered:** "soy yogurt, plain" and "coconut milk (400ml can)" still warn for milk, and "white and yellow onion" and "1 white or yellow bell pepper" for egg.

### "LF mjölk" and "pasta, ej glutenfri" are not free (BUT-2760, 2026-12-27)

SUPERSEDES "An exact registry name keeps full verdict authority" in the BUT-2483 entry of 2026-12-21 and in the BUT-2608 entry,
for the rows below. Default taken on Malin's standing rule that a false "free from" is fixed directly. She was shown no card.

- **What was wrong.** The registry has "LF grädde", "lf mjölk" and "LF yoghurt" as names of the lactose-free products, so such
  a row read as free of laktos, "ej LF mjölk" too. LF is also short for low fat. "Mjölk, ej laktosfri" and "pasta, ej glutenfri"
  were matched to the lactose-free milk and the gluten-free pasta, and read as free.
- **What.** When a row is matched to a registry food named "laktosfri" or "glutenfri" and the row holds a code or letter that can
  mean something else, or a no before the word or its own code (`ej L`, `ej LF`, `ej Lfri`, `ej G`, `ej GF`, `ej Gfri`), its
  laktos or gluten is unknown (`UnsureFreeFrom`), even when the word "laktosfri"/"glutenfri" also stands on the line. So is each
  diet that rules it out. The row's other verdicts stand: "LF mjölk" still contains mjölk and is still free of gluten.
- **"Minus L" before another food.** `MatchCertainty._openedAnotherFood` now checks past an exact two-word own name and any
  describing words after it, so "2 dl minus L pasta", "2 dl minus L färsk pasta" and "2 dl minus L pasta plus salt" are unknown
  instead of free of gluten or lactose, while "2 dl minus L" and "2 dl minus L mjölk" stay lactose-free.
- **Shopping list letters.** `ShoppingLineCleaner.clean` checks `raw` for uppercase `(L)`/`(G)` right before the food, so
  "3 (L) tortillabröd" and "1 cup (L) mjölk" keep `(l)` on the list instead of being covered by ordinary stock.
- **The word wins.** "Laktosfri mjölk (LF)" and "LF mjölk (laktosfri)" are free as before, and so is "GF pasta", since GF has no
  other plausible meaning in a recipe.
- **The registry is unchanged,** so the rule works with the registry already in Firestore.
- **The version** is 2.4.37, shared with the BUT-2758 entry above, so both changes reach stored results in one retagging.
- **The cost.** Someone who writes "LF mjölk" for lactose-free milk gets "Ej kontrollerat" for laktos.
- **Not covered:** lowercase "2 (l) mjölk" and "200 (g) mozzarella" stay indistinguishable from litres and grams after a bare
  number, and `(ML)` stays read as millilitres (existing `shopping_line_cleaner_test.dart` expectation and mirrored in
  `functions/src/family/free-from-marks.ts`, where `lib/services/ingredients/free_from_marks.dart` is at 500 lines).

### An unknown word before a known food proves nothing free (BUT-2779, 2026-12-28)

SUPERSEDES "`kTagGeneratorVersion` is 2.4.37." in the BUT-2758 entry above, "The version is 2.4.37, shared with the BUT-2758 entry above, so both changes reach stored results in one retagging." in the BUT-2760 entry above, and "Rows such as \"krossat vete till servering\" were read as pork; the food itself was not read there before either, and the row is now unknown." and "An unknown word right before a food the app knows ("zhoug mjölk") is still read as describing it. BUT-2779 holds that and "zhoug filet"; neither is accepted, only left out of this change." in the BUT-2773 entry above. `kTagGeneratorVersion` is 2.4.38.

- **What.** In `MatchCertainty._covers`, any word appearing before the matched food that is neither recognized by `isFood` (in `certifiedLookup`, this also includes exact single-word names of other parts already judged `known` on the same row, so compound foods like `grytkött` in "500 g grytkött i kycklingbuljong" stay read), nor a salad leaf (`DescribingWords.leaves`) before `sallad`/`sallat`, nor accepted by `WordsBefore.describe` sets `unread = true`, so the row is unexplained and proves nothing free ("zhoug mjölk", "zhoug filet", "zorka tomat"). `IngredientLineParts` strips a trailing `till servering`, `till garnering` or `till dekoration` after a letter before lookup so rows such as "krossat vete till servering" keep reading the food (`cracked-wheat`).
- **Word lists and endings.** `WordsBefore.describe` accepts `MatchCertainty.describes`, `WordsBeside.sayNothing(afterMed: false)`, Swedish participle/adjective endings (`_how`) except `_foodEnding` (including `oat`, `wheat`, `krydda`, `chocolat`, `crust`, `curd`, `kurd`, `flathead`, `goat`, `griljerad`, `lindad`, `creamed`, `floured`, `crusted`, `battered`, `breaded`, `buttered`, `smörad`, `gräddfärsk`, `gräddfärskt`, `ostad` and `panerad`), `_others` (including `garnera`, `servera`, `huvud` and `ring`, without `kind`), `GroceryBrands`, `_makers` (including `köket`, without `planti`, `sproud`, `yipin`, `anamma`, `fazer` or `cloetta`), and a word preceded by `(?<!\p{L})` and followed by `®`/`™` in the line. `leaves`, `dishHeads` and `kindStems` moved from `MatchCertainty` to `DescribingWords`.
- **Corpus measurement (497 gold recipes, 372 verified, 4 219 lines in `butlery-corpus`).**
  - Baseline (`2.4.36`): `cov1 = 255` (verified `210`), `allKnown = 214` (verified `175`), `knownLines = 3 743`.
  - Raw handoff patch: `cov1 = 239` (verified `197`, -13), `allKnown = 203` (verified `166`, -9), `knownLines = 3 683`.
  - After adding unambiguous Swedish words (`alltför`, `aning`, `bricka`, `dm`, `grön`, `hela`, `jämnstor`, `kokhett`, `kuvert`, `ljum`, `långsmala`, `nystötta`, `några`, `röd`, `skalet`, `skalremsor`, `späd`, `späda`, `strån`, `stånd`, `thailändsk`, `uppbunden`, `vispbar`): `cov1 = 250` (verified `206`, -4), `allKnown = 211` (verified `173`, -2), `knownLines = 3 704`. The 4 verified recipes losing `cov1` are `Den glada sillen` (`inte`), `Fisk à la Madame Junod` (`herbamare-salt`), `Sura jordpäron från Österrike` (`fett`) and `Prickad potatis` (OCR typo `söderklämda`); only `Den glada sillen` and `Prickad potatis` lose `allKnown`.
- **Not covered / left unknown on purpose.** `fett`, `inte`, `herbamare`, `reko`, `söderklämda` and `lättmajonnäs + gräddfil` stay unknown. `alpro` is still stripped by `GroceryBrands`, and exact registry entry `griljerad-skinka` (`"griljerad skinka"`) lacks `gluten`/`egg`/`mustard` in the registry itself (so `WordsBefore` is never asked for it, though `griljerad` before other foods such as `"griljerad lax"` or `"julgriljerad skinka"` is rejected). Malin approved the corpus uncertainty delta on 2026-12-28.

### Light margarine, and what a pasted list keeps (BUT-2716, BUT-2746, 2026-12-27)

SUPERSEDES "`kTagGeneratorVersion` is 2.4.38." in the BUT-2779 entry above. Defaults taken while mending the two tickets,
not Malin's decisions.

- **What.** `kTagGeneratorVersion` is 2.4.39, so every recipe is tagged once more.
- **Light margarine has milk.** "Margarin (lätt)", "margarin, lätt", "margarine (low fat)" and "low fat margarine" are read
  as lättmargarin, as margarine under 60 % fat already is. They read as free of milk before. How it is prepared is not
  read so: "margarin, lätt smält", "margarin (lätt rumstempererat)", "margarin (lättsaltat)". The import keeps "(lätt)"
  right after its own food. When a word or an amount follows ("margarin (lätt) 1 pkt.") the row says
  "lättmargarin 1 pkt." instead, since the tagger can stop at a parenthesis and hide that it did not understand the rest.
- **Nothing opens a list.** A recipe with no rows is free of nothing; one row makes it read as free of every food in the
  text that was left out. So a rescue may add to a list that already has a row, and never give a text its first one. Three
  versions of this change broke that, each with a false "free".
- **A tip is a step.** "Tips: servera med räkor" after the list goes last among the steps. A food named only there is not
  read for allergens, as the decision about foods a text only mentions (FO-22, Malin 2026-12-22). It is moved only when it
  reads as plain sentences to its end (`ListTip`), every other food the text names outside its steps is in a row, and no
  word in the list may be a food nobody knows ("zhoug", `UnknownWords`). Else it
  stays among the rows: as a row it also keeps the recipe from reading as free of a food that was lost, and a warning too
  many is better than one too few. After a tip that goes on as a list ("Tips: servera med bröd Till såsen: sojasås") the
  foods are added by name, to a list that has rows.
- **A list no sign could split stays one row.** The foods the tagger reads in it itself are no longer added by name under it.
  In such a row an allergen can go from contains to unknown, since the split that gave it was wrong. It does not become free.
- **A row under a row below the method.** "Lite sojasås" right under "2 dl grädde" there is a row.
- **Dairy foods in a sentence.** Crème fraiche and other common dairy foods are in `DishNameAllergens`, so a list that is hard
  to part no longer loses them and reads as free of milk. They join a list that has a row. Aged cheese is only in the half
  that says it may hold milk: it says nothing of lactose.
- **Measured** 2026-12-27 against main with BUT-2754 in it, on 82 565 generated texts, 16 507 of them made after the last
  change; 45 000 have foods without amounts under a title or a heading. The 9 136 texts that give no rows on main give none
  here. No text got a wrong "free" for a food it names that main did not give. Texts with one: 6 905 (main 8 581), nearly
  all among those 45 000. The texts are generated, not real recipes.
- **Not covered, and as before.** "Mandel 1 förpackning" is cut in two. "Kaka ingredienser jordnötter" over measured rows
  loses the food. Foods without an amount over measured rows under a title, and the first food after "Ingredienser:" on
  its line, can be lost while other rows are read, and the recipe then reads as free of them (lists without amounts or
  "Ingredienser" were mended in BUT-2781). A food the app does not know below the method ("Zhoug"); a list on one line
  that mixes orders.

### A group that vanishes with its owner's account does not empty the household (BUT-2776, 2026-12-27)

Default taken; follows villkor 13 (Malin 2026-12-07, "Ja, hushållet lever vidare").
- **What.** The erasure hands the group over or unlinks the household before it deletes the group, but every step goes on after a
  failure. A household still linked when the group went lost everybody but the erased owner. Now `onHouseholdGroupWritten` asks whether the
  owner is erased: a marker in `erasures_in_progress` under an hour old, or no Auth account. A `group_moves` row means a handover and is
  left alone. If erased, whoever was on the group's last member list stays, whoever had already left goes out with their share,
  the group and chat links go, and `deleteFamilyData` takes the owner out. A failure throws, so the event is retried, which also
  covers "Radera nu", that has no retry of its own.
- **Not keeping the group for a re-run.** That would leave the erased person's group standing after "Radera nu", and a re-run would hand it
  over without the open-report check, since the first run cleared the chat's pointer to the group.
- **A missing `users/{uid}` is not proof of erasure**, since what follows deletes that person's household data.
- **Accepted gap.** The marker's write and every unlink fail, and the trigger runs in the seconds before the Auth account is gone.

### Glazed ham holds its crust, a Christmas ham may (A2, 2026-12-29)

SUPERSEDES "`kTagGeneratorVersion` is 2.4.39." in the BUT-2716/BUT-2746 entry above, and "exact registry entry `griljerad-skinka` (`\"griljerad skinka\"`) lacks `gluten`/`egg`/`mustard` in the registry itself (so `WordsBefore` is never asked for it, though `griljerad` before other foods such as `\"griljerad lax\"` or `\"julgriljerad skinka\"` is rejected)" in the BUT-2779 entry above. `kTagGeneratorVersion` is 2.4.40. Default taken, not Malin's decision.

- **What.** Registry row `griljerad-skinka` gets `contains-gluten`, `egg` and `mustard` in `docs/tagging/data/Butlery_Ingredients_INGREDIENTS.csv` (synced to Firestore by `sync-ingredients.yml` on merge; snapshot rebuilt by `tools/ingredient_snapshot.dart`, nutrition table hash refreshed by `tools/nutrition_table_build.dart`). "griljerad skinka", "glaserad skinka", "glazed ham" and "baked ham" read that row and now contain gluten, ägg and senap; they read as free of all three before. `MatchCertainty._read` no longer treats a prefixed coating word (`_coatingWords`, including `griljerad`/`glaserad`) as a match on its own, so `"julgriljerad skinka"` and `"zhouggriljerad skinka"` stay fail-closed (`cov < 1`, never free) while still warning for the crust's allergens.
- **Julskinka.** "julskinka" reads `christmas-ham`, not `griljerad-skinka` (the row has the name itself; the alias on `griljerad-skinka` never wins). `christmas-ham` is in `UnknownMake.someMakersAdd` with `contains-gluten`, `egg` and `mustard`, so a julskinka proves none of them absent: it reads "Ej kontrollerat", not "innehåller", since it is sold and left over both with and without its crust.
- **The cost.** "glazed ham" and "glaserad skinka" glazed with only honey or sugar warn for gluten and ägg too, and "rimmad julskinka", which is raw, reads unknown for the three. A warning too many rather than one too few.
- **Not covered.** The alias `julskinka` stays on `griljerad-skinka` in the registry, unused by the lookup.

### Plant-based brands without a named plant base stay unknown (A3, 2026-12-29)

SUPERSEDES "`kTagGeneratorVersion` is 2.4.40." in the A2 entry above (and `2.4.41` in `tag_generator.dart`), and "`alpro` is still stripped by `GroceryBrands`" in the BUT-2779 entry above. Default taken under Malin's standing rule against false "free from" verdicts and `docs/loften/mersocialt.md` (`MS-31`), no decision card.

- **What.** `kTagGeneratorVersion` is 2.4.42. `GroceryBrands.strip` strips a plant-based brand (`alpro`) only when the remaining name explicitly states a plant base and product form (`alpro sojamjölk`, `alpro havredryck`, `alpro mandelmjölk`, `alpro kokosmjölk`, `alpro risdryck`, `alpro soy milk`, etc.), never turning `"alpro mjölk"` into cow's milk or `"alpro dryck"` into rum (`rom`).
- **Tagger guard.** `WordsBefore.describe` rejects plant-based brands (`alpro`, `oatly`, `planti`, `violife`, `naturli`, `sproud`, `oddlygood`) even when followed by `®`/`™`, and removes `alpro`/`oatly` from `_makers`. `MatchCertainty._withoutBrand` strips `alpro®`/`alpro-` only when `GroceryBrands.strip` accepts the explicit plant-base product. `FreeOfClaim` treats those plant-based brands as ruling out `_animal` (and `certifiedLookup` drops a false `rom` match on `"alpro dryck"` without `rom`/`rum`), so `"alpro mjölk"`, `"alpro yoghurt"`, `"alpro grädde"`, `"alpro dryck"`, `"planti grädde"`, `"sproud mjölk"`, `"naturli smör"`, and `"violife ost"` never report cow's dairy (`mjölk`/`laktos` = `Ej kontrollerat`) and never read as free of soy, gluten, or tree nuts.
- **Pantry identity unchanged.** `GroceryBrands._brands` is unchanged and `FreeFromMarks` already intercepts `alpro`, so `IngredientIdentity.nameKey` and `functions/src/family/pantry-identity.ts` are unaffected.

### What the week could not judge is marked, whatever the menu setting says (BUT-2761, 2027-01-01)

SUPERSEDES, in the BUT-2362 line, that the calendar marks only "unsafe dishes whatever the setting": a dish or box of the week with an allergen the household tracks at UNKNOWN is marked "Ej bedömd för allergier" whatever `includeUnknownInMenu` says (that setting steers suggestions only), and so is a dish whose recipe is not on the phone, another member's private one included, and every dish and box of a meal where somebody's allergies could not be read (`MealAllergenScope.isComplete`; a member who has not shared theirs is no read failure); Hem shows the same of its planned dish, by the household without laying a trip over the week, so it can warn for a traveller when Meny does not (BUT-2761, 2027-01-01, default taken, awaiting Malin)

Why: with the setting on, which is the default, a dish nobody had checked looked the same as one
known to be free. Malin decided on 2026-12-20 that the recipe page names what is not checked; the
week and Hem now say the same. The cost is more "Ej bedömd" marks in a library with many unread
ingredients. Undo: `_unknownMarked` in `meal_allergen_scope.dart`.

### A remembered "none" chooses the own week and pantry offline (BUT-2840, 2027-01-01)

Extends BUT-1961 (trusting a known absence offline) to two more reads. Default taken, not Malin's decision.

- **What.** Offline, an empty household query says the same for a person in no household and one whose households were never
  fetched, so `HouseholdWeekScope` and `HouseholdPantryScope` refused both, and everybody without a household lost the week and the
  pantry at each offline start. The scopes now keep "none" per account on the device (`HouseholdAbsenceStore`,
  `household_none_v1_`) and use it only when the read fails as unknown. It is not kept for the session, so the next read asks again.
- **What "none" is.** For the week: no household week applies, which is a person in no household, alone in one, or in one not linked
  to a group. For the pantry: no household at all.
- **When it goes.** A household seen, a join or a changed household switch on this phone, a refused household read and every sign-out
  remove it; after a join, a switch or a refusal it is not written again until the app is started anew, since the server makes a
  household a moment after the switch. It is written and used only for the account signed in both when the question was asked and when
  the answer came.
- **Also.** `FirebaseHouseholdWeekPlanRepository.fetchForWeek` reads a household week the device knows is missing as empty once the
  server read has failed as offline. `fetchFreshWeek`, which guest needs are judged by, still fails.
- **Not changed.** `HouseholdRepository.shareStanding` still throws on an empty cached answer: the child profile warning relies on
  it. No allergen verdict reads the remembered answer.
- **Accepted gap.** Someone who, while this phone is offline, joins a household on another device, is added to one by someone else, or
  gets a first housemate or a group link in the one they have, sees and fills their own week and pantry here until the household is
  read again; a pantry list already open stays on the own pantry until it is opened again. The
  household's week is not touched by it, and `firestore.rules` refuses a household week saved from a stale empty copy, since it
  names no `baseRevId`.
### A serving tip and an optional addition hold back no "free from" (BUT-2843, 2027-01-02)

SUPERSEDES, for what is only eaten with a dish, "a dish named beside the recipe's own ("servera med ostpaj") does" hold back free-from (version 2.4.46, BUT-2812): `kTagGeneratorVersion` is 2.4.47; a serving tip in a step or the description ("servera med bröd", "servera med riven ost", "passar till fisk", "serve with rice") and food a step plainly calls optional ("toppa med parmesan om du vill", "toppa gärna med ost", "valfritt", "if you like") hold back no "free from" when no row names the food, so a recipe that says "servera med bröd" may read glutenfritt; food put on the dish, in it or under it ("toppa med", "strö över", "på toppen", "servera i pitabröd", "serve on toast"), a tip with a measured amount ("1 dl grädde") or in the definite form ("osten"), the title, and whatever is unclear hold it back as before; a food in a row always counts (`CountedStepText`; Malin 2027-01-01 "men serveringstips borde inte påverka allergener alls" and card "Räkna det som läggs på", 2027-01-02 card "Nej, valfritt räknas inte")

Why: with the check of other dishes in 2.4.46, "servera med bröd" took every "free from" off a recipe whose own food had no
gluten. Malin decided that what is only eaten with the dish, and what the step says one may leave out, is not in the recipe.
What ends up in the food still counts, listed or not.

- **Fail closed.** A tip or an optional food is taken out only when every word from its opener to the end of the sentence is known
  (`StepShapes`): known foods, words that describe them, and endings or further steps known to leave the food alone. A step
  before the tip has to name a food of its own or be one that puts nothing on ("låt puttra"). An unknown word, as in "servera överöst med parmesan" or "med bröd och bryt i zhoug", counts. So does a tip when one of the next
  three sentences points back to it ("strö dem över tillsammans med persilja") or has a step that does not say with what ("Strö
  över och garnera med persilja.", "Späd vid behov."). "Gärna" about how much ("gärna rikligt med ost") is no option, and
  only the food an "om du vill" stands by is optional: "nötter och persilja om du vill" keeps the nuts.
- **The dish check stays for what is put on.** `ServedDishes` reads the text without the tips, so "smula kakor över" and
  "Kyckling med pizza" hold back as before.
- **The cost.** Somebody allergic to gluten gets no warning about the bread the recipe suggests beside it, as Malin chose.
- **Known gap.** An optional food that becomes a row counts as listed: one with an amount on the AI path, and a pasted text
  without a list. A warning too many.

### More ways to say a serving tip are read as one (BUT-2848, 2027-01-02)

Widens "a serving tip in a step or the description … hold back no "free from"" (2.4.47): `kTagGeneratorVersion` is 2.4.48; more whole-sentence shapes are read as tips ("gott att doppa bröd i", "lika bra till musslor som till kyckling", "servera med en sallad på nötter", "rosta bröd att servera till", "till efterrätt passar", "toast some bread to serve alongside"), "soppan" in a tip is the recipe itself whatever its title says, and a sentence that can as well say what goes in the dish or can be swapped in ("smakar bäst med", "passar lika bra med räkor som med kyckling", "works well with peanut butter", "till grytan passar"), and one that makes something ready ("gör en röra av ägg att servera till"), takes out only what is eaten beside any dish (bread, rice, pasta, potatoes, salad); every other word, and a later sentence that puts the food on, counts as before (`ServingTips`, BUT-2848; Malin 2027-01-01 "men serveringstips borde inte påverka allergener alls")

Why: 22 of 57 ordinary tips were still held back in the first version. The shapes stay whole sentences: one unknown word and
the food counts. Bread in forms the food lists lack ("tunnbrödet", "frallor", "pitta") counts when food is put in it or on it,
unless a row names bread or has gluten, or the recipe is that bread (`BreadWords`).

### A misspelled or unlisted food in a step holds back "free from" (BUT-2844, BUT-2849, 2027-01-02)

SUPERSEDES "`kTagGeneratorVersion` is 2.4.48" in the entry above: `kTagGeneratorVersion` is 2.4.49; a food no row has holds back "free from" also when a step, the description or the title misspells it ("mozarellan", "shirmp"), writes it in a form the food lists lack ("strömmingen", "haddock") by a name they lack ("kippers", "satésås", "torkade aprikoser") or as a compound they do not take apart ("ostbitarna", "laxröran"; not "nötgryta", which is beef, and not the dish itself, the title up to "med" and its like; "glassen" is no food where that part names ice cream), and an import whose rows the AI read then marks the recipe as possibly lacking a food (`SlippedFood`, `UnlistedStepFoods`); every food the word is nearest to has to be in the rows; a serving tip or an optional addition still does not count; it never says "contains"; words of their own are left out (`ordinaryStepWords`), so a slip that makes another word ("sil", "tunna") is not seen, nor two slips in a short word; in a step "char", "chestnuts" and "pizzadeg" are not read as food; correcting the word in an imported recipe does not take the import's own mark away.

Default taken, not Malin's decision.

Why: a row no list knows already reads as unknown, but a word in a step that no list knew was passed over, so "rör ner
mozarellan" with no cheese in the list could read as free from milk. The rule asks the tagger about each food the word may be,
and only ever takes a "free from" away.

- **Why a list of words.** Close to the short food names lie many ordinary words ("heat" and "wheat"). Each word in
  `ordinaryStepWords` was judged by hand. One missing there costs a warning; one too many hides a food, so likely slips ("råka",
  "pawns") stay out.
- **"Pizzadeg".** The dough is made of the flour in the rows, and a bought one is a row of its own.
- **Unknown foods.** A food that is no slip and in no list ("zhoug") is still passed over in a step (BUT-2839).

### Uncommon foods with an allergen are registry rows (BUT-2839, 2027-01-02)

SUPERSEDES "`kTagGeneratorVersion` is 2.4.49" in the BUT-2844 entry above: `kTagGeneratorVersion` is 2.4.50; 81 uncommon foods, most with an allergen, are registry rows ("doubanjiang", "xo-sås", "romesco", "old bay", "ranch", "spätzle"), and 17 rows got more names ("soya", "matyoghurt", "sweet chilisås", "kataifi"); what some makers add reads "Ej kontrollerat" (`uncommonMakersAdd`), read from Open Food Facts' ingredient lists 2027-01-02 and, where there were few products, from the usual recipe; `asafoetida` now contains gluten (wheat flour in 9 of 10 products) and `daim-bits` soy; a compound of two known foods still reads unknown, so "old bay shrimp" lost the crustacean it read before; named only in a step they hold back "free from" (`UnlistedStepFoods`), except sauces and spice mixes with no allergen of their own that cooks often make from the rows ("chermoula", "toum", "mole", "chimichurri", "pistou", "hawaij"), which are passed over in a step though a bought one can have one; any other food no list knows ("zhoug") is still passed over there, since a general guard took a right "free from" from 5 of the 188 unopened recipes that showed one; a few names that were guessed from a part of the word read unknown where they read contains ("amarettikex" gluten, "tikka masala-pasta" gluten).

Default taken, not Malin's decision.

Why: a row no list knew read unknown for everything, and the same food named only in a step was passed over, so the recipe could read as free from what the food holds.
A new registry row must not read as free from something a common brand has in it, so whatever is uncertain is listed as what makers add.

The production sync refused every new row with no way round. It now takes them when the run has a written reason (`allow_large`); a deleted row and a row count the new rows do not explain still stop it.
