# Trying a change in the real app

Operating instructions. Tests are not the app: before saying a visible change works, run it.

## Web against the local emulators (a cloud thread or your own machine)

```bash
bash scripts/emulator/start.sh        # emulators + seed; leave it running
flutter run -d chrome --dart-define=USE_FIREBASE_EMULATOR=true
```

Needs Node 22, Java 21 and `firebase-tools`; details and gaps in `local-emulator.md`.

To drive it headless with Playwright, build instead of run, then serve `build/web`:

```bash
flutter build web --profile --dart-define=USE_FIREBASE_EMULATOR=true
python3 -m http.server 8000 -d build/web
```

`--profile` is required: local mode refuses to start in a release build.
`.github/workflows/design-system.yml` shows how CI installs Playwright with Chromium.
Run as written 2026-12-24 with `firebase-tools` 15.13.0; the newest release wanted Java 25.
Sign in with "Prova utan konto". That day "Hoppa över" in the introduction answered with an
error though the choice was saved; reloading the page went on into the app.

To try two accounts: a sign-up needs `signup_allowlist/{email}` with a future `expireAt` in the
Firestore emulator, and `emailVerified: true` set through the auth emulator. The emulator sends
every Firestore trigger `authType: unknown`, so a function that asks who wrote
(`onHouseholdWeekWritten`) does nothing there; call its handler with the person's uid instead.

## Web against staging

```bash
flutter run -d chrome --dart-define=ENV=staging
```

The staging browser key accepts `localhost` and staging's own Hosting domains only.
Accounts and seeding: `staging.md`.

## Android (phone)

Run the workflow `build-staging-apk.yml` by hand from `main`. It builds flavor `staging`
(`se.butlery.app.staging`, installs beside the production app) and uploads
`butlery-staging-<sha>.apk`, kept for 3 days. It builds `main` only, so a change is
tried this way after it is merged.

## Say what you did

Name the route, what you clicked and what you saw. Not run means say so.
