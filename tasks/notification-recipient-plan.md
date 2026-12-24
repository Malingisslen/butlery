# BUT-2668: a notification for another account is not acted on

Problem: a push says what it is about but not whom it is for, so the app acts on it as whoever is
signed in. An app started by a tap while signed out hands it to whoever signs in next. The
phone's own reminders (plan the week, take out of the freezer) have the same gap.

## A. Choices
1. The server names the recipient at the last step, where the message goes to Google, not where it is
   composed. Every sender, the queue of held pushes and older app versions are then covered, and a
   sender's own value is overwritten. Alternative: each sender adds it; one can forget.
2. A push for someone else is dropped without a word: no page, nothing marked read or delivered.
   Alternative: a message "this was for another account", which tells about somebody else's notice.
3. A push without a recipient (sent before the server change, or from the Firebase console) is
   treated as today. Weakest point: those already on a phone keep the fault until they are gone.
4. A tap made signed out opens its page if the account it was for is the one that signs in.

## B. Order
- [x] `functions/src/shared/fcm-tokens.ts`: `withRecipient(userId, data)`, used by `sendPushToUser`.
- [x] `functions/src/notifications/send-notification.ts`: the silent push uses it too.
- [x] `lib/services/notifications/notification_service.dart`: foreground and tapped pushes for another
      account are dropped before anything is recorded.
- [x] `local_notification_payload_parser.dart`, `local_reminder_service.dart`, `thaw_reminder_sync.dart`:
      the phone's own reminders carry their account.
- [x] `notification_deep_link_router.dart`, `lib/app/butlery_app.dart`: the router drops a reminder of
      another account, or when nobody is signed in.
- [x] `lib/app/local_reminder_bootstrap.dart`: a direct switch of account cancels the old account's
      reminders, as its own description says. Today only a sign-out does.

Stakeholder router: tier "single", no high-stakes hits. Conditions: no new reads or writes; the
installed app 0.9.0+31 ignores the new key; the account id goes only to the recipient's own phones.

## C. Verification
- `fcm-tokens.test.ts`, `send-notification.test.ts`: recipient on both paths, a forged one replaced.
  Guard: every file that sends to Google builds its data with `withRecipient`.
- `cold_start_push_tap_test.dart`: other account, right account, no recipient, app open.
- Router, reminder, thaw and bootstrap tests. Each safeguard removed once to see a test fail.
- `flutter analyze` on changed files, the architecture tests, workflow map.
- Staging, then production, for the functions that send pushes. The app half needs the next version.
- Not provable here: a real push on a phone with two accounts.

## What this means in plain language
- A notice meant for another account no longer opens anything, and is not marked as read.
- If the app is started by a notice while signed out, the page opens only if the right person signs in.
- The same goes for the phone's own reminders to plan the week and take food out of the freezer.
- The server part can go out at once; the version people have today is not affected.
- The protection itself starts with the next version of the app.
- Risk: small. Nothing is stored or deleted, and it can be undone.
