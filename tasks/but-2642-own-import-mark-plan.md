# BUT-2642: only you read your own mark on a share

## Cause
`shared_content/{id}/engagements/{uid}` holds the id of the copy its owner saved. Everyone who
can read the share can read every mark, and with the id a hand-rolled client can report, comment
on or rate a copy it cannot read.

## Change
`firestore.rules`: the read on `engagements` becomes `request.auth.uid == userId`, as the
collection-group rule for the same rows already is. Writes are unchanged. Views and dismissals
are unchanged: they hold no recipe id.

## Who reads marks
The app on main and at 5bb60be (the change that set version 0.9.0+30; the binary itself was not
checked) reads only the person's own row, in the import and join status. The readers of all
marks (`getEngagements`, `getEngagementCount`, `getEngagementsByAction`) have no caller. Export
and erasure read as admin or the person's own rows.

## Verification
Emulator: own mark readable, also when it does not exist yet; the sharer and another member
refused on someone else's mark and on the list; importing twice still works; a sharer re-setting
an existing member row is refused, and a second share that skips it goes through (proof for
BUT-2649).

## Deploy
Target rules: staging, then production, once the coordinator knows. BUT-2644's rules deploy waits for
this one. Undo: put the old line back and deploy again.

## Records
The BUT-2642 deviation is superseded: the id is no longer readable by others.

## För Malin
Den som sparar ett recept du delat lämnar ett märke efter sig, och i det märket står vilken kopia
hen sparade. Andra som fått samma recept kunde i teorin läsa det med ett eget program. Nu kan var
och en bara läsa sitt eget märke. Inget ser annorlunda ut i appen.
