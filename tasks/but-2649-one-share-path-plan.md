# BUT-2649: one way to share a recipe

## Cause
Two dialogs (a friend's profile, a group's page) share through `RecipeSharingManager`, which
writes its own `shared_content` row without `members/{uid}` rows. The recipient's list and
`getSharedRecipe` both go by those rows, so the share is not listed and cannot be opened. For a
personal recipe it also makes a second, collaborative recipe for the sharer on every share.

## Change
1. `RecipeSharingManager.shareRecipe` keeps its guards (block filter, empty group, cap), the
   push and the feed event, and hands the share itself to `SocialRecipeCoordinator`, the path
   the ordinary share dialog uses: `shareRecipeWithFriends`, or `shareRecipeWithGroups` when a
   group was picked. The coordinator is reached through a closure from the DI module.
2. The second writer goes: `_writeToSharedRecipesCollection`, the collaborative copy,
   `_grantAccessOnReshare`, and `duplicateAndShareRecipe`, which nothing calls.
3. `SocialRecipeSharingService`: sharing again as "read" keeps an editor an editor. The removed
   path promised that and the ordinary path did not.
4. The feed event shows the photo of the sharer's own recipe also the second time it is shared,
   since the recipe is now converted in place (MS-02).

5. `addMember` leaves an existing member row alone. The rules have no update on it, so sharing
   again was refused whole, from the ordinary dialog too (found in review).
6. The share's retries reach 3 s, the gap the rules want between two new rows, so several
   recipes shared at once all land (found in review).

Open, own ticket BUT-2651: readers of a shared recipe can read the owner's rating, tags and
heirloom note, as from the ordinary dialog today.

## What changes for the user
- The recipe reaches the recipient, once, however many times it is shared.
- The sharer no longer gets an extra copy.
- The recipient reads the recipe and saves a copy. Before, this path made them editors.
- The word filter applies here as in the ordinary dialog.

## Departs from
BUT-1812 (Malin 2026-08-16, one row per share) was taken because a row keyed on the recipe id
could belong to someone else. The ordinary path looks up the sharer's own row only, so that
collision cannot happen. Told to Malin.

## Not touched
Rules, functions, and the readers that still accept the old rows (`recipeId`).

## Verification
Test through manager and coordinator against a fake Firestore: the recipient's list holds the
share, it opens, sharing twice gives one row, no second recipe. Red on the old code.
Not run: the app, the real Firestore, a real push.

## För Malin
Delar du ett recept från en väns profil eller från en grupp kommer det nu fram under "Delat med
mig" och går att öppna och spara, precis som från den vanliga dela-knappen. Delar du samma recept
igen blir det inte en rad till, och du får inget extra recept själv. Notisen och raden i flödet
är kvar. Delar du flera nya recept på en gång tar det ungefär tre sekunder per recept.

Kvar att rätta (BUT-2651): den du delar ett recept med kan läsa ditt betyg, namnen på dina egna
taggar, arvsanteckningen och en del av dina rättningar. Så är det redan i dag från den vanliga
dela-knappen, och nu även härifrån. Det ska vara rättat före testgruppen.
