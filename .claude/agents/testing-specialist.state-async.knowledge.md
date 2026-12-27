# testing-specialist — chapter: state-async

- **A CLEAR-ON-ENTRY call (`_beginMutation`, "reset the parked reason") pinned by a count on the
  SUCCESS path is graded against DELETION only, never against being MOVED below the early
  returns — and moving it is the historical defect, not deleting it.** Both mutants are
  identical from a happy-path fixture. The pin has to sit on a branch that `return false`s
  before reaching the collaborator; a sibling method in the same suite usually already has that
  case to copy. Same shape as the guard-POSITION rule above, wearing an error-reporting costume
  (BUT-1718).
- **A retry or refresh called from `initState` can notify a SHARED source synchronously, during
  build.** Pin it with the other listener already mounted underneath; a view pumped alone never
  sees it (BUT-2539).
- **A test asserting that a value SURVIVES a rebuild cannot tell "carried through" from "never
  rebuilt"** — the fixture REACHING the branch is a separate fact from the assertion
  DISCRIMINATING it. Pin the rebuild itself beside the carry (BUT-1971).
- **A disposal guard's RATIONALE COMMENT names a reaching path, and that is a measured claim about
  WHOSE continuation resumes — trace it, because one comment text pasted into sibling leaves is
  right in some and wrong in others.** "The owning ViewModel resumes after an `await` and touches
  this object" holds where the VM awaits a SERVICE and then touches the leaf; it is FALSE where the
  VM merely delegates (`return await _manager.foo(...)`, nothing after the await) — there the
  leaf's OWN async body is what resumes, typically in its `finally`. Same grep settles the method
  ENUMERATION such a comment carries: a method that reaches no `notifyListeners` on any path cannot
  reach the guard, so listing it is over-claiming. Strike both, never reword (BUT-1641).
- **A synchronous post-dispose call is an ADEQUATE pin for `if (_isDisposed) return` and pins
  nothing about REACHABILITY.** The guard has no await and `dispose()` sets the flag before
  `super.dispose()`, so no interleaving exists for an async test to expose — settle it
  analytically, not with a probe. What is still owed is one Completer test per leaf that OWNS the
  await, driving the real async method disposed mid-flight: it is the only thing that pins which
  method actually reaches the guard, and it is what catches an over-enumerated comment (BUT-1641).
- **An optimistic-publish ROLLBACK is pinned only for the field the refusal test reads.** Every
  OTHER restored field is deletable-green whenever the fixture's collateral collection is EMPTY.
  Grade FIELD BY FIELD, seed each collateral collection NON-EMPTY and DIFFERENT from what the
  operation would leave, and check the RETRY-after-failure path — a lost re-armed snapshot is
  permanent data loss the failure test cannot see. A `finally` release is pinned only
  incidentally (BUT-1975/1965).
- **Once every write RELEASES the shared publish guard at publish (before awaiting the save), the
  guard is true only inside synchronous code and NO single-threaded test can observe it** — so a
  `guarded:`/single-flight flag on such a path is unobservable, and every "a pending X does not
  refuse Y" test naming it has an empty kill set: flipping the flag alone stays green, and so does
  reverting that path's optimistic publish. Grade such a test by asking which SINGLE mutant reddens
  it; when the answer is "only a two-part mutant", strike the test and its regression comment rather
  than repointing its stub, and check the surviving pin is the one that observes state while the save
  is PENDING (BUT-1988).
- **"This `notifyListeners()` is redundant" is a claim about which SURVIVING notify carries the
  flag's TRUE state to a `context.watch` listener, and it is settled by a LISTENER RECORDER, not by
  reasoning.** Record the flag's value at every notification and assert the sequence
  (`contains(true)` plus `last isFalse`); a state-only assertion after the fact is green even when
  no listener was ever told. The removal is safe when a notify fires inside the same synchronous run
  with the flag still up — typically the optimistic publish (BUT-1987).
- **An OPTIMISTIC publish is pinned only where a test observes state while the write is still
  PENDING — count the `Completer`s, one per COPY of the publish, not one per method.**
  `grep -n "Completer\|unawaited"` on the suite is the whole check. Ask FIRST whether the publish
  is optimistic at all.
- **A cleanup that DELETES a pair of unsafe delegates and deliberately KEEPS one twin leaves the
  KEPT twin unpinned** — the survivor gets a rationale sentence instead of a test. Close it with
  a PAIR (failure fallback + persisted passthrough); the fallback assertion alone is satisfied by
  an "always empty" mutant (BUT-1948).
- **The silent-return→throw rewrite seen from the other end**: putting `await expectLater(call,
  throwsA(...))` ABOVE a surviving "nothing was written" assertion makes that assertion
  UNREACHABLE when the throw is missing, so it no longer carries the missing-guard mutant. What it
  still kills is the ORDERING mutant (write, THEN throw) — the only sentence a comment may claim.
  Grade matcher discrimination from the TYPE LATTICE (`PermissionDeniedException implements
  Exception` vs `StateError` an `Error`), and attribute a denial to ONE conjunct (BUT-1962).
- **Grade a read-side guard against EVERY WRITER in the file — and the sentence "every save site
  guards on null" IS the finding.** The unguarded site is reliably the one that DERIVES its
  payload instead of mutating the loaded one, and a null fallback there can retarget the write to
  the WRONG week. **Refuse the aggregate probe the fix round offers back**: "neutralising every
  guard reddens exactly N" ranges over the SET and cannot see a per-site gap — mutate one site at a
  time (BUT-1939).
- **A write that must survive the screen's teardown moves to a view model that teardown disposes, and the repo's own `if (isDisposed) return` rule becomes the mutant.** A context-gone test on the old handler does not follow the code: re-home it as a `Completer`-gated call, `dispose()` before completing, the persisted result asserted null first as the premise, then present after (BUT-950). A per-record fold into a stored notice needs two records in the fixture, one non-default `provisional`.
**Structural vacuity:**
- **An auth-gated `executeServiceOperation` wrapper hollows a raw-mock suite in BOTH directions.**
  `_isAuthenticated()` calls `ServiceLocator.get<AuthRepository>()`, which THROWS in a file with no
  DI harness, so the method returns `defaultValue` having never touched the repository, and
  `safeExecute` catches EVERYTHING so no `throwsA` test can pass while the wrapper is there.
  REMOVING it is a free analytic non-vacuity proof for any fail-loud fix. **The remedy is a HARNESS,
  not a redesign** — `setupUnitWithProductionLocator()` + a `FakeAuthRepository` auth state; the
  proof it worked is any arm asserting the SUCCESS value (BUT-1928).
- **The same swallow falsifies ORDERING-SAFETY comments two files away** — "do A before B, so if A
  fails B never runs" is FALSE whenever A wraps its write in `executeServiceOperation`. Grade every
  "if X fails, Y stays unwritten" sentence by opening X's method and asking whether anything can
  propagate out of it; usually only a guard that throws ABOVE the wrapper does (BUT-1928).
- **An ORDERING fix (resolve A before B) is mutation-dead whenever the suite INJECTS A** — the
  testable constructor param resolves A synchronously, hiding a reverted fire-and-forget order
  (BUT-1838).
- **A process-memory guard set (`_cancelledInFlight`-style) is consulted by only ONE branch of its
  reader, and the fixture's entity type decides whether that branch runs.** Here only the
  cook-snap group path of `dropIfBare` reads the set; every `recipe`-typed fixture deletes via
  `markCompleted` regardless, so a `.clear()` in the pass-start sweep is deletable-green until a
  cook-snap row is cancelled mid-upload, never finishes, and a pass is expected to drop it. Grade
  the clear/remove sites by which fixture type reaches the read (BUT-2294 PR 5c).
- **Changing a status assertion to `row == null` is the intended contract change only when the
  SAME suite keeps a `status == 'cancelled'` case for each reason a row must survive** (address in
  Storage, mid-upload, live album sibling). Check those three survive before agreeing the
  mass-edit is not weakening (BUT-2294 PR 5c).
### Disposal & lifecycle guard idioms (BaseViewModel family)
- `BaseViewModel` already guards disposal twice — only test a subclass's OWN guard when it protects an
  observable effect no base guard blocks.
- Two quadrants: delegate disposed BY this VM → `returnsNormally`+`notified==0`; delegate is a SHARED
  SERVICE outliving the VM → `returnsNormally` is VACUOUS, assert the service's error SURVIVES
  disposal.
- A class with both local `_isDisposed` and inherited `isDisposed` must use the SAME flag its own
  callbacks use. `executeAsync` RETHROWS on failure — prove via a caller retrying only on THROW.
- `dispose()` clearing DATA (not just controllers) opens a use-after-dispose window — dispose
  mid-operation, assert the write still carries user data.
- A "disposes its children" test asserting only `returnsNormally` is vacuous — materialize the child,
  assert it's dead after (`addListener`→`throwsFlutterError`).
- A suite whose every stubbed stream is already COMPLETING pins no cancellation — use a
  `StreamController`, assert `hasListener` true-before/false-after.
- **A stubbed `stateStream` must REPLAY like the service's real one.** A service exposing a
  seeded `BehaviorSubject` delivers its current value to every new listener one microtask
  after `listen()` — i.e. while a constructor's own `executeNamedOperation('init')` is still
  in `_activeOperations`. A handler that re-runs that op then hits the duplicate-op
  `StateError`, which the caller's `catch` turns into a user error. A plain `StreamController`
  or `Stream.empty()` stub never replays, so the collision is invisible; read the service's
  `stateStream` getter and stub `BehaviorSubject.seeded(<its seed>)` (BUT-2189).
- A throw-on-disposed guard inside a shared builder is safe only at callers that catch —
  `notifyListeners()` post-dispose is DEBUG-ONLY, so never conclude "unreachable" from a debug-mode
  trace. **The MIRROR is the commoner comment defect: only the WRITE side asserts.**
  `TextEditingController.text` resolves to `ValueNotifier.value`, a bare field read with no
  `debugAssertNotDisposed`, so "reads the controller on a disposed State → an assertion in debug" is
  false — the read is silent and the real harm is the work that follows. Grade a disposal comment by
  which MEMBER it names (BUT-1831).
- A `manager.dispose()` fix's wiring half ships untested — delete the OWNER's `dispose()` line as a
  probe. The flip is the returned future THROWING instead of resolving null.
- A `Completer` whose `.future` is never awaited is dead plumbing — grep for `.future`. A polling loop
  returning a cached `_lastResult` drops the second caller's work.
- Any concurrency fix needs the second caller actually LAUNCHED (warm-up, gate on a `Completer`,
  launch B, settle) — assert `same(inFlight, queued)`, `queued==null` post-dispose, and exactly ONE
  persisted id from the overlapping pair. **The concurrency VACUITY carrier is LAST-WRITER-WINS**: two
  in-flight edits whose trailing arms both write one field resolve in CREATION order, so a test
  asserting the final value is answered by the ordering and not by the guard it names. The
  discriminating shape lets the NEWER edit finish first (BUT-1971).

- A new error/message seam is only as good as its READERS — a caller that awaits then shows success
  unconditionally means the message is never shown or cleared.
- Enumerate optimistic-rollback siblings by SHAPE (catch blocks restoring local state, `return
  false`), not the ticket's wording.
- When a data-loss ticket ships root cause + safety gate, the gate gets tests and the root cause gets
  none — grep the root-cause CLASS across `test/`. The third untested layer is usually the VIEW's
  outcome→message branch: assert the INVARIANT, be CHANNEL-AGNOSTIC.
- A "reads live state, not the cache" contract is only tested if the fixture makes the two DIFFER.
- **A brief's "sets the error" can describe a path production does not have** — read the VM method's every `return` before stubbing: `MenuVotingViewModel.settle` returns the service's `false` without `setError`, so the snackbar's generic fallback is what the user sees. Pin the return and the order of collaborator calls; do not assert an error the VM never writes (BUT-2118).
- **A listener or re-check pin needs the instrument that observes it.** A write AFTER dispose is green with the listener leaked (the handler returns on `!mounted`), so count `addListener`/`removeListener` through a wrapping `Listenable` (1 mounted, 0 gone). A re-check pin needs the in-flight read to return its PRE-write answer (take `super.read()` first, then hold on a `Completer`), else the held read sees the write itself and the re-check is never the only route; assert the hold was entered as a premise (BUT-950).
- **A dirty-flag sentinel (`_xEdited` -> pass value vs `Untouched`) owes the SET-site leg, not only the clear and default legs.** Tests for "untouched passes the sentinel", "reset clears it" and "removal passes null" are all satisfied by a mutant that deletes the flag's `= true` in the upload/pick path, so the chosen value is silently never saved. The pin is pick/upload then save, asserting the VALUE reaches the service (BUT-2294 PR 11).
- A "replace in the same step" claim needs a FAILURE-leg test: make the new insert throw and assert the old row and its file survive. A success-only test stays green when the cancel moves outside the transaction. (BUT-2294 PR 12, Info)
- **State remembered "when the action is applied" is lost on the paths where there is nothing to apply.** Test the remembered effect with a fixture needing zero changes, not only one where apply runs (BUT-2628, "utan nötter" on a nut-free week).
- **A new collaborator call on an existing path reddens mocktail suites that never stubbed it** (`Null is not a subtype of Future<T?>`): grep the suites that drive the caller through a mock of that collaborator (BUT-2628, `parsePrompt` in the swap).
- **Inside `testWidgets`, awaiting `StreamSubscription.cancel()` can hang the chain** (the SDK's ready-made future lives outside the fake zone): reach the state without subscribing, and pump once before pumping past a timeout. A stub's `Future.value()` built in `setUp` hangs the same way: build it inside the stubbed call. A never-listened single-subscription controller also hangs `tearDown` on `close()`.

- **A per-id accumulator that folds two answers must be tested on each side-effect FLAG, in
  both orders.** Folding the merged recipe can look right while a flag from the earlier answer
  is overwritten by the later one (replace then merge lost "delete the stored text", BUT-2552).
  Assert the side-effect call, not only the written fields.

- **A "cancel aborts the request" test needs a `BaseClient` that answers only when `(request as http.Abortable).abortTrigger` completes**, asserted not aborted BEFORE the cancel and aborted after; send it through `PinnedHttpClient(inner:)` so the production wrapper is in the path (BUT-2484).
- **A device list keyed by account reads EMPTY under the default `AutoSaveManager.defaultOwnerIdProvider`** (it answers nobody), so "nothing waiting, nothing fetched" passes vacuously. Set the provider (or inject `currentUserId`) and restore it (BUT-2484).
- **A facade VM's "forwards to X" test proves nothing about the screen.** Grep which members the view reads, inject REAL view models for those and assert on what they show; a `verify` on a mocked sibling VM stays green when the page draws from another one (BUT-2679).
- "Nothing happened" from a sync/service that catches and logs is often the HARNESS throwing inside it: a mocked `ensureReady` leaves `tz.local` unset (initialise it in the test), and `when()` on a concrete mixin method (`OwnRecipesOnly.libraryRecipeById`) is no stub (BUT-2488).
- **A cancel on sign-out is masked by the run's own user-id check** — a test that only signs out stays green with `cancel()` deleted. Sign out and in again as the SAME account while the page is held (BUT-2707).

### In-memory facts beside a persisted draft (BUT-2488)
- A fact that makes a dish on screen safe for the wish but lives only in memory (swaps) needs a
  RESTORE test: the draft keeps recipe ids, and the restore filters by the household, not by the
  week's wish. Use a person who tracks nothing, or the household filter drops the dish and hides it.
- **A matcher with an optional discriminator ("which part answers for which row") needs the fixture
  where list order would pick the WRONG row** (the ticked one standing first), once per call site that
  passes the argument: dropping `neededParts` from either write in `MenuShoppingListWriter` takes a
  food's open row off only in that order (BUT-2545).
- **A `HemViewModel` fixture without `replaceDish` never reads the suggestion pool while a dish is on the card**, so a test that strikes or moves tonight's dinner sees no suggestion, unlike the app. Pass `replaceDish` (BUT-2761).
