/**
 * BUT-2800: `onAdminGranted` / `onAdminRevoked` retry, live-state convergence,
 * and error semantics.
 *
 * Verifies:
 *   1. Granting / revoking updates the `admin` custom claim while preserving
 *      unrelated custom claims.
 *   2. Out-of-order retry of `onAdminGranted` after `admins/{uid}` is deleted
 *      does NOT re-grant admin (and revokes if still present); out-of-order
 *      retry of `onAdminRevoked` after re-grant does NOT revoke admin.
 *   3. Idempotent re-delivery when the claim already matches live `admins/{uid}`
 *      does not call `setCustomUserClaims`.
 *   4. Transient Auth errors are RE-THROWN (so `retry: true` retries them).
 *   5. Permanent `auth/user-not-found` errors are logged and NOT thrown (so a
 *      stray `admins/{uid}` doc does not retry until expiry).
 *   6. Expired events log `cascade.abandoned` and return without calling Auth.
 *
 * Run with: npx ts-node src/__tests__/sync-admin-claim.test.ts
 */

import { getApps, initializeApp } from "firebase-admin/app";
import {
  AdminClaimAuth,
  AdminClaimDb,
  onAdminGranted,
  onAdminRevoked,
  syncAdminClaimWithDeps,
} from "../admin/sync-admin-claim";
import { CASCADE_ABANDONED_LOG } from "../shared/cascade-abandoned";
import { CASCADE_MAX_EVENT_AGE_MS } from "../shared/with-timeout";
import { printedErrorLines } from "./_printed-error-lines";
import { assertEqual, runTests, UnitCase } from "./_unit-runner";

if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-sync-admin-claim" });
}

function makeFakeDb(adminUids: string[]): AdminClaimDb {
  const admins = new Set(adminUids);
  return {
    collection(name: string) {
      return {
        doc(id: string) {
          return {
            async get() {
              return { exists: name === "admins" && admins.has(id) };
            },
          };
        },
      };
    },
  };
}

function makeFakeAuth(
  initialClaims: Record<string, unknown>,
  opts: { getError?: Error; setError?: Error } = {},
): { auth: AdminClaimAuth; calls: Array<{ uid: string; claims: Record<string, unknown> }> } {
  const calls: Array<{ uid: string; claims: Record<string, unknown> }> = [];
  const auth = {
    async getUser(_uid: string) {
      if (opts.getError) throw opts.getError;
      return { customClaims: { ...initialClaims } };
    },
    async setCustomUserClaims(uid: string, claims: Record<string, unknown> | null) {
      if (opts.setError) throw opts.setError;
      calls.push({ uid, claims: { ...(claims ?? {}) } });
    },
  } as unknown as AdminClaimAuth;
  return { auth, calls };
}

const OLD_TIME = new Date(Date.now() - CASCADE_MAX_EVENT_AGE_MS - 60_000).toISOString();

const cases: UnitCase[] = [
  {
    name: "live admins/{uid} present grants admin: true and preserves existing custom claims",
    fn: async () => {
      const db = makeFakeDb(["u-1"]);
      const { auth, calls } = makeFakeAuth({ ageCompliant: true });
      const changed = await syncAdminClaimWithDeps({ db, auth }, "u-1");
      assertEqual(changed, true, "changed");
      assertEqual(calls.length, 1, "one setCustomUserClaims call");
      assertEqual(
        JSON.stringify(calls[0].claims),
        JSON.stringify({ ageCompliant: true, admin: true }),
        "merged claims",
      );
    },
  },
  {
    name: "live admins/{uid} absent revokes admin claim and preserves existing custom claims",
    fn: async () => {
      const db = makeFakeDb([]);
      const { auth, calls } = makeFakeAuth({ ageCompliant: true, admin: true });
      const changed = await syncAdminClaimWithDeps({ db, auth }, "u-1");
      assertEqual(changed, true, "changed");
      assertEqual(calls.length, 1, "one setCustomUserClaims call");
      assertEqual(
        JSON.stringify(calls[0].claims),
        JSON.stringify({ ageCompliant: true }),
        "remaining claims",
      );
    },
  },
  {
    name: "out-of-order retry after revocation never re-grants admin: true",
    fn: async () => {
      // admins/u-1 was deleted and onAdminRevoked already cleared the claim;
      // a late retry of onAdminGranted must see liveSnap.exists === false and do nothing.
      const db = makeFakeDb([]);
      const { auth, calls } = makeFakeAuth({ ageCompliant: true });
      const changed = await syncAdminClaimWithDeps({ db, auth }, "u-1");
      assertEqual(changed, false, "no change after revocation");
      assertEqual(calls.length, 0, "does not re-grant admin");
    },
  },
  {
    name: "out-of-order retry after re-grant never revokes admin: true",
    fn: async () => {
      // admins/u-1 was re-created and granted; a late retry of onAdminRevoked
      // must see liveSnap.exists === true and leave admin: true intact.
      const db = makeFakeDb(["u-1"]);
      const { auth, calls } = makeFakeAuth({ ageCompliant: true, admin: true });
      const changed = await syncAdminClaimWithDeps({ db, auth }, "u-1");
      assertEqual(changed, false, "no change after re-grant");
      assertEqual(calls.length, 0, "does not revoke admin");
    },
  },
  {
    name: "transient setCustomUserClaims failure is re-thrown to trigger retry",
    fn: async () => {
      const db = makeFakeDb(["u-1"]);
      const { auth } = makeFakeAuth({}, {
        setError: Object.assign(new Error("backend unavailable"), { code: "auth/internal-error" }),
      });
      let threw = false;
      try {
        await syncAdminClaimWithDeps({ db, auth }, "u-1");
      } catch {
        threw = true;
      }
      assertEqual(threw, true, "transient error must throw");
    },
  },
  {
    name: "permanent auth/user-not-found does not throw (avoids retry loop)",
    fn: async () => {
      const db = makeFakeDb(["missing-uid"]);
      const { auth, calls } = makeFakeAuth({}, {
        getError: Object.assign(new Error("no user"), { code: "auth/user-not-found" }),
      });
      const changed = await syncAdminClaimWithDeps({ db, auth }, "missing-uid");
      assertEqual(changed, false, "not changed");
      assertEqual(calls.length, 0, "no claim write");
    },
  },
  {
    name: "expired events log cascade.abandoned and skip Auth/Firestore calls",
    fn: async () => {
      for (const [name, trigger] of [
        ["onAdminGranted", onAdminGranted],
        ["onAdminRevoked", onAdminRevoked],
      ] as const) {
        const { lines, error } = await printedErrorLines(() =>
          (trigger as unknown as { run: (e: unknown) => Promise<void> }).run({
            time: OLD_TIME,
            params: { uid: "u-secret" },
          }),
        );
        assertEqual(error, undefined, `${name} did not throw`);
        assertEqual(
          JSON.stringify(lines),
          JSON.stringify([
            { severity: "ERROR", message: CASCADE_ABANDONED_LOG, cascade: name, eventTime: OLD_TIME },
          ]),
          `${name} logged cascade.abandoned without uid`,
        );
      }
    },
  },
];

void runTests("BUT-2800: sync-admin-claim retry and age guard", cases);
