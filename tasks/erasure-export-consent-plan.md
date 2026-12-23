# Plan (2026-12-23): BUT-2650, BUT-2661, BUT-2659, BUT-2605

## A. BUT-2650: a yes to AI must not switch other consents off (app)
- `FirebaseConsentRepository.getUserConsent`: null only when there is no document; a failed read throws. `readConsent(refresh: true)` in the service skips the cached answer.
- `ConsentService`: `readConsent()` throws on a failed read and never caches it. `getUserConsent()` keeps answering null (fail closed) and does not cache a failure. `saveConsent` saves nothing when the current record cannot be read. New `grantPurpose(purpose)`: reads from the SERVER, saves only when the purpose is off, keeps every other purpose and `grantedAt`. New `forgetCachedConsent()`. `needsConsentRenewal()` is false when the record cannot be read, so the renewal question does not open on a guess.
- `AiConsentMixin.recordAiConsent` calls `grantPurpose`; it no longer trusts the cached yes.
- `LlmService`: a server refusal for consent drops the cached record (a yes given up on another device).
- `ConsentViewModel.loadConsent` uses `readConsent()`, so Samtycken shows its error state instead of five switches off; `saveConsent` refuses while the record is unread. Same bug, found in the sweep.

## B. BUT-2661: friends' lists after an erasure (functions)
- New `account/cascade/friendships.ts`, moved out of `on-user-deleted.ts`: per chunk, one batch deletes the friend's row, lowers `friendsCount`, writes the audit rows and deletes the user's own row. The own row is what a rerun finds, so nothing is lowered twice.
- Runs after tier 1 (invite seats and chat seats read friendships) and before tier 2. If it fails, tier 2 keeps the `friends` subcollection so that `onUserDeleted`, which calls the same function, can finish.
- Probe: the friends' rows are read back; a row left counts as residual.

## C. BUT-2605: `chat_groups.memberAddedBy` (functions)
- New field `seatedByUserIds` (the values of `memberAddedBy` as an array), written by the one membership writer, so erasure and probe can query it.
- Erasure rewrites every value naming the erased user: "deleted" when they were that member's friend at that moment, otherwise the value is removed, which the child check already reads as "nobody may vouch" and blocks. A household handover keeps moving a minor's seat to the new owner when they are friends.
- The child check lets a minor seated by "deleted" stay. Malin's decision (2026-12-23, "Ja, barnet stannar"); it is what production does today. The opposite answer is one line: remove the value instead.
- The backstop trigger skips a removal when the seat changed after the event it judges; that change has its own event.
- Must ship with B: B removes the friend row that today keeps these children in their groups.

## D. BUT-2659: the export of shares you sent (functions)
- `SHARE_SENT_KEYS` gains the sharer's own fields for recipes and menus, not only the four in the ticket. `menuSnapshot`, `listData`, `blockHeld*` stay out as decided; `KNOWN_GAPS` text says `menuSnapshot`.
- Test compares the list with the fields the Dart writers set. Stale comments naming `recipe_sharing_manager` are deleted or corrected.

## Not done here
- Rows already left in production by earlier erasures. Cleaning them deletes data and needs Malin's yes.

## Verify
- Jest: whole cascade then `onUserDeleted` against the fake/emulator Firestore, friend row gone and count lowered once; failed step; rerun; minor seat kept / non-friend seat blocked; probe legs; export.
- Flutter: failed read then yes to AI saves nothing; other purposes and `grantedAt` survive; stale cached yes; Samtycken error state.
- Deploy: staging, then named functions in production. No rules change, no index (single-field array-contains).

## Acceptance criteria from the stakeholder review
Router tier: full panel. One reviewer covered privacy, trust and safety, security, database, legal and cost; verdict fail with four blocking points, all built:
1. Friendships only after the seat rewrite succeeded, in the cascade and in `onUserDeleted`.
2. No backfill (no users yet); groups are also found through `memberIds`, `departedUserIds` and `createdBy`.
3. The backstop cuts menu access only for those it removed.
4. The probe asks the friend list collected before the erasure, requests included.
Also built: erasure markers in `acceptFriendRequest`, one transaction per chunk, `grantPurpose` in a transaction that leaves `consentVersion`, withdrawal without a read, one constant for the erased adder.
Changed after the security review: withdrawing without a consent record works against the real rules (they answer permission-denied, not not-found), accepting a renewal changes the version only, the page that could not load the consents keeps the withdraw button, and the audit row for a grant names the purpose.
Changed while building: an AI offer that did not ask for consent records none (`ensureAiConsent`), so a consent withdrawn elsewhere is not given back unasked.

## För Malin
När någon raderar sitt konto försvinner personen också ur vännernas vänlistor och ur uppgiften om vem som lade till vem i gruppchattar. Dataexporten visar hela det du delat om dina recept och menyer. Ett ja till AI ändrar bara AI-valet, och går samtyckena inte att läsa sparas ingenting.
