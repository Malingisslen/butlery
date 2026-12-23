# BUT-2653: a block takes away the direct access to a shared recipe

## Cause
`holdRow` takes the person off the recipe only when their permission is a string. The app stores it
as the `ResourcePermission` index, so the access stayed. The tests used strings.

## Change
`functions/src/social/hold-shares-on-block.ts`: a number counts too, and `0` (viewer) is a
permission. The held entry keeps the value as stored, so the unblock gives back the same one.
Unchanged by decision (BUT-2169): access through a group stays.

## Verification
The test fixtures use the app's format: seven cases red on the old code. The unblock gives back
viewer, not more. Type check.

## Deploy
Function `holdSharesOnBlock` only, staging then production, after the coordinator knows. Blocks
made before this keep the access they left; not repaired, there being no users before the test group.
Undo: revert and deploy again.

## För Malin
När du blockerar någon försvann receptet ur deras lista, men de kunde fortfarande läsa det med ett eget
program. Nu tas läsrätten bort, och den kommer tillbaka om du häver blockeringen. Recept som är
delade med en hel grupp ni båda är med i syns fortfarande där, som du bestämt tidigare.
