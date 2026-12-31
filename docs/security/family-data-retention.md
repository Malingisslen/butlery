# Family Rating Data — Retention Policy (BUT family Phase 5 item 16)

GDPR Article 30 record covering the `diner_profiles` and `family_ratings`
collections (the household family-rating feature). Mirrors the structure of
[`audit-logs-retention.md`](./audit-logs-retention.md).

## Status

✅ **DPO-CONFIRMED (2026-06-29): 24 months, warn-before-purge.** The dormancy
sweep is **built and tested**: `purgeDormantFamilyData`
(`functions/src/family/purge-dormant-family-data.ts`), a weekly scheduled Cloud
Function (europe-west1) that warns dormant households (a row in each member's notification list, a push and a
`familyDataPurgeScheduledAt` grace stamp) and, after the 30-day grace window,
purges their `diner_profiles` + `family_ratings` (strict batch). Verified by
`purge-dormant-family-data.integration.test.ts` on the emulator. Account
**deletion** (right to erasure) is handled separately by `deleteFamilyData` in
the account-deletion cascade.

Account **deletion** (right to erasure) is already fully handled by that cascade
— this document covers **storage limitation** (Art. 5(1)(e)): purging family
data for *dormant* households that were never explicitly deleted.

## Retention window (PROPOSED)

| Data | Trigger | Recommended retention | Justification |
|---|---|---|---|
| `diner_profiles` + `family_ratings` for a household | Household dormancy — no cook event, no rating, and no member sign-in | **24 months** of inactivity → **notify, then purge** unless reactivated | Art. 5(1)(e) storage limitation. **24 months matches the widely-cited industry best practice for dormant accounts** (dormant 2 years → notify the user → delete unless they reactivate) — see research below. The **notify-before-purge** step is part of that best practice and is added here. Aligns with our own 24-month consent-retention precedent (`audit-logs-retention.md`, Art. 7(1)). Family ratings only have value while the household is actively cooking. |

### Research backing (web, 2026-06; DPO to confirm — not legal advice)
- **GDPR Art. 5(1)(e)** sets no fixed number — retention is purpose-driven and
  must be justified, documented, and reviewed (Recital 39). So 24 months is a
  *justified* period, not a statutory one.
- **Industry best practice (multiple GDPR guidance sources):** a dormant account
  at **2 years** is notified and then deleted unless reactivated. Our 24-month +
  notify design matches this directly.
- **Children's data (IMY / Swedish regulator):** children's personal data is
  *särskilt skyddsvärt* (especially protected), must be erasable promptly, and
  the **retention length is itself a factor** in whether processing children's
  data is justified. This argues **against anything longer than 24 months**, and
  the DPO may reasonably set a **shorter** window for the Art. 9 allergen data
  specifically (stronger minimisation for the most sensitive field).
- **Statutory carve-outs** (bokföringslagen etc.) don't apply — family ratings
  and diner profiles are not accounting/tax records, so no legal-hold extends them.

**DPO decision (the one number to confirm):** 24 months for the whole household
record, OR a split (e.g. 24 months for profiles/ratings, shorter for the Art. 9
allergen field). The sweep mechanism handles either.

**Dormancy signal (as proposed in June; what is built is under "Sweep" below):** the most recent of — the household's newest
`recipe_cook_events` entry, newest `family_ratings.lastUpdatedAt`, and any
member account's last sign-in. A household is dormant when that max is older
than the retention window. A **reminder notification** is sent before the purge
(e.g. 30 days prior) so an active-but-quiet household can reactivate. The exact
signal + notice lead-time are part of what the DPO confirms.

## Per-field record (Art. 30) — `diner_profiles`

| Field | Purpose | Lawful basis | Special category? |
|---|---|---|---|
| `name` | Identify the non-account diner (child/guest) within the household | A child: Art. 6(1)(a) — guardian consent. An adult guest: open, for the lawyer (BUT-2575); no consent is asked | No |
| `ageBand` | Coarse age band (toddler/child/teen/adult); drives the minor-consent gate | Art. 6(1)(a); Art. 8 (children) | No |
| `avatarColor` | UI personalisation only | Art. 6(1)(a) | No |
| `allergenPreferences.trackedAllergens` | Present-aware allergen filtering / safety | **Art. 9(2)(a) — the guardian's explicit consent** (health data). A child only: an adult's profile cannot hold it since 2026-12-27 (BUT-2724) | **YES (Art. 9)** |
| `allergenPreferences.trackedDietary` | Diet filtering of the household's menu, swaps in a recipe (BUT-2488) | **Art. 9(2)(a) — the guardian's explicit consent**, the same as the allergens, a child only | **YES (Art. 9)**: health, and halal or kosher can hint at belief |
| `guardianConsent.byUid` | Which adult granted consent (consent demonstrability) | Art. 7(1) — demonstrate consent | No (a UID) |
| `guardianConsent.at` / `consentVersion` / `includesAllergenConsent` | Versioned, timestamped consent record | Art. 7(1) | No |
| `householdId` / `createdBy` | Scope the profile to its household + custodian | Art. 6(1)(a) | No |
| `createdAt` / `updatedAt` | Lifecycle; `updatedAt` contributes to the dormancy signal | Art. 6(1)(c) | N/A (housekeeping) |

## Per-field record (Art. 30) — `family_ratings`

| Field | Purpose | Lawful basis | Special category? |
|---|---|---|---|
| `recipeId` / `householdId` | Scope the verdict to a recipe + household | Art. 6(1)(f) — legitimate interest (household meal planning) | No |
| `memberId` / `memberType` | Whose verdict it is (account uid or diner-profile id) | Art. 6(1)(f) | No |
| `stars` (1–5) | The private household verdict | Art. 6(1)(f) | No |
| `enteredByUid` | Who physically entered the verdict ("inmatat av {name}") | Art. 6(1)(f) | No |
| `createdAt` / `lastUpdatedAt` | Lifecycle; `lastUpdatedAt` contributes to the dormancy signal | Art. 6(1)(c) | N/A |

## Per-field record (Art. 30) — `households/{hid}/weeks/{YYYY-Www}` (BUT-2561)

Retention: two years after the week (Malin, 2026-12-07, "Två år"), deleted by
`purgeOldHouseholdWeeks` in the weekly family sweep, keyed on the document id; all
weeks go when the household is deleted (`onHouseholdWritten`). Backups keep their
own schedule.

| Field | Purpose | Lawful basis | Special category? |
|---|---|---|---|
| `entries` (dishes, `proposedBy`, `votedInBy`) | The household's planned meals and who proposed or voted for them | Art. 6(1)(b) — contract | No |
| `presenceBySlot` / `awayBySlot` / `usualEaters` / `eaterCounts` | Who eats and who is away per meal, teens included (Art. 8 context). A person's id goes when they leave or their diner profile is deleted, see below | Art. 6(1)(b) | No |
| `lunchboxes` (`takerIds`) | Who takes a lunch box; the id goes in the same way | Art. 6(1)(b) | No |
| `parties`, `entries[].course` (BUT-2546) | Which dinners are a party and which part of it a dish is; kept with the week | Art. 6(1)(b) | No |
| `partyNeeds` (BUT-2546) | What the food at a party must be ("free of nuts"), so that every dish is checked. No name, no number of guests, no free text | Open before launch: Art. 6 and 9 bases to be decided with a lawyer (Malin 2026-12-24; BUT-2780) | **Possibly**: with a single extra guest it can point at that person's health |
| `contributorUserIds` | Finds the week again for a member's erasure after they leave | Art. 6(1)(c) | No (uids) |
| `userId` / `householdId` / `revId` / `baseRevId` / `createdAt` / `updatedAt` | Scope, save conflicts, lifecycle; `updatedAt` contributes to the dormancy signal | Art. 6(1)(b) | N/A (housekeeping) |

`partyNeeds` has its own, shorter period, on a person's own week (`weekly_menu_plans`)
too: the app stops using it when the day is over, and `purgePassedPartyNeeds` deletes it
on the first Monday after, at most a week later. A failed week fails the run and is tried
again the next Monday. Every member of the household reads it while it stands, teens and
members who join later included. Backups keep their own schedule.

When a member leaves or a diner profile is deleted, the server takes that person's id out of
`presenceBySlot`, `awayBySlot`, `usualEaters` and `takerIds` (BUT-2729): in these weeks, in the
members' own weeks (`weekly_menu_plans`) and in the usual weeks on the household and on the
accounts. A leave also takes the others and the diners out of the leaver's own weeks, except
people they still share a household with. The triggers are `onHouseholdWritten` and
`onDinerProfileDeleted`; for own weeks and for a deleted diner a failed run is tried again for an
hour, then given up with an error in the log.

The same two triggers take the id out of who ate what the accounts have cooked
(`recipe_cook_events/{uid}/events`, `attendeeMemberIds`, BUT-2739), with the same people as for own
weeks. The dish, the day, the rating and the note are the cook's own and stay.

When somebody leaves and no adult is left, `onHouseholdWritten` deletes the children's diner profiles
(BUT-2764, `children-without-adult.ts`). The weekly family sweep does the same for a household whose
event was lost. A member whose age is not known keeps them.

What can remain after that:

- "Behåll min" on a person's own week, after another device's save, writes the id back into that
  week when the household's members cannot be read just then, or come back as an empty list
  (BUT-2738).
- A week saved on a phone without a connection before the removal, sent afterwards, can do the
  same. For the household's week the phone checks the roster before it merges, when it can be read.
- A diner deleted at the same moment as a member leaves can stay in that member's own weeks:
  each of the two triggers then reads a household the other has already changed.
- A child named as cook stays on the dish as long as the week exists (policy 1.55).
- A cooking saved on a phone without a connection before the removal and sent afterwards keeps the
  id in `attendeeMemberIds`, until the cooking is deleted or the account is erased.

**The allergy or diet a dish was chosen for** (`variants[].reasonKey`, Art. 9 data that names
nobody) is taken off when a diner profile is deleted (`onDinerProfileDeleted`) or loses it, as when
the consent is withdrawn (`onDinerProfileUpdated`), in the household's weeks and the members' own
(BUT-2740). An adult who leaves, stops sharing or erases their account has the same effect
(BUT-2748): `onHouseholdAllergenShareWritten` for the household's weeks and the others' own,
`onHouseholdWritten` for the leaver's own. The own weeks of someone who only stops sharing are left
alone. It stays while anyone else has the need: a share, another diner, and for an own week the
owner's own list and the other households they are in; a coming party whose guests need it keeps it
that day where the food would otherwise change, and it goes with their needs the Monday after
(`purgePassedPartyNeeds`). When any of that cannot be read nothing is taken, and the run is tried again for an hour.
In an own week the food stays as it was chosen, without the reason. What can remain:

- **A run that fails for an hour** gives up and logs `cascade.abandoned`. The alert "Cleanup gave up"
  was created and tested on 2026-12-27. It emails the operator, who runs cleanup by
  hand (`rerun-week-reason-cleanup`, BUT-2753; `docs/ops/gcp-alerting-runbook.md`). Until then the
  reasons stay. The clean-up takes the reasons, not the people in who eats, and deletes weeks left under a
  household that is gone. Each run that writes needs Malin's yes.
- **A consent renewed more slowly than ten seconds** can cost a swap on a portion in the household's
  weeks, in the others' own weeks, and in a leaver's own weeks for another household.
- **A dormant household that is purged (BUT-2789):** the household stays. Removal of
  profiles and shared allergies triggers the existing cleanup of menu reasons. The
  personal allergy settings on the member account are separate and stay in place.
- **Rows stored before this change** for a diner who was already gone: in the household's week until
  its next save, in an own week until the week is deleted. Not counted and not cleaned.
- **A phone writing back:** "Behåll min" on an own week (BUT-2738), a week save queued before the
  removal, or a dish added on household data some minutes old. The household's week loses it at a
  later save, an own week does not, except a swap on one person's portion.

## Per-field record (Art. 30) — the household list and pantry (BUT-2561, BUT-2491)

`households/{hid}/lists/main/household_list_items/{id}` (the household's one shopping list;
its head `lists/main` holds only a name and `updatedAt`) and
`households/{hid}/household_pantry/{id}`. Written by every member who is signed in, not a
guest and age-compliant, teens included (`firestore.rules`), and by
`mergeOwnPantryIntoHousehold`, which moves a member's own pantry in. Retention: deleted with
the household (`onHouseholdWritten`, and the account cascade when the erased user was the
sole member); deleted by the dormant-household purge below after its warning and grace;
a member who leaves takes nothing with them; account erasure removes the person's uids and
the names beside them and keeps the rows. Art. 15: exported in the family section for the
households the requester is a current member of, other members' names kept; a household they
left is not exported (`article-15-4-balancing-register.md` rows 29 and 30).

| Field | Purpose | Lawful basis | Special category? |
|---|---|---|---|
| List row: `name`, `amount`, `unit`, `category`, `note`, `bought`, `origins`, `generatedFrom` / `generatedAs`, `ingredientId`, `pantryMark`, `previous` | What the household needs to buy, and which week's dishes a row came from | Art. 6(1)(b) — contract | No |
| List row: `addedByUserId` / `addedByDisplayName`, `purchasedByUserId` / `purchasedByDisplayName`, `lastModifiedByUserId` / `lastModifiedByDisplayName` | Who added, bought ("Köpt av") or last changed a row, shown to the household | Art. 6(1)(b) | No |
| Pantry row: `ingredientName`, `ingredientId`, `quantity`, `unit`, `location`, `expiryDate`, `note`, `isStaple`, `previous` | What the household has at home, read by menu suggestions and the shopping list | Art. 6(1)(b) | No |
| Pantry row: `updatedBy` | The member who last wrote the row; finds it for that member's erasure | Art. 6(1)(b) | No (a uid) |
| `addedAt` / `purchasedAt` / `lastModifiedAt` / `updatedAt` | Lifecycle; `updatedAt` contributes to the dormancy signal | Art. 6(1)(b) | N/A (housekeeping) |

## Per-field record (Art. 30) — the household's meal boxes (BUT-2561, BUT-2486)

`households/{hid}/household_meal_boxes/{boxId}`, the household's fridge and freezer. Written
by every member who is signed in, not a guest and age-compliant, teens included
(`firestore.rules`), and by `mergeOwnMealBoxesIntoHousehold`, which moves a member's own boxes
in under the same id. Retention as the list and pantry above: deleted with the household and by
the dormant-household purge; a member who leaves takes nothing with them; account erasure
removes the person's `updatedBy` and keeps the box, without touching `updatedAt`. Art. 15:
exported in the family section for the households the requester is a current member of, at
most 300 per household with a truncation flag; a household they left is not exported
(`article-15-4-balancing-register.md` rows 31 and 32).

| Field | Purpose | Lawful basis | Special category? |
|---|---|---|---|
| `recipeTitle`, `recipeId`, `location`, `storedOn`, `count`, `takes` | Which cooked dishes the household has in the fridge or freezer, how many, since when, and which planned meals take from them | Art. 6(1)(b) — contract | No |
| `updatedBy` | The member who last wrote the box; finds it for that member's erasure | Art. 6(1)(b) | No (a uid) |
| `updatedAt` | Lifecycle; contributes to the dormancy signal | Art. 6(1)(b) | N/A (housekeeping) |

## Per-field record (Art. 30) — the household's dish wishes (BUT-2561 del 6)

`households/{hid}/dish_wishes/{recipeOwnerId}_{recipeId}`, dishes members wish for the
household's next week. Written by every member who is signed in, not a guest and age-compliant,
teens included (`firestore.rules`); a child's heart only by an adult. At most 30 per household:
`onHouseholdDishWishCreated` deletes a new wish above that. Retention: deleted once `createdAt`
is more than 28 days old by `purgeOldHouseholdDishWishes` in the weekly family sweep (Malin,
2026-12-20, "Ja, efter fyra veckor"), and with the household; the dormant-household purge does
not read or delete them. A member who leaves (`onHouseholdWritten`) and account erasure (step
`household_dish_wishes`) take the person off `votedInBy` and `contributorUserIds`, set a
`proposedBy` naming them to null, delete a wish left without hearts and delete every wish of the
person's recipes; server writes leave `updatedAt`. Art. 15: exported in the family section for
the households the requester is a current member of, without the document id, `recipeOwnerId`
and `contributorUserIds`; a household they left is not exported
(`article-15-4-balancing-register.md` rows 33 and 34).

| Field | Purpose | Lawful basis | Special category? |
|---|---|---|---|
| `recipeTitle`, `recipeId`, `recipeOwnerId` | Which dish is wished for and whose recipe it is | Art. 6(1)(b) — contract | No |
| `proposedBy`, `votedInBy` | Who wished for it and which members gave it a heart, shown to the household | Art. 6(1)(b) | No |
| `forProfileIds` | Which children without an account an adult gave a heart for (diner profile ids); no erasure path of its own, goes with the wish | Art. 6(1)(b) | No |
| `contributorUserIds` | Everyone who wrote the wish; finds it for that person's erasure | Art. 6(1)(b) | No (uids) |
| `createdAt`, `updatedAt` | Lifecycle; `createdAt` decides the 28-day purge; not a dormancy signal | Art. 6(1)(b) | N/A (housekeeping) |

## Per-field record (Art. 30) — a member's own trip (BUT-2561 del 5b)

`households/{hid}/household_away/{uid}`, one trip per person and household ("Jag är bortrest"),
at most 28 days. Written and deleted only by the person, teens included, when signed in, not a
guest, age-compliant and a member (`firestore.rules`); read by every member. Retention: deleted
by `purgeEndedHouseholdAway` in the weekly family sweep once its `to` is before yesterday by the
Stockholm calendar, and with the household; the dormant-household purge does not read or delete
it. A member who leaves (`onHouseholdWritten`) and account erasure (step `household_away`, a
collection-group query on `uid`) delete the person's trip. Art. 15: the requester's own trip
(`from`, `to`) in the family section for the households they are a current member of; other
members' trips are not exported.

| Field | Purpose | Lawful basis | Special category? |
|---|---|---|---|
| `uid` | Whose trip it is, equal to the document id; finds it for that person's erasure | Art. 6(1)(b) — contract | No (a uid) |
| `from`, `to` | The first and last day the person is away, so the household's week counts them out | Art. 6(1)(b) | No |
| `updatedAt` | Lifecycle; not a dormancy signal | Art. 6(1)(b) | N/A (housekeeping) |

## Disclosure / portability note

Per Art. 15/20, the data export (`FamilyExportManager`, Phase 5 item 14) gives a
household's creator all of its diner profiles, a member who joined the profiles
they entered, and a sole remaining member every profile and family rating
(BUT-2414) — **including a child's Art. 9 allergen data and the guardian-consent
record**. Verdicts are otherwise the requester's own or the ones they entered.
This third-party-special-category disclosure to a joint controller is a
documented condition the DPIA must explicitly cover (it surfaces only
already-consented stored data; it introduces no new consent collection).

## Sweep (BUILT — `purgeDormantFamilyData`)

Weekly scheduled task (`purgeDormantFamilyDataTask`, region `europe-west1`), two-pass so data is
never purged the instant it becomes eligible:
1. **Dormancy signal** = newest of the household's `updatedAt`, its diner
   profiles' `updatedAt`, its family ratings' `lastUpdatedAt`, its weeks'
   `updatedAt` (`households/{hid}/weeks`, read only when the others are older
   than the line), its newest list row, pantry row or meal box, and the newest
   `consentGrantedAt` or `updatedAt` across its `household_allergen_shares`
   (read only if otherwise dormant), and when a
   member last used the app (Auth's `lastRefreshTime`, asked last, never stored). Each household
   visited also loses its weeks older than two years (`purgeOldHouseholdWeeks`,
   below), its dish wishes older than 28 days (`purgeOldHouseholdDishWishes`,
   above) and its trips that ended before yesterday (`purgeEndedHouseholdAway`,
   above).
2. **Warn pass** — a household crossing the 24-month line gets a warning in
   each member's notification list (`notification_history`) and a
   `familyDataPurgeScheduledAt = now + 30d` stamp and a `familyDataWarningAt` receipt
   in the same batch, then a push subject to quiet hours. Older warnings did not name
   shared allergies. Households with those shares must get a new warning and the full
   grace period. A member without the app cannot be reached by email.
3. **Purge pass** — once the grace window elapses and the household is still
   dormant, its shared allergies and dietary choices, diner profiles and ratings
   are deleted. The sweep checks the last write before deleting a share. A failed
   batch fails the run. The list, pantry, meal boxes and usual weeks are removed as
   well. The same grace applies if shared allergies are the only data. The household
   and member accounts remain.
4. **Reactivation** at any point clears the scheduled purge; a member opening the
   app is enough.

**2026-12-26 (BUT-2721):** until this date the warning was written to
`user_notifications`, which no screen reads, and a member's use of the app did not
count. No push was sent.

**2026-10-09 (BUT-1671):** a pass resumes across weekly runs. Each run stops
after `SWEEP_DEADLINE_MS` (240 s), saves the last household id it reached in
`_internal/family_purge_cursor` and continues there the next week; the cursor
is overwritten every run and deleted when a pass reaches the end. A purge can
therefore happen after its scheduled date; the accepted slip is 28 days, and a
pass older than that logs `family-retention.pass_overdue` and the run is
recorded failed. A deferred run logs `family-retention.sweep_deferred`. A household whose
processing throws is logged (`family-retention.household_failed`) and passed
over until the next pass, and the run is recorded failed.

Scope note: only the household's family data is purged (storage limitation for
this feature); account-level lifecycle is separate.
