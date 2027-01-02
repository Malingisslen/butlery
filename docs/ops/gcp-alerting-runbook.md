# GCP Alerting Setup Runbook

**Status: ACTIVE — 5 alert policies live in `butlery-prod`, created 2026-11-03 (the old copies died with `butlery-app-1`, BUT-2433).**

Operational runbook for Google Cloud Monitoring alerts in `butlery-prod`.
Companion to `infrastructure/alerting/setup-gcp-alerts.sh`, which is
idempotent and applies the policies directly via `gcloud`.

---

## Why this matters

Without alerting, a runaway Cloud Function or a downstream incident can
burn through quota and budget for hours before anyone notices. After
activation:

- **MTTD** (mean time to detect) for CF errors and CF latency regressions
  drops from "next time the founder logs in" to ~5 minutes.
- Re-running the script is safe — it skips policies whose `displayName`
  already exists.

---

## Current status (as of 2026-11-03)

| Control | Status | Evidence |
|---|---|---|
| Alert policy script | ACTIVE + IDEMPOTENT | `infrastructure/alerting/setup-gcp-alerts.sh` |
| Notification channel | LIVE | `projects/butlery-prod/notificationChannels/12013824077202165813` (email: info@butlery.se), created 2026-11-03; verification-email click not confirmed |
| `Cloud Functions - High Error Rate` | LIVE, enabled, routed to channel | `policies list --project=butlery-prod` 2026-11-03: enabled=True |
| `Cloud Functions - High Latency` | LIVE, enabled, routed to channel | `policies list --project=butlery-prod` 2026-11-03: enabled=True |
| Moderation x2, Import tier shift | LIVE, enabled, routed to channel | same listing, 3 more policies from the script |
| `Account erasure incomplete` (BUT-2512) | LIVE, enabled, routed to channel | `policies list --project=butlery-prod` 2026-11-21: enabled=True. The log line could not match it until BUT-2753 (2026-12-27); deployed 2026-12-27; test mail received the same day |
| `Cleanup gave up` (BUT-2753) | CREATED 2026-12-27, routed to channel | `projects/butlery-prod/alertPolicies/12386286316609463625`; test mail received 2026-12-27 09:58 UTC |
| Firestore read-rate alert | NOT SHIPPED | metric/resource-type schema churn — see "Deferred policies" below |
| Firebase Auth failure-rate alert | NOT SHIPPED | legacy metric retired — see "Deferred policies" below |
| Budget alerts (separate flow) | LIVE (read 2027-01-02) | `butlery-prod` 50 SEK/month, credits included, alerts at 50 %, 100 % and forecast 100 %; also 150 SEK for the billing account and 50 SEK for staging. No channel or Pub/Sub set, so mail goes to Google's default billing recipients (not seen as a ticked box in the console). No alert mail confirmed received. An alert stops no spend. |

---

## Deferred policies (intentional gaps)

Two policies originally scoped were dropped because their underlying
metrics moved between schemas faster than gcloud's filter validator
caught up. Details so future maintainers don't re-fight this:

- **Firestore read-rate**: `firestore.googleapis.com/document/read_count`
  was rejected with every reasonable `resource.type` filter
  (`firestore_database`, `firestore.googleapis.com/Database`, omitting
  it entirely). Cost protection is better served by GCP Billing budget
  alerts, which fire on the actual signal (€/day spend) rather than a
  metric proxy. See section 6 below.
- **Firebase Auth failure-rate**:
  `firebaseauth.googleapis.com/api/response_count` no longer exists —
  Firebase Auth metrics moved under Identity Platform and require
  project enablement. Firebase Auth has built-in throttling, so this is
  a nice-to-have rather than a must-have.

If either is needed later, add them via GCP Console
(<https://console.cloud.google.com/monitoring/alerting>) — the metric
picker resolves resource types automatically. Capture the resulting
policy JSON via `gcloud alpha monitoring policies describe` and fold it
back into the script.

---

## One-time setup (run once by an authenticated maintainer)

### 1. Install gcloud CLI

If `gcloud --version` errors, install it. macOS:

```bash
# Homebrew (recommended on macOS)
brew install --cask google-cloud-sdk

# Verify
gcloud --version
```

Linux / Windows / scripted installs: see
<https://cloud.google.com/sdk/docs/install>. Pick the package for your
platform; do not install the snap version on Linux — it sandboxes the
config dir and breaks `gcloud auth application-default login`.

### 2. Authenticate and select the project

```bash
gcloud auth login
gcloud config set project butlery-prod

# Verify you can see the project — should print "butlery-prod".
gcloud config get-value project
```

If `gcloud auth login` fails with a quota project warning, also run:

```bash
gcloud auth application-default login
gcloud auth application-default set-quota-project butlery-prod
```

### 3. Create the email notification channel

Pick the email address that should receive alerts. For Butlery this is
the project ops alias (`info@butlery.se`) until the team grows.

```bash
gcloud alpha monitoring channels create \
  --project=butlery-prod \
  --type=email \
  --display-name="Butlery Alerts" \
  --channel-labels=email_address=info@butlery.se
```

Capture the channel resource name from the output — it looks like
`projects/butlery-prod/notificationChannels/1234567890123456789`. If you
miss it, list and pick:

```bash
gcloud alpha monitoring channels list \
  --project=butlery-prod \
  --format='value(name)'
```

GCP sends a verification email. **Click the link before continuing** — an
unverified channel silently drops alerts.

### 4. Export the channel ID and run the script

The script aborts with a clear error if `GCP_NOTIFICATION_CHANNEL_ID` is
unset — fail-loud, never silently apply alerts that can't page anyone.

```bash
export GCP_NOTIFICATION_CHANNEL_ID="projects/butlery-prod/notificationChannels/<id from step 3>"

bash infrastructure/alerting/setup-gcp-alerts.sh
```

The script writes policy JSON to a temp dir, applies each policy via
`gcloud alpha monitoring policies create`, and verifies all expected
display names exist afterwards. It is idempotent — re-running skips
policies whose `displayName` already exists.

### 5. Verify the policies are live

```bash
gcloud alpha monitoring policies list \
  --format='value(displayName, enabled, notificationChannels[0])'
```

Every policy should be `enabled=True` and routed to the notification
channel from step 3.

GCP normally sends a verification email when the channel is created
(step 3) — clicking it confirms the channel works. If no email arrives,
re-issue verification:

```bash
gcloud alpha monitoring channels verify "$GCP_NOTIFICATION_CHANNEL_ID"
```

**Prove that each mail arrives.** A live policy is not proof: "Account erasure
incomplete" was live from 2026-11-21 while its log line could not match it. For every
alert on a log line, write the line by hand. It changes nothing in the app:

```bash
for message in "cascade.abandoned" \
  "[account-erasure] scheduled erasure gave up incomplete" \
  "[account-erasure] on-demand erasure incomplete" \
  "moderation_review_needed" \
  "ingredient_suggestion_review_needed" \
  "import_tier_distribution_shift"; do
  gcloud logging write alert-test --project=butlery-prod --severity=ERROR \
    --payload-type=json "{\"message\": \"$message\", \"test\": true}"
done
```

Within some minutes info@butlery.se should have one mail for each of the five policies
(the two erasure lines share one, so the second may come in the same mail). Write the
date in the table at the top for each that came. One that did not come does not work,
whatever the list says. A real event within the policy's rate limit after the test (an
hour for "Cleanup gave up", five minutes for the others) sends no mail of its own, so
look in the log afterwards.

### 6. Configure budget alerts (separate flow — manual)

Cloud Monitoring policies do not cover billing. Add budget alerts via
the GCP Console:

1. <https://console.cloud.google.com/billing> — pick the Butlery billing
   account.
2. Budgets & alerts > Create budget.
3. Scope: `butlery-prod`. Amount: a monthly figure you can absorb if
   things go wrong (a few hundred SEK is usually enough at this stage).
4. Thresholds: 50% (email), 80% (email), 100% (email). Add Slack /
   PagerDuty later if the team grows.

---

## Re-running the script

Safe to re-run as long as `GCP_NOTIFICATION_CHANNEL_ID` is exported. The
`create_policy_if_missing` helper checks `displayName` against existing
policies and skips matches — no duplicates.

To delete and re-create a policy (e.g. to change the threshold):

```bash
gcloud alpha monitoring policies list \
  --filter="displayName='Cloud Functions - High Error Rate'" \
  --format='value(name)'
# Then:
gcloud alpha monitoring policies delete <policy-resource-name>
# Then re-run the script.
```

---

## Account erasure incomplete

Fires when a scheduled account erasure gives up after its last automatic
attempt (a run that threw or timed out counts as one), or when an erasure the user started in the app ends incomplete. Some
of that person's data is still stored. GDPR gives one month from the request
to finish it.

1. In Logs Explorer, list every log line matching the policy's filter since
   the incident opened: one notification can cover several people. For each
   `uid_prefix`, open `deletion_audit_logs` in Firestore, filter
   `gdprCompliant == false`, and find the newest row whose `userId` starts
   with it. `failedCollections` names what was left.
2. Re-run the erasure: create `account_deletion_requests/{userId}` with
   `scheduledFor` = now (a Timestamp), `requestedAt` = now, `attempts` = 0 and
   `reason` = "manual re-run". The hourly `runDueAccountDeletions` runs the
   whole erasure again, also when the Auth account is already gone.
3. An hour later, check for a new `deletion_audit_logs` row for that `userId`.
   `failedCollections` should be empty or only `auth_deletion` (the Auth
   account was already gone). `erasure_crashed` means the last run threw or
   timed out before it could say what was left. If the same step fails again, the cause is in
   the function logs for `[deletion-cascade]` at that time.

`gdprCompliant: true` does not cover what `notCovered` lists. The allergy a dish in
somebody else's week was chosen for is taken off after the erasure, by the household
triggers; when that fails, "Cleanup gave up" below fires. The same goes for the person's id
among who ate what somebody else has cooked (`attendeeMemberIds`, BUT-2739); the clean-up
below does not take that one, as only the event says whose id is gone.

An erasure started in the app that throws or times out before it returns writes
neither line, so this alert does not fire for it.

---

## Cleanup gave up

Fires when a cleanup that starts by itself has failed for more than an hour
(`cascade.abandoned`, BUT-2753). At most one mail an hour, and one mail can cover
several, so list every log line with that message since the incident opened. The
`cascade` field says what was left. The line never says whose it was.

| `cascade` | What may be left | What to do |
|---|---|---|
| `onDinerProfileDeleted`, `onDinerProfileUpdated` | A child's allergy or diet as the reason for a dish, in the household's weeks and the members' own | The clean-up below |
| `onHouseholdAllergenShareWritten own weeks` | The same, for an adult who left, stopped sharing or erased their account, in the others' own weeks. The household's weeks are still being tried | The clean-up below |
| `onHouseholdWritten own weeks` | The household's allergies and diets in the leaver's own weeks | The clean-up below |
| `onHouseholdWritten` | An earlier step fails, and it is still being tried. Someone who left may still be able to open recipes. If the household was deleted, its weeks, list and pantry may be left with nobody to read them. If the last adult left, the children's diner profiles are left until the next weekly family sweep | Find the error for `onHouseholdWritten` at that time and fix it first. Then the clean-up below, which shows such weeks as `orphanedWeeks` |
| `onIngredientSoftDeleted`, `onIngredientPropertiesChanged` | Recipes with allergens worked out from the ingredient as it was; `ingredientId` names it | Not the clean-up below: find the error, then change the ingredient again or call `bulkMarkForRetagging` |

**The clean-up** takes every allergy and diet nobody has now out of all weeks, and
deletes weeks left under a household that is gone.

**A ticked run cannot be undone, and it does more than the privacy policy says.** The
policy (section on allergies: "finns kvar tills veckan eller kontot raderas") promises
that what the app chose for somebody in their own week stays, with the allergy it was
chosen for, after they take back their consent. A ticked run takes that allergy away,
since it cannot tell it from one left by a removed person. So ask Malin before **each**
ticked run, with the numbers from the dry run. An old yes does not count.

1. Find out why it failed (the function's own errors just before the line). If the
   cause is still there the clean-up may fail too. Wait until no new
   `onHouseholdWritten` lines come: while it is still being tried it can give the
   members of a deleted household their copy of the weeks, which a ticked run would
   delete first.
2. GitHub, Actions, "Rerun week reason cleanup", Run workflow on `main`, with the box
   **unticked**. It counts and changes nothing.
3. Read the numbers. `found` is how many weeks hold something that is to go,
   `skipped` the ones it cannot judge, `orphanedWeeks` the weeks of deleted
   households. **`found` above 0 does not by itself mean that a cleanup failed**: it
   includes the ordinary reasons listed below. The log line is what says that one did.
4. With Malin's yes, run it again with the box **ticked**.
5. Run it once more unticked. `found` should be 0, except for weeks somebody has saved
   since. A red run means that some weeks could not be read, written or deleted: run
   it again.

What a ticked run takes besides what the failed cleanup left, in people's own weeks:

- what the week's owner has taken off their own list (the promise above);
- what came from the wish the week was made from ("utan nötter");
- what came from the common allergens the app counts when somebody's allergies could
  not be read;
- what a coming party's guests need, except a swap on one portion, which stays until
  the day is over.

What happens to the food:

- **In an own week** it stays as it was chosen, and only the allergy it was chosen for
  goes. The exception is a swap on one portion that nobody needs, which goes whole.
- **In a household's week** a choice ("smör eller margarin") that nobody needs goes
  whole, since the rules refuse one without an allergy. The dish and the shopping list
  then follow the recipe as written. A swap for the whole dish stays, one on a
  portion goes. This is what happens on any ordinary day too (H-84).

What it does not do:

- It does not take people out of who eats. After `onDinerProfileDeleted` or
  `onHouseholdWritten` a removed person can stay ticked in a week until somebody
  changes it.
- It does not delete a deleted household's list, pantry and boxes, and its former
  members get no copy of the weeks it deletes.

---

## Tuning thresholds

The starting thresholds in the script are conservative — a small consumer
app at low traffic can trip the Firestore-ops policy on a single bulk
import. After two weeks of steady-state data, review:

- **CF error rate > 5%** — fine if traffic is steady; raise to 10% if
  cold-start blips dominate the signal.
- **CF latency p99 > 10s** — generous; lower to 5s once cold starts are
  warmed.

---

## Related runbooks and tickets

- `docs/ops/backups.md` — Firestore PITR and weekly exports (BUT-418)
- `docs/ops/storage-lifecycle-runbook.md` — Cloud Storage versioning + 30-day lifecycle (BUT-419)
- `docs/ops/moderation-runbook.md` — admin actioning of reports
- BUT-450 — this runbook's parent ticket. **Activated 2026-04-26.**
- `infrastructure/alerting/setup-gcp-alerts.sh` — idempotent setup script
