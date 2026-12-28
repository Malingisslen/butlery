# BUT-2667: a push tap that starts the app opens the right page

Problem: `FCMService` reads `getInitialMessage()` while the services start, before `butlery_app.dart`
has set `NotificationService.onNotificationTapped`. The message can only be read once, so the tap is
lost for every push type. A tap while the app is open or in the background works.

## Change
- [x] `lib/services/notifications/notification_service.dart`: with no handler set, keep the tap
      (account, route, data) in memory. `deliverHeldTap(userId)` hands it over once, and drops it if
      the account differs. `resetForLogout` drops it before its first await.
- [x] `lib/app/local_reminder_bootstrap.dart` (started only after the router is wired): once someone is
      signed in, deliver the held tap after the next frame, to whoever is signed in at that frame. A
      sign-out drops it, like the held local reminder.
- [x] `docs/onboarding/workflow-map.html`: the edges that describe tap routing, one new.

Not in scope: the app is started by a tap while signed out. The message is then read at the next
sign-in, and nothing in it says which account it was for. That needs `recipientUid` from the server.

Stakeholder router: tier "single" (Information Architect / Wayfinding), no high-stakes hits.
Conditions: the tap lands on the page it names with home beneath it, never on another account's
session, and never twice.

## Verification
- `cold_start_push_tap_test.dart`, with the real `NotificationService`, `FCMService` and
  `LocalReminderBootstrap`: held until the router is wired and someone is signed in, opened once after
  a frame, dropped for another account and at sign-out, handed over directly when the router is wired.
  Each safeguard is removed once to see a test fail.
- `local_reminder_bootstrap_test.dart` and the other notification suites unchanged and green.
- Analyze on changed files, `test/unit/architecture`, `test/architecture` where it reads these files,
  the DI fallback test, `tools/check_workflow_map.py`.
- Not provable here: a real push on a phone with the app closed.

## Sammanfattning för Malin
Trycker du på en notis när appen är helt stängd öppnas i dag bara startsidan. Efter ändringen öppnas
det notisen handlar om, till exempel receptet. Byts kontot eller loggar någon ut innan dess slängs
trycket, så ingen hamnar i någon annans notis. Risk: liten, inget sparas och inget raderas. Det som
återstår är att prova med en riktig notis på en telefon.
