# BUT-2651: the owner's own fields stay the owner's when a recipe is shared

## Cause
Everyone a recipe is shared with reads the owner's whole recipe document, and rules cannot hide one
field. "Samarbete" (BUT-2607) answered that by moving the owner's fields to a private document, but
then the owner no longer sees them. "Dela" never moved them. A shared menu's dishes carry the rating,
the heirloom note and the source of the recipe too.

A first version of this plan split and joined the two documents in the app. The review found ten
ways that could lose or leak a field (stale copies, the form, offline, field writers). Rejected. The
second review's nine conditions are written into the parts below.

## Decision: the owner's document is never split; the others read a copy
The owner's `users/{uid}/recipes/{id}` stays whole and becomes readable by the owner alone. The server
keeps `users/{uid}/member_recipes/{id}` beside it, as `syncPublicRecipe` keeps the profile copy, and
members read that. Nothing the owner has can be lost, since nothing is moved.

### Before: BUT-2653, own change
A block does not take away the read access to a shared recipe, since the function expects text where
the app stores a number.

### Part 1, app only (BUT-2654)
- **The owner can save an own shared recipe, and a save of content never writes sharing.** Today the form
  saves it as personal without its members, so the friends lose it silently, and
  `updatePersonalRecipeOutcome` refuses tag edits, corrections and accepted suggestions on it. A content
  save (form, queue, "Behåll min version") leaves `type` and `socialData` out of the write and of
  `_sameContent`; only share, member and unshare operations write them. Otherwise a queued save
  brings back someone a block or an erasure has removed, since neither raises `rev`.
- In the same transaction it takes from the server's document what others write: cook count and date,
  rating statistics, family average. The form drops the cook count today, and the rules refuse a lower one.
- "Behåll min version" and the 30-day restore take the server's sharing. When sharing was switched
  meanwhile, the owner's fields come from the recipe as it is now (`RecipeOwnerFields.coreOver`).
- The owner's star on an own shared recipe is saved as their own rating; the members' rating system
  refuses an owner, so the star never stuck.
- **A dish in a shared menu, a live menu and a ballot leaves out every owner field**, from one list with
  `RecipeOwnerFields` (`toMenuDish`; `NON_DISH_KEYS` in `dish-creator.ts` follows). In the same change:
  a dish is never opened or saved as the recipe. It has the recipe's id and reads as personal at
  revision 0 (`menu_list_rows.dart`), so the owner's save would put the stripped dish over the
  recipe. The owner's recipe is read by id first, and a missing one is not saved.

### Part 2, function
- `syncMemberRecipe`, in the trigger that already runs for `users/{uid}/recipes/{id}`, in one
  transaction on the documents as they are now (at-least-once, no order): members present, write the
  copy; none, or recipe gone, or erasure under way: delete it. Before and after are compared first, so a cook mark or a rating starts no transaction.
- It is its own step beside the profile copy: written or deleted also when that step throws for a retry, and
  its own failure is retried too.
- A change of members always rewrites the copy, so a listener that is already open is ended. `syncedAt`
  is left out of the comparison.
- It carries what a member needs: type, owner and `memberPermissions` (the edit right is read there),
  `tagResult`, the shared corrections and each part's status, so no recipe looks safer than it is.
- The copy is built from an allowlist of keys. Never: rating, family average and count, personal tag
  names and ids, related recipes, heirloom, source artefact, profile choice, removed photos, page text,
  favourite, cook count and dates, `undoneCookEventId`,
  the owner's diet "free from" and added or removed tags (as `splitForSharing`), a part's source link.
  A test lists every key `RecipeCore.toFirestore` can write and fails for one that is not placed.
- Erasure takes a person out of copies in other people's accounts on its own, with a probe leg, and does
  not trust the trigger for it.
- Account deletion, the reset script, the export (a copy of the requester's own recipe: exempt, named),
  photo references and the moderation's evidence know the collection.

### Part 3, rules and reading
- `member_recipes/{id}`: read (get only) when the caller is in `memberPermissions` on the recipe itself,
  read with one `get()`, so removing a member works at once for a new read. A block does too for
  a direct share (BUT-2653); access through a group stays, by decision. No client writes it.
- The two places the app reads another person's recipe (`readSharedRecipe`/`watchSharedRecipe` and
  `getSourceRecipe`) read the copy. A recipe reached only through the household keeps today's path.
- Just after a share the copy may be some seconds away: the reader tries again a few times before it says
  the recipe is gone.
- A missing copy and a refused one both fall back to the recipe: before part 4 for everyone, after it for
  household readers, who are refused on the copy. `watchSharedRecipe` never answers null for a missing
  copy, since null means "access lost" there and locks the form.

### Part 4, after the next app version is out
- First a one-time job that writes the missing copies, and only copies: the trigger runs on writes, so a
  recipe shared earlier and untouched has none. It must report zero shared recipes without a copy.
- Out is not installed. When the old version is cut off is Malin's decision, asked then.
- `recipes/{id}`: the `memberPermissions` limb of the read rule is removed. This is what closes the leak.
  0.9.0+30 cannot open a friend's recipe after it, so it waits for the new version.
- Only then "Samarbete" stops moving the owner's fields. A recipe already moved gets them back when
  sharing stops, as today. Putting them back sooner would write in saved recipes, which needs
  Malin's yes; not proposed, there being no users before the test group.

## For the invitation
A member reads `users/{owner}/member_recipes/{id}`, always the latest version, live. A suggestion is still
created against the recipe id; its rule reads membership on the recipe as now. An accepted suggestion
is an ordinary owner save, once part 1 lets the owner save a shared recipe. Nobody but the owner
reads `recipes/{id}`.

Agreed with the invitation's thread 2026-12-23: the invitee gets their own read copy in
`users/{invitee}/invited_recipes` and is not in `memberPermissions`. So the allowlist is a shared server
function (`buildMemberCopy`) that both copies use, the recipe trigger is one function with steps, and
the suggestion rules' membership check is its own rules function if this change touches it.

## Not in this change
- A household member who may open a dish or the collection still reads the recipe whole, rating and
  note included. A question for Malin through the coordinator.
- Menus already shared keep what they hold until they are shared again.

## Cost
Per save of a shared recipe: two reads (the recipe and the erasure
marker) and one write more, in a trigger that already runs, when something members see has changed. Per read
by a member: one rules `get()`. Recipes that are not shared: no extra write.

## Verification
- Part 1: red on old code: a dish carries none of the fields; form save of a shared recipe keeps
  members and type; tag, correction and suggestion saves succeed on it.
- Part 2: unit and emulator: allowlist test, share, edit, unshare, member removed, delete, trash and
  restore, erasure, redelivery, two events in the wrong order.
- Part 3: rules tests: member reads the copy, stranger, removed member and list refused, nobody writes.
- Emulator with two accounts: the recipient opens the recipe, sees an edit, and a raw read of the copy
  holds none of the fields; the owner sees rating, tags and note throughout and after restart.
- Part 4: rules test: a member is refused on the recipe; the app still opens it.

## Order and undo
Part 1 in its own PR. Parts 2 and 3 in the next, function before rules,
  coordinator told first, one rules deploy at a time. Part 4 is its own PR after the app version.
Undo: 1 to 3 by reverting (the recipe is still readable); 4 by putting the rule line back.

## För Malin
När du delar ett recept får vännen i dag läsa hela ditt recept, med ditt betyg, dina egna taggar och
arvsanteckningen, om hen använder ett eget program. I stället får vännen en egen version som
appen håller uppdaterad och som saknar allt det privata. Ditt eget recept rörs aldrig, så du kan inte
tappa något. Läckan är helt stängd först när nästa appversion är ute, eftersom den gamla appen
annars inte kan öppna vänners recept. Vi rättar också att en ändring i ett delat recept i dag kan ta bort det för
vännerna.
