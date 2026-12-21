# cloud-functions-specialist — chapter: scheduled-jobs

### Scheduled analytics & lifecycle jobs
- Never assume a date field's type (ISO vs `Timestamp` varies per collection).
- Anomaly gates: `baseline≥MIN_SAMPLES` AND `stddev>0` AND `|z|>3` AND
  `|today-mean|≥ABSOLUTE_FLOOR` — without the floor, pre-launch counts fire
  constantly. A consumer job SKIPS (never assumes zero) on a missing producer
  doc. `Math.floor(elapsed/DAY)` mis-classifies the sub-day remainder.
- **A daily job probing "today" only measures the hours BEFORE its own run
  time** — probe the PREVIOUS COMPLETED UTC day and derive date, query
  window, rollup offsets AND active-user cutoff from that one base. A
  REALTIME writer into a SCANNED collection is invisible for the hours after
  the run (`runOpsSnapshot`, 06:00 UTC over `system_events`), and evicts job
  rows from that collection's other readers. Put a realtime counter in an
  ADDRESSED doc (`analytics/{group}/daily/{date}` + `increment`) and name its
  reader, or it is a number nobody sees.
- **An `onSchedule` BODY is unreachable from a unit test, so anything written
  only there is unpinned** — a receipt/summary row typed out AGAIN inside the
  test asserts the test's own literal and stays green when the production
  `add({...})` is renamed or deleted, which is precisely the failure such a row
  has (a mis-spelled key is invisible to `runOpsSnapshot` and the ops-log tab
  with no error anywhere). Split wrapper/core like `cleanupOldRateLimitsCore`
  and drive the CORE.
- **A cleanup job's own `timeoutSeconds` needs an `__endpoint` pin, not a
  comment** — `deploy-manifest.test.ts` enumerates exports for REGION and
  `maxInstances` only, so a declared timeout is unguarded; assert
  `__endpoint.timeoutSeconds` and that the in-code self-budget is below it, or
  the job joins the siblings whose 8-minute budgets have never been reachable.
- **A dirty-mark a scheduled pass consumes is lost for good if its WRITER swallows
  the failure.** The pass only sees marks that landed, so a "never throws" mark step on
  a `retry: true` trigger must return its failure and the trigger must throw AFTER the
  main path ran (redelivery re-marks; the main path is idempotent). Only NOT_FOUND
  (grpc 5 = "not a sharer") is benign. One hot doc taking every mark (a whole-collection
  retag) is exactly where ABORTED/DEADLINE_EXCEEDED appear (`markRecipeDirty`).
- **A repair that re-derives a rollup delta must use the nightly job's window
  CONSTANTS and pin each LENGTH at its edge** — a user seen at offset N-1 counts, at
  N does not, per window (`wau7d` 7, `wau28d` 28). A fixture three days apart leaves
  `offset <= days` and `WAU_28D = 7` green, and the wrong delta is permanent: the
  re-run sees no false left to flip.
- **A collection-group sweep that PATH-scopes rows after the read re-reads every
  skipped row on every run** — under `orderBy(timestamp)` skipped rows older than
  the in-scope ones are read first and can use up the run's real timeout (an
  `onSchedule` without `timeoutSeconds` gets 60s). Log the
  skipped count so the first prod run measures it. Narrowing a sweep off a DEAD
  parent spelling turns "deleted at N days" into "kept forever" for its residue.
- **`servingComposite` (`__tests__/_query-index-coverage.ts`) checks COLLECTION-
  scope composites only** — it answers "served" for any `collectionGroup` shape
  without a range+equality pair (single-field auto indexes are collection-scoped,
  so those need a `fieldOverrides` COLLECTION_GROUP entry) and ignores every
  `orderBy` after the first. Pin a group query's override separately.
- **Auth `UserRecord.metadata` times are `toUTCString()` strings, whole seconds.** A
  fake built the same way rounds a "1 ms short of N days" boundary fixture ONTO the
  line; step a boundary by 1000 ms. A sweep module importing
  `request-account-deletion` needs `admin.initializeApp` BEFORE its `require`
  (module-level `admin.firestore()`), or the suite dies with `app/no-app` at load.

- **An `onSchedule` `serviceAccount` must be the FULL email** — firebase-tools 15.13.0
  passes it unexpanded to the Cloud Scheduler job's `oidcToken.serviceAccountEmail`, and
  the short `name@` form is refused with HTTP 400 at deploy (the function is created, the
  job is not). Write `name@${process.env.GCLOUD_PROJECT}.iam.gserviceaccount.com`
  (discovery env carries GCLOUD_PROJECT from `--project`) and pin
  `__endpoint.serviceAccountEmail` by re-requiring the module under a set env.

### Auth-context triggers (`onDocumentWrittenWithAuthContext`)
- **`authType` is not a person/server classifier you can deny-list from the SDK docs** — a
  signed-in end user's own REST write (ID token + web API key) reached the trigger as
  `api_key`. Keep ONE classifier: `isPersonAuth` (`moderation/report-decision.ts`,
  `NON_USER_AUTH` = `service_account`/`system`/`unauthenticated`/`unknown`); a gate whose real
  check is `authId === <uid field>` calls it rather than a local copy (`writerUid`,
  `on-household-week-written.ts`) and lets the uid equality do the work; log a
  uid-free match boolean (`ownerMatch`) so the next staging run shows whether `authId` is the
  uid for that type. Emulator tests cannot show the deployed `authType`; only a staging journey can.
- **A "nothing relevant changed" early return in front of a RECONCILING transaction also drops
  what a no-op pass could still write from state OUTSIDE the event** — `syncWeekGrants` re-reads
  the live week, the household and the grants, so an entries-identical save can still stamp an
  inherited/`share`/`wish` basis (the wish suite pins "the week's next save while the wish lasts
  gives it the basis"). Before accepting such a skip (`onlyReviewKeysChanged`), enumerate every
  input the pass reads besides the event and name the path that owns each. And pin the WIRING, not
  only the predicate: drive the handler with a review-only event after changing an outside input
  (household roster set directly) and assert the grant's `updateTime` is unchanged, with an
  other-key control that DOES pick it up — a predicate-only test stays green with the `return` gone.
