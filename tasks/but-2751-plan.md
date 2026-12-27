# BUT-2751: only an adult may consent for a child's diner profile

Malin 2026-12-27, card "Vem ska få godkänna ett barns allergier i matprofil?" -> "Bara vuxna i hushållet"
(Den som är under 18 ser barnets profil men kan inte lägga in eller ändra den.)

## Why
The person who saves a child's profile ticks "Jag är vårdnadshavare och samtycker". Accounts exist from 15, and
neither the form, the viewmodel nor `firestore.rules` asks whether the person is an adult. A 15-year-old can give a
consent that only a guardian can give (GDPR art. 6.1 a, 9.2 a; art. 8 in spirit).

## Steps
1. **Rules** (`diner_profiles`): create, update and delete of a profile whose stored OR incoming `ageBand` is not
   `adult` also requires `isAccountAdult()`. Reads stay for every member. An adult guest without allergies stays open to
   everyone (Malin 2026-12-21: teenagers are limited only where the law requires it). One extra read (the writer's own
   user document) per write of a child's profile, none for adults' profiles or reads. Unknown age is refused.
2. **ViewModel**: `canManageChildren` from `UserService.currentUserProfile.isAccountAdult`; save, withdraw and delete
   refuse a child's profile for anyone else.
3. **View**: for a teenager the child's row in Mitt hushåll shows name, age, allergies and dislikes but does not open;
   one line under the list says that only an adult can add or change a child. The add form offers only an adult guest.
4. **Text**: policy sv + en (own card to Malin), version by the agreed order (1.93), `family-rating-dpia.md` R1,
   doc comments that say any member may write, ADR-0003 amendment, test header.
5. **Ledger**: new rows in `docs/loften/hushallet.md`.
6. **Order**: rules to staging, production, then hosting for the policy. No users exist, so no transition for old apps.

## Not covered
- An adult who is not the guardian can still tick. The app has no link between a child and a guardian.
- A teenager who gave a consent earlier: no real users, nothing to repair.
- The repository keeps its membership check only; the rule is the authority.

## Verification
- Rules tests on the emulator: teenager denied create/update/delete of a child, denied child->adult and adult->child,
  allowed to read, allowed an adult guest; adult allowed all; unknown age denied. Red when the guard is removed.
- ViewModel tests (save, withdraw, delete as teenager), widget tests (row does not open, note, form without age tabs).
- Render of the view in light and dark; `check_loften`; analyze.

## Review 2026-12-27 (one agent, all panel stakes): conditions folded in
1. Delete is included. Malin's first card named add and change; the thread told her "och ta bort" in the same minute and
   the policy sentence she is asked to approve names it. Deleting a child's profile silently ends the allergy filter.
   No exception for a teenager left alone in a household: account deletion and the policy's contact address remain.
   Follow-up ticket: child profiles in a household with no adult left.
2. The edit form of an adult guest hides the age tabs for a teenager too, and a new form starts on adult.
3. `canManageChildren` reads the profile through `OwnProfileReader`, listens, and shows no "only an adult" line while the
   profile is not loaded. An account with neither birth year nor `isMinor` is refused by the rule only.
3b. BUT-2765 (same rule, found in this review) is fixed here too: `createdBy` and a new or widened consent name the writer.
4. Rule: band compared before `isAccountAdult()`; delete has its own expression. Extra tests: no users document, a
   teenager who is household admin, a `view` adult allowed, a teenager deleting an adult guest.
5. The older denial tests run as an adult, so they fail for the right reason.
6. Dated entries in both deviation files (supersedes "a minor account holder ticking as the guardian"), the withdrawal
   row of the policy, DPIA R1 and R5, header of `on-diner-profile-deleted.ts`.
Accepted: a teenager can enter a real child as an adult guest, without allergies.
Undo: redeploy the previous rules; the app part has no stored data.

## Sammanfattning för Malin
Bara vuxna i hushållet kan lägga in, ändra eller ta bort ett barns matprofil. En tonåring ser barnets namn, ålder och
allergier, och kan fortfarande lägga in en vuxen gäst.
Risk: finns ingen vuxen kvar i hushållet kan ingen ändra barnets profil i appen. Det får ett eget ärende.
