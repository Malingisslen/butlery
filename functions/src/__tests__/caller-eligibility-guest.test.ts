/**
 * BUT-920: guests (Firebase anonymous sign-in) are refused by the social
 * callables' eligibility gates in `shared/caller-eligibility.ts`.
 *
 * The age refusal and the guest refusal share the `permission-denied` code, so
 * every refusal here is identified by its message: an anonymous caller holding
 * `ageCompliant: true` can only be refused by the guest branch.
 *
 * Run: npx ts-node src/__tests__/caller-eligibility-guest.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import { runTests, UnitCase, assertEqual } from "./_unit-runner";
import {
  assertNotGuest,
  assertAgeCompliant,
  CallerAuth,
} from "../shared/caller-eligibility";
import { joinGroupHousehold } from "../family/join-group-household";
import { startHouseholdWeek } from "../family/start-household-week";
import { setHouseholdRecipeShare } from "../family/set-household-recipe-share";
import { mergeOwnPantryIntoHousehold } from "../family/merge-own-pantry";
import { mergeOwnMealBoxesIntoHousehold } from "../family/merge-own-meal-boxes";
import { setHomeHousehold } from "../family/set-home-household";
import * as rateLimiter from "../middleware/rate_limiter";
import { RATE_LIMIT_CONFIGS } from "../middleware/rate_limiter";

/**
 * Source with comments removed, so a commented-out call is not counted. Naive
 * about comment markers inside string literals.
 */
function stripComments(src: string): string {
  return src.replace(/\/\*[\s\S]*?\*\//g, "").replace(/\/\/[^\n]*/g, "");
}

type GatedCallable =
  | typeof joinGroupHousehold
  | typeof startHouseholdWeek
  | typeof setHouseholdRecipeShare
  | typeof mergeOwnPantryIntoHousehold
  | typeof mergeOwnMealBoxesIntoHousehold
  | typeof setHomeHousehold;

/**
 * Runs a callable's body with `enforceRateLimit` swapped for a recorder that
 * throws, so a caller that got past the eligibility gate shows up as the
 * sentinel and never reaches Firestore.
 */
async function runGated(
  callable: GatedCallable,
  auth: CallerAuth,
  data: Record<string, unknown>,
): Promise<{
  err: { code?: string; message?: string } | null;
  limiterCalls: number;
  limiterArgs: unknown[][];
}> {
  const mutable = rateLimiter as { enforceRateLimit: unknown };
  const real = mutable.enforceRateLimit;
  let limiterCalls = 0;
  const limiterArgs: unknown[][] = [];
  mutable.enforceRateLimit = async (...args: unknown[]) => {
    limiterCalls++;
    limiterArgs.push(args);
    throw new Error("sentinel: reached the rate limiter");
  };
  try {
    await (callable.run as (req: unknown) => Promise<unknown>)({ auth, data });
    return { err: null, limiterCalls, limiterArgs };
  } catch (err) {
    return { err: err as { code?: string; message?: string }, limiterCalls, limiterArgs };
  } finally {
    mutable.enforceRateLimit = real;
  }
}

const runJoin = (auth: CallerAuth) =>
  runGated(joinGroupHousehold, auth, { ownerId: "owner", groupId: "group" });
const runStart = (auth: CallerAuth) =>
  runGated(startHouseholdWeek, auth, { householdId: "household" });
const runShare = (auth: CallerAuth) =>
  runGated(setHouseholdRecipeShare, auth, { householdId: "household", on: true });
const runMerge = (auth: CallerAuth) =>
  runGated(mergeOwnPantryIntoHousehold, auth, {});
const runMergeBoxes = (auth: CallerAuth) =>
  runGated(mergeOwnMealBoxesIntoHousehold, auth, {});
const runSetHome = (auth: CallerAuth) =>
  runGated(setHomeHousehold, auth, { householdId: "household" });

/**
 * The limiter was asked about the caller under the callable's own key, and
 * that key has its own bucket: a key missing from `RATE_LIMIT_CONFIGS` falls
 * back to the shared `default` one.
 */
function assertOwnLimiterKey(limiterArgs: unknown[][], key: string): void {
  assertEqual(limiterArgs[0]?.[0], passwordWithClaim.uid, "limiter uid");
  assertEqual(limiterArgs[0]?.[1], key, "limiter key");
  assertEqual(Object.prototype.hasOwnProperty.call(RATE_LIMIT_CONFIGS, key), true,
    `${key} in RATE_LIMIT_CONFIGS`);
}

function refusal(fn: () => void): { code?: string; message?: string } | null {
  try {
    fn();
    return null;
  } catch (err) {
    return err as { code?: string; message?: string };
  }
}

const anonymousWithClaim: CallerAuth = {
  uid: "guest",
  token: { ageCompliant: true, firebase: { sign_in_provider: "anonymous" } },
};
const passwordWithClaim: CallerAuth = {
  uid: "full",
  token: { ageCompliant: true, firebase: { sign_in_provider: "password" } },
};

const cases: UnitCase[] = [
  {
    name: "assertNotGuest refuses an anonymous token with permission-denied guest-not-allowed",
    fn: () => {
      const e = refusal(() =>
        assertNotGuest({ uid: "g", token: { firebase: { sign_in_provider: "anonymous" } } }),
      );
      assertEqual(e?.code, "permission-denied", "code");
      assertEqual(e?.message, "guest-not-allowed", "message");
    },
  },
  {
    name: "assertAgeCompliant refuses an anonymous token even with ageCompliant:true, via the guest branch",
    fn: () => {
      const e = refusal(() => assertAgeCompliant(anonymousWithClaim));
      assertEqual(e?.code, "permission-denied", "code");
      assertEqual(e?.message, "guest-not-allowed", "message");
    },
  },
  {
    name: "a password-provider token with the claim passes both gates",
    fn: () => {
      assertEqual(refusal(() => assertNotGuest(passwordWithClaim)), null, "assertNotGuest");
      assertEqual(refusal(() => assertAgeCompliant(passwordWithClaim)), null, "assertAgeCompliant");
    },
  },
  {
    name: "assertNotGuest allows a token with no firebase field, and no auth at all",
    fn: () => {
      assertEqual(refusal(() => assertNotGuest({ uid: "u", token: {} })), null, "empty token");
      assertEqual(refusal(() => assertNotGuest({ uid: "u" })), null, "no token");
      assertEqual(refusal(() => assertNotGuest(undefined)), null, "no auth");
    },
  },
  {
    name: "control: a non-guest without the claim is still refused by the AGE branch",
    fn: () => {
      const e = refusal(() =>
        assertAgeCompliant({ uid: "u", token: { firebase: { sign_in_provider: "password" } } }),
      );
      assertEqual(e?.code, "permission-denied", "code");
      assertEqual(
        e?.message,
        "Account is not age-verified for social features.",
        "message",
      );
    },
  },
  {
    name: "joinGroupHousehold refuses a guest holding ageCompliant:true before the rate limiter",
    fn: async () => {
      const { err, limiterCalls } = await runJoin(anonymousWithClaim);
      assertEqual(err?.code, "permission-denied", "code");
      assertEqual(err?.message, "guest-not-allowed", "message");
      assertEqual(limiterCalls, 0, "limiter calls");
    },
  },
  {
    name: "control: joinGroupHousehold lets a password caller with the claim through to the rate limiter, under its own key",
    fn: async () => {
      const { err, limiterCalls, limiterArgs } = await runJoin(passwordWithClaim);
      assertEqual(err?.message, "sentinel: reached the rate limiter", "message");
      assertEqual(limiterCalls, 1, "limiter calls");
      assertOwnLimiterKey(limiterArgs, "joinGroupHousehold");
    },
  },
  {
    name: "startHouseholdWeek refuses a guest holding ageCompliant:true before the rate limiter",
    fn: async () => {
      const { err, limiterCalls } = await runStart(anonymousWithClaim);
      assertEqual(err?.code, "permission-denied", "code");
      assertEqual(err?.message, "guest-not-allowed", "message");
      assertEqual(limiterCalls, 0, "limiter calls");
    },
  },
  {
    name: "startHouseholdWeek refuses a non-guest without ageCompliant before the rate limiter",
    fn: async () => {
      const { err, limiterCalls } = await runStart({
        uid: "u",
        token: { firebase: { sign_in_provider: "password" } },
      });
      assertEqual(err?.message, "Account is not age-verified for social features.", "message");
      assertEqual(limiterCalls, 0, "limiter calls");
    },
  },
  {
    name: "control: startHouseholdWeek lets a password caller with the claim through to the rate limiter, under its own key",
    fn: async () => {
      const { err, limiterCalls, limiterArgs } = await runStart(passwordWithClaim);
      assertEqual(err?.message, "sentinel: reached the rate limiter", "message");
      assertEqual(limiterCalls, 1, "limiter calls");
      assertOwnLimiterKey(limiterArgs, "startHouseholdWeek");
    },
  },
  {
    name: "setHouseholdRecipeShare refuses a guest holding ageCompliant:true before the rate limiter",
    fn: async () => {
      const { err, limiterCalls } = await runShare(anonymousWithClaim);
      assertEqual(err?.code, "permission-denied", "code");
      assertEqual(err?.message, "guest-not-allowed", "message");
      assertEqual(limiterCalls, 0, "limiter calls");
    },
  },
  {
    name: "setHouseholdRecipeShare refuses a non-guest without ageCompliant before the rate limiter",
    fn: async () => {
      const { err, limiterCalls } = await runShare({
        uid: "u",
        token: { firebase: { sign_in_provider: "password" } },
      });
      assertEqual(err?.message, "Account is not age-verified for social features.", "message");
      assertEqual(limiterCalls, 0, "limiter calls");
    },
  },
  {
    name: "setHouseholdRecipeShare refuses a malformed request before the rate limiter",
    fn: async () => {
      const { err, limiterCalls } = await runGated(setHouseholdRecipeShare, passwordWithClaim,
        { householdId: "household", on: "yes" });
      assertEqual(err?.code, "invalid-argument", "code");
      assertEqual(limiterCalls, 0, "limiter calls");
    },
  },
  {
    name: "control: setHouseholdRecipeShare lets a password caller with the claim through to the rate limiter, under its own key",
    fn: async () => {
      const { err, limiterCalls, limiterArgs } = await runShare(passwordWithClaim);
      assertEqual(err?.message, "sentinel: reached the rate limiter", "message");
      assertEqual(limiterCalls, 1, "limiter calls");
      assertOwnLimiterKey(limiterArgs, "setHouseholdRecipeShare");
    },
  },
  {
    name: "mergeOwnPantryIntoHousehold refuses a guest holding ageCompliant:true before the rate limiter",
    fn: async () => {
      const { err, limiterCalls } = await runMerge(anonymousWithClaim);
      assertEqual(err?.code, "permission-denied", "code");
      assertEqual(err?.message, "guest-not-allowed", "message");
      assertEqual(limiterCalls, 0, "limiter calls");
    },
  },
  {
    name: "mergeOwnPantryIntoHousehold refuses a non-guest without ageCompliant before the rate limiter",
    fn: async () => {
      const { err, limiterCalls } = await runMerge({
        uid: "u",
        token: { firebase: { sign_in_provider: "password" } },
      });
      assertEqual(err?.message, "Account is not age-verified for social features.", "message");
      assertEqual(limiterCalls, 0, "limiter calls");
    },
  },
  {
    name: "control: mergeOwnPantryIntoHousehold lets a password caller with the claim through to the rate limiter, under its own key",
    fn: async () => {
      const { err, limiterCalls, limiterArgs } = await runMerge(passwordWithClaim);
      assertEqual(err?.message, "sentinel: reached the rate limiter", "message");
      assertEqual(limiterCalls, 1, "limiter calls");
      assertOwnLimiterKey(limiterArgs, "mergeOwnPantryIntoHousehold");
    },
  },
  {
    name: "mergeOwnMealBoxesIntoHousehold refuses a guest holding ageCompliant:true before the rate limiter",
    fn: async () => {
      const { err, limiterCalls } = await runMergeBoxes(anonymousWithClaim);
      assertEqual(err?.code, "permission-denied", "code");
      assertEqual(err?.message, "guest-not-allowed", "message");
      assertEqual(limiterCalls, 0, "limiter calls");
    },
  },
  {
    name: "mergeOwnMealBoxesIntoHousehold refuses a non-guest without ageCompliant before the rate limiter",
    fn: async () => {
      const { err, limiterCalls } = await runMergeBoxes({
        uid: "u",
        token: { firebase: { sign_in_provider: "password" } },
      });
      assertEqual(err?.message, "Account is not age-verified for social features.", "message");
      assertEqual(limiterCalls, 0, "limiter calls");
    },
  },
  {
    name: "control: mergeOwnMealBoxesIntoHousehold lets a password caller with the claim through to the rate limiter, under its own key",
    fn: async () => {
      const { err, limiterCalls, limiterArgs } = await runMergeBoxes(passwordWithClaim);
      assertEqual(err?.message, "sentinel: reached the rate limiter", "message");
      assertEqual(limiterCalls, 1, "limiter calls");
      assertOwnLimiterKey(limiterArgs, "mergeOwnMealBoxesIntoHousehold");
    },
  },
  {
    name: "setHomeHousehold refuses a guest holding ageCompliant:true before the rate limiter",
    fn: async () => {
      const { err, limiterCalls } = await runSetHome(anonymousWithClaim);
      assertEqual(err?.code, "permission-denied", "code");
      assertEqual(err?.message, "guest-not-allowed", "message");
      assertEqual(limiterCalls, 0, "limiter calls");
    },
  },
  {
    name: "setHomeHousehold refuses a non-guest without ageCompliant before the rate limiter",
    fn: async () => {
      const { err, limiterCalls } = await runSetHome({
        uid: "u",
        token: { firebase: { sign_in_provider: "password" } },
      });
      assertEqual(err?.message, "Account is not age-verified for social features.", "message");
      assertEqual(limiterCalls, 0, "limiter calls");
    },
  },
  {
    name: "setHomeHousehold refuses an id that is not a document id before the rate limiter",
    fn: async () => {
      const { err, limiterCalls } = await runGated(
        setHomeHousehold, passwordWithClaim, { householdId: "a/b" });
      assertEqual(err?.code, "invalid-argument", "code");
      assertEqual(limiterCalls, 0, "limiter calls");
      const absent = await runGated(setHomeHousehold, passwordWithClaim, {});
      assertEqual(absent.err?.code, "invalid-argument", "absent id refused, not read as null");
      assertEqual(absent.limiterCalls, 0, "absent: limiter calls");
    },
  },
  {
    name: "control: setHomeHousehold lets a password caller with the claim through to the rate limiter, under its own key",
    fn: async () => {
      const { err, limiterCalls, limiterArgs } = await runSetHome(passwordWithClaim);
      assertEqual(err?.message, "sentinel: reached the rate limiter", "message");
      assertEqual(limiterCalls, 1, "limiter calls");
      assertOwnLimiterKey(limiterArgs, "setHomeHousehold");
    },
  },
  {
    // These callables build a module-level `admin.firestore()` and cannot be
    // imported without an app, so the call site is pinned on source: present,
    // and ahead of the first read of the request payload.
    name: "acceptFriendRequest, acceptGroupInvitation and setProfileSearchability call assertNotGuest before reading request.data",
    fn: () => {
      for (const file of [
        "accept-friend-request.ts",
        "accept-group-invitation.ts",
        "set-profile-searchability.ts",
      ]) {
        const src = stripComments(
          fs.readFileSync(path.resolve(__dirname, "..", "social", file), "utf8"),
        );
        const calls = src.split("assertNotGuest(request.auth);").length - 1;
        assertEqual(calls, 1, `${file}: assertNotGuest(request.auth) call count`);
        const at = src.indexOf("assertNotGuest(request.auth);");
        const dataAt = src.indexOf("request.data");
        if (dataAt < 0 || at > dataAt) {
          throw new Error(`${file}: assertNotGuest must run before request.data is read`);
        }
      }
    },
  },
];

runTests("BUT-920 caller eligibility: guests", cases).catch((err) => {
  console.error(err);
  process.exit(1);
});
