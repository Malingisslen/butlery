# cloud-functions-specialist — chapter: data-pipelines


### Storage triggers (storage/)
- **A Storage object NAME is PII** — `users/{uid}/…`, `feedback/{uid}/…` carry the uid, and a
  raw `ApiError` repeats the name. Log `bucket` + `errorCodeOf(err)`, never `name`/`err`. A 404
  on the `onObjectFinalized` head read means the owner deleted first: `info` + return. The
  trigger declares no `retry`, so return-vs-throw changes nothing for redelivery. A log-hygiene
  test must capture EVERY level it claims (a stub on `logger.error` alone cannot see an
  `info`/`warn` that leaks the name).

### TS↔Dart parity twins (canonical-pool-key.ts et al.)
- Case-insensitive triggers need per-letter classes, not `/i`. Module-scope
  `/g` regexes are stateful with `.test()`/`.exec()` in long-lived isolates.
  Shared word lists and cross-port VECTORS: compiled-in consts or one shared
  JSON fixture, pinned on BOTH sides, never a runtime load.
- **A golden parity fixture pins only the branches its vectors REACH.** "TS matches
  Dart" stays green with a TS branch deleted when no vector enters it, and the TS side
  is the authority. A new rule in `dishAnchor` (or any twin) owes one vector per branch
  in `pool_key_parity.json`, each probed by mutating a scratch COPY of the TS file
  against both fixtures (adjacency-break by a stop word, by a qualifier, by an
  empty OCR token).

### Telemetry callables (events/)
- **A counter a callable bumps from a client event is only as true as the set of events
  the client sends.** When a client change widens WHICH outcomes reach the callable
  (cache hits, assisted results, new channels, social pipelines), re-check every aggregate
  the handler writes against the new population, even if the CF lines are untouched.
  `site_configs.successCount`/`failureCount` feed `SiteConfig.isReliable` → the parser's
  quality bar, so only a live site parse may move them: gate in an exported pure predicate
  (`countsForSite`) and derive `success` from the validated `outcome`, never a second
  client flag.
- A Dart test pins `VALID_*` lists by regex `export const NAME\s*=\s*\[([^\]]*)\]` — no type
  annotation before `=`, no `]` inside the list.

### LLM quota wrappers (llm/guest-import-quota.ts)
- **A refunding quota wrapper keys the refund on SPEND, never on success.** Giving back
  a per-uid slot while keeping a SHARED counter turns every refusal inside the wrapper
  into a free burn of that shared counter; refunding everything on `success:false`
  turns a paid model call into a free one. `withGuestImportQuota`: a throw refunds the
  call, `success:false` refunds the call only at `estimatedCost == 0`. A daily refund
  checks the charge's own `dayKey`.
- **A refund that releases a SHARED-KEY resource is decided per KEY, never per call.**
  Concurrent calls on one client id share the slot and the shared count the opener
  charged, so the opener's refund must not release them while a sibling holds the id.
  `guest_quotas/{uid}.imports[id] = {open, day, spent}`: charge bumps `open`, refund
  drops it, success never does; the slot comes back only at `open == 0`, and the daily
  count only if no call on that id ever had `spent`. A re-add-on-success repair
  (`arrayUnion` back) is the wrong shape: it skips `GUEST_IMPORT_LIMIT` and never
  re-charges the shared count. Stage BOTH orderings with deferred handler gates.
- **A client string used as a MAP KEY is a field name**: the backend (emulator included)
  refuses `^__.*__$` with INVALID_ARGUMENT "field name '…' is reserved"; the Node SDK
  does not check it. An id regex that admits `_` must exclude that shape, or the write
  fails as an `internal` callable error.
- The shared `_fake-firestore.ts` records WRITES only. To assert what a transaction
  READ (e.g. a hot shared doc touched only on a new id), wrap the store in a `Proxy`
  whose `runTransaction` passes a `tx` with a recording `get`.

### LLM prompts & prompts-config
- Compiled-in prompt edits are INERT while a Firestore `system/prompts`
  override doc is live — ship a matching prod-doc update. A new prompt field
  must be OPTIONAL with per-field fallback (a required-keys set reverts every
  live override), and mirroring a config field means grepping every test
  fixture, or a stale one flips to fallback and passes vacuously.
- **A multi-line prompt template must never open a line with `*` or `//`.** The commit
  gate's `struck-doc-references` strike rule (`stripComments` in the plugin `_common.mjs`)
  treats any line matching `^\s*(?:\/\/\/?|\*)` as a comment, string literal or not, so a
  doc-reference strip from such a prompt line would reach no reviewer. Prompts use `- `
  bullets; flag a `* ` bullet in a template literal.
- **A skip for one input KIND must use the predicate the request builder uses to PICK that
  kind.** `buildContentParts` takes base64 when truthy, else the URL, so a skip keyed on
  `imageBase64 === undefined` let `imageBase64: ""`/`null` + `imageUrl` re-send the URL.
  Write `isUrl: !imageBase64`, and pin it end-to-end through `runOcrRecipeImage` (a test
  calling the helper with `isUrl: true` stays green with the wiring broken).
- **A merge-back under a cap fills only the FREE slots.** Sort-then-slice pushes out items
  already read and `dropped - added` misses them; skip the extra call when the cap is
  already full (`skipped_cap`). Every no-call skip gets its own outcome value, never the
  one a sent call uses, or a recovered/none ratio counts calls that never happened.

- **An input cap protects only the work done AFTER it.** `scrubPii`'s `EMAIL_REGEX` is quadratic
  on an unbroken run, so an array input checks its TOTAL raw size before the per-line scrub, not
  only count and line length. Code that checks a model answer is bounded by quotes x page: a
  `regex.test(line.slice(0, at))` per occurrence is quadratic, and a timeout after the model
  answered is a paid call the ledger never records. Cut a string AFTER scrubbing it, never before.
- **An "unplaced" count is kept in every reader of the same field**: a partly invalid line list
  counts in the quoted row as in the plain one, or a lost half reads as a whole answer.

### Ingredient sync, allergen data & admin exports/ETL (admin/ family)
- `admin/` scripts run `main()` at import — extract pure cores to test.
- **A hand-run script's delete/keep OVERLAP guard no-ops the WHOLE script in
  silence** (`reset-user-data.ts`); repairing it removes the header's only
  enforcement, so the durable barrier is a HUMAN step nothing can pre-satisfy: a
  typed `CONFIRMATION_PHRASE`, `!dryRun`-scoped, above the first `runPhases(`.
  Its Auth-wipe phase fires
  `onUserDeleted`, which writes into collections Phase 2 is concurrently deleting.
- **A run-time REPORT of "what no list decides" reads EVERY register the deleters
  use** (one erased by its OWN tier step — `pantry` — is in no list and fires on
  every account), never steers the run, and never says
  what an appearing name MEANS: trigger-owned rows come from ordinary app use.
- **Moving a collection to `COLLECTIONS_TO_KEEP` only half-decides it.** Its
  SUBCOLLECTIONS need a fail-closed allowlist, and a subcollection-level prune
  leaves PARENT-DOCUMENT FIELDS behind — measure them in the verification pass
  rather than promising them in a comment. A kept-collection existence probe
  (`.limit(1).get()`) reports "empty" for a collection whose parents hold only
  subcollections; `listDocuments()` answers, and bills one read per document. A
  `dryRun` flag on a helper that DELEGATES deletion is inert unless the helper
  reads it — delete it.
- **A source pin owes**: a grep-UNIQUE anchor; the guard's EFFECT, not its position
  (`process.exit(0|1)` INSIDE the gate); `//`-stripping, which stops NEITHER
  `&& false` NOR a `/* */` wrap; and the INVOKER, its literal DERIVED from the
  declaration, anchored `/^const NAME = "([^"]+)"/m` (`String.match` takes the
  FIRST hit — an unstripped `/** */` quoting it wins).
- **A "wipes all" claim needs TWO sources, never a number**: `firestore.rules`
  top-level `match` blocks (blind to server-only) UNION a `functions/src` scan
  resolving `Collections.X`, `(export )?const N = "…"` PER FILE (an IMPORTED name
  must stay unresolved), `collectionGroup(…)`, and doc paths in BOTH quote and
  backtick form. ONE anchor per branch, on a name only THAT branch finds and
  something writes; the mutant must COMPILE (TS6133 is not a red test).
  That scan collapses a `users/{uid}` subcollection only when `.collection("users").doc(…)`
  sits in the SAME chain: `userRef.collection("consent")` off a variable reads as a TOP-LEVEL
  collection and reddens `every collection this repo knows about is decided` — write such
  refs as one inline chain. The reset prune's `dailyDocRef` scan likewise needs a string
  LITERAL group; a named const is reported unresolved.
- **A skip register's reason is a MEASURED claim about EVERY writer** — it authorises
  retention, and rules are not evidence (the Admin SDK bypasses them): `system_events`
  read clean in two writers while a third wrote raw uids in a doc id and a field.
- Normalization parity must hold across every matching surface (sync stamp,
  server hold-gate, Dart client); list-split regexes stay in lockstep.
- **A new collection that holds even a HASHED uid owes a deletion leg, a probe leg and an Art. 15
  section** (`erasure-collection-coverage.test.ts` refuses a collection reached by none of
  deletion, a TTL or `UNREVIEWED`; `erasure-export-coverage.test.ts` maps every residue section to
  a step). The cheaper shape is often to keep identity OUT: a lock naming the RUN, not the admin
  (`ingredient_change_locks`), needs only an `UNREVIEWED` line. A probe leg on a hash cannot ride
  the uid-valued loop in `residual-probe-owner-keyed.ts`; it is its own `count()` leg.
- **GitHub's REST ref update has no compare-and-swap** (`PATCH /git/refs` takes only `force`).
  A bot that force-rebuilds a branch re-reads `main` AND the branch ref immediately before the
  PATCH and aborts on either moving; the residual window is named, not claimed closed. Errors from
  a token-bearing client carry method + path TEMPLATE + status only — a fetch error message or a
  401 body can echo the credential (`admin/github-app.ts`).
- **A bot-PR fake (`_fake-bot-repo.ts`) logs WRITES only**, so "makes no GitHub call" needs a
  counter on the reads (`getRefSha`/`getFile`/`findOpenPull`) too. A case named for a shared
  `readBotBranch` guard (foreign commits) must stage the guard's input: seed a commit on the
  branch with a non-App author and expect `foreign-commits` in that part's error.
- **An orphan-Storage KEEP-SET fails toward "orphan", so a hand-named source list is the
  defect.** Denormalised copies keep a replaced photo's URL alive: `shared_content`
  (`recipeImageUrl`, menu dish `imageUrls`), `recipe_suggestions.suggestion`, menu snapshots,
  `chat_groups.memberAvatarUrls`. Walk `db.listCollections()` recursively (sub-subcollections
  too) and enumerate parents with `listDocuments()` (a phantom `users/{uid}` has no doc but
  has subcollections), or pin a fail-closed allowlist against `firestore.rules` top-level
  `match` blocks with a reason per skipped collection.
- **A hand-run destructive sweep takes an operator-approved CAP and refuses the WHOLE run
  above it, before the first delete** (`assertWithinCap`, `--apply` needs `--max-delete`). Pin
  each delete with `ifGenerationMatch` and treat 404/412 as skipped; a MISSING generation must
  skip the object, never coerce to `""` — the SDK forwards any value `!== undefined` to the
  query string, so the pin's meaning then rests on the server, not on the code.
- Export/mining: verify FIELD PARITY against the writer. Best test is a
  PRIVACY WHITELIST — seed adversarial PII-shaped fields, assert the exported
  key set is EXACTLY allow-listed.

### Storage finalize triggers (storage/)
- **A post-erasure upload backstop decides on the PATH uid, never `metadata.uploadedBy`**
  (client-written). `storage/erased-owner-upload.ts`: gone = `accountExists` false
  (`auth/user-not-found`/`auth/invalid-uid`) OR `erasureUnderway(marker)` on
  `erasures_in_progress/{uid}` — reuse that helper, never re-derive staleness. A definite
  "gone" from either source wins over an error on the other; otherwise any error KEEPS the
  object (fail open). Runs before the byte download and before `rejectAndAudit`. Its
  `audit_logs` row carries `userIdHash` only and the uid segment of `resourceId` hashed —
  a raw uid written after erasure is residue nothing will erase.
- `handleFinalizedObject(obj, deps)` is the seam; `moderate-upload.integration.test.ts` runs
  without an Auth emulator, so its `users/` objects reach moderation through the fail-open
  branch, not the "live" one.
- **A `retry: true` trigger that deletes on a status TRANSITION must re-read the stored
  state before deleting once any path can reverse that transition** (`reopenReport` vs
  the evidence lifecycle), or a late delivery destroys what the reversal re-created.
- **A create-only copy (`ifGenerationMatch: 0`) followed by a second write is not
  idempotent if 412 means "skip the rest"**: on redelivery the 412 comes from YOUR OWN
  earlier copy, so the follow-up (`setMetadata` with the download token) never runs. On 412,
  read the destination and finish the job when it carries your marker (e.g. the same
  `reportId`); treat only a marker-less object as someone else's.
- **An action that a reviewer view gates must be bounded by what that view SHOWED.** A
  view that caps (count, bytes) or omits items while the action covers the whole set lets
  the action reach unseen items; record the shown set server-side (generations, not
  names) and act on that set only. Budget a base64 callable answer on ENCODED size (×4/3).
  A "saw everything" flag built with `Array.every` is TRUE on an empty set — require the
  set to be non-empty, or a case of only unviewable items unlocks the action.
- **I/O added AHEAD of a fail-open protective step inherits that step's fail-open duty.**
  `moderateUpload` declares no `retry` and the sweep walks only `quarantine/`, so a throw from
  a case-grouping read (`chooseReportId`) before `quarantine()` leaves an explicit image public
  for good: wrap it, fall back to a fresh id. A notice gated on a helper's boolean ("moved") is
  only as true as the branches that helper SWALLOWS: a caught `source.delete` failure that still
  returns true tells the owner "removed" about a visible image. Any copy that carries `reportId`
  is also re-filed by the sweep.
- **A NAME cannot tell a server object from a client one under a mirrored prefix.**
  `quarantine/users/{uid}/…` mirrors `users/{uid}/{allPaths=**}`, which a client may name
  anything, so no regex (anchored or not) separates a pointer from a quarantined image.
  Classify on server-only metadata (a quarantine copy always carries `reportId`), and test the
  classifier against the client-shaped name itself.
