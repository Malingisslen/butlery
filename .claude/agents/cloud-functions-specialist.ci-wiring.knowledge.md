# cloud-functions-specialist — chapter: ci-wiring

- **Prove endpoint config, never reason about it:** `npm run
  test:deploy-manifest` imports the ENTRY POINT (the only way the global call
  runs), pinning region, numeric `maxInstances` and the cascades'
  `concurrency === 1`. An unset v2 option is a sentinel OBJECT, not null
  (`== null` is FALSE) — check `typeof x === "number"`. Vacuity is in the
  `gcfv2` FILTER: guard the filtered COUNT per caller, keep presence AND value
  pins, and make a by-NAME pin fail rather than skip on a missing export.
- **No global option reaches EVERY export, and never TALLY endpoints.**
  `onUserDeleted` is gcfv1 (own `.region().runWith()`) and others pin their own
  region — grep `\.region(|region: "` and exclude every hit from an "every
  function" claim, rather than trusting a roster written here.
- **A new public `onRequest` export runs an owner's hostile document for any visitor** — cap
  every raw field's LENGTH before `new URL` or a `searchParams.delete` loop (quadratic), and size
  `memory` for `sharp` by DECODED bytes (16-bit, interlaced, progressive and EXIF-rotated files
  are held whole), plus the RSS of the whole `index.js`, never by pixels alone.
  Allow only jpeg/png/webp by `metadata().format` first: an SVG declares its own size and unpacks what it embeds.

### CI / test wiring / ops
- **A cross-language pinned literal has a POINTER on each side, and MOVING one
  half breaks the other's repair instruction** — the drift comment tells the
  next reader where the twin lives (`log-safe-conversation-id.test.ts` ⇄
  `test/unit/core/utils/log_sanitizer_test.dart`), so a suite split updates
  BOTH files in one commit, and a new hand-rolled suite carries its OWN
  `run`/`failed`/`check`/exit harness plus its `test:*` line or it runs
  nowhere. Never write how MANY places pin the value: the Dart side pins the
  same masked literal in more than one test.
- **A TTL field is INERT without a policy** — `fieldOverrides` `"ttl": true` +
  `firebase deploy --only firestore:indexes`. `--force` deletes every live
  override absent from the file; only `gcloud firestore fields ttls list`
  proves ACTIVE vs DECLARED.
- Post-deploy smoke: `firebase functions:list --json` + grep stable names.
  `deploy` exiting 0 does not prove callability; a run concluding `failure`
  does not prove the DEPLOY step failed.
- **An ops script's top-level `catch` that prints `err.message` re-leaks what the
  module excluded** — a batch `update` NOT_FOUND names the whole doc path
  (emulator: `no entity to update ... name: "<uid>_<date>"`), so a uid-keyed doc id
  lands in the Actions log. Convert every Firestore throw at its SITE (query AND
  `commit`) to a code-only error; a probe-only wrapper leaves the commit path raw.
- **A step whose `if:` names only a step OUTCOME is DEAD after a failure** —
  GitHub ANDs an implicit `success()`. Write `always() && (...)`.
- **A guard READING files outside `functions/src` is asleep unless the workflow
  `paths:` reach them** — derive the list from what the guard OPENS and assert
  it against BOTH the `push` and `pull_request` blocks; fixing one is the
  half-miss. A hand-rolled `paths:` parser fails CLOSED. Assert PER GUARD — a
  sibling scenario's derived assertion covers only ITS inputs — and reach the
  ORCHESTRATOR assembling the output, not just the helper directory.
  `assertGuardTriggersCoverItsDartInputs` takes lib/ paths only; a docs or
  `firestore.rules` input needs its own `paths:` entry and assertion. Two guards
  in two languages must never cite EACH OTHER for a case neither covers: a
  TEXT scan sees the token, the behavioural test sees named keys, and a rename
  escapes both — name the residual, never describe it as covered.
- **A source-scanning erasure guard counts READERS as writers.**
  `discoverUserSubcollectionWriters` (`account-deletion-cascade.test.ts`) flags any
  `.collection(users).doc(x).collection("y")` chain, and `reset-analytics-prune.test.ts`
  flags any `.collection("analytics").doc(<variable>)` outside `reviewedVariableChains`.
  A new export reader of an erased path reddens both: add the name to
  `COVERED_BY_OWN_STEP` (which seeds and runs the real deleter) and spell analytics parents
  as literals. Never reshape the chain so the regex misses it.
- **Count a probe's FAIL lines from a FILE, never a pipe**: once a failure message is
  large (an `assertEqual` over thousands of rows) a piped `ts-node` run came back
  truncated while the same run redirected to a file was complete. A no-uid-in-logs test
  patches `process.stdout/stderr.write`; patching `console.*` captured nothing from
  `firebase-functions/logger`.
- **Making a shared helper's `db` injectable as `db = getFirestore()` moves the call
  ABOVE its early return** — a default parameter is evaluated at entry, so every caller's
  no-op path now needs a Firebase app. A sibling suite driving that caller with no
  `initializeApp` (`send-notification.test.ts` → `deactivateStaleTokens([])`) dies
  `app/no-app` mid-run. Take `db?: Firestore` and resolve `db ?? getFirestore()` after the
  guard, and run EVERY suite that imports the helper's callers, not just the helper's own.
- A callable whose handler is not `async` lets the App Check guard's scan run on to the next `async` in the file, so a second `enforceAppCheck: true` before that point could hide the flag's removal; keep one callable per file or make the handler `async`.
- **A source pin slicing a `firestore.rules` match block must end where the BLOCK ends, never at
  its first `allow delete`** — helper `function`s (`changesOk`, `textOk`) are declared below the
  `allow` lines, so such a slice cannot see them and the pin is red on the committed rules. Prove
  each anchor sits inside the slice (`indexOf(anchor) < end`) before trusting a FAIL as drift.
  Prove such a pin bites WITHOUT touching the tree: `ts-node -r <preload>` that patches
  `fs.readFileSync` to serve a mutated scratch copy, run once on an UNMUTATED copy (must stay green)
  and once per mutant.
- **A "hand-run" `functions/scripts/*.js` is often WORKFLOW-run — gating it is a change to its
  callers too.** Grep `.github/workflows` for the script name before accepting a new required
  flag (`--project`) or a new `require("../lib/…")`: `lib/` is gitignored, so a workflow without
  `npm run build` fails MODULE_NOT_FOUND, and one without the flag fails REFUSED. A script whose
  `main().catch` prints only `err.code || err.name` swallows `requireProject`'s REFUSED reason.
  A "gate before init" source pin owes comment-stripped code, ORDER and the init ARGUMENT —
  `\brequireProject\b` anywhere in the text survives `initializeApp()` with no argument.
  A one-line `run: node … | tee` with no `shell:` runs under `bash -e`, no pipefail, so the
  script's refusal exits the step green.
- **A guard on how CI names a project must parse every spelling the CLI and actions accept** — `--project`, `-P`, `firebase use`, and action `projectId:`/`project_id:` inputs; a guard reading one spelling passes the others.
