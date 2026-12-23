# BUT-2648: remove the ping entirely

Decision: Malin 2026-12-22, "ta bort den helt detta är lite dumt". Not in scope: the row of online
members (FamilyPresenceBar), presence, live cooking sessions, friends' activity.

Facts: a ping expires within an hour of being sent (rules) and the ten-minute sweep deletes it an
hour later (`functions/src/scheduled/ping_sweeper.ts`).

## PR 1: the app (ships in the next app version)
- [ ] Delete `ping_service.dart`, `ping.dart`, `ping_compose_sheet.dart` and their tests and DI.
- [ ] `activity_pings_feed.dart` also draws the group's friend activity, which STAYS. Rename to
      `group_activity_feed.dart` (`GroupActivityFeed`), keep polling, pausing, friend filter and
      row look; drop the ping stream and the acknowledge row. Its loading flag was cleared by the
      ping stream, so the flag goes away: the feed draws whatever activity it has.
- [ ] `FamilyPresenceBar`: drop the long-press only. `groupId` still scopes the members.
- [ ] `ActivityEventType.pinged` and its toggle under privacy. A stored `pinged` falls back to
      `cooked` through `fromString`; nothing in lib ever wrote one. A stored opt-out key is ignored.
- [ ] The three ping strategies, `NotificationPayloadType.ping`, all ping texts (sv + en).
      `/group` stays a valid push route.
- [ ] Data export: drop the `pings` section. The server erasure step stays until PR 2, so the
      coverage test maps `pings` to a decided line in ACCEPTED_DEVIATIONS.
- [ ] Row in `docs/loften/mersocialt.md`; supersede the ping entry (BUT-2616) in the deviation files;
      Play data-safety runbook. The privacy policy never named pings: no text change, no new version.

Rules, trigger, sweep and erasure are untouched, so any deploy from main is safe for app 0.9.0+30.

Also in PR 1: `rules_writer_keys.dart` loses its ping writer while the rules block stays, so the block
moves to the drift test's knowingly-uncovered list. The generated DI fallbacks, the design-state
host and the allow-lists that name the deleted files follow. Judgement calls: the export leaves
before the erasure does (a ping lives about two hours, and only 0.9.0+30 can send one), and a
stored `pinged` opt-out key is left as it is.

## PR 2a: rules only (after an app version with PR 1 is out and installed)
- [ ] Remove both `pings` matches and their tests' allow cases; keep denials (own, group,
      collection group). Remove the uncovered-list entry.
- [ ] Tell the coordinator, staging green, then the rules in production. Rules go BEFORE functions
      here, unlike the usual order: the hourly cap and the sweep must stand while creates are allowed.
- [ ] At least 2 h 10 min after that: a read-only count of `pings` in production. Not 0 after a
      day: a row the sweep cannot see; ask Malin, never delete by hand.

## PR 2b: functions (merged only when 2a is live and the count is 0)
- [ ] Remove `onPingCreated`, `pingSweeperTask`, the topic and schedule entry, the erasure step and
      its probe, the reset-list row, `ping` in notification importance, the indexes in the file
      (live ones stay; harmless). Add both names to `scripts/retired_functions.txt`; from that merge
      any functions deploy deletes them, so not before 2a.
- [ ] Redeploy by name: `schedulerTick`, `requestAccountDeletion`, `runDueAccountDeletionsTask` and
      the functions that read notification importance.
- [ ] `role-paths.json`, the `pings` line in the export coverage test.

## Verification
- PR 1: group page tests (activity shows, pauses in the background, asks only for friends in the
  group), notification and router tests, export tests, guards; full analyze; goldens in CI.
- PR 2a: the emulator rules suites, the drift test. PR 2b: functions unit tests, the deletion cascade
  tests, `production_guard_test.mjs`. Each: staging green before production.

## Sammanfattning för Malin
Pingen försvinner ur appen: knuffen, texterna, notisen och valet under integritet. Gruppens sida
visar fortfarande vad vännerna lagat och delat. Serverdelen tas bort när en ny appversion är ute.
Risk: liten. Ingen har kunnat skicka en knuff, så ingen förlorar något. Blir något fel går varje
steg att backa genom att lägga tillbaka ändringen, och inga sparade uppgifter raderas för hand.
