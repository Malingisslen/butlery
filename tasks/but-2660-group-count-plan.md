# BUT-2660: a group invitation counts nobody twice

Asked by the coordinator 2026-12-24, after a web test. Not a new decision by Malin. The feature is off.

## Cause
`sendRecipeInvitations` stores a number per group in `recipe_invite_members.groupInvites`.
`acceptRecipeInvitation` gives the person a seat, which the owner sees by name, and leaves the number alone.
One person is then shown twice under "Delat med".

## Change
In the accept transaction, when the invitation row came through a group: one off that group's number, and
the entry goes when nobody is left. Same write as the seat. One file, `accept-recipe-invitation.ts`.

- Decided on the ROW's `viaGroupId`, never the seat's. The seat's is null for a minor, so a number that
  stayed put would tell the owner who is one.
- A person waiting in a group who is then picked by name has a row without a group. Their yes leaves the
  number alone: moving it would tell the owner that the group reached them.
- A no leaves the number alone, as before.

## Change 2: sending again (asked by the coordinator the same day)
Cause: an invitation lasts 7 days, but every round moves the group entry's date. People whose invitation ran
out while the entry lived on were added a second time. A block deletes the waiting row, so after an unblock
nothing said that the person was already in the number.

- The entry gets `since`, when its number started from zero. A row sent through that group at or after
  `since`, and not accepted, is in the number. Sending to that person again adds nothing.
- Same person, now through another group: moves from the first group's number to the second's.
- A block no longer deletes a group's waiting row. It is replaced by a trace without `toUserId`, names or
  recipe content, which neither person can read. Until the old invitation would have run out, a new round
  to a group skips that person as if they still waited. Sent count 1 with an unmoved number would tell the
  owner that there had been a block. After that date they are invited again and not counted again.
- A no: the row is `rejected`, still in the number, so sending again after 30 days adds nothing and the
  number never drops because of a no.
- NOT solved: someone waiting in a group and then picked by name stays in the number. Taking them off
  would tell the owner whom the group reached (Malin's "Bara antalet"), and that row is readable by the owner,
  so it cannot carry a mark either.

Files: `recipe-invitation-store.ts`, `send-recipe-invitations.ts`, `sync-invited-recipes.ts`,
`end-invitations-between.ts`.

## Who else reads the number
- Second round (`writeGroupCounts`): adds whoever is new, or starts over when the entry is gone.
- Taking back a group: finds the rows by `viaGroupId`, not by the entry. A missing entry is a no-op.
- `endSeat`: keeps the document while a group entry is open. With the entry gone at zero, the document
  goes with the last seat.
- Expiry: the entry's date is not moved by a yes.
- Erasure: goes by `ownerId` and `memberIds`. Not affected.
- Export: gives the stored number as `people_reached`, which from now on leaves out those who said yes
  (they are listed under `invited`). The label is Dart and not changed here.

## Stakeholders
`stakeholder_router.py`: run on the accept file: tier single (Trust & Safety, Vendor). No new vendor or
cost: no extra read; a block writes a row where it deleted one. Trust & Safety, as acceptance criteria: a no is not visible, a minor is not visible, and the group
does not say whom it reached. No separate persona review was run.

## Verification
`recipe-invitations.integration.test.ts` against the emulator: number after a grown-up's and a minor's yes,
after a repeated tap, after a no, after a yes to an invitation by name, entry gone at zero, second round,
and taking the group back afterwards. For change 2: a round after expiry, after a block and unblock, after an
old no, and through another group. New checks red without the change. `tsc`, `check_loften.mjs`.
Not run: the app.

## För Malin
När någon i en grupp tackar ja till ett recept flyttar hen från gruppens antal till en egen rad med namn.
Förut stod samma person på båda ställena. Ett nej syns fortfarande inte för den som bjudit in.
Bjuder man in samma grupp igen räknas de som redan är med inte en gång till.
