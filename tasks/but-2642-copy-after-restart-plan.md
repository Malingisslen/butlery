# BUT-2642: one copy per share, also after a restart

Follow-up to `tasks/but-2643-sharing-plan.md` (PR 1852), where a repeated save is stopped only
until the app closes.

## Cause
`SocialRecipeCoordinator.copyShareOnce` remembers copies in memory. The mark written on import
(`shared_content/{share}/engagements/{uid}`) says that a copy was made, not which one.

## Change
1. `FirebaseSharedRecipeRepository`: `markAsImported` takes the copy's id and stores it in the
   mark's existing `targetId`; `savedCopyId` reads it back.
2. `SocialRecipeCoordinator`: `joinSharedRecipe` passes the id on; `copyShareOnce` asks the mark
   before it makes a copy, inside the future it stores, so simultaneous presses still give one.
3. `SharedRecipeViewModel`: "still there" looks in memory first, then reads that one recipe from
   the user's own collection, since memory holds only the newest recipes.

## Outcomes
- Copy still there: no new one. Copy deleted: a new one, with a new id.
- The mark cannot be read: the copy is made. A duplicate can be deleted, a refused first save
  cannot be worked around.
- The mark names a copy but the recipe cannot be read: the save fails with the usual error.
- Not covered: a mark written before this change, a mark that failed to be written, and a mark
  Firestore has removed (`expireAt`, 90 days after the latest save).

## Rejected
A fixed recipe id made from the user and the share. The trash holds a deleted recipe under its
own id and refuses a second one, so a copy saved again could not be deleted for a while.

## Data
No new field, no rules change: `targetId` is already in the model, the export allowlist and the
erasure. The sharer and everyone else in the share may read the mark by the rules, so a
hand-rolled client can now learn the id of the copy: see the BUT-2642 entry in
`docs/architecture/ACCEPTED_DEVIATIONS.md`. Cost: two reads per press of save (the share row
and the mark), one more when the mark names a copy that is not in memory.

## Verify
Unit tests for each outcome above, with the fix removed once to see them fail; analyze; gates.

## För Malin
Sparar du samma delade recept igen, även efter att appen startats om, får du inte längre en
dubblett. Har du raderat din kopia kan du spara receptet på nytt. Minnet av vad du sparat gäller
i ungefär tre månader.
