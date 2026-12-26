# DPIA addendum — The household's shopping list, pantry and meal boxes (BUT-2561 del 4, BUT-2491)

**Data Protection Impact Assessment (GDPR Article 35) — addendum to
[`dpia-household-recipe-sharing.md`](dpia-household-recipe-sharing.md) and
[`dpia-household-allergen-sharing.md`](dpia-household-allergen-sharing.md)**

> ✅ **APPROVED** by Malin Gisslén (controller) on **2026-12-19**, with R1 and R5 accepted as stated
> in the policy (privacy policy 1.52, sections 5.1 and 8). Drafted by engineering as a starting
> point for the controller's review, not as legal advice. The app flag `enable_household_list` and
> the server switch `system/config.householdListEnabled` stay off until privacy policy 1.52 is live.

- **Feature:** a household with more than one account gets one shared shopping list, one shared
  pantry and shared fridge and freezer boxes. The week's items go to the household list; the own
  list is shown as "Egna saker". A member's own pantry and boxes are merged into the household's
  with `mergeOwnPantryIntoHousehold` / `mergeOwnMealBoxesIntoHousehold`.
- **Controller:** Butlery (Malin Gisslén, sole founder).

## 1. Description of the processing

| Data | Where | Who reads | Written by |
|---|---|---|---|
| List row: name, amount, unit, category, the dishes it comes from (`origins`), ticked, `addedByUserId`/`addedByDisplayName`, `purchasedByUserId`/`purchasedByDisplayName`/`purchasedAt`, `lastModifiedByUserId`/`lastModifiedByDisplayName`/`lastModifiedAt`, `updatedAt` | `households/{hid}/lists/main/household_list_items` | Every member | Every member signed in, not a guest, age-compliant (teens included) |
| Pantry row: the item and its amount, `updatedBy` (uid, no name), `updatedAt` | `households/{hid}/household_pantry` | Every member | As above |
| Meal box: recipe id and title, fridge or freezer, date stored, count, `takes` (date → portions), `swaps` (the row in the recipe and the food used instead, not who or why; BUT-2488), `updatedBy`, `updatedAt` | `households/{hid}/household_meal_boxes` | Every member | As above |
| Merge stamps: uid → time of merge | `pantryMergedBy`, `mealBoxesMergedBy` on `households/{hid}` | Every member | Cloud Functions |

No field is Art. 9 data. Items and dishes can hint at the household's diet, and the readers are
the people who live and eat there.

## 2. Necessity & proportionality

- One list and one pantry per home is the purpose (Malin 6 Dec: "en hushållslista automatiskt";
  "eget skafferi läggs ihop"). Membership, written only by the server, is the access; no invitation.
- "Köpt av" with a name is shown to the household so two people do not buy the same thing; pantry
  and boxes keep only a uid, no name.
- Storage limitation: ticked list rows are loaded for 14 days and deleted by the weekly family
  sweep once the tick is more than 30 days old on the server's clock (Malin 19 Dec); a dormant
  household's list, pantry and boxes go after 730 days plus a 30-day warning; the whole tree goes
  when the household is deleted.
- Cost: no new scheduled job (the ticked-row purge runs inside `purgeDormantFamilyData`), no AI.

## 3. Risks to data subjects & mitigations

### R1 — Names stay after a member leaves
A leaver's uid and name stay on the rows they added, changed or bought until they erase their
account (as for the weeks, BUT-1971). **Mitigation:** erasure removes uids and names on rows in
current and former households (`household-shared-rows.ts`, collection-group queries); ticked rows
go after 30 days. **Residual:** an unticked row a leaver added keeps their name until someone
removes it or the household is deleted.

### R2 — Client-written names
`*DisplayName` fields are written by the phone and can name the wrong person; the uids are bound
to the writer by the rules (accepted deviation, 2026-12-16).

### R3 — The merge cannot be undone
Own rows are deleted and amounts summed into the household's. **Mitigation:** the app asks first
("…och det går inte att ångra"); the policy says so; the merge is per row in a transaction, so an
interrupted run never doubles.

### R4 — Teens
Teens with an account read and write the list, pantry and boxes (Malin 6 Dec: "ser allt … bockar
av"). They see adults' names on "Köpt av".

### R5 — Private recipe names reach the household
A row's `origins` and a box's title name the dish, a private recipe's included (BUT-2485, Malin
6 Dec). Members can read them.

### R6 — Export
Art. 15: rows of every household the requester is a current member of, with other members' names
as in the app; a household they left is not exported (Malin 16 Dec, "Nej, som veckorna").

## 4. Outcome
Approved on 2026-12-19 with R1 and R5 accepted as stated in the policy.

## 5. Linked artifacts
`docs/architecture/ACCEPTED_DEVIATIONS.md` (household list and pantry 2026-12-16, meal boxes
2026-12-18, ticked rows 2026-12-19); PRs #1574, #1594, #1602, #1617, #1622; privacy policy 1.52.

## 6. Controller decision & sign-off
- [x] Approved as drafted, with R1 and R5 accepted as stated in the policy, Malin Gisslén, 2026-12-19
- [ ] Not approved; the flag stays off
