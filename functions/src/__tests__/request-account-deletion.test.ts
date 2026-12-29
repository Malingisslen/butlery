/**
 * BUT-788 — `requestAccountDeletion` orchestrator tests.
 *
 * Covers the contract of `runAccountDeletionWithDeps`:
 *
 *   1. End-to-end shape — every cascade step name appears in the result
 *      envelope; orchestrator calls `auth.deleteUser` LAST and `storage.
 *      bucket().deleteFiles` for the user's prefix.
 *   2. Auth-delete failure — surfaces as `failedCollections: [..., "auth_
 *      deletion"]` and `success: false` without aborting the audit log.
 *   3. Audit-log shape — preserves the `deletion_audit_logs` schema the
 *      prior client implementation wrote, including the 180-day `expireAt`
 *      and `gdprCompliant` derived flag.
 *   4. SHA-256 email hash — never plaintext in the audit row.
 *
 * Per-step cascade semantics (recipes-cascade, group-menu scrub, sharedTo
 * scrub, etc.) ARE NOT covered here — those need a real Firestore emulator
 * to exercise faithfully. Filed as a follow-up.
 *
 * Run: npx ts-node src/__tests__/request-account-deletion.test.ts
 */

import { FieldPath, Firestore, Timestamp } from "firebase-admin/firestore";
import { Auth } from "firebase-admin/auth";
import { Storage } from "firebase-admin/storage";
import { getApps, initializeApp } from "firebase-admin/app";
import * as fs from "fs";
import * as path from "path";
import { createHash } from "crypto";
import { ERASURE_MARKER_WINDOW_MS } from "../social/hold-shares-on-block";
import { grantDocument, mondayOf } from "../family/household-recipe-access";
import { currentWeekKey } from "../family/start-household-week";
if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-acct-deletion" });
}

// eslint-disable-next-line @typescript-eslint/no-require-imports
const {
  runAccountDeletionWithDeps,
  assertRecentSignIn,
  requestAccountDeletion,
  REAUTH_MAX_AGE_SECONDS,
} = require("../account/request-account-deletion");
// eslint-disable-next-line @typescript-eslint/no-require-imports
const { scheduleAccountDeletion } = require("../account/account-deletion-schedule");

/** Hand-rolled fake collection — every method returns an empty snapshot so
 * the cascade walks the full step list without doing real I/O. Records the
 * write to `deletion_audit_logs` so we can assert its shape. */
interface RecordedAuditRow {
  userId: string;
  emailHash: string | null;
  reason: string;
  deletedCollections: string[];
  failedCollections: string[];
  gdprCompliant: boolean;
  notCovered?: string[];
  expireAt: unknown;
  deletionTimestamp: unknown;
}

interface FakeDbState {
  auditRows: RecordedAuditRow[];
  /**
   * BUT-2046 follow-up. This fake answers every read with an empty snapshot,
   * so the legal-hold path was unreachable from here and the callable's RETURN
   * — the hop the Art. 12(4) dialog is rendered from — had no test at all.
   *
   * The seam is deliberately narrow: it seeds ONE `reports` row, and only for a
   * query carrying TWO `where` clauses. `hasOpenModerationCase` is the only
   * reader on this collection that chains two, so `deleteUserReports` (a single
   * `reporterId` equality) still sees the empty snapshot it always saw and no
   * other step's behaviour moves.
   */
  openReportRow?: Record<string, unknown>;
  /**
   * Every `(collection, field)` this run was asked to filter on.
   *
   * The `held` ARGUMENT at the cascade's call site was pinned by nothing:
   * `deleteModerationSystemEvents(db, uid, held)` has `held = false`, so
   * deleting the third argument compiles, and the deleter's own scenarios grade
   * the FUNCTION by calling it directly. Recording the queries lets this suite
   * grade the WIRING, which is the only place that argument exists.
   */
  queries?: Array<[string, string]>;
  /**
   * Makes the `reports` PREDICATE query throw — gated on two `where` clauses
   * like the seeding branch above, so `deleteUserReports` (a single equality on
   * the same collection) is untouched and the failure stays isolated to the
   * hold evaluation.
   *
   * Without it the suite could only ever produce a NON-provisional hold, and
   * the assertion that the callable carries `provisional` was answered by the
   * fixture rather than by the code — a mutant hard-wiring `provisional: false`
   * in the allowlist passed.
   */
  throwOnReportsQuery?: boolean;
  /** Makes every `chat_groups` query throw, so the step that rewrites seats fails. */
  throwOnChatGroupQuery?: boolean;
  /**
   * A report the ERASED user filed. Answered only for a query with exactly ONE
   * `where` on `reports` — `deleteUserReports`'s `reporterId` equality — so the
   * two-`where` predicate seam above is untouched.
   */
  filedReportRow?: Record<string, unknown>;
  /**
   * BUT-2169: queries, writes to `erasures_in_progress` and the Auth delete in
   * the order they happened, so the marker can be placed against the steps.
   */
  log?: string[];
  /** What the cascade wrote to `erasures_in_progress`. */
  markerData?: unknown;
  /** Makes the marker write throw. */
  throwOnMarkerSet?: boolean;
  /**
   * Hushållet del 3a: household recipe grants by document path. Only the
   * grant step's reads, transactions and `recursiveDelete` see this map, so
   * every other collection stays empty.
   */
  grants?: Map<string, Record<string, unknown>>;
  /** Makes a `limit(1)` read of the grants collection group throw (the probe). */
  throwOnGrantProbe?: boolean;
  /**
   * Hushållet del 3b: `recipe_household_share/*`, `recipe_household_index/*`
   * and `households/*` documents by path. Only the share step's queries
   * (`recipeSharerIds`, `readerIds`), its document refs, batch deletes and
   * transactions see this map.
   */
  shares?: Map<string, Record<string, unknown>>;
  /** Makes a `limit(1)` share query throw (the probe's sharer and reader legs). */
  throwOnShareProbe?: boolean;
}

function emptySnapshot(): {
  empty: boolean;
  size: number;
  docs: unknown[];
  data(): { count: number };
} {
  return { empty: true, size: 0, docs: [], data: () => ({ count: 0 }) };
}

function makeBatch() {
  return {
    delete(_ref: unknown) {
      // no-op
    },
    update(_ref: unknown, _data: unknown) {
      // no-op
    },
    set(_ref: unknown, _data: unknown) {
      // no-op
    },
    async commit() {
      // no-op
    },
  };
}

const GRANTS = "household_recipe_grants";

function isGrantPath(p: unknown): p is string {
  return typeof p === "string" && p.startsWith("recipe_household_access/");
}

function makeFakeDb(state: FakeDbState): Firestore {
  function grantRefOf(p: string) {
    const parts = p.split("/");
    return {
      path: p,
      id: parts[3],
      parent: { id: parts[2], parent: { id: parts[1] } },
    };
  }

  function grantSnapshot(paths: string[]) {
    const grants = state.grants ?? new Map();
    const docs = paths.map((p) => ({
      id: p.split("/")[3],
      ref: grantRefOf(p),
      data: () => ({ ...grants.get(p) }),
    }));
    return { empty: docs.length === 0, size: docs.length, docs, data: () => ({ count: docs.length }) };
  }

  function grantGroupQuery(
    filters: Array<[string, unknown]>,
    limitN?: number,
    afterPath?: string,
  ): unknown {
    return {
      where(field: string, op: string, value: unknown) {
        if (op !== "array-contains") {
          throw new Error(`fake grants: only array-contains is modelled, got ${op}`);
        }
        return grantGroupQuery([...filters, [field, value]], limitN, afterPath);
      },
      orderBy() {
        return grantGroupQuery(filters, limitN, afterPath);
      },
      limit(n: number) {
        return grantGroupQuery(filters, n, afterPath);
      },
      startAfter(doc: { ref: { path: string } }) {
        return grantGroupQuery(filters, limitN, doc.ref.path);
      },
      async get() {
        if (limitN === 1 && state.throwOnGrantProbe) {
          throw Object.assign(new Error("unavailable"), { code: 14 });
        }
        const grants = state.grants ?? new Map<string, Record<string, unknown>>();
        let paths = [...grants.keys()].sort().filter((p) => filters.every(([f, v]) => {
          const arr = grants.get(p)?.[f];
          return Array.isArray(arr) && arr.includes(v);
        }));
        if (afterPath !== undefined) paths = paths.filter((p) => p > afterPath);
        if (limitN !== undefined) paths = paths.slice(0, limitN);
        return grantSnapshot(paths);
      },
    };
  }

  function shareMap(): Map<string, Record<string, unknown>> {
    return state.shares ?? new Map();
  }

  /** Applies an update the way Firestore would, for the transforms the step uses. */
  function patched(cur: Record<string, unknown>, patch: Record<string, unknown>): Record<string, unknown> {
    const next = { ...cur };
    for (const [k, v] of Object.entries(patch)) {
      const kind = (v as { constructor?: { name?: string } })?.constructor?.name;
      if (kind === "ArrayRemoveTransform") {
        const gone = (v as unknown as { elements: unknown[] }).elements;
        next[k] = Array.isArray(next[k]) ? (next[k] as unknown[]).filter((x) => !gone.includes(x)) : [];
      } else if (kind === "ServerTimestampTransform") {
        next[k] = new Date();
      } else if (typeof kind === "string" && kind.endsWith("Transform")) {
        throw new Error(`fake shares: ${kind} is not modelled`);
      } else {
        next[k] = v;
      }
    }
    return next;
  }

  function shareDocRef(p: string): unknown {
    return {
      id: p.split("/")[1],
      path: p,
      async get() {
        return shareDocSnap(p);
      },
      async update(patch: Record<string, unknown>) {
        const cur = shareMap().get(p);
        if (cur === undefined) throw Object.assign(new Error("not found"), { code: 5 });
        shareMap().set(p, patched(cur, patch));
      },
      async delete() {
        shareMap().delete(p);
      },
    };
  }

  function shareDocSnap(p: string) {
    const data = shareMap().get(p);
    return {
      id: p.split("/")[1],
      exists: data !== undefined,
      ref: shareDocRef(p),
      data: () => (data ? { ...data } : undefined),
    };
  }

  function shareQuery(coll: string, field: string, value: unknown, limitN?: number, after?: string): unknown {
    return {
      orderBy() {
        return shareQuery(coll, field, value, limitN, after);
      },
      limit(n: number) {
        return shareQuery(coll, field, value, n, after);
      },
      startAfter(doc: { ref: { path: string } }) {
        return shareQuery(coll, field, value, limitN, doc.ref.path);
      },
      async get() {
        if (limitN === 1 && state.throwOnShareProbe) {
          throw Object.assign(new Error("unavailable"), { code: 14 });
        }
        let paths = [...shareMap().keys()].sort().filter((p) => {
          const arr = shareMap().get(p)?.[field];
          return p.startsWith(`${coll}/`) && Array.isArray(arr) && arr.includes(value);
        });
        if (after !== undefined) paths = paths.filter((p) => p > after);
        if (limitN !== undefined) paths = paths.slice(0, limitN);
        const docs = paths.map(shareDocSnap);
        return { empty: docs.length === 0, size: docs.length, docs, data: () => ({ count: docs.length }) };
      },
    };
  }

  function isShareQuery(name: string, field: unknown): field is string {
    return state.shares !== undefined && (
      (name === "households" && field === "recipeSharerIds") ||
      (name === "recipe_household_share" && field === "readerIds"));
  }

  function isShareDoc(p: unknown): p is string {
    return state.shares !== undefined && typeof p === "string" &&
      /^recipe_household_(share|index)\/[^/]+$/.test(p);
  }

  function makeCollection(
    name: string,
    whereDepth = 0,
    collPath = name,
    firstWhereField?: string,
  ): unknown {
    // See `FakeDbState.openReportRow`: two chained `where` clauses on `reports`
    // is `hasOpenModerationCase` and nothing else in the cascade.
    const seeded =
      name === "reports" && whereDepth >= 2 && state.openReportRow !== undefined
        ? state.openReportRow
        : undefined;
    const query: {
      get(): Promise<ReturnType<typeof emptySnapshot>>;
      where(
        field?: string | FieldPath,
        op?: string,
        value?: unknown,
      ): typeof query;
      limit(): typeof query;
      orderBy(): typeof query;
      select(): typeof query;
      startAt(): typeof query;
      endAt(): typeof query;
      count(): { get(): Promise<{ data(): { count: number } }> };
      listDocuments(): Promise<unknown[]>;
      doc(id: string): unknown;
      add(data: RecordedAuditRow): Promise<{ id: string }>;
    } = {
      async get() {
        if (name === GRANTS && state.grants !== undefined) {
          return grantSnapshot([...state.grants.keys()].sort()
            .filter((p) => p.startsWith(`${collPath}/`)));
        }
        if (name === "chat_groups" && whereDepth >= 1 && state.throwOnChatGroupQuery) {
          throw Object.assign(new Error("unavailable"), { code: 14 });
        }
        if (name === "reports" && whereDepth >= 2 && state.throwOnReportsQuery) {
          throw Object.assign(new Error("unavailable"), { code: 14 });
        }
        if (
          name === "reports" &&
          whereDepth === 1 &&
          firstWhereField === "reporterId" &&
          state.filedReportRow !== undefined
        ) {
          const row = state.filedReportRow;
          return {
            empty: false,
            size: 1,
            docs: [
              {
                id: "filed1",
                data: () => row,
                get: (f: string) => row[f],
                ref: { id: "filed1", path: "reports/filed1" },
              },
            ],
            data: () => ({ count: 1 }),
          } as ReturnType<typeof emptySnapshot>;
        }
        if (seeded === undefined) return emptySnapshot();
        return {
          empty: false,
          size: 1,
          docs: [
            {
              id: "rep1",
              data: () => seeded,
              get: (f: string) => seeded[f],
              ref: { id: "rep1", delete: async () => undefined },
            },
          ],
          data: () => ({ count: 1 }),
        } as ReturnType<typeof emptySnapshot>;
      },
      where(
        field?: string | FieldPath,
        _op?: string,
        _value?: unknown,
      ) {
        if (typeof field === "string") {
          (state.queries ??= []).push([name, field]);
          state.log?.push(`query:${name}.${field}`);
        }
        if (whereDepth === 0 && isShareQuery(name, field)) {
          return shareQuery(name, field, _value) as typeof query;
        }
        const firstField =
          firstWhereField ?? (typeof field === "string" ? field : undefined);
        return makeCollection(name, whereDepth + 1, collPath, firstField) as typeof query;
      },
      // BUT-1838/BUT-1801 gave the capped sweeps a `.limit(CAP + 1)` so they can
      // DECLINE an implausible row count instead of truncating one. Without this
      // method the `chat_groups` and `messages` steps threw
      // `…where(...).limit is not a function`, and the orchestration test read
      // that as two failed GDPR erasure steps — a cascade failure that has
      // nothing to do with orchestration, exactly as the `listDocuments` note
      // below describes. Returning `query` keeps the chain resolving to `get()`
      // — the real Admin SDK's `Query.limit()` is chainable, so this models it
      // honestly rather than papering over a production defect.
      //
      // Be clear about what this buys: the fake holds nothing, so both steps now
      // sweep an EMPTY result and neither the cap branch nor the delete branch
      // is taken. All this suite proves is that the orchestrator invokes them
      // and neither throws — which is its job. Their real behaviour, including
      // the decline above the cap, is proven in
      // `account-deletion-cascade-chat-groups.test.ts`
      // (`scenario_implausibleChatGroupCountDeclines`) and
      // `account-deletion-cascade-polls-reactions.test.ts`
      // (`scenario_implausiblePollVoteCountDeclines`), not here.
      limit() {
        return query;
      },
      // BUT-1390 added a documentId() range chain to the subcollection
      // cascade (orderBy(documentId()).startAt(...).endAt(...)); the fake
      // must return itself for each so the chain resolves to `get()`.
      orderBy() {
        return query;
      },
      // BUT-2660: the shared_content steps read references only.
      select() {
        return query;
      },
      startAt() {
        return query;
      },
      endAt() {
        return query;
      },
      count() {
        return {
          async get() {
            return { data: () => ({ count: 0 }) };
          },
        };
      },
      // BUT-1697: the shopping-list sweep and its residual probe use
      // `listDocuments()`, not `get()` — only that call can see a MISSING
      // parent document that still owns an `items` subcollection. This fake
      // holds nothing, so an empty list is the honest answer; the point is that
      // the method EXISTS, otherwise the step throws and the orchestration test
      // reports a cascade failure that has nothing to do with orchestration.
      async listDocuments(): Promise<unknown[]> {
        return [];
      },
      doc(id: string): unknown {
        if (isShareDoc(`${collPath}/${id}`)) return shareDocRef(`${collPath}/${id}`);
        return makeDoc(name, id, `${collPath}/${id}`);
      },
      async add(data: RecordedAuditRow) {
        if (name === "deletion_audit_logs") {
          state.auditRows.push(data);
        }
        return { id: `synthetic-${state.auditRows.length}` };
      },
    };
    return query;
  }

  function makeDoc(collectionName: string, id?: string, docPath?: string): unknown {
    const docApi = {
      id,
      path: docPath,
      async get() {
        return emptySnapshot();
      },
      async set(data: unknown) {
        if (collectionName === "erasures_in_progress") {
          if (state.throwOnMarkerSet) throw new Error("marker unavailable");
          state.markerData = data;
        }
        state.log?.push(`set:${collectionName}/${id}`);
      },
      async delete() {
        state.log?.push(`delete:${collectionName}/${id}`);
      },
      collection(sub: string) {
        return makeCollection(sub, 0, `${docPath}/${sub}`);
      },
      // BUT-1957: `probeResidualData` now ENUMERATES the `users/{uid}`
      // subcollections instead of naming them. That enumeration's catch fails
      // CLOSED, so a fake without this method makes every run report
      // `residual_data_detected` — this suite read it as a failed GDPR step and
      // the orchestration test went red for a reason that has nothing to do
      // with orchestration, the same shape as the `listDocuments` and `limit`
      // notes above.
      //
      // Empty is the honest answer here (this fake holds nothing), and it means
      // this suite proves only that the call EXISTS. What the enumeration
      // actually reports, and that its two exclusions are load-bearing, is
      // proven against the in-memory store in
      // `account-deletion-cascade-user-subcollections.test.ts`.
      async listCollections(): Promise<unknown[]> {
        return [];
      },
    };
    return docApi;
  }

  return {
    collection(name: string) {
      return makeCollection(name);
    },
    collectionGroup(name: string) {
      if (name === GRANTS && state.grants !== undefined) return grantGroupQuery([]);
      // Always empty — cascade steps just walk past.
      //
      // BUT-1822: `limit()` and `count()` are here for the same reason
      // `listDocuments()` is above — a missing method makes the
      // step throw, which this suite would report as an ORCHESTRATION failure
      // that has nothing to do with orchestration.
      const query = {
        get: async () => emptySnapshot(),
        where() {
          return query;
        },
        orderBy() {
          return query;
        },
        limit() {
          return query;
        },
        count() {
          return {
            async get() {
              return { data: () => ({ count: 0 }) };
            },
          };
        },
      };
      return query;
    },
    batch() {
      const batch = makeBatch();
      return {
        ...batch,
        delete(ref: { path?: unknown }) {
          if (isShareDoc(ref?.path)) shareMap().delete(ref.path);
        },
      };
    },
    async recursiveDelete(ref: { path: string }) {
      state.log?.push(`recursiveDelete:${ref.path}`);
      for (const p of [...(state.grants?.keys() ?? [])]) {
        if (p.startsWith(`${ref.path}/`)) state.grants?.delete(p);
      }
    },
    // BUT-1697: the shared shopping-list scrub runs one transaction per list.
    // Both shared queries return empty here, so the loop never spins — but a
    // fake missing the method turns any future seeded fixture into a TypeError
    // that reads as an orchestration failure rather than a fixture gap.
    async runTransaction<T>(
      fn: (tx: unknown) => Promise<T>,
    ): Promise<T> {
      return fn({
        async get(ref: { path?: string }) {
          if (state.grants !== undefined && isGrantPath(ref?.path)) {
            const data = state.grants.get(ref.path);
            return { exists: data !== undefined, data: () => (data ? { ...data } : undefined) };
          }
          if (isShareDoc(ref?.path)) return shareDocSnap(ref.path);
          // Every query here is empty, so no step should reach a transaction.
          // A stub that answered would let a seeded fixture pass having
          // scrubbed nothing.
          throw new Error(
            "contract fake reached runTransaction: seed the emulator suite instead",
          );
        },
        update(ref: { path?: string }, patch: Record<string, unknown>) {
          if (!isShareDoc(ref?.path)) return;
          const cur = shareMap().get(ref.path);
          if (cur === undefined) throw Object.assign(new Error("not found"), { code: 5 });
          shareMap().set(ref.path, patched(cur, patch));
        },
        set(ref: { path?: string }, data: Record<string, unknown>) {
          if (state.grants !== undefined && isGrantPath(ref?.path)) state.grants.set(ref.path, data);
        },
        delete(ref: { path?: string }) {
          if (state.grants !== undefined && isGrantPath(ref?.path)) state.grants.delete(ref.path);
        },
      });
    },
  } as unknown as Firestore;
}

interface FakeAuthCalls {
  deleteUserUid: string | null;
  throwOnDelete: boolean;
  log?: string[];
}

function makeFakeAuth(calls: FakeAuthCalls): Auth {
  return {
    async deleteUser(uid: string) {
      calls.deleteUserUid = uid;
      calls.log?.push("auth.deleteUser");
      if (calls.throwOnDelete) {
        throw new Error("auth/user-not-found");
      }
    },
  } as unknown as Auth;
}

interface FakeStorageCalls {
  deletePrefixes: string[];
}

function makeFakeStorage(calls: FakeStorageCalls): Storage {
  return {
    bucket() {
      return {
        async deleteFiles(opts: { prefix: string }) {
          calls.deletePrefixes.push(opts.prefix);
        },
      };
    },
  } as unknown as Storage;
}

interface TestCase {
  name: string;
  fn: () => Promise<void>;
}

const tests: TestCase[] = [];
function test(name: string, fn: () => Promise<void>): void {
  tests.push({ name, fn });
}

/**
 * Smoke: every cascade step name shows up in `deletedCollections`, the
 * audit log is written, and `auth.deleteUser` is called with the right uid.
 * The empty-snapshot fake means every step trivially succeeds — that's
 * fine for an orchestration contract test, but means it does NOT prove the
 * per-step Firestore behavior. See follow-up for per-step coverage.
 */
test("BUT-788: full cascade reports every step + writes audit + calls auth.deleteUser", async () => {
  const state: FakeDbState = { auditRows: [] };
  const db = makeFakeDb(state);
  const authCalls: FakeAuthCalls = { deleteUserUid: null, throwOnDelete: false };
  const auth = makeFakeAuth(authCalls);
  const storageCalls: FakeStorageCalls = { deletePrefixes: [] };
  const storage = makeFakeStorage(storageCalls);

  const result = await runAccountDeletionWithDeps(
    { db, auth, storage },
    "uid-alice",
    "alice@example.com",
    "user_request",
  );

  if (!result.success) {
    // `result.errors` and not just the collection names: a failing step here is
    // a GDPR erasure step, and "chat_groups failed" alone sends the next reader
    // to read the whole cascade rather than the one line that threw.
    throw new Error(
      `expected success, got failed: ${JSON.stringify(result.failedCollections)}`
        + ` — errors: ${JSON.stringify(result.errors)}`,
    );
  }
  if (authCalls.deleteUserUid !== "uid-alice") {
    throw new Error(`auth.deleteUser uid mismatch: ${authCalls.deleteUserUid}`);
  }
  if (!storageCalls.deletePrefixes.includes("users/uid-alice/")) {
    throw new Error(`storage prefix not deleted: ${JSON.stringify(storageCalls.deletePrefixes)}`);
  }
  if (!storageCalls.deletePrefixes.includes("feedback/uid-alice/")) {
    throw new Error(`feedback storage prefix not deleted: ${JSON.stringify(storageCalls.deletePrefixes)}`);
  }

  // Spot-check a few expected step names — full list is in the source.
  //
  // `feature_retention` and `retention_analytics` are named because deleting
  // either registration line left every one of their own unit tests green —
  // those tests `require()` the deleter directly, so nothing else notices when
  // the cascade stops calling it (BUT-1800).
  //
  // `notification_effectiveness` is named for the same reason (BUT-1956), and
  // there is a second one: `notification_analytics` sits directly above it in
  // the tier list and reads like it already covers this, so a future edit that
  // removes the line as a duplicate would look like tidying.
  const expected = [
    "recipes",
    "menus",
    "shopping_lists",
    "personal_tags",
    "feature_retention",
    "retention_analytics",
    "notification_effectiveness",
    // BUT-1917. The same failure this list exists for: removing its tier
    // entry leaves the whole cascade suite green while the erasure stops
    // running — and the emulator lane seeds no block row, so its
    // `failedCollections` assertion stays green too.
    "blocks",
    // BUT-2028, and the same reason again: its own scenario in the cascade
    // suite `require()`s the deleter directly, so removing this tier entry
    // stops the erasure without reddening anything there.
    "ingredient_suggestions",
    "ingredient_change_requests",
    // BUT-1693, same reason: the cascade suite requires the deleter directly.
    "household_allergen_shares",
    // P5-U27b, same reason.
    "recipe_suggestions",
    // P6-U09, same reason.
    "mfa_recovery_data",
    // BUT-920, same reason.
    "guest_quota",
    // BUT-2032, and the same reason a third time: the cascade suite's own
    // scenarios `require()` `deleteModerationSystemEvents` directly, so dropping
    // this tier entry stops the erasure with every one of them still green.
    "moderation_system_events",
    // BUT-2353, same reason: the cascade suite requires the deleter directly.
    "moderation_appeals",
    // BUT-2046, same reason: the cascade suite calls both deleters directly, so
    // dropping either tier entry stops the erasure with every scenario there
    // still green. The reporter leg runs AFTER tier 1 and lands in the same
    // envelope.
    "user_moderation",
    "reports_content_owner",
    "public_profile",
    "feedback",
    "social_requests",
    "recipe_cook_events",
    "scheduled_notifications",
    "report_history_as_reporter",
    // BUT-2072, same reason: the cascade suite requires the scrub directly.
    "rating_recipe_owner",
    // BUT-2112, same reason.
    "comment_recipe_owner",
    "comment_shared_with",
    "comment_likes",
    // BUT-2115, same reason.
    "comment_reactions",
    // BUT-2398, same reason.
    "message_reactions",
    // BUT-2272, same reason.
    "recipe_member_permissions",
    // BUT-2651, same reason.
    "member_recipe_copies",
    // Same reason; all three run before tier 1.
    "recipe_invite_seats",
    // BUT-2605, BUT-2661, same reason.
    "chat_group_seats",
    "friendships",
    "recipe_invitations_owned",
    "recipe_copied_from",
    // BUT-2463, same reason.
    "deep_links",
    "recipe_links",
    "messages",
    "shared_content",
    "comments_ratings",
    "fcm_tokens",
    "notifications",
    "storage_files",
    "preferences",
    "consent_records",
    "user_subcollections",
    "profile",
  ];
  for (const step of expected) {
    if (!result.deletedCollections.includes(step)) {
      throw new Error(`expected step '${step}' in deletedCollections, got ${JSON.stringify(result.deletedCollections)}`);
    }
  }

  // BUT-2169: the held-share scrub runs alone on both sides of tier 1's
  // `blocks` delete. Run alone, its two queries (held, then owned) are
  // adjacent; inside the parallel tier 1 other steps' queries interleave.
  const order = (state.queries ?? []).map(([c, f]) => `${c}.${f}`);
  const blocksAt = order.indexOf("blocks.blockerId");
  const scrubs = order
    .map((key, i) => (key === "shared_content.blockHeldUserIds" &&
      order[i + 1] === "shared_content.sharedByUserId" ? i : -1))
    .filter((i) => i >= 0);
  if (blocksAt < 0 || !scrubs.some((i) => i < blocksAt) ||
      !scrubs.some((i) => i > blocksAt)) {
    throw new Error(`held-share scrub must run alone before and after blocks: ${JSON.stringify(order)}`);
  }

  // BUT-2072: the owner scrub must query after `comments_ratings` has deleted
  // the user's self-ratings, which its query also matches.
  const q = state.queries ?? [];
  const deleteAt = q.findIndex(([c, f]) => c === "recipe_ratings" && f === "userId");
  const scrubAt = q.findIndex(([c, f]) => c === "recipe_ratings" && f === "recipeOwnerId");
  if (deleteAt < 0 || scrubAt < 0 || scrubAt < deleteAt) {
    throw new Error(`rating_recipe_owner must run after comments_ratings: ${JSON.stringify(q)}`);
  }
});

/**
 * BUT-2169: the erasure marker is in place before any step can delete a
 * `blocks` row (each delete fires a release that must see it), and the cascade
 * never deletes it, whether Auth's delete succeeds or fails: a release that
 * checked the account before that delete can still be running. The TTL on
 * `expireAt` removes it.
 */
test("BUT-2169: the erasure marker precedes every step and is left to its TTL", async () => {
  for (const throwOnDelete of [false, true]) {
    const log: string[] = [];
    const state: FakeDbState = { auditRows: [], log };
    const before = Date.now();
    const result = await runAccountDeletionWithDeps(
      {
        db: makeFakeDb(state),
        auth: makeFakeAuth({ deleteUserUid: null, throwOnDelete, log }),
        storage: makeFakeStorage({ deletePrefixes: [] }),
      },
      "uid-carol",
      "carol@example.com",
      "user_request",
    );

    const setAt = log.indexOf("set:erasures_in_progress/uid-carol");
    const firstQuery = log.findIndex((e) => e.startsWith("query:"));
    if (setAt < 0 || firstQuery < 0 || setAt > firstQuery) {
      throw new Error(`marker must be written before the first step: ${JSON.stringify(log)}`);
    }
    if (log.includes("delete:erasures_in_progress/uid-carol")) {
      throw new Error(`marker must be left to its TTL (auth fails: ${throwOnDelete})`);
    }
    const marker = state.markerData as
      { startedAtMs: number; expireAt: Timestamp } | undefined;
    if (!marker || marker.startedAtMs < before ||
        marker.expireAt.toMillis() !== marker.startedAtMs + 2 * ERASURE_MARKER_WINDOW_MS) {
      throw new Error(`marker must carry startedAtMs and expireAt: ${JSON.stringify(marker)}`);
    }
    if (result.errors.some((e: string) => e.startsWith("erasure_marker"))) {
      throw new Error(`unexpected marker error: ${JSON.stringify(result.errors)}`);
    }
  }
});

/**
 * BUT-2169: a failed marker write erases nothing and is not a failed step; it
 * is reported in `errors` and the erasure still succeeds.
 */
test("BUT-2169: a failed marker write is an error, not a failed erasure", async () => {
  const state: FakeDbState = { auditRows: [], throwOnMarkerSet: true };
  const result = await runAccountDeletionWithDeps(
    {
      db: makeFakeDb(state),
      auth: makeFakeAuth({ deleteUserUid: null, throwOnDelete: false }),
      storage: makeFakeStorage({ deletePrefixes: [] }),
    },
    "uid-dave",
    "dave@example.com",
    "user_request",
  );
  if (!result.success || result.failedCollections.length !== 0) {
    throw new Error(`erasure must still succeed: ${JSON.stringify(result.failedCollections)}`);
  }
  if (!result.errors.some((e: string) => e.startsWith("erasure_marker: marker unavailable"))) {
    throw new Error(`marker failure must be in errors: ${JSON.stringify(result.errors)}`);
  }
});

/**
 * Audit-log row shape. ProfileViewModel + the GDPR export bundle read
 * `deletion_audit_logs` by field name; a silent rename would break both.
 */
test("BUT-788: audit log row preserves the deletion_audit_logs schema", async () => {
  const state: FakeDbState = { auditRows: [] };
  const result = await runAccountDeletionWithDeps(
    {
      db: makeFakeDb(state),
      auth: makeFakeAuth({ deleteUserUid: null, throwOnDelete: false }),
      storage: makeFakeStorage({ deletePrefixes: [] }),
    },
    "uid-bob",
    "bob@example.com",
    "I changed my mind.",
  );

  if (state.auditRows.length !== 1) {
    throw new Error(`expected 1 audit row, got ${state.auditRows.length}`);
  }
  const row = state.auditRows[0];
  if (row.userId !== "uid-bob") throw new Error("audit userId wrong");
  const expectedHash = createHash("sha256").update("bob@example.com").digest("hex");
  if (row.emailHash !== expectedHash) {
    throw new Error("emailHash not SHA-256 of caller email (PII leak risk)");
  }
  if (row.reason !== "I changed my mind.") {
    throw new Error("reason not preserved in audit row");
  }
  if (typeof row.gdprCompliant !== "boolean") {
    throw new Error("gdprCompliant must be a boolean");
  }
  if (!Array.isArray(row.deletedCollections)) {
    throw new Error("deletedCollections must be an array");
  }
  if (
    JSON.stringify(row.notCovered) !==
    '["allergy_reasons_in_others_weeks","attendee_ids_in_others_cook_events"]'
  ) {
    throw new Error(`the row must say what it does not cover: ${JSON.stringify(row.notCovered)}`);
  }
  if (result.auditLogId === null || typeof result.auditLogId !== "string") {
    throw new Error("auditLogId must be returned in the response");
  }
});

/**
 * BUT-920: a guest has no email, and the sweep passes "". The row carries a
 * null hash rather than the hash of the empty string, which every guest
 * would share; the reason says why the account went.
 */
test("BUT-920: a guest erasure (empty email) writes emailHash null", async () => {
  const state: FakeDbState = { auditRows: [] };
  await runAccountDeletionWithDeps(
    {
      db: makeFakeDb(state),
      auth: makeFakeAuth({ deleteUserUid: null, throwOnDelete: false }),
      storage: makeFakeStorage({ deletePrefixes: [] }),
    },
    "uid-guest",
    "",
    "guest_inactive_30_days",
  );
  if (state.auditRows.length !== 1) {
    throw new Error(`expected 1 audit row, got ${state.auditRows.length}`);
  }
  const row = state.auditRows[0];
  if (row.emailHash !== null) {
    throw new Error(`expected emailHash null for a guest, got ${JSON.stringify(row.emailHash)}`);
  }
  if (row.reason !== "guest_inactive_30_days") {
    throw new Error("reason not preserved in audit row");
  }
});

/**
 * BUT-920: the callable cannot run without an app, so its fallback for a token
 * with no email is pinned on source. A non-empty fallback would be hashed into
 * the audit row as if it were an address.
 */
test("BUT-920: requestAccountDeletion falls back to an empty email, not a placeholder", async () => {
  const src = fs
    .readFileSync(path.join(__dirname, "..", "account", "request-account-deletion.ts"), "utf8")
    .replace(/\/\*[\s\S]*?\*\//g, "")
    .replace(/\/\/[^\n]*/g, "");
  const reads = src.match(/request\.auth\.token\.email\s*\?\?\s*("[^"]*")/g) ?? [];
  if (reads.length !== 1 || !/\?\?\s*""$/.test(reads[0])) {
    throw new Error(`expected one \`request.auth.token.email ?? ""\`, got ${JSON.stringify(reads)}`);
  }
});

/**
 * If `auth.deleteUser` throws (e.g., user already deleted out-of-band), the
 * orchestrator records `auth_deletion` in failedCollections, marks success
 * false, but STILL writes the audit log. The audit row remains the trail
 * the GDPR officer reads if anything later needs investigation.
 */
test("BUT-788: auth.deleteUser failure → failedCollections + success=false, audit still written", async () => {
  const state: FakeDbState = { auditRows: [] };
  const authCalls: FakeAuthCalls = { deleteUserUid: null, throwOnDelete: true };
  const result = await runAccountDeletionWithDeps(
    {
      db: makeFakeDb(state),
      auth: makeFakeAuth(authCalls),
      storage: makeFakeStorage({ deletePrefixes: [] }),
    },
    "uid-charlie",
    "c@example.com",
    "user_request",
  );

  if (result.success) {
    throw new Error("expected success=false when auth.deleteUser throws");
  }
  if (!result.failedCollections.includes("auth_deletion")) {
    throw new Error("failedCollections should include 'auth_deletion'");
  }
  if (state.auditRows.length !== 1) {
    throw new Error("audit row must still be written when auth delete fails");
  }
  if (state.auditRows[0].gdprCompliant !== false) {
    throw new Error("gdprCompliant should be false when there are failedCollections");
  }
});

/**
 * BUT-2661: when a seat could not be rewritten the friendships stay, and the
 * step says so. Reported as done, tier 2 would delete the user's own friend
 * list, which `onUserDeleted` needs to try again.
 */
test("BUT-2661: a failed seat rewrite also fails the friendships step", async () => {
  const run = async (throwOnChatGroupQuery: boolean) =>
    (await runAccountDeletionWithDeps(
      {
        db: makeFakeDb({ auditRows: [], throwOnChatGroupQuery }),
        auth: makeFakeAuth({ deleteUserUid: null, throwOnDelete: false }),
        storage: makeFakeStorage({ deletePrefixes: [] }),
      },
      "uid-seat",
      "s@example.com",
      "user_request",
    )).failedCollections;

  const failed = await run(true);
  if (
    !failed.includes("chat_group_seats") ||
    !failed.includes("friendships") ||
    !failed.includes("social_requests")
  ) {
    throw new Error(`seat, friendships, and social_requests steps must all be reported: ${JSON.stringify(failed)}`);
  }
  const clean = await run(false);
  if (clean.length !== 0) {
    throw new Error(`control must be clean: ${JSON.stringify(clean)}`);
  }
});

/**
 * The audit row's `expireAt` is 180 days from now (the prior client value).
 * The TTL sweeper relies on this to clean up retention-windowed rows.
 */
test("BUT-788: audit row carries a 180-day expireAt", async () => {
  const state: FakeDbState = { auditRows: [] };
  const beforeMs = Date.now();
  await runAccountDeletionWithDeps(
    {
      db: makeFakeDb(state),
      auth: makeFakeAuth({ deleteUserUid: null, throwOnDelete: false }),
      storage: makeFakeStorage({ deletePrefixes: [] }),
    },
    "uid-d",
    "d@example.com",
    "r",
  );
  const expireAt = state.auditRows[0].expireAt as Timestamp;
  const expireMs = expireAt.toMillis();
  const expectedMs = beforeMs + 180 * 24 * 60 * 60 * 1000;
  const drift = Math.abs(expireMs - expectedMs);
  if (drift > 60_000) {
    throw new Error(`expireAt drift too large: ${drift}ms (expected ~180d)`);
  }
});


test("BUT-2046: an open moderation case is retained, and the RETURN carries it", async () => {
  const state: FakeDbState = {
    auditRows: [],
    openReportRow: {
      reporterId: "uid-bob",
      contentOwnerId: "uid-alice",
      status: "in_review",
    },
  };
  const db = makeFakeDb(state);
  const authCalls: FakeAuthCalls = { deleteUserUid: null, throwOnDelete: false };
  const storageCalls: FakeStorageCalls = { deletePrefixes: [] };

  const result = await runAccountDeletionWithDeps(
    { db, auth: makeFakeAuth(authCalls), storage: makeFakeStorage(storageCalls) },
    "uid-alice",
    "alice@example.com",
    "user_request",
  );

  // The hop OUT of the function. `retained` reaching `DeletionResult` is not
  // enough: the callable returns a hand-written allowlist, and the Art. 12(4)
  // dialog is rendered from what crosses that boundary. Nothing in the cascade
  // suite exercises this return.
  if (result.retained.length !== 1) {
    throw new Error(
      `expected one retained record on the RETURN, got ${JSON.stringify(result.retained)}`,
    );
  }
  if (result.retained[0].legalBasis !== "GDPR Art. 17(3)(e)") {
    throw new Error(`wrong basis: ${JSON.stringify(result.retained[0])}`);
  }
  // A `Timestamp` does not survive the callable boundary; the client parses a
  // string. Asserting only "is set" would pass on the wrong type.
  if (typeof result.retained[0].holdUntil !== "string") {
    throw new Error(
      `holdUntil must cross as a string, got ${typeof result.retained[0].holdUntil}`,
    );
  }
  // The Art. 12(4) notice hedges its wording on this (BUT-2047), and the hold
  // DOCUMENT never crosses the callable boundary — so the allowlist is the only
  // thing that can carry it. An ordinary hold is not provisional.
  if (result.retained[0].provisional !== false) {
    throw new Error(
      `an answered predicate must not read as provisional: ${JSON.stringify(result.retained[0])}`,
    );
  }

  // Condition A: a lawful hold is NOT a failure, which is the whole reason
  // `retained` is a field beside `failedCollections` rather than inside it.
  if (!result.success) {
    throw new Error(
      `a held erasure must still report success, failed: ${JSON.stringify(result.failedCollections)}`,
    );
  }
  if (!result.deletedCollections.includes("erasure_hold_evaluated")) {
    throw new Error(
      `expected the 'erasure_hold_evaluated' step, got ${JSON.stringify(result.deletedCollections)}`,
    );
  }
  // The audit row must not claim `user_moderation` was deleted on the same
  // erasure whose `retained` says it was kept — two answers about one document.
  if (result.deletedCollections.includes("user_moderation")) {
    throw new Error(
      "a held erasure must not report user_moderation as deleted",
    );
  }
  if (result.deletedCollections.includes("reports_content_owner")) {
    throw new Error(
      "a held erasure must not anonymize reports_content_owner",
    );
  }
  // The audit row is the operator's only record of the hold, and no other test
  // reads it: deleting the `retained:` mapping from `writeDeletionAuditLog`
  // leaves every other suite green.
  const audit = state.auditRows[0] as unknown as {
    gdprCompliant: boolean;
    retained: unknown[];
  };
  if (audit.gdprCompliant !== true) {
    throw new Error("a lawful hold must not flip gdprCompliant");
  }
  if (!Array.isArray(audit.retained) || audit.retained.length !== 1) {
    throw new Error(
      `audit row lost 'retained': ${JSON.stringify(audit.retained)}`,
    );
  }
  // The FIELDS, not only the count. `writeDeletionAuditLog` builds its own
  // hand-written projection — the third of three for this record — so a field
  // reaching the callable's return does not reach the ops row by itself.
  const keptRow = audit.retained[0] as {
    resourceType?: string;
    provisional?: boolean;
  };
  if (keptRow.resourceType !== "user_moderation") {
    throw new Error(`audit row lost resourceType: ${JSON.stringify(keptRow)}`);
  }
  if (keptRow.provisional !== false) {
    throw new Error(
      `the ops row must be able to tell a decided hold from an undecidable one: ${JSON.stringify(keptRow)}`,
    );
  }

  // The `held` ARGUMENT, graded at the call site. Production returns from
  // `deleteModerationSystemEvents` BEFORE the `details.contentOwnerId` sweep
  // when held, so that query's absence is the argument arriving. Dropping the
  // third argument compiles (`held = false`) and is green everywhere else —
  // the deleter's own scenarios call the function directly and never see the
  // wiring.
  const owner = (state.queries ?? []).filter(
    ([c, f]) => c === "system_events" && f === "details.contentOwnerId",
  );
  if (owner.length !== 0) {
    throw new Error(
      "a held erasure must not sweep system_events on details.contentOwnerId",
    );
  }
  // And the reporter leg DID run — the hold is one-directional, so its absence
  // would mean the whole step was skipped rather than the argument honoured.
  const reporter = (state.queries ?? []).filter(
    ([c, f]) => c === "system_events" && f === "details.reporterId",
  );
  if (reporter.length === 0) {
    throw new Error(
      "the reporter leg must still run under a hold — one-directional by design",
    );
  }
});

test("BUT-2047: an undecidable predicate crosses as a PROVISIONAL hold", async () => {
  const state: FakeDbState = { auditRows: [], throwOnReportsQuery: true };
  const db = makeFakeDb(state);
  const authCalls: FakeAuthCalls = { deleteUserUid: null, throwOnDelete: false };
  const storageCalls: FakeStorageCalls = { deletePrefixes: [] };

  const result = await runAccountDeletionWithDeps(
    { db, auth: makeFakeAuth(authCalls), storage: makeFakeStorage(storageCalls) },
    "uid-alice",
    "alice@example.com",
    "user_request",
  );

  // Held, because an unanswerable question must not resolve to "nothing kept".
  if (result.retained.length !== 1) {
    throw new Error(
      `an undecidable predicate must still hold: ${JSON.stringify(result.retained)}`,
    );
  }
  // And flagged, because the Art. 12(4) notice hedges its wording on this
  // (BUT-2047). The hold DOCUMENT never crosses the callable boundary, so this
  // allowlist is the only thing that can carry it.
  if (result.retained[0].provisional !== true) {
    throw new Error(
      `an undecidable predicate must read as provisional: ${JSON.stringify(result.retained[0])}`,
    );
  }
  // And the ops row carries the same answer, which is the arm that makes the
  // assertion in the sibling test discriminate rather than pin a constant.
  const auditRow = (state.auditRows[0] as unknown as {
    retained: Array<{ provisional?: boolean }>;
  }).retained[0];
  if (auditRow?.provisional !== true) {
    throw new Error(
      `audit row must record the hold as provisional: ${JSON.stringify(auditRow)}`,
    );
  }
  // The erasure reports itself incomplete — the failure costs the REPORT, not
  // the answer.
  if (result.success) {
    throw new Error("a failed hold evaluation must not report success");
  }
});

test("BUT-2046: with no open case the return is unchanged — retained is empty", async () => {
  const state: FakeDbState = { auditRows: [] };
  const db = makeFakeDb(state);
  const authCalls: FakeAuthCalls = { deleteUserUid: null, throwOnDelete: false };
  const storageCalls: FakeStorageCalls = { deletePrefixes: [] };

  const result = await runAccountDeletionWithDeps(
    { db, auth: makeFakeAuth(authCalls), storage: makeFakeStorage(storageCalls) },
    "uid-alice",
    "alice@example.com",
    "user_request",
  );

  if (result.retained.length !== 0) {
    throw new Error(
      `no open case must retain nothing, got ${JSON.stringify(result.retained)}`,
    );
  }
  // The positive control for the assertion above: with no hold, the owner leg
  // IS swept. Without this, "the query is absent" would pass on a run that
  // never reached the step at all.
  const owner = (state.queries ?? []).filter(
    ([c, f]) => c === "system_events" && f === "details.contentOwnerId",
  );
  if (owner.length === 0) {
    throw new Error(
      "an unheld erasure must sweep system_events on details.contentOwnerId",
    );
  }
});

test("2026-09-18: a report the erased user FILED in an open case is retained, and the RETURN carries it", async () => {
  const state: FakeDbState = {
    auditRows: [],
    filedReportRow: {
      reporterId: "uid-alice",
      contentOwnerId: "uid-bob",
      status: "new",
    },
  };
  const db = makeFakeDb(state);
  const authCalls: FakeAuthCalls = { deleteUserUid: null, throwOnDelete: false };
  const storageCalls: FakeStorageCalls = { deletePrefixes: [] };

  const result = await runAccountDeletionWithDeps(
    { db, auth: makeFakeAuth(authCalls), storage: makeFakeStorage(storageCalls) },
    "uid-alice",
    "alice@example.com",
    "user_request",
  );

  const kept = result.retained.filter(
    (r: { resourceType: string }) => r.resourceType === "reports",
  );
  if (kept.length !== 1) {
    throw new Error(
      `expected one reporter-side retained record, got ${JSON.stringify(result.retained)}`,
    );
  }
  if (kept[0].legalBasis !== "GDPR Art. 17(3)(b)") {
    throw new Error(`wrong basis: ${JSON.stringify(kept[0])}`);
  }
  if (typeof kept[0].holdUntil !== "string" || kept[0].provisional !== false) {
    throw new Error(`malformed record: ${JSON.stringify(kept[0])}`);
  }
  // It is not the REPORTED person's hold: nothing else was retained.
  if (result.retained.length !== 1) {
    throw new Error(`unexpected extra record: ${JSON.stringify(result.retained)}`);
  }
  if (!result.success) {
    throw new Error(`a kept report is not a failure: ${JSON.stringify(result.failedCollections)}`);
  }
});

test("2026-09-18: a report the erased user FILED in a CLOSED case retains nothing", async () => {
  const state: FakeDbState = {
    auditRows: [],
    filedReportRow: {
      reporterId: "uid-alice",
      contentOwnerId: "uid-bob",
      status: "closed",
    },
  };
  const db = makeFakeDb(state);
  const authCalls: FakeAuthCalls = { deleteUserUid: null, throwOnDelete: false };
  const storageCalls: FakeStorageCalls = { deletePrefixes: [] };

  const result = await runAccountDeletionWithDeps(
    { db, auth: makeFakeAuth(authCalls), storage: makeFakeStorage(storageCalls) },
    "uid-alice",
    "alice@example.com",
    "user_request",
  );

  if (result.retained.length !== 0) {
    throw new Error(
      `a closed case must retain nothing, got ${JSON.stringify(result.retained)}`,
    );
  }
});

// ---- BUT-920: the recent-sign-in gate and guests ----

const NOW_SEC = 1_800_000_000;

function signInRefusal(
  provider: string | undefined,
  authTime: number | undefined,
  linkedProviders = 0,
): { code?: string; message?: string; details?: { code?: string } } | null {
  const token: Record<string, unknown> = {};
  if (provider !== undefined) token.firebase = { sign_in_provider: provider };
  if (authTime !== undefined) token.auth_time = authTime;
  try {
    assertRecentSignIn({ uid: "u", token }, NOW_SEC, linkedProviders);
    return null;
  } catch (err) {
    return err as { code?: string; message?: string; details?: { code?: string } };
  }
}

test("BUT-920: a guest's token older than the re-auth window is accepted", async () => {
  const e = signInRefusal("anonymous", NOW_SEC - 30 * 24 * 60 * 60);
  if (e !== null) throw new Error(`guest refused: ${e.code} ${e.message}`);
});

test("BUT-920: an anonymous token for an account that has since linked a provider is refused requires-recent-login", async () => {
  const e = signInRefusal("anonymous", NOW_SEC - REAUTH_MAX_AGE_SECONDS - 1, 1);
  if (e?.code !== "failed-precondition" || e.details?.code !== "requires-recent-login") {
    throw new Error(`expected requires-recent-login, got ${JSON.stringify(e)}`);
  }
});

test("BUT-920: a password token older than the re-auth window is still refused requires-recent-login", async () => {
  const e = signInRefusal("password", NOW_SEC - REAUTH_MAX_AGE_SECONDS - 1);
  if (e?.code !== "failed-precondition" || e.details?.code !== "requires-recent-login") {
    throw new Error(`expected requires-recent-login, got ${JSON.stringify(e)}`);
  }
  const fresh = signInRefusal("password", NOW_SEC - REAUTH_MAX_AGE_SECONDS);
  if (fresh !== null) throw new Error(`a token exactly at the window must pass, got ${fresh.message}`);
});

test("BUT-920: the exemption is the anonymous provider only", async () => {
  for (const provider of ["google.com", "apple.com", "custom", undefined]) {
    const e = signInRefusal(provider, NOW_SEC - REAUTH_MAX_AGE_SECONDS - 1);
    if (e?.details?.code !== "requires-recent-login") {
      throw new Error(`${provider}: expected requires-recent-login, got ${JSON.stringify(e)}`);
    }
  }
  const missing = signInRefusal("password", undefined);
  if (missing?.code !== "unauthenticated") {
    throw new Error(`a non-guest without auth_time must be refused, got ${JSON.stringify(missing)}`);
  }
});

test("BUT-920: the callable refuses a stale password token before any read", async () => {
  let caught: { code?: string; details?: { code?: string } } | null = null;
  try {
    await requestAccountDeletion.run({
      auth: {
        uid: "u",
        token: {
          firebase: { sign_in_provider: "password" },
          auth_time: Math.floor(Date.now() / 1000) - REAUTH_MAX_AGE_SECONDS - 60,
        },
      },
      data: {},
    });
  } catch (err) {
    caught = err as { code?: string; details?: { code?: string } };
  }
  if (caught?.details?.code !== "requires-recent-login") {
    throw new Error(`expected requires-recent-login, got ${JSON.stringify(caught)}`);
  }
});

// The accepting branch goes on to the cascade on the module's real Firestore,
// so the callable's use of the gate is pinned on source.
test("BUT-920: the callable passes its caller to assertRecentSignIn before resolving the reason", async () => {
  const src = fs
    .readFileSync(path.resolve(__dirname, "..", "account", "request-account-deletion.ts"), "utf8")
    .replace(/\/\*[\s\S]*?\*\//g, "")
    .replace(/\/\/[^\n]*/g, "");
  const call = "assertRecentSignIn(request.auth, Math.floor(Date.now() / 1000), linkedProviders);";
  const lookup = "(await getAuth().getUser(request.auth.uid)).providerData.length";
  if (src.split(lookup).length - 1 !== 1 || src.indexOf(lookup) > src.indexOf(call)) {
    throw new Error("the guest exemption must be confirmed against the Auth record before the gate");
  }
  if (src.split(call).length - 1 !== 1) throw new Error(`expected exactly one ${call}`);
  const reasonAt = src.indexOf("await resolveDeletionReason(db");
  if (reasonAt < 0 || src.indexOf(call) > reasonAt) {
    throw new Error("assertRecentSignIn must run before the reason is resolved");
  }
});

async function scheduleRefusal(
  provider: string,
  authTime: number,
): Promise<{ code?: string; message?: string; details?: { code?: string } } | null> {
  try {
    await scheduleAccountDeletion.run({
      auth: { uid: "u", token: { firebase: { sign_in_provider: provider }, auth_time: authTime } },
      data: {},
    });
    return null;
  } catch (err) {
    return err as { code?: string; message?: string; details?: { code?: string } };
  }
}

test("BUT-920: scheduleAccountDeletion refuses a guest, fresh token or stale, before any read", async () => {
  const nowSec = Math.floor(Date.now() / 1000);
  for (const authTime of [nowSec, nowSec - REAUTH_MAX_AGE_SECONDS - 60]) {
    const e = await scheduleRefusal("anonymous", authTime);
    if (e?.code !== "failed-precondition" || e.details?.code !== "guest-use-immediate-deletion") {
      throw new Error(`auth_time ${authTime}: expected guest-use-immediate-deletion, got ${JSON.stringify(e)}`);
    }
  }
});

test("BUT-920 control: scheduleAccountDeletion still meets a stale password token with requires-recent-login", async () => {
  const e = await scheduleRefusal("password", Math.floor(Date.now() / 1000) - REAUTH_MAX_AGE_SECONDS - 60);
  if (e?.details?.code !== "requires-recent-login") {
    throw new Error(`expected requires-recent-login, got ${JSON.stringify(e)}`);
  }
});

/**
 * Hushållet del 3a: a grant document as `grantDocument` writes it, opening
 * [recipeId] to [readers] of household `h1` for the current week.
 */
function seededGrant(ownerId: string, recipeId: string, readers: string[]) {
  const week = currentWeekKey(new Date());
  const doc = grantDocument(ownerId, recipeId, {
    h1: { weeks: { [week]: "owner" }, readers },
  }, mondayOf(week));
  if (doc === null) throw new Error("fixture: grantDocument returned null");
  return doc;
}

test("Hushållet del 3a: the cascade deletes own grants and removes the uid as a reader", async () => {
  const own = "recipe_household_access/uid-gina/household_recipe_grants/r1";
  const others = "recipe_household_access/uid-owner/household_recipe_grants/r2";
  const grants = new Map<string, Record<string, unknown>>([
    [own, seededGrant("uid-gina", "r1", ["uid-hugo"])],
    [others, seededGrant("uid-owner", "r2", ["uid-gina", "uid-hugo"])],
  ]);
  if (!(grants.get(others)?.readerIds as string[]).includes("uid-gina")) {
    throw new Error("fixture: the other owner's grant must name uid-gina as a reader");
  }
  const authCalls: FakeAuthCalls = { deleteUserUid: null, throwOnDelete: false };
  const result = await runAccountDeletionWithDeps(
    {
      db: makeFakeDb({ auditRows: [], grants }),
      auth: makeFakeAuth(authCalls),
      storage: makeFakeStorage({ deletePrefixes: [] }),
    },
    "uid-gina",
    "gina@example.com",
    "user_request",
  );

  if (grants.has(own)) throw new Error("the erased user's own grant must be deleted");
  const kept = grants.get(others);
  if (kept === undefined) throw new Error("the other owner's grant must stay for uid-hugo");
  if ((kept.readerIds as string[]).includes("uid-gina") ||
      !(kept.readerIds as string[]).includes("uid-hugo")) {
    throw new Error(`readerIds must lose only uid-gina: ${JSON.stringify(kept.readerIds)}`);
  }
  const readers = (kept.byHousehold as Record<string, { readers: string[] }>).h1.readers;
  if (readers.includes("uid-gina")) {
    throw new Error(`byHousehold.h1.readers must lose uid-gina: ${JSON.stringify(readers)}`);
  }
  if (result.failedCollections.length !== 0) {
    throw new Error(`expected no failed collections: ${JSON.stringify(result.failedCollections)}`
      + ` — errors: ${JSON.stringify(result.errors)}`);
  }
  if (authCalls.deleteUserUid !== "uid-gina") throw new Error("auth.deleteUser must run");
});

test("Hushållet del 3a: a grant probe that cannot read reports residue and auth still runs", async () => {
  const authCalls: FakeAuthCalls = { deleteUserUid: null, throwOnDelete: false };
  const result = await runAccountDeletionWithDeps(
    {
      db: makeFakeDb({ auditRows: [], grants: new Map(), throwOnGrantProbe: true }),
      auth: makeFakeAuth(authCalls),
      storage: makeFakeStorage({ deletePrefixes: [] }),
    },
    "uid-ivan",
    "ivan@example.com",
    "user_request",
  );
  if (!result.failedCollections.includes("residual_data_detected")) {
    throw new Error(`expected residual_data_detected: ${JSON.stringify(result.failedCollections)}`);
  }
  if (result.failedCollections.includes("household_recipe_grants")) {
    throw new Error("the throw must reach only the probe, not the erasure step");
  }
  if (authCalls.deleteUserUid !== "uid-ivan") throw new Error("auth.deleteUser must still run");
});

test("Hushållet del 3b: the cascade deletes own share and index, and removes the uid as reader and sharer", async () => {
  const shares = new Map<string, Record<string, unknown>>([
    ["recipe_household_share/uid-gina", {
      ownerId: "uid-gina", householdIds: ["h1"], readerIds: ["uid-hugo"], readers: { h1: ["uid-hugo"] },
    }],
    ["recipe_household_index/uid-gina", { schemaVersion: 1, recipes: {}, count: 0 }],
    ["recipe_household_share/uid-owner", {
      ownerId: "uid-owner", householdIds: ["h1"],
      readerIds: ["uid-gina", "uid-hugo"], readers: { h1: ["uid-gina", "uid-hugo"] },
    }],
    ["households/h1", { recipeSharerIds: ["uid-gina", "uid-owner"] }],
  ]);
  const authCalls: FakeAuthCalls = { deleteUserUid: null, throwOnDelete: false };
  const result = await runAccountDeletionWithDeps(
    {
      db: makeFakeDb({ auditRows: [], shares }),
      auth: makeFakeAuth(authCalls),
      storage: makeFakeStorage({ deletePrefixes: [] }),
    },
    "uid-gina",
    "gina@example.com",
    "user_request",
  );

  if (shares.has("recipe_household_share/uid-gina")) throw new Error("the erased user's share must be deleted");
  if (shares.has("recipe_household_index/uid-gina")) throw new Error("the erased user's index must be deleted");
  const kept = shares.get("recipe_household_share/uid-owner");
  if (kept === undefined) throw new Error("the other owner's share must stay for uid-hugo");
  if (JSON.stringify(kept.readerIds) !== JSON.stringify(["uid-hugo"])) {
    throw new Error(`readerIds must lose only uid-gina: ${JSON.stringify(kept.readerIds)}`);
  }
  const readers = (kept.readers as Record<string, string[]>).h1;
  if (JSON.stringify(readers) !== JSON.stringify(["uid-hugo"])) {
    throw new Error(`readers.h1 must lose only uid-gina: ${JSON.stringify(readers)}`);
  }
  const sharers = shares.get("households/h1")?.recipeSharerIds;
  if (JSON.stringify(sharers) !== JSON.stringify(["uid-owner"])) {
    throw new Error(`recipeSharerIds must lose only uid-gina: ${JSON.stringify(sharers)}`);
  }
  if (result.failedCollections.length !== 0) {
    throw new Error(`expected no failed collections: ${JSON.stringify(result.failedCollections)}`
      + ` — errors: ${JSON.stringify(result.errors)}`);
  }
  if (authCalls.deleteUserUid !== "uid-gina") throw new Error("auth.deleteUser must run");
});

test("Hushållet del 3b: a share probe that cannot read reports residue and auth still runs", async () => {
  const authCalls: FakeAuthCalls = { deleteUserUid: null, throwOnDelete: false };
  const result = await runAccountDeletionWithDeps(
    {
      db: makeFakeDb({ auditRows: [], shares: new Map(), throwOnShareProbe: true }),
      auth: makeFakeAuth(authCalls),
      storage: makeFakeStorage({ deletePrefixes: [] }),
    },
    "uid-ivan",
    "ivan@example.com",
    "user_request",
  );
  if (!result.failedCollections.includes("residual_data_detected")) {
    throw new Error(`expected residual_data_detected: ${JSON.stringify(result.failedCollections)}`);
  }
  if (result.failedCollections.includes("household_recipe_shares")) {
    throw new Error("the throw must reach only the probe, not the erasure step");
  }
  if (authCalls.deleteUserUid !== "uid-ivan") throw new Error("auth.deleteUser must still run");
});

async function run(): Promise<void> {
  console.log("BUT-788: requestAccountDeletion orchestrator tests\n");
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
