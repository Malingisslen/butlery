# BUT-2662: a tap on "X vill se ditt recept" offers to share it

## Cause
The handler removed in 301a0c8 passed the request to the recipe page. The router that is left,
`NotificationDeepLinkRouter`, opens the page without it, so the row "X vill se det här receptet" with
"Dela med X" never shows. The app forwards the recipe's id and the type of the notice to the router, not the request's id.

## Change (app only: no function, rule or index)
- `firebase_social_request_repository.dart`: `pendingRecipeShareRequestsFor(recipeId)`, the signed-in
  user's own pending requests for one recipe, newest first. Equality filters only, so no new index;
  the sorting is done in the app.
- New `services/notifications/tapped_share_request.dart`: picks the newest one that has not expired
  and is not from someone the user has blocked, and puts the sender's profile name on it.
- `notification_deep_link_router.dart`: on `/recipe` with type `recipe_share_request`, looks the
  request up beside the recipe read and passes it as `shareRequest`.
- `butlery_app.dart`: the wiring. The lookup is a required parameter, so it cannot be left out unseen.

## Acceptance criteria (router: tier "single")
- **Security:** the query asks for `toUserId ==` the signed-in user, which is what the read rule
  requires. A rules test shows it is allowed to the owner and refused to anyone else, and that the
  owner may set the status to accepted. Only the recipe's creator is shown the row, as today.
- **Trust & Safety:** the name comes from the sender's profile, as in the notice itself, never from
  the text the sender's app wrote on the request. An unknown name reads "Okänd användare". No row for
  a blocked sender or a request older than 7 days.
- **Performance and cost:** nothing is read for any other notice type. The lookup runs at the same
  time as the recipe read and is given at most 3 seconds.
- **Never in the way:** no request, a failure or a slow answer opens the recipe as today.

## Verification
Router tests (passed on, other types do not ask, none/failure/slow answer), tests of the pick and of
the query, a case in `app-list-queries-rules.test.ts`, `flutter analyze` on the changed files.

## Undo
Revert. No stored data changes.

## För Malin
När någon ber om ett av dina recept får du en notis. I dag öppnar den bara receptet, utan något sätt
att svara. Nu visar receptsidan raden "X vill se det här receptet" med knappen "Dela med X". Har du
redan svarat, eller är förfrågan äldre än en vecka, öppnas receptet som vanligt.
