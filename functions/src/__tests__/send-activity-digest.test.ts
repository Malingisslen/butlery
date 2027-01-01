/**
 * Sprint C3 (2026-04-25): Activity-digest push respects prefs + quiet hours.
 *
 * Before this sprint, `send-activity-digest.ts` called `sendPushToUser`
 * directly, bypassing the master toggle and Europe/Stockholm quiet-hours
 * window introduced in BUT-438.  After this sprint the digest path goes
 * through `sendPushToUserRespectingPreferences` so all three gates apply:
 *
 *   1. Master `enabled` toggle on `user_notification_preferences/{uid}`
 *   2. Quiet hours (Stockholm wall-clock, DST-safe via `Intl`)
 *   3. Token availability (no active FCM token → not counted as sent)
 *
 * BUT-1427: the per-frequency gate for digest is the `digestFrequency !==
 * 'never'` check in the scheduler itself; the helper's category param is now
 * `digest` (its own dedicated channel toggle, default-on) instead of
 * `reEngagement`, so opting out of win-back pings no longer silences the
 * digest.  We don't run the full scheduler trigger end-to-end (that needs
 * the emulator); instead we exercise the same `sendPushToUserRespectingPreferences`
 * surface the scheduler now funnels through, which is the only line that
 * changed.
 *
 * Run with: npx ts-node src/__tests__/send-activity-digest.test.ts
 */

import {
  sendPushToUserRespectingPreferences,
} from "../shared/preference-aware-push";
import {
  digestActivityQueries,
  wantsActivityDigest,
} from "../analytics/send-activity-digest";
import {
  makeRecordingDb,
  recorded,
  servingComposite,
} from "./_query-index-coverage";
import * as fs from "fs";
import * as path from "path";

interface SendCall {
  userId: string;
  title: string;
  body: string;
  data?: Record<string, string>;
}

interface Scenario {
  name: string;
  prefs: Record<string, unknown> | null;
  /** UTC time the test should pretend "now" is. */
  nowUtcIso: string;
  expectSent: boolean;
  expectReason: string;
}

function makeDeps(
  prefs: Record<string, unknown> | null,
  nowUtcIso: string,
  sends: SendCall[]
) {
  return {
    getPreferences: async (_userId: string) => prefs,
    getNow: () => new Date(nowUtcIso),
    // BUT-1223: stub the rate-cap seam — the real checkAndIncrement opens a
    // Firestore transaction via admin.firestore() (no app in unit env).
    checkRateCap: async () => ({
      allowed: true,
      count: 0,
      cap: 10,
      reason: "ok" as const,
    }),
    send: async (
      userId: string,
      notification: { title: string; body: string },
      data?: Record<string, string>
    ) => {
      sends.push({
        userId,
        title: notification.title,
        body: notification.body,
        data,
      });
      return { successCount: 1, failureCount: 0 };
    },
  };
}

// 14:00 UTC on a non-DST winter day → 15:00 Europe/Stockholm (CET, UTC+1).
const WINTER_AFTERNOON_UTC = "2026-01-19T14:00:00Z"; // a Monday at 15:00 CET
// 23:30 UTC on a winter day → 00:30 Stockholm next day, inside 22:00-08:00.
const WINTER_LATE_NIGHT_UTC = "2026-01-19T23:30:00Z";

const scenarios: Scenario[] = [
  {
    name: "digest sends when prefs allow (master on, weekly digest, daytime)",
    prefs: {
      enabled: true,
      digestFrequency: "weekly",
      quietHoursStart: { hour: 22, minute: 0 },
      quietHoursEnd: { hour: 8, minute: 0 },
    },
    nowUtcIso: WINTER_AFTERNOON_UTC,
    expectSent: true,
    expectReason: "sent",
  },
  {
    name: "digest is BLOCKED when master enabled=false",
    prefs: {
      enabled: false,
      digestFrequency: "weekly",
    },
    nowUtcIso: WINTER_AFTERNOON_UTC,
    expectSent: false,
    expectReason: "master_disabled",
  },
  {
    name: "digest is BLOCKED during Europe/Stockholm quiet hours",
    prefs: {
      enabled: true,
      digestFrequency: "weekly",
      quietHoursStart: { hour: 22, minute: 0 },
      quietHoursEnd: { hour: 8, minute: 0 },
    },
    nowUtcIso: WINTER_LATE_NIGHT_UTC,
    expectSent: false,
    expectReason: "quiet_hours",
  },
  {
    name: "digest sends when prefs doc is missing (defaults to opted-in)",
    prefs: null,
    nowUtcIso: WINTER_AFTERNOON_UTC,
    expectSent: true,
    expectReason: "sent",
  },
  {
    // BUT-1427: dedicated digest opt-out blocks the push.
    name: "digest is BLOCKED when the digest category is opted out",
    prefs: {
      enabled: true,
      digestFrequency: "weekly",
      digest: false,
    },
    nowUtcIso: WINTER_AFTERNOON_UTC,
    expectSent: false,
    expectReason: "opted_out",
  },
  {
    // BUT-1427: the whole point — digest is decoupled from re-engagement.
    // A user who silenced win-back pings still gets their weekly digest.
    name: "digest STILL sends when reEngagement is opted out (decoupled)",
    prefs: {
      enabled: true,
      digestFrequency: "weekly",
      reEngagement: false,
    },
    nowUtcIso: WINTER_AFTERNOON_UTC,
    expectSent: true,
    expectReason: "sent",
  },
];

async function runTests(): Promise<void> {
  console.log("Sprint C3: Activity-digest preference-aware push tests\n");
  console.log("======================================================\n");

  let failed = 0;

  for (const s of scenarios) {
    const sends: SendCall[] = [];
    const deps = makeDeps(s.prefs, s.nowUtcIso, sends);
    const result = await sendPushToUserRespectingPreferences(
      "user-digest-1",
      {
        title: "Veckans sammanfattning",
        body: "Du hade 3 aktiviteter den här veckan",
      },
      "digest",
      { type: "activity_digest" },
      deps
    );

    const sentMatch = result.sent === s.expectSent;
    const reasonMatch = result.reason === s.expectReason;
    const sendCountMatch = s.expectSent
      ? sends.length === 1
      : sends.length === 0;

    if (sentMatch && reasonMatch && sendCountMatch) {
      console.log(`  PASS  ${s.name}`);
    } else {
      failed++;
      console.log(`  FAIL  ${s.name}`);
      console.log(
        `        expected sent=${s.expectSent} reason=${s.expectReason}, ` +
          `got sent=${result.sent} reason=${result.reason}, ` +
          `send-call count=${sends.length}`
      );
    }
  }

  // The scheduler's own frequency gate, which the scenarios above never reach:
  // they exercise the push helper, and a stored 'daily' (a removed dropdown
  // option, never migrated) must keep meaning "send" (BUT-1844).
  const frequencyCases: Array<[unknown, boolean]> = [
    ["weekly", true],
    ["daily", true],
    ["never", false],
  ];
  for (const [value, expected] of frequencyCases) {
    const ok = wantsActivityDigest(value) === expected;
    if (!ok) failed++;
    console.log(
      `  ${ok ? "PASS" : "FAIL"}  digestFrequency ${JSON.stringify(value)} ` +
        `${expected ? "sends" : "is skipped"}`
    );
  }

  // The predicate above proves nothing if the scheduler stops calling it.
  // Comments stripped: a commented-out call would otherwise satisfy the match.
  const schedulerSource = fs
    .readFileSync(
      path.join(__dirname, "..", "analytics", "send-activity-digest.ts"),
      "utf8"
    )
    .replace(/\/\*[\s\S]*?\*\//g, "")
    .replace(/(^|[^:])\/\/.*$/gm, (_m, keep: string) => keep);
  const wired = schedulerSource.includes("!wantsActivityDigest(digestFrequency)");
  if (!wired) failed++;
  console.log(
    `  ${wired ? "PASS" : "FAIL"}  the scheduler skips users through wantsActivityDigest`
  );

  // BUT-2800: per-user activity counts must use aggregation `.count().get()`
  // rather than loading full documents via unbounded `.get()`.
  const usesCountAgg =
    schedulerSource.includes("q.recipes.count().get()") &&
    schedulerSource.includes("q.comments.count().get()") &&
    schedulerSource.includes("q.ratings.count().get()") &&
    schedulerSource.includes("q.shares.count().get()");
  if (!usesCountAgg) failed++;
  console.log(
    `  ${usesCountAgg ? "PASS" : "FAIL"}  the scheduler uses .count().get() for all activity queries`
  );

  // Every count runs inside one Promise.all per user, so a single query
  // without its composite throws FAILED_PRECONDITION and ends the whole run.
  const queries = digestActivityQueries(
    makeRecordingDb() as never,
    "uShape",
    {} as never,
  );
  const queryNames = Object.keys(queries) as Array<keyof typeof queries>;
  for (const name of queryNames) {
    const rec = recorded(queries[name]);
    const ok = servingComposite(rec);
    if (!ok) failed++;
    console.log(
      `  ${ok ? "PASS" : "FAIL"}  the ${name} count on ${rec.path.join("/")} has its index`
    );
  }
  const shares = recorded(queries.shares);
  const sharesLive =
    shares.path.join("/") === "shared_content" &&
    shares.filters.some((f) => f.field === "contentType" && f.op === "==");
  if (!sharesLive) failed++;
  console.log(
    `  ${sharesLive ? "PASS" : "FAIL"}  the share count reads recipe shares in shared_content`
  );

  const total =
    scenarios.length + frequencyCases.length + 2 + queryNames.length + 1;
  console.log(
    `\n${total - failed}/${total} passed` + (failed ? `, ${failed} failed` : "")
  );
  if (failed > 0) process.exit(1);
}

runTests().catch((err) => {
  console.error(err);
  process.exit(1);
});
