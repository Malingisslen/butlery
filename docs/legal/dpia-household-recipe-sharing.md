# DPIA addendum — Recipes in the household week and shared recipe collections (BUT-2561 del 3)

**Data Protection Impact Assessment (GDPR Article 35) — addendum to
[`dpia-household-allergen-sharing.md`](dpia-household-allergen-sharing.md) and
[`family-rating-dpia.md`](family-rating-dpia.md)**

> ✅ **APPROVED** by Malin Gisslén (controller) on **2026-12-15**, with R1 accepted as stated in
> the policy, and the policy clause (privacy policy 1.48, sections 5.1 and 8). Drafted by
> engineering as a starting point for the controller's review, not as legal advice. The feature
> stays behind the off flag `enable_household_week` until policy 1.48 is live.

- **Feature 3a (recipes in the week):** when an adult puts their own recipe in the household's
  shared week, every other member (teens included, Malin 9 Dec) may read that recipe, read-only,
  for weeks from last week to eight weeks ahead (ADR-0047).
- **Feature 3b (shared collections):** an adult opts in (`setHouseholdRecipeShare`, off by
  default) to let the other adults' weekly-menu suggestions draw on their recipes. A server-built
  index of up to 1000 recipes is readable by the adults of every household the sharer is in.
- **Controller:** Butlery (Malin Gisslén, sole founder).

## 1. Description of the processing

| Data | Where | Who reads | Written by |
|---|---|---|---|
| Whole recipe document of a dish in a household week (title, ingredients, steps, tags, rating, cook data, social fields) | `users/{owner}/recipes/{id}` (unchanged) | Other household members holding a grant, `get` only | Owner |
| Grant: recipe id, weeks per household and basis, readers and their end time, `expireAt` | `recipe_household_access/{owner}/household_recipe_grants/{recipe}` | Rules only (1 `get`) | Cloud Functions |
| Share: owner, households, reader uids, rebuild state | `recipe_household_share/{owner}` | Rules only | Cloud Functions |
| Index row per recipe: title, ingredients, meal type, time, image URLs, thumbnail, `tagResult` + `tagOverrides` (allergen/diet verdicts), embedded-part status, rating pool key, own rating + count, family average + count, last cooked, favourite | `recipe_household_index/{owner}` | Adults in `share.readerIds` | Cloud Functions |

Recipe allergen/diet labels describe a recipe, not a person, so they are not Art. 9 data on their
own. They sit beside the owner's favourites and cooking history, which together say something about
the household's eating; the readers are the people who eat it.

## 2. Necessity & proportionality

- One week per home (Malin 6 Dec) is pointless if members cannot open the recipe they are to cook.
  Reading is scoped to dishes in the week and to a bounded window, never the whole collection.
- Sharing the collection is opt-in, per person, adults only, and can be turned off.
- The index is an allowlist (`INDEX_ROW_CORE_KEYS`): description and steps are left out, so
  suggestions run on a projection, not on the recipes.
- Cost: one index read per sharing adult when the week opens; no per-recipe reads for suggestions.

## 3. Risks to data subjects & mitigations

### R1 — The recipe reaches the reader whole
A grant opens the full document: personal tags, rating, cook count, last cooked, favourite and
`socialData` (who else it is shared with). The app hides rating, cook data, sharing, comments and
snaps in the view (`publicCopy`), but the bytes reach the device. Recipes carry no notes field;
comments and cook snaps have their own rules and stay closed. A share reader (adult) may also `get` ANY of the sharer's recipes whole, not only the index
projection (`firestore.rules`), and a dish another adult adds from the share opens
for every member, teens included (basis `share`). **Mitigation:** a grant needs a dish in the week
inside the window, sharing is opt-in and adults-only, reading is `get` never `list`, read-only; the
policy says so plainly. **Residual:** a projection (as the public
profile copy `public_recipes` does) would close it; that is server work and is a controller decision (card 14 Dec).

### R2 — Access outlives its reason
Access ends the day after the week (Monday + 8 days, UTC); the grant document goes by TTL ~7 days
later. A removed dish, a deleted recipe, a leaver and an erasure end it at once. **Residual
(accepted deviation, 2026-12-09):** a lost `onHouseholdWritten` leaves a leaver a reader until the
Monday pass; a seen photo URL outlives the grant (token URLs never expire).

### R3 — Teens
Teens read dishes in the week (Malin 9 Dec) but are never index readers and cannot share. Age is
`isAccountAdult` (birth year, else `isMinor == false`).

### R4 — Blocking inside a household
Blocking does not stop a grant or index read (accepted deviation). Household members live together;
a member who must be cut off leaves or is removed, which ends access.

### R5 — Several households
The index is readable by adults in every household the sharer is in. Turning sharing off for one
household keeps the index while another still shares (accepted deviation, 2026-12-14). The toggle
copy must say "dina hushåll" if a person can be in more than one.

### R6 — Forged ownership
`recipeOwnerId` on a week entry is client-written; it never grants alone. An own-basis grant needs
the writer's `authId` to equal it (`writerUid`, `isPersonAuth`).

### R7 — Export and erasure
Art. 15: the owner's grants and share are exported without readers (Art. 15(4)); a reader's
export does not show grants naming them. Erasure deletes own grants, share and index, and removes
the uid as reader elsewhere (`request-account-deletion.ts`).

## 4. Outcome
Approved on 2026-12-15 with R1 accepted as stated in the policy.

## 5. Linked artifacts
ADR-0047; `docs/architecture/ACCEPTED_DEVIATIONS.md` (del 3a 2026-12-09, del 3b 2026-12-14);
PRs #1472, #1495, #1535, #1546, #1549; privacy policy 1.48.

## 6. Controller decision & sign-off
- [x] Approved as drafted (R1 accepted, said in the policy), Malin Gisslén, 2026-12-15
- [ ] Approved on condition that R1 is closed before the flag
