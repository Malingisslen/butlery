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

## 7. Addendum (2026-12-20): dish wishes, children's hearts and read access (BUT-2561 del 6)

Not yet reviewed or signed off by the controller. Drafted by engineering from the code in part
6a.

**Processing.** A household member can wish for a dish for the household's next week
(`households/{hid}/dish_wishes/{recipeOwnerId}_{recipeId}`), and members add hearts to a wish. An
adult can also give a heart for a child who has no account: the child's diner profile id goes in
the wish's `forProfileIds`. The wish carries the recipe's title and id, who proposed it, which
accounts hearted it and which children's profiles did, and when it was created. No image.

### R8 — A child's heart is visible to the whole household
- **Who writes it.** Only an adult member (`isAccountAdult`) adds or removes a child's heart, one
  per write. The rules do not check that the id names a profile of this household, so an adult
  member can write any id (accepted deviation, 2026-12-20); the app (part 6b) is to offer only
  the household's children.
- **Who sees it.** Every member of the household reads every wish, teens included
  (`isHouseholdMember`). A heart names a profile id; the app (part 6b) is to show it as the
  child's name from the household's own diner profiles.
- **How long.** Until the wish is deleted: when a saved suggestion takes the dish (the app,
  part 6b), when the last heart is removed, or by the weekly family sweep once the wish is more
  than 28 days old (`purgeOldHouseholdDishWishes`, Malin 20 Dec "Ja, efter fyra veckor"), so at
  the first sweep that reaches the household after that; a sweep that spans several runs, or a
  failed purge, reaches it later. A household's deletion takes its wishes.
- **No erasure path of its own.** Deleting a diner profile does not reach the wishes; the
  profile id stays on a wish until the wish goes as above (accepted deviation, 2026-12-20). When
  the adult who gave the heart leaves or is erased, the child's heart stays and keeps the wish.
- **Export.** The Art. 15 export of a current member carries `for_profile_ids` with each wish
  (`docs/security/article-15-4-balancing-register.md` row 33).

**Residual.** A child's wish is household-internal and short-lived; the risk is a mistaken or
forged id shown to the household for up to four weeks plus a sweep. Controller decision pending.

### R9 — A wish for one's own recipe opens it to the household
- **What opens.** A member who wishes for one of their own recipes opens the recipe document
  whole, as R1 describes, to the household's other members, teens included, for 14 days from the
  wish's creation (`onHouseholdDishWishCreated`, `byHousehold.{hid}.wishUntil` on the recipe's
  grant), with no dish in a week. This widens R1's mitigation "a grant needs a dish in the week".
  The recipe rule is unchanged: it reads `readerUntil` on the grant. Policy 1.55 says so.
- **Who can open it.** Only the owner's own wish: the writer must be both the proposer and the
  recipe's owner, the recipe must exist and the owner must be a member. A member who wishes for
  someone else's recipe, or names someone else as owner, opens nothing.
- **How long.** 14 days, not extended by hearts and not shortened by deleting the wish. If the
  dish is put in a week during those days, that week opens it to the day after the week (Malin
  "Ja, hela den veckan", 20 Dec); a week the dish is copied on to afterwards does not. The Monday pass removes a passed time. The owner leaving, a reader leaving
  or being erased, the owner's erasure and the recipe's deletion end it as for recipes in the
  week.
- **Export.** The owner's export lists their grants' weeks and the wish time per household.

**Residual.** The owner chooses to open their recipe by wishing for it, and the policy says what
follows; the remaining risk is an owner not expecting the wish to open the full recipe.
Controller decision pending.

## 8. Addendum (2026-12-20): trips, "Jag är bortrest" (BUT-2561 del 5b)

Not yet reviewed or signed off by the controller. Drafted by engineering from the server part of
5b; the app part is built after it.

**Processing.** A household member can mark that they are away for a number of days
(`households/{hid}/household_away/{uid}`: the member's uid, the first and last day, and when it
was written). One trip per person and household, at most 28 days.

### R10 — Absence dates are visible to the whole household
- **Who writes it.** Only the person, about themselves, a teen included (Malin 20 Dec "Ja, som när
  en vuxen kryssar ur"); no adult sets or removes another member's trip (`firestore.rules`).
- **Who sees it.** Every member of the household reads every member's trip, teens included
  (`isHouseholdMember`). When someone is away from home is personal data the household learns,
  and it says when the home may be empty. The app is to read trips only when planning (the trip
  sheet, Få förslag, "Vilka äter?"; Malin 20 Dec "När veckan planeras") and never to write them
  into the household week.
- **Allergen effect.** With the per-meal allergen choice on, the app is to treat a member on a
  trip as away for lunch and middag on its days (accepted deviation, it supersedes the BUT-2362
  entry for a trip). Nothing about the trip is stored in the week, so a dish placed while someone was away
  is checked against them again once the trip is gone.
- **How long.** Until the person deletes it, until they leave the household (`onHouseholdWritten`
  deletes it), until their account is erased (step `household_away`, with a probe leg), or until
  the weekly family sweep after the trip ended: a trip whose last day is before yesterday by the
  Stockholm calendar is deleted (`purgeEndedHouseholdAway`), at the first sweep that reaches the
  household after that; a sweep that spans several runs, or a failed purge, reaches it later. A
  household's deletion takes its trips.
- **Export.** The Art. 15 export of a current member carries their own trip (`from`, `to`) per
  household. Other members' trips are theirs and are not in it.

**Residual.** The dates of a trip of up to 28 days, readable by the household until the first
weekly sweep after it ends. The household already sees who eats at home in "Vilka äter?". Controller
decision pending; the privacy policy sentence goes to Malin before merge.

## 9. Addendum (2026-12-21): "Hur gick veckan" and "Lagat idag" on the household week (BUT-2561 del 8)

What is processed: on the household week, `review` (when the week was settled, whether it was
settled silently, whether it was undone) and `cooked` (which of the week's dishes were marked
"Lagat idag", with the time). Neither names a person (Malin P1, 2026-12-21). The member who answers
gets cook events for the week's dinners in their own `recipe_cook_events`, and their own recipes'
cook count; the household pantry is reduced in the same write.

### R11 — The household sees when dinners were cooked

- **Who reads.** Every member, teens included, as they already read the week.
- **Who writes.** Every member, teens included, but only these keys (accepted deviation
  2026-12-21, which supersedes "a teen reads").
- **How long.** With the week: two years after it (H-67), the member's leave and erasure as for
  the week. Cook events follow the existing cook-event retention and erasure.
- **Export.** The week is exported as stored, `review` and `cooked` included
  (`family_export_manager.dart`), `contributorUserIds` withheld as before.

**Residual.** The household can see which evenings a dinner was marked cooked. It already sees the
week's plan. No new person-level field. Controller decision pending.
