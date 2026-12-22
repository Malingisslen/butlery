/**
 * BUT-1386 — `verifySignupAge` DI-core tests.
 *
 * Exercises the contract of `runVerifySignupAgeWithDeps(deps, uid, birthYear, mode)`
 * and the `enforceIpAuditCap(db, ip)` FinOps guard against hand-rolled fake
 * `admin` surfaces (mirrors `request-account-deletion.test.ts` — no emulator,
 * no real Firebase). Each case asserts side effects on injected fakes.
 *
 * Behaviour covered:
 *   1. ≥15 admitted — compliant:true, ageCompliant claim set (existing claims
 *      preserved), birthYear merged into BOTH user paths, exactly ONE
 *      `consent_age_verification` audit row with hashed uid + decade, no raw
 *      birthYear in the row.
 *   2. Idempotent retry — pre-set ageCompliant claim re-ensures the artifacts
 *      (BUT-1435): claim NOT re-set, birthYear re-merged into both paths, and
 *      exactly ONE consent audit row (deterministic id → no duplicate).
 *   3. <15 rejected — compliant:false, auth.deleteUser called, ONE
 *      `age_verification_rejected` row with NO uid / userIdHash / birthYear,
 *      and NO claim set.
 *   4. <15 + deleteUser throws — function rethrows (never returns compliant).
 *   5. enforceIpAuditCap — under cap increments; at/over cap throws
 *      resource-exhausted; a transaction error fails closed (throws).
 *   6. BUT-920 guest mode — the same artefacts and the same under-15 deletion,
 *      and no claim write on a first call or a retry.
 *
 * Run: npx ts-node src/__tests__/verify-signup-age.test.ts
 */

import { Firestore } from "firebase-admin/firestore";
import { Auth } from "firebase-admin/auth";
import { getApps, initializeApp } from "firebase-admin/app";
import * as fs from "fs";
import * as path from "path";
import { createHash } from "crypto";
if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-verify-signup-age" });
}

// eslint-disable-next-line @typescript-eslint/no-require-imports
const {
  runVerifySignupAgeWithDeps,
  enforceIpAuditCap,
  MIN_AGE_YEARS,
} = require("../account/verify-signup-age");

/** SHA-256 12-char hex prefix — must match `shared/hash-uid.ts`. */
function expectedHashUid(uid: string): string {
  return createHash("sha256").update(uid).digest("hex").substring(0, 12);
}

interface AuditRow {
  operation: string;
  userIdHash?: string;
  isAgeCompliant?: boolean;
  birthDecade?: string;
  birthYear?: number;
  reason?: string;
  basis?: string;
  timestamp?: unknown;
  [key: string]: unknown;
}

interface MergeWrite {
  path: string;
  data: Record<string, unknown>;
  merge: boolean;
}

interface FakeDbState {
  auditRows: AuditRow[];
  setWrites: MergeWrite[];
  /** Doc ids of audit rows written with set(), when a case records them. */
  auditIds?: string[];
  /** Stored documents by path; a merge-set merges into them. */
  docs?: Record<string, Record<string, unknown>>;
  /** Documents that land just before a transaction starts: another call
   *  writing between this call's first read and its transaction. */
  landBeforeTransaction?: Record<string, Record<string, unknown>>;
}

/** Minimal Firestore fake recording `add` to audit_logs and `doc().set()`
 *  merge writes — enough to assert the function's documented side effects.
 *  A transaction runs its handler once against the same store. */
function makeFakeDb(state: FakeDbState): Firestore {
  const docs = (state.docs ??= {});
  function record(path: string, data: Record<string, unknown>, merge: boolean): void {
    state.setWrites.push({ path, data, merge });
    docs[path] = merge ? { ...(docs[path] ?? {}), ...data } : { ...data };
  }
  function makeDocRef(path: string): unknown {
    return {
      path,
      async get() {
        const data = docs[path];
        return { exists: data !== undefined, data: () => data };
      },
      async set(data: Record<string, unknown>, opts?: { merge?: boolean }) {
        record(path, data, opts?.merge === true);
      },
    };
  }
  return {
    async runTransaction<T>(
      handler: (tx: unknown) => Promise<T>,
    ): Promise<T> {
      Object.assign(docs, state.landBeforeTransaction ?? {});
      return handler({
        get: (ref: { get: () => Promise<unknown> }) => ref.get(),
        set: (
          ref: { path: string },
          data: Record<string, unknown>,
          opts?: { merge?: boolean },
        ) => record(ref.path, data, opts?.merge === true),
      });
    },
    collection(name: string) {
      return {
        // Rejection audit uses add() (non-dedup, auto-id).
        async add(data: AuditRow) {
          if (name === "audit_logs") state.auditRows.push(data);
          return { id: `synthetic-${state.auditRows.length}` };
        },
        // BUT-1435: the consent audit now uses a deterministic doc id + set().
        doc(id: string) {
          return {
            async set(data: AuditRow, _opts?: { merge?: boolean }) {
              if (name === "audit_logs") {
                state.auditRows.push(data);
                state.auditIds?.push(id);
              }
            },
          };
        },
      };
    },
    doc(path: string) {
      return makeDocRef(path);
    },
  } as unknown as Firestore;
}

interface FakeAuthState {
  /** Claims returned by getUser — simulates an already-verified retry. */
  existingClaims: Record<string, unknown> | undefined;
  /** Captured argument of setCustomUserClaims, null until called. */
  setClaimsArg: Record<string, unknown> | null;
  setClaimsCallCount: number;
  deleteUserUid: string | null;
  deleteUserCallCount: number;
  throwOnDelete: boolean;
}

function makeFakeAuth(state: FakeAuthState): Auth {
  return {
    async getUser(_uid: string) {
      return { customClaims: state.existingClaims };
    },
    async setCustomUserClaims(_uid: string, claims: Record<string, unknown>) {
      state.setClaimsCallCount++;
      state.setClaimsArg = claims;
    },
    async deleteUser(uid: string) {
      state.deleteUserCallCount++;
      state.deleteUserUid = uid;
      if (state.throwOnDelete) {
        throw new Error("auth/user-not-found");
      }
    },
  } as unknown as Auth;
}

function freshAuthState(
  existingClaims?: Record<string, unknown>,
): FakeAuthState {
  return {
    existingClaims,
    setClaimsArg: null,
    setClaimsCallCount: 0,
    deleteUserUid: null,
    deleteUserCallCount: 0,
    throwOnDelete: false,
  };
}

interface TestCase {
  name: string;
  fn: () => Promise<void>;
}

const tests: TestCase[] = [];
function test(name: string, fn: () => Promise<void>): void {
  tests.push({ name, fn });
}

function assert(cond: boolean, msg: string): void {
  if (!cond) throw new Error(msg);
}

const CURRENT_YEAR = new Date().getFullYear();

/**
 * Case 1 — an adult (and exactly-15) caller is admitted: the claim is set
 * with existing claims preserved, birthYear is merged into both read paths,
 * and exactly one consent-category audit row records the derived facts only.
 */
test("≥15 admitted: claim set (preserving existing), dual birthYear merge, one consent audit row", async () => {
  for (const birthYear of [CURRENT_YEAR - MIN_AGE_YEARS, 1990]) {
    const dbState: FakeDbState = { auditRows: [], setWrites: [] };
    const authState = freshAuthState({ premium: true }); // pre-existing claim
    const uid = "uid-adult";

    const result = await runVerifySignupAgeWithDeps(
      { db: makeFakeDb(dbState), auth: makeFakeAuth(authState) },
      uid,
      birthYear,
      { guest: false },
    );

    assert(result.compliant === true, `expected compliant:true for birthYear ${birthYear}`);

    // Claim set exactly once, preserving the pre-existing `premium` claim.
    assert(authState.setClaimsCallCount === 1, "setCustomUserClaims should be called once");
    assert(authState.setClaimsArg?.ageCompliant === true, "ageCompliant must be true in claims");
    assert(authState.setClaimsArg?.premium === true, "existing claims must be preserved (spread)");
    assert(authState.deleteUserCallCount === 0, "admitted user must NOT be deleted");

    // birthYear merged into BOTH user paths.
    const merges = dbState.setWrites.filter((w) => w.merge && w.data.birthYear === birthYear);
    const paths = merges.map((w) => w.path);
    assert(paths.includes(`users/${uid}`), `users/${uid} birthYear merge missing`);
    assert(
      paths.includes(`users/${uid}/settings/preferences`),
      "settings/preferences birthYear merge missing",
    );
    assert(merges.every((w) => w.merge === true), "birthYear writes must use { merge: true }");

    // Exactly one consent audit row, derived-facts-only.
    assert(dbState.auditRows.length === 1, `expected 1 audit row, got ${dbState.auditRows.length}`);
    const row = dbState.auditRows[0];
    assert(
      row.operation === "consent_age_verification",
      "operation must be consent_age_verification (drives 730-day retention)",
    );
    assert(row.isAgeCompliant === true, "isAgeCompliant must be true");
    assert(typeof row.birthDecade === "string", "birthDecade must be a string");
    assert(row.userIdHash === expectedHashUid(uid), "userIdHash must be the hashed uid");
    assert(
      !("birthYear" in row),
      "audit row must NOT carry a raw birthYear (data minimisation)",
    );
  }
});

/**
 * Case 2 — a retry whose token already carries ageCompliant:true RE-ENSURES the
 * compliance artifacts idempotently (BUT-1435): it must NOT re-set the claim,
 * but it MUST (re)write birthYear into both paths and (re)write exactly ONE
 * consent audit row — so a partial-failure retry (claim set, artifacts missing)
 * converges. The deterministic-id audit + merge-set birthYear make this safe to
 * repeat with no duplicates.
 */
test("idempotent retry: re-ensures birthYear + one consent row, does NOT re-set claim", async () => {
  const dbState: FakeDbState = { auditRows: [], setWrites: [] };
  const authState = freshAuthState({ ageCompliant: true });
  const uid = "uid-retry";

  const result = await runVerifySignupAgeWithDeps(
    { db: makeFakeDb(dbState), auth: makeFakeAuth(authState) },
    uid,
    1990,
    { guest: false },
  );

  assert(result.compliant === true, "retry of a compliant user must still return compliant:true");
  assert(authState.setClaimsCallCount === 0, "must NOT re-set claims on idempotent retry");
  assert(authState.deleteUserCallCount === 0, "must NOT delete a compliant user");

  // birthYear re-merged into BOTH read paths (recovers a partial-failure retry).
  const merges = dbState.setWrites.filter((w) => w.merge && w.data.birthYear === 1990);
  const paths = merges.map((w) => w.path);
  assert(paths.includes(`users/${uid}`), "retry must re-merge birthYear into users/{uid}");
  assert(
    paths.includes(`users/${uid}/settings/preferences`),
    "retry must re-merge birthYear into settings/preferences",
  );

  // Exactly ONE consent row (deterministic id → no duplicate on retry).
  assert(
    dbState.auditRows.length === 1,
    `retry must write exactly one consent row, got ${dbState.auditRows.length}`,
  );
  assert(
    dbState.auditRows[0].operation === "consent_age_verification",
    "the re-ensured row must be the consent audit",
  );
  assert(
    !("birthYear" in dbState.auditRows[0]),
    "consent row must still carry no raw birthYear",
  );
});

/**
 * BUT-674 — a compliant ADULT gets `isMinor:false` on BOTH
 * `users/{uid}` (rules-read, DM gate) and `users/{uid}/settings/preferences`
 * (client hydrates its UserProfile from this private doc).
 */
test("BUT-674 compliant adult: both docs get isMinor:false", async () => {
  for (const birthYear of [1990, CURRENT_YEAR - 19]) {
    const dbState: FakeDbState = { auditRows: [], setWrites: [] };
    const authState = freshAuthState(undefined);
    const uid = "uid-adult-674";

    const result = await runVerifySignupAgeWithDeps(
      { db: makeFakeDb(dbState), auth: makeFakeAuth(authState) },
      uid,
      birthYear,
      { guest: false },
    );

    assert(result.compliant === true, `expected compliant:true for birthYear ${birthYear}`);
    // BUT-1454: the response threads isMinor back to the onboarding client.
    assert(result.isMinor === false, `adult response must carry isMinor:false (birthYear ${birthYear})`);

    const userWrite = dbState.setWrites.find((w) => w.path === `users/${uid}`);
    assert(userWrite !== undefined, `users/${uid} write missing for birthYear ${birthYear}`);
    assert(userWrite!.data.isMinor === false, `adult must get isMinor:false on users/{uid} (birthYear ${birthYear})`);

    const prefsWrite = dbState.setWrites.find(
      (w) => w.path === `users/${uid}/settings/preferences`,
    );
    assert(prefsWrite !== undefined, `settings/preferences write missing for birthYear ${birthYear}`);
    assert(
      prefsWrite!.data.isMinor === false,
      `adult must get isMinor:false on settings/preferences (birthYear ${birthYear})`,
    );

    assert(
      dbState.setWrites.every((w) => !("isSearchable" in w.data)),
      `no CF write may carry isSearchable for an adult (birthYear ${birthYear})`,
    );
  }
});

/**
 * BUT-674 — a compliant MINOR gets `isMinor:true` on BOTH
 * `users/{uid}` (read by firestore.rules to gate 1:1 DMs) and
 * `users/{uid}/settings/preferences` (client hydrates its UserProfile from this
 * private doc, so this is how the app learns it's a minor account for analytics
 * minimization).
 */
test("BUT-674 compliant minor: both docs get isMinor:true and no profile is created", async () => {
  for (const age of [15, 16, 17, 18]) {
    const dbState: FakeDbState = { auditRows: [], setWrites: [] };
    const authState = freshAuthState(undefined);
    const uid = "uid-minor-674";

    const result = await runVerifySignupAgeWithDeps(
      { db: makeFakeDb(dbState), auth: makeFakeAuth(authState) },
      uid,
      CURRENT_YEAR - age,
      { guest: false },
    );

    assert(result.compliant === true, `age ${age} must be compliant (≥15)`);
    // BUT-1454: the response threads isMinor:true so onboarding can suppress search.
    assert(result.isMinor === true, `age ${age} response must carry isMinor:true`);
    assert(authState.deleteUserCallCount === 0, `age ${age} is compliant — must not be deleted`);

    const userWrite = dbState.setWrites.find((w) => w.path === `users/${uid}`);
    assert(userWrite !== undefined, `users/${uid} write missing for age ${age}`);
    assert(userWrite!.data.isMinor === true, `age ${age} must get isMinor:true on users/{uid}`);

    const prefsWrite = dbState.setWrites.find(
      (w) => w.path === `users/${uid}/settings/preferences`,
    );
    assert(prefsWrite !== undefined, `settings/preferences write missing for age ${age}`);
    assert(
      prefsWrite!.data.isMinor === true,
      `age ${age} must get isMinor:true on settings/preferences (client hydrates minor status from here)`,
    );

    // BUT-2600: with no profile yet, none may be made from a bare flag.
    assert(
      dbState.setWrites.every((w) => !("isSearchable" in w.data)),
      `no profile may be written when none exists, age ${age}`,
    );
  }
});

/**
 * BUT-674 — an idempotent retry for a MINOR (claim already ageCompliant:true)
 * still re-writes isMinor:true into BOTH docs without crashing, and never writes
 * isSearchable. Re-writing the same server-authoritative value on retry is
 * harmless (merge-set, same value) so a partial-failure retry converges.
 */
test("BUT-674 idempotent retry for minor: still writes isMinor:true to both docs, no isSearchable, no crash", async () => {
  const dbState: FakeDbState = { auditRows: [], setWrites: [] };
  const authState = freshAuthState({ ageCompliant: true }); // retry — claim pre-set
  const uid = "uid-minor-retry-674";

  const result = await runVerifySignupAgeWithDeps(
    { db: makeFakeDb(dbState), auth: makeFakeAuth(authState) },
    uid,
    CURRENT_YEAR - 16, // 16-year-old
    { guest: false },
  );

  assert(result.compliant === true, "retry of a compliant minor must return compliant:true");
  assert(result.isMinor === true, "retry response for a minor must carry isMinor:true");
  assert(authState.setClaimsCallCount === 0, "retry must NOT re-set the claim");

  const userWrite = dbState.setWrites.find((w) => w.path === `users/${uid}`);
  assert(userWrite !== undefined, `retry must still write users/${uid}`);
  assert(userWrite!.data.isMinor === true, "retry must re-write isMinor:true on users/{uid}");
  assert(userWrite!.merge === true, "the users/{uid} write must use { merge: true }");

  const prefsWrite = dbState.setWrites.find(
    (w) => w.path === `users/${uid}/settings/preferences`,
  );
  assert(prefsWrite !== undefined, "retry must still write settings/preferences");
  assert(prefsWrite!.data.isMinor === true, "retry must re-write isMinor:true on settings/preferences");
  assert(prefsWrite!.merge === true, "the settings/preferences write must use { merge: true }");

  // No isSearchable resurfaces on retry either.
  assert(
    dbState.setWrites.every((w) => !("isSearchable" in w.data)),
    "retry must not write isSearchable anywhere",
  );
});

/**
 * Case 3 — a minor is rejected: account deleted, no claim set, and the
 * rejection audit row is deliberately non-identifying (no uid / userIdHash /
 * birthYear — Legal: never link an identity to being under 15).
 */
test("<15 rejected: deleteUser called, no claim, non-identifying rejection audit row", async () => {
  const dbState: FakeDbState = { auditRows: [], setWrites: [] };
  const authState = freshAuthState(undefined);
  const uid = "uid-minor";

  const result = await runVerifySignupAgeWithDeps(
    { db: makeFakeDb(dbState), auth: makeFakeAuth(authState) },
    uid,
    CURRENT_YEAR - (MIN_AGE_YEARS - 1), // 14 years old
    { guest: false },
  );

  assert(result.compliant === false, "under-15 must return compliant:false");
  assert(result.isMinor === false, "rejected (deleted) path must report isMinor:false");
  assert(authState.deleteUserCallCount === 1, "under-15 must trigger auth.deleteUser");
  assert(authState.deleteUserUid === uid, "deleteUser must target the caller's uid");
  assert(authState.setClaimsCallCount === 0, "rejected minor must NOT get any custom claim");
  assert(dbState.setWrites.length === 0, "rejected minor must NOT have birthYear written anywhere");

  assert(dbState.auditRows.length === 1, `expected 1 rejection row, got ${dbState.auditRows.length}`);
  const row = dbState.auditRows[0];
  assert(
    row.operation === "age_verification_rejected",
    "operation must be age_verification_rejected",
  );
  // The whole point: the row must not be linkable to a person.
  assert(!("userIdHash" in row), "rejection row must NOT carry userIdHash");
  assert(!("uid" in row), "rejection row must NOT carry uid");
  assert(!("birthYear" in row), "rejection row must NOT carry birthYear");
  assert(!("birthDecade" in row), "rejection row must NOT carry birthDecade");
});

/**
 * Case 4 — if deleting the just-created minor account fails, the function must
 * rethrow so the client cannot proceed as admitted. It must never return a
 * compliant result on this path.
 */
test("<15 + deleteUser throws: function rethrows, never returns compliant", async () => {
  const dbState: FakeDbState = { auditRows: [], setWrites: [] };
  const authState = freshAuthState(undefined);
  authState.throwOnDelete = true;

  let threw = false;
  let returned: unknown = undefined;
  try {
    returned = await runVerifySignupAgeWithDeps(
      { db: makeFakeDb(dbState), auth: makeFakeAuth(authState) },
      "uid-minor-2",
      CURRENT_YEAR - (MIN_AGE_YEARS - 1),
      { guest: false },
    );
  } catch {
    threw = true;
  }

  assert(threw, "function must rethrow when auth.deleteUser fails");
  assert(
    returned === undefined,
    "function must NOT return a value (esp. not compliant) when deletion fails",
  );
  assert(authState.setClaimsCallCount === 0, "no claim should be set on the rejection path");
});

// ---- BUT-920 guest mode ----

/**
 * A compliant guest gets the artefacts an ordinary signup gets (birthYear and
 * isMinor on both docs, the consent row) and the same response, but no claim
 * write. Ages 16 and 30 so both isMinor values are exercised.
 */
test("BUT-920 guest ≥15: artefacts and consent row written, no claim set", async () => {
  for (const age of [16, 30]) {
    const dbState: FakeDbState = { auditRows: [], setWrites: [] };
    const authState = freshAuthState({ premium: true });
    const uid = "uid-guest";
    const birthYear = CURRENT_YEAR - age;

    const result = await runVerifySignupAgeWithDeps(
      { db: makeFakeDb(dbState), auth: makeFakeAuth(authState) },
      uid,
      birthYear,
      { guest: true },
    );

    assert(result.compliant === true, `age ${age}: guest must be compliant`);
    assert(result.isMinor === (age < 18), `age ${age}: isMinor in the response`);
    assert(authState.setClaimsCallCount === 0, `age ${age}: a guest must not get any claim`);
    assert(authState.deleteUserCallCount === 0, `age ${age}: a compliant guest is not deleted`);

    for (const p of [`users/${uid}`, `users/${uid}/settings/preferences`]) {
      const w = dbState.setWrites.find((x) => x.path === p);
      assert(w !== undefined, `age ${age}: ${p} write missing`);
      assert(w!.merge === true, `age ${age}: ${p} must be a merge-set`);
      assert(w!.data.birthYear === birthYear, `age ${age}: ${p} birthYear`);
      assert(w!.data.isMinor === (age < 18), `age ${age}: ${p} isMinor`);
    }

    assert(dbState.auditRows.length === 1, `age ${age}: one consent row, got ${dbState.auditRows.length}`);
    const row = dbState.auditRows[0];
    assert(row.operation === "consent_age_verification", `age ${age}: consent operation`);
    assert(row.userIdHash === expectedHashUid(uid), `age ${age}: hashed uid`);
    assert(!("birthYear" in row), `age ${age}: no raw birthYear in the row`);
    assert(!("event" in row), `age ${age}: a guest signup row carries no upgrade event`);
  }
});

/**
 * A guest's retry must not reach the claim write either.
 */
test("BUT-920 guest retry: two calls, still no claim, one consent row id", async () => {
  const dbState: FakeDbState = { auditRows: [], setWrites: [], auditIds: [] };
  const authState = freshAuthState(undefined);
  const deps = { db: makeFakeDb(dbState), auth: makeFakeAuth(authState) };

  for (let attempt = 0; attempt < 2; attempt++) {
    const result = await runVerifySignupAgeWithDeps(deps, "uid-guest-retry", 1990, {
      guest: true,
    });
    assert(result.compliant === true, `attempt ${attempt}: compliant`);
  }
  assert(authState.setClaimsCallCount === 0, "no claim on either call");
  assert(
    new Set(dbState.auditIds).size === 1,
    `both calls write the same consent row id, got ${JSON.stringify(dbState.auditIds)}`,
  );
});

/** A guest under 15 takes the signup deletion path unchanged. */
test("BUT-920 guest <15: deleted, no claim, no artefacts, non-identifying row", async () => {
  const dbState: FakeDbState = { auditRows: [], setWrites: [] };
  const authState = freshAuthState(undefined);

  const result = await runVerifySignupAgeWithDeps(
    { db: makeFakeDb(dbState), auth: makeFakeAuth(authState) },
    "uid-guest-14",
    CURRENT_YEAR - (MIN_AGE_YEARS - 1),
    { guest: true },
  );

  assert(result.compliant === false && result.isMinor === false, "rejected response");
  assert(authState.deleteUserUid === "uid-guest-14", "the guest's account is deleted");
  assert(authState.setClaimsCallCount === 0, "no claim");
  assert(dbState.setWrites.length === 0, "no birthYear written");
  assert(dbState.auditRows.length === 1, "one rejection row");
  assert(dbState.auditRows[0].operation === "age_verification_rejected", "rejection operation");
  assert(!("userIdHash" in dbState.auditRows[0]), "rejection row is not linkable");
});

/**
 * The callable builds a module-level Firestore and calls enforceIpAuditCap on
 * it, so its body is not reachable here; the guest flag's source is pinned on
 * source instead. Deleting the argument fails to compile, but passing a
 * constant would not.
 */
test("BUT-920 the verifySignupAge callable derives guest mode from the caller's token", async () => {
  const src = fs
    .readFileSync(path.resolve(__dirname, "..", "account", "verify-signup-age.ts"), "utf8")
    .replace(/\/\*[\s\S]*?\*\//g, "")
    .replace(/\/\/[^\n]*/g, "");
  const wired = "{ guest: isGuestCaller(request.auth) }";
  assert(src.split(wired).length - 1 === 1, `expected exactly one ${wired}`);
});

// ---- enforceIpAuditCap ----

interface FakeCapDoc {
  exists: boolean;
  count: number;
}

interface FakeCapState {
  doc: FakeCapDoc;
  /** When true, runTransaction rejects to simulate a Firestore/tx error. */
  txError: boolean;
  setCalls: number;
  lastSetData: Record<string, unknown> | null;
}

function makeFakeCapDb(state: FakeCapState): Firestore {
  const ref = { __isRef: true };
  const tx = {
    async get(_ref: unknown) {
      return {
        exists: state.doc.exists,
        data: () => ({ count: state.doc.count }),
      };
    },
    set(_ref: unknown, data: Record<string, unknown>) {
      state.setCalls++;
      state.lastSetData = data;
      state.doc.count = (data.count as number) ?? state.doc.count;
      state.doc.exists = true;
    },
  };
  return {
    collection(_name: string) {
      return { doc(_id: string) { return ref; } };
    },
    async runTransaction(fn: (t: typeof tx) => Promise<void>) {
      if (state.txError) throw new Error("firestore unavailable");
      return fn(tx);
    },
  } as unknown as Firestore;
}

/** Under the cap (count 0 < 5): resolves and increments the counter. */
test("enforceIpAuditCap: under cap resolves and increments", async () => {
  const state: FakeCapState = {
    doc: { exists: false, count: 0 },
    txError: false,
    setCalls: 0,
    lastSetData: null,
  };
  await enforceIpAuditCap(makeFakeCapDb(state), "1.2.3.4");
  assert(state.setCalls === 1, "under cap must write the counter");
  assert(state.lastSetData?.count === 1, "counter must increment to 1 from 0");
});

/** At the cap (count 5 >= 5): throws an HttpsError tagged resource-exhausted. */
test("enforceIpAuditCap: at/over cap throws resource-exhausted", async () => {
  for (const count of [5, 9]) {
    const state: FakeCapState = {
      doc: { exists: true, count },
      txError: false,
      setCalls: 0,
      lastSetData: null,
    };
    let code: string | undefined;
    let threw = false;
    try {
      await enforceIpAuditCap(makeFakeCapDb(state), "1.2.3.4");
    } catch (err) {
      threw = true;
      code = (err as { code?: string }).code;
    }
    assert(threw, `expected throw at count ${count}`);
    // firebase-functions HttpsError codes are prefixed "functions/".
    assert(
      code === "resource-exhausted" || code === "functions/resource-exhausted",
      `expected resource-exhausted, got code: ${code}`,
    );
    assert(state.setCalls === 0, "must NOT increment the counter when over cap");
  }
});

/** A Firestore/transaction error fails CLOSED — the cap throws, never resolves. */
test("enforceIpAuditCap: transaction error fails closed (throws, not resolve)", async () => {
  const state: FakeCapState = {
    doc: { exists: false, count: 0 },
    txError: true,
    setCalls: 0,
    lastSetData: null,
  };
  let threw = false;
  let code: string | undefined;
  try {
    await enforceIpAuditCap(makeFakeCapDb(state), "1.2.3.4");
  } catch (err) {
    threw = true;
    code = (err as { code?: string }).code;
  }
  assert(threw, "a Firestore error must make the cap throw (fail closed), not resolve");
  assert(
    code === "resource-exhausted" || code === "functions/resource-exhausted",
    `fail-closed should surface resource-exhausted, got: ${code}`,
  );
});

/**
 * A stored year decides every later call: firestore.rules reads
 * users/{uid}.isMinor, so a
 * second call with another year must change nothing and answer from the
 * stored year. One case per branch that writes the artefacts.
 */
const MINOR_YEAR = CURRENT_YEAR - 16;
const ADULT_YEAR = 1990;

function storedMinorDb(uid: string): FakeDbState {
  return {
    auditRows: [],
    setWrites: [],
    docs: { [`users/${uid}`]: { birthYear: MINOR_YEAR, isMinor: true } },
  };
}

function assertStillMinor(
  state: FakeDbState,
  uid: string,
  result: { compliant: boolean; isMinor: boolean },
): void {
  assert(result.compliant === true, "a stored compliant year must stay compliant");
  assert(result.isMinor === true, "the answer must come from the stored minor year");
  const root = state.docs?.[`users/${uid}`];
  assert(root?.birthYear === MINOR_YEAR, `stored birthYear changed to ${root?.birthYear}`);
  assert(root?.isMinor === true, "stored isMinor must stay true");
  assert(
    !state.setWrites.some((w) => w.data.birthYear === ADULT_YEAR),
    "the new adult year must not be written anywhere",
  );
}

test("stored minor year: retry with an adult year changes nothing (claim set)", async () => {
  const uid = "uid-teen-retry";
  const dbState = storedMinorDb(uid);
  const authState = freshAuthState({ ageCompliant: true });
  const result = await runVerifySignupAgeWithDeps(
    { db: makeFakeDb(dbState), auth: makeFakeAuth(authState) },
    uid,
    ADULT_YEAR,
    { guest: false },
  );
  assertStillMinor(dbState, uid, result);
});

test("stored minor year: guest call with an adult year changes nothing", async () => {
  const uid = "uid-teen-guest";
  const dbState = storedMinorDb(uid);
  const authState = freshAuthState(undefined);
  const result = await runVerifySignupAgeWithDeps(
    { db: makeFakeDb(dbState), auth: makeFakeAuth(authState) },
    uid,
    ADULT_YEAR,
    { guest: true },
  );
  assertStillMinor(dbState, uid, result);
  assert(authState.setClaimsCallCount === 0, "a guest still gets no claim");
});

test("stored minor year: former guest (no claim yet) with an adult year changes nothing", async () => {
  const uid = "uid-teen-former-guest";
  const dbState = storedMinorDb(uid);
  const authState = freshAuthState(undefined);
  const result = await runVerifySignupAgeWithDeps(
    { db: makeFakeDb(dbState), auth: makeFakeAuth(authState) },
    uid,
    ADULT_YEAR,
    { guest: false },
  );
  assertStillMinor(dbState, uid, result);
  assert(authState.setClaimsArg?.ageCompliant === true, "the first pass still sets the claim");
});

test("stored adult year: a later under-15 year neither deletes the account nor changes the year", async () => {
  const uid = "uid-adult-under15-retry";
  const dbState: FakeDbState = {
    auditRows: [],
    setWrites: [],
    docs: { [`users/${uid}`]: { birthYear: ADULT_YEAR, isMinor: false } },
  };
  const authState = freshAuthState({ ageCompliant: true });
  const result = await runVerifySignupAgeWithDeps(
    { db: makeFakeDb(dbState), auth: makeFakeAuth(authState) },
    uid,
    CURRENT_YEAR - 10,
    { guest: false },
  );
  assert(result.compliant === true && result.isMinor === false, "answer from the stored adult year");
  assert(authState.deleteUserCallCount === 0, "a stored adult must never be deleted by a new year");
  assert(
    dbState.docs?.[`users/${uid}`]?.birthYear === ADULT_YEAR,
    "the stored adult year must stay",
  );
});

test("stored year without isMinor (pre-BUT-674 account): isMinor is filled in, year kept", async () => {
  const uid = "uid-legacy";
  const dbState: FakeDbState = {
    auditRows: [],
    setWrites: [],
    docs: { [`users/${uid}`]: { birthYear: MINOR_YEAR } },
  };
  const result = await runVerifySignupAgeWithDeps(
    { db: makeFakeDb(dbState), auth: makeFakeAuth(freshAuthState({ ageCompliant: true })) },
    uid,
    ADULT_YEAR,
    { guest: false },
  );
  const root = dbState.docs?.[`users/${uid}`];
  assert(result.isMinor === true, "answer from the stored year");
  assert(root?.birthYear === MINOR_YEAR && root?.isMinor === true, "isMinor added, year kept");
  assert(
    dbState.docs?.[`users/${uid}/settings/preferences`]?.birthYear === MINOR_YEAR,
    "the settings copy follows the stored year",
  );
});

test("race: a year stored by another call after the first read wins inside the transaction", async () => {
  const uid = "uid-race";
  const dbState: FakeDbState = {
    auditRows: [],
    setWrites: [],
    landBeforeTransaction: { [`users/${uid}`]: { birthYear: MINOR_YEAR, isMinor: true } },
  };
  const result = await runVerifySignupAgeWithDeps(
    { db: makeFakeDb(dbState), auth: makeFakeAuth(freshAuthState(undefined)) },
    uid,
    ADULT_YEAR,
    { guest: false },
  );
  assertStillMinor(dbState, uid, result);
});

// BUT-2600: the profile is made before the age is known, so the call that
// settles the age also takes a minor or a guest out of people-search.
async function searchAfterAgeCheck(opts: {
  year: number;
  before: boolean;
  guest?: boolean;
  settledYear?: number;
}): Promise<boolean> {
  const uid = "uid-search-2600";
  const docs: Record<string, Record<string, unknown>> = {
    [`public_profiles/${uid}`]: { displayName: "Test", isSearchable: opts.before },
  };
  if (opts.settledYear !== undefined) {
    docs[`users/${uid}`] = { birthYear: opts.settledYear, isMinor: true };
  }
  await runVerifySignupAgeWithDeps(
    {
      db: makeFakeDb({ auditRows: [], setWrites: [], docs }),
      auth: makeFakeAuth(freshAuthState(undefined)),
    },
    uid,
    opts.year,
    { guest: opts.guest ?? false },
  );
  assert(docs[`public_profiles/${uid}`].displayName === "Test", "the name must be kept");
  return docs[`public_profiles/${uid}`].isSearchable as boolean;
}

test("BUT-2600 a teen's searchable profile leaves search with the age check", async () => {
  for (const age of [15, 16, 17, 18]) {
    const after = await searchAfterAgeCheck({ year: CURRENT_YEAR - age, before: true });
    assert(after === false, `age ${age} must not be searchable`);
  }
});

test("BUT-2600 an adult's value is left alone, a guest's profile leaves search", async () => {
  const year = CURRENT_YEAR - 30;
  for (const before of [true, false]) {
    const after = await searchAfterAgeCheck({ year, before });
    assert(after === before, `an adult's isSearchable ${before} must be left alone`);
  }
  assert(
    (await searchAfterAgeCheck({ year, before: true, guest: true })) === false,
    "a guest must be out of search",
  );
});

test("BUT-2600 a retry leaves a teen's own opt-in alone", async () => {
  const year = CURRENT_YEAR - 16;
  const after = await searchAfterAgeCheck({ year, before: true, settledYear: year });
  assert(after === true, "a choice made after the age was settled must survive");
});

async function run(): Promise<void> {
  console.log("BUT-1386: verifySignupAge DI-core tests\n");
  console.log("=====================================================\n");
  let failed = 0;
  for (const t of tests) {
    try {
      await t.fn();
      console.log(`  PASS  ${t.name}`);
    } catch (err) {
      failed++;
      console.log(`  FAIL  ${t.name}`);
      console.log(`        ${(err as Error).message}`);
    }
  }
  console.log(
    `\n${tests.length - failed}/${tests.length} passed` +
      (failed ? `, ${failed} failed` : ""),
  );
  if (failed > 0) process.exit(1);
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
