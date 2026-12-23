/**
 * BUT-651: pure-decision tests for the global notification rate cap.
 *
 * Covers `evaluateCap`, `readCaps`, `priorityOfType`, and which counter
 * `checkAndIncrement` writes (against a fake transaction, not the emulator).
 *
 * Run: `npx ts-node src/__tests__/notification-rate-cap.test.ts`
 */

import { FieldValue } from "firebase-admin/firestore";
import {
  checkAndIncrement,
  DEFAULT_NONCRITICAL_CAP,
  DEFAULT_PERSONAL_CAP,
  DEFAULT_TOTAL_CAP,
  evaluateCap,
  Priority,
  priorityOfType,
  readCaps,
} from "../notifications/notification-rate-cap";
import { sendPushToUserRespectingPreferences } from "../shared/preference-aware-push";
import { assertEqual, runTests, UnitCase } from "./_unit-runner";

const cases: UnitCase[] = [
  {
    name: "readCaps falls back to defaults when env unset",
    fn: () => {
      const caps = readCaps({});
      assertEqual(caps.total, DEFAULT_TOTAL_CAP, "total default");
      assertEqual(caps.noncritical, DEFAULT_NONCRITICAL_CAP, "noncritical default");
    },
  },
  {
    name: "readCaps honors numeric env values",
    fn: () => {
      const caps = readCaps({
        PUSH_CAP_TOTAL_PER_24H: "20",
        PUSH_CAP_NONCRITICAL_PER_24H: "8",
      });
      assertEqual(caps.total, 20, "total from env");
      assertEqual(caps.noncritical, 8, "noncritical from env");
    },
  },
  {
    name: "readCaps falls back when env is malformed",
    fn: () => {
      const caps = readCaps({
        PUSH_CAP_TOTAL_PER_24H: "abc",
        PUSH_CAP_NONCRITICAL_PER_24H: "-5",
      });
      assertEqual(caps.total, DEFAULT_TOTAL_CAP,
        "non-numeric falls back");
      assertEqual(caps.noncritical, DEFAULT_NONCRITICAL_CAP,
        "non-positive falls back");
    },
  },
  {
    name: "evaluateCap allows under both caps",
    fn: () => {
      const r = evaluateCap({
        totalCount: 3,
        personalCount: 0,
        noncriticalCount: 2,
        priority: "noncritical",
        caps: { total: 10, noncritical: 5, personal: 50 },
      });
      assertEqual(r.allowed, true, "under both caps → allowed");
      assertEqual(r.reason, "ok", "reason ok");
    },
  },
  {
    name: "evaluateCap blocks noncritical at noncritical cap",
    fn: () => {
      const r = evaluateCap({
        totalCount: 6,
        personalCount: 0,
        noncriticalCount: 5,
        priority: "noncritical",
        caps: { total: 10, noncritical: 5, personal: 50 },
      });
      assertEqual(r.allowed, false, "noncritical at noncritical cap → blocked");
      assertEqual(r.reason, "noncritical_cap", "reason noncritical_cap");
    },
  },
  {
    name: "evaluateCap allows critical past noncritical cap (under total cap)",
    fn: () => {
      const r = evaluateCap({
        totalCount: 6,
        personalCount: 0,
        noncriticalCount: 5,
        priority: "critical",
        caps: { total: 10, noncritical: 5, personal: 50 },
      });
      assertEqual(r.allowed, true, "critical bypasses noncritical cap");
    },
  },
  {
    name: "evaluateCap blocks critical at total cap",
    fn: () => {
      const r = evaluateCap({
        totalCount: 10,
        personalCount: 0,
        noncriticalCount: 5,
        priority: "critical",
        caps: { total: 10, noncritical: 5, personal: 50 },
      });
      assertEqual(r.allowed, false, "even critical respects total cap");
      assertEqual(r.reason, "total_cap", "reason total_cap");
    },
  },
  {
    name: "evaluateCap total cap takes precedence over noncritical cap",
    fn: () => {
      const r = evaluateCap({
        totalCount: 11,
        personalCount: 0,
        noncriticalCount: 6,
        priority: "noncritical",
        caps: { total: 10, noncritical: 5, personal: 50 },
      });
      // Both caps exceeded — total takes precedence (it's the harder rule).
      assertEqual(r.reason, "total_cap", "total cap wins when both exceeded");
    },
  },
];


const CAPS = { total: 10, noncritical: 5, personal: 50 };

/** Runs `checkAndIncrement` against one in-memory counter doc. */
async function counted(
  stored: Record<string, number>,
  priority: Priority,
): Promise<{ allowed: boolean; writes: Array<Record<string, unknown>> }> {
  const writes: Array<Record<string, unknown>> = [];
  const ref: any = { collection: () => ref, doc: () => ref };
  const fake = {
    collection: () => ref,
    runTransaction: async (fn: (tx: unknown) => unknown) =>
      fn({
        get: async () => ({ exists: true, data: () => stored }),
        set: (_: unknown, data: Record<string, unknown>) => writes.push(data),
      }),
  };
  /* eslint-disable-next-line @typescript-eslint/no-require-imports */
  const sdk = require("firebase-admin/firestore");
  const original = sdk.getFirestore;
  const swap = (value: unknown) =>
    Object.defineProperty(sdk, "getFirestore", {
      configurable: true,
      enumerable: true,
      get: () => value,
    });
  swap(() => fake);
  try {
    const result = await checkAndIncrement({ userId: "u", priority, caps: CAPS });
    return { allowed: result.allowed, writes };
  } finally {
    swap(original);
  }
}

function increments(write: Record<string, unknown>, key: string, by: number): boolean {
  return (write[key] as FieldValue | undefined)?.isEqual(FieldValue.increment(by)) === true;
}

/** The priority the preference-aware sender hands the cap for this `data`. */
async function priorityAsked(data?: Record<string, string>): Promise<Priority | undefined> {
  let asked: Priority | undefined;
  await sendPushToUserRespectingPreferences(
    "u",
    { title: "t", body: "b" },
    "digest",
    data,
    {
      getPreferences: async () => ({}),
      send: async () => ({ successCount: 1, failureCount: 0 }) as never,
      checkRateCap: async (args) => {
        asked = args.priority;
        return { allowed: true, count: 0, cap: 1, reason: "ok" };
      },
    },
  );
  return asked;
}

const personalCases: UnitCase[] = [
  {
    name: "readCaps reads the personal cap, with a default for unset or unusable values",
    fn: () => {
      assertEqual(readCaps({}).personal, DEFAULT_PERSONAL_CAP, "default");
      assertEqual(readCaps({ PUSH_CAP_PERSONAL_PER_24H: "7" }).personal, 7, "env");
      assertEqual(
        readCaps({ PUSH_CAP_PERSONAL_PER_24H: "0" }).personal,
        DEFAULT_PERSONAL_CAP,
        "zero",
      );
    },
  },
  {
    name: "a personal push passes when the total and noncritical caps are used up",
    fn: () => {
      const r = evaluateCap({
        totalCount: 10,
        noncriticalCount: 10,
        personalCount: 49,
        priority: "personal",
        caps: CAPS,
      });
      assertEqual(r.allowed, true, "allowed");
    },
  },
  {
    name: "a personal push is stopped at its own cap",
    fn: () => {
      const r = evaluateCap({
        totalCount: 0,
        noncriticalCount: 0,
        personalCount: 50,
        priority: "personal",
        caps: CAPS,
      });
      assertEqual(r.allowed, false, "blocked");
      assertEqual(r.reason, "personal_cap", "reason");
    },
  },
  {
    name: "ordinary and critical pushes are not stopped by personal ones",
    fn: () => {
      for (const priority of ["noncritical", "critical"] as Priority[]) {
        const r = evaluateCap({
          totalCount: 0,
          noncriticalCount: 0,
          personalCount: 500,
          priority,
          caps: CAPS,
        });
        assertEqual(r.allowed, true, priority);
      }
    },
  },
  {
    name: "priorityOfType: the four answered types are personal, the rest ordinary",
    fn: () => {
      for (const type of [
        "new_message",
        "friend_request_received",
        "recipe_share_request",
        "recipe_invitation",
      ]) {
        assertEqual(priorityOfType(type), "personal", type);
      }
      assertEqual(priorityOfType("comment_posted"), "noncritical", "comment");
      assertEqual(priorityOfType("recipe_invitation_ended"), "noncritical", "ended");
      assertEqual(priorityOfType(undefined), "noncritical", "missing");
    },
  },
  {
    name: "a personal push adds to personalCount alone",
    fn: async () => {
      const r = await counted({ count: 10, personalCount: 1 }, "personal");
      assertEqual(r.allowed, true, "allowed");
      assertEqual(r.writes.length, 1, "one write");
      assertEqual(increments(r.writes[0], "personalCount", 1), true, "personalCount +1");
      assertEqual("count" in r.writes[0], false, "count untouched");
      assertEqual("criticalCount" in r.writes[0], false, "criticalCount untouched");
    },
  },
  {
    name: "an ordinary push adds to count and leaves personalCount alone",
    fn: async () => {
      const r = await counted({ personalCount: 50 }, "noncritical");
      assertEqual(increments(r.writes[0], "count", 1), true, "count +1");
      assertEqual("personalCount" in r.writes[0], false, "personalCount untouched");
    },
  },
  {
    name: "a stored personalCount at the cap blocks and writes nothing",
    fn: async () => {
      const r = await counted({ personalCount: 50 }, "personal");
      assertEqual(r.allowed, false, "blocked");
      assertEqual(r.writes.length, 0, "no write");
    },
  },
  {
    name: "the sender counts a chat message as personal, by data.notificationType",
    fn: async () => {
      assertEqual(
        await priorityAsked({ notificationType: "new_message" }),
        "personal",
        "new_message",
      );
    },
  },
  {
    name: "the sender counts a comment, and a push without data, as ordinary",
    fn: async () => {
      assertEqual(
        await priorityAsked({ notificationType: "comment_posted" }),
        "noncritical",
        "comment_posted",
      );
      assertEqual(await priorityAsked(undefined), "noncritical", "no data");
    },
  },
  {
    name: "a stored quiet hour that is no time of day does not withhold the push (BUT-2624)",
    fn: async () => {
      for (const end of [{}, "22:00", { hour: 25, minute: 0 }, { hour: "8", minute: 0 }]) {
        const result = await sendPushToUserRespectingPreferences(
          "u1", { title: "t", body: "b" }, "friends", {},
          {
            getPreferences: async () =>
              ({ quietHoursStart: { hour: 0, minute: 0 }, quietHoursEnd: end }) as never,
            getNow: () => new Date("2026-12-23T01:00:00Z"),
            checkRateCap: async () => ({ allowed: true, count: 0, cap: 5, reason: "ok" }),
            send: async () => ({ successCount: 1, failureCount: 0 }) as never,
          },
        );
        assertEqual(result.reason, "sent", `end ${JSON.stringify(end)}`);
      }
    },
  },
];

void runTests("BUT-651 notification-rate-cap helpers", [...cases, ...personalCases]);
