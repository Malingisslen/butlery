/**
 * BUT-647: Server-side quiet-hours gate.
 *
 * Coverage:
 *   1. Inside-window low-importance push is DROPPED (no enqueue).
 *   2. Inside-window high-importance push is DELAYED (enqueued).
 *   3. Outside-window: gate proceeds regardless of importance.
 *   4. DST boundary: spring-forward in Europe/Stockholm doesn't break the
 *      window check.
 *   5. Missing prefs doc: gate proceeds (default-allow, don't black-hole).
 *   6. User-set timezone (America/New_York) vs UTC: window evaluated in
 *      the user's local tz.
 *   7. RC flag disabled (notifications.enabled.<type> = false): drop.
 *
 * Run with: npx ts-node src/__tests__/quiet-hours.test.ts
 */

import { evaluateSendGate } from "../shared/notification-gate";
import { classifyImportance } from "../shared/notification-importance";
import { __resetRcFlagsCacheForTests } from "../shared/notification-rc-flags";
import { isInWindow, localHourMinute, QuietHoursConfig,
  nextWindowEndUtc, evaluateQuietHours, loadQuietHoursConfig,
} from "../shared/quiet-hours";

interface EnqueueCall {
  userId: string;
  notificationType: string;
  deliverAt: Date;
  payload: { title: string; body: string; data: Record<string, string> };
}

interface RecordCall {
  userId: string;
  notificationType: string;
  channel: string;
}

interface State {
  enqueues: EnqueueCall[];
  recordCalls: RecordCall[];
}

function makeState(): State {
  return { enqueues: [], recordCalls: [] };
}

function makeDeps(state: State, prefs: Partial<QuietHoursConfig> | null) {
  return {
    rcDeps: {
      loader: async () => ({}),
      now: () => Date.now(),
      ttlMs: 1000,
    },
    quietHoursLoader: async () =>
      ({
        timezone: prefs?.timezone ?? "Europe/Stockholm",
        start: prefs?.start ?? null,
        end: prefs?.end ?? null,
        enabled: Boolean(prefs?.start && prefs?.end),
      }) as QuietHoursConfig,
    enqueue: async (opts: EnqueueCall) => {
      state.enqueues.push(opts);
      return "fake-doc-id";
    },
    recordEvent: async (opts: RecordCall) => {
      state.recordCalls.push(opts);
    },
  };
}

let totalRun = 0;
let totalFailed = 0;

function record(name: string, ok: boolean, detail?: string): void {
  totalRun++;
  if (ok) {
    console.log(`  PASS  ${name}`);
  } else {
    totalFailed++;
    console.log(`  FAIL  ${name}`);
    if (detail) console.log(`        ${detail}`);
  }
}

function testBut2400AppTypes(): void {
  const high = [
    "recipe_share_request", "collaboration_invite", "comment_mention",
    // BUT-2721: sent by a night job, so a drop would lose nearly every one.
    "family_data_retention",
  ];
  const notHigh = high.filter((t) => classifyImportance(t) !== "high");
  record("BUT-2400 app-sent types are delayed, not dropped", notHigh.length === 0, `low=${notHigh.join(",")}`);
  record("BUT-2400 a chat message is dropped, not queued", classifyImportance("new_message") === "low");
}

async function testCase1InsideWindowLowImportanceDrops(): Promise<void> {
  __resetRcFlagsCacheForTests();
  const state = makeState();
  // 23:30 UTC winter → 00:30 Stockholm, inside 22:00-08:00.
  const now = new Date("2026-01-15T23:30:00Z");
  const decision = await evaluateSendGate({
    userId: "u1",
    notificationType: "win_back_mild", // low importance
    payload: { title: "t", body: "b", data: {} },
    now,
    ...makeDeps(state, {
      start: { hour: 22, minute: 0 },
      end: { hour: 8, minute: 0 },
    }),
  });
  const ok =
    decision.action === "dropped" &&
    state.enqueues.length === 0 &&
    state.recordCalls.length === 0;
  record(
    "inside-window low-importance push is DROPPED",
    ok,
    `action=${decision.action} enqueues=${state.enqueues.length} record=${state.recordCalls.length}`
  );
}

async function testCase2InsideWindowHighImportanceDelays(): Promise<void> {
  __resetRcFlagsCacheForTests();
  const state = makeState();
  const now = new Date("2026-01-15T23:30:00Z"); // 00:30 Stockholm
  const decision = await evaluateSendGate({
    userId: "u2",
    notificationType: "comment_posted", // high importance
    payload: { title: "t", body: "b", data: { route: "/comment_thread" } },
    now,
    ...makeDeps(state, {
      start: { hour: 22, minute: 0 },
      end: { hour: 8, minute: 0 },
    }),
  });
  const ok =
    decision.action === "delayed" &&
    state.enqueues.length === 1 &&
    state.recordCalls.length === 1 &&
    state.recordCalls[0].channel === "scheduled_queue" &&
    decision.deliverAt instanceof Date;
  record(
    "inside-window high-importance push is DELAYED + enqueued",
    ok,
    `action=${decision.action} enqueues=${state.enqueues.length} ` +
      `record=${state.recordCalls.length} channel=${state.recordCalls[0]?.channel}`
  );
}

async function testCase3OutsideWindowProceeds(): Promise<void> {
  __resetRcFlagsCacheForTests();
  const state = makeState();
  // 14:00 UTC winter → 15:00 Stockholm, outside 22:00-08:00.
  const now = new Date("2026-01-15T14:00:00Z");
  const decision = await evaluateSendGate({
    userId: "u3",
    notificationType: "win_back_mild",
    payload: { title: "t", body: "b", data: {} },
    now,
    ...makeDeps(state, {
      start: { hour: 22, minute: 0 },
      end: { hour: 8, minute: 0 },
    }),
  });
  const ok = decision.action === "proceed" && state.enqueues.length === 0;
  record(
    "outside-window pushes PROCEED",
    ok,
    `action=${decision.action} enqueues=${state.enqueues.length}`
  );
}

async function testCase4DstBoundary(): Promise<void> {
  // 2026-03-29 02:00 Europe/Stockholm jumps to 03:00 (CET → CEST).
  // At 02:30 UTC on that day, local time is 04:30 CEST. Quiet window
  // 22:00-04:00 should still resolve — 04:30 is OUTSIDE the window
  // (window ends at 04:00 local).
  __resetRcFlagsCacheForTests();
  const state = makeState();
  const now = new Date("2026-03-29T02:30:00Z");
  const decision = await evaluateSendGate({
    userId: "u4",
    notificationType: "win_back_mild",
    payload: { title: "t", body: "b", data: {} },
    now,
    ...makeDeps(state, {
      start: { hour: 22, minute: 0 },
      end: { hour: 4, minute: 0 },
    }),
  });
  // Verify the local-time computation lands at 04:30 CEST.
  const local = localHourMinute(now, "Europe/Stockholm");
  const localCorrect = local.hour === 4 && local.minute === 30;
  const ok = decision.action === "proceed" && localCorrect;
  record(
    "DST boundary: 02:30 UTC is 04:30 CEST (outside 22:00-04:00)",
    ok,
    `local=${local.hour}:${local.minute} action=${decision.action}`
  );
}

async function testCase5MissingPrefsDefaultAllow(): Promise<void> {
  __resetRcFlagsCacheForTests();
  const state = makeState();
  const now = new Date("2026-01-15T23:30:00Z"); // would be inside if prefs existed
  const decision = await evaluateSendGate({
    userId: "u5",
    notificationType: "win_back_mild",
    payload: { title: "t", body: "b", data: {} },
    now,
    ...makeDeps(state, null), // no quiet hours configured
  });
  const ok = decision.action === "proceed";
  record(
    "missing prefs / no quiet hours configured → PROCEED (don't black-hole)",
    ok,
    `action=${decision.action}`
  );
}

async function testCase6UserTimezoneOverridesUtc(): Promise<void> {
  __resetRcFlagsCacheForTests();
  const state = makeState();
  // 03:00 UTC. In NY (EST UTC-5) that's 22:00 local — inside 22:00-08:00.
  // Same UTC time in Stockholm (CET UTC+1) is 04:00 — also inside, but
  // the test specifically validates the per-user timezone is respected:
  // we'll use a window that's only quiet in NY.
  // Window 22:00-23:30 — at 03:00 UTC: NY=22:00 (inside), Stockholm=04:00 (outside).
  const now = new Date("2026-01-15T03:00:00Z");
  const decision = await evaluateSendGate({
    userId: "u6",
    notificationType: "win_back_mild",
    payload: { title: "t", body: "b", data: {} },
    now,
    ...makeDeps(state, {
      timezone: "America/New_York",
      start: { hour: 22, minute: 0 },
      end: { hour: 23, minute: 30 },
    }),
  });
  const ok = decision.action === "dropped";
  record(
    "user-set timezone (America/New_York) is honored over UTC",
    ok,
    `action=${decision.action}`
  );
}

async function testCase7RcFlagDisabledDrops(): Promise<void> {
  __resetRcFlagsCacheForTests();
  const state = makeState();
  const now = new Date("2026-01-15T14:00:00Z"); // outside any window
  const decision = await evaluateSendGate({
    userId: "u7",
    notificationType: "win_back_mild",
    payload: { title: "t", body: "b", data: {} },
    now,
    rcDeps: {
      // RC says win_back_mild is disabled.
      loader: async () => ({
        "notifications.enabled.win_back_mild": "false",
      }),
      now: () => Date.now(),
      ttlMs: 1000,
    },
    quietHoursLoader: async () => ({
      timezone: "Europe/Stockholm",
      start: null,
      end: null,
      enabled: false,
    }),
    enqueue: async (opts) => {
      state.enqueues.push(opts);
      return "x";
    },
    recordEvent: async (opts) => {
      state.recordCalls.push(opts);
    },
  });
  const ok = decision.action === "type_disabled";
  record(
    "RC flag notifications.enabled.<type>=false → type_disabled",
    ok,
    `action=${decision.action}`
  );
}

async function unitInWindowWrap(): Promise<void> {
  const ok = isInWindow(
    { hour: 0, minute: 30 },
    { hour: 22, minute: 0 },
    { hour: 8, minute: 0 }
  );
  record("isInWindow handles wrap-around 22:00→08:00 at 00:30", ok);
}

/** The push must go out when the window ends, whatever minute it was sent. */
function unitNextWindowEnd(): void {
  const cases: [string, string, { hour: number; minute: number }, string][] = [
    ["sent at 22:03, ends 08:00", "2026-01-15T21:03:00Z", { hour: 8, minute: 0 }, "2026-01-16T07:00:00.000Z"],
    ["sent at 23:59:30, ends 08:00", "2026-01-15T22:59:30Z", { hour: 8, minute: 0 }, "2026-01-16T07:00:00.000Z"],
    ["sent at 00:30, ends 07:15", "2026-01-15T23:30:00Z", { hour: 7, minute: 15 }, "2026-01-16T06:15:00.000Z"],
    ["sent at 07:59, ends 08:00", "2026-01-16T06:59:00Z", { hour: 8, minute: 0 }, "2026-01-16T07:00:00.000Z"],
    ["the night summer time starts", "2026-03-28T21:03:00Z", { hour: 8, minute: 0 }, "2026-03-29T06:00:00.000Z"],
    ["the night summer time ends", "2026-10-24T20:03:00Z", { hour: 8, minute: 0 }, "2026-10-25T07:00:00.000Z"],
    ["an end the clock skips", "2026-03-28T21:03:00Z", { hour: 2, minute: 30 }, "2026-03-29T01:30:00.000Z"],
  ];
  for (const [name, now, end, expected] of cases) {
    const got = nextWindowEndUtc(new Date(now), end, "Europe/Stockholm").toISOString();
    record(`window end: ${name}`, got === expected, `got ${got}, expected ${expected}`);
  }
}

/** The owner's client writes these; one that is no time of day is no quiet hours. */
async function testMalformedStoredPoints(): Promise<void> {
  const good = { hour: 8, minute: 0 };
  const bad: [string, unknown][] = [
    ["an empty map", {}],
    ["a string", "22:00"],
    ["an hour past 23", { hour: 25, minute: 0 }],
    ["an hour as text", { hour: "8", minute: 0 }],
    ["a minute past 59", { hour: 8, minute: 60 }],
    ["a fractional hour", { hour: 8.5, minute: 0 }],
    ["a negative hour", { hour: -1, minute: 0 }],
  ];
  const now = new Date("2026-01-15T23:30:00Z"); // 00:30 Stockholm
  for (const [name, value] of bad) {
    for (const field of ["quietHoursStart", "quietHoursEnd"]) {
      const stored = {
        quietHoursStart: { hour: 22, minute: 0 },
        quietHoursEnd: good,
        [field]: value,
      };
      const db = {
        collection: () => ({
          doc: () => ({ get: async () => ({ exists: true, data: () => stored }) }),
        }),
      };
      let outcome = "";
      try {
        const d = await evaluateQuietHours("u", now, (uid) =>
          loadQuietHoursConfig(uid, db as never));
        outcome = `enabled=${d.config.enabled} inWindow=${d.inWindow}`;
      } catch (err) {
        outcome = `threw ${err}`;
      }
      record(`${field} as ${name} counts as no quiet hours`,
        outcome === "enabled=false inWindow=false", outcome);
    }
  }
}

async function unitUnknownTimezoneIsStockholm(): Promise<void> {
  const now = new Date("2026-01-15T23:30:00Z"); // 00:30 Stockholm
  for (const timezone of ["foo", 7, {}]) {
    const stored = {
      quietHoursStart: { hour: 0, minute: 15 },
      quietHoursEnd: { hour: 7, minute: 0 },
      timezone,
    };
    const db = {
      collection: () => ({
        doc: () => ({ get: async () => ({ exists: true, data: () => stored }) }),
      }),
    };
    let outcome = "";
    try {
      const d = await evaluateQuietHours("u", now, (uid) =>
        loadQuietHoursConfig(uid, db as never));
      outcome = `${d.config.timezone} inWindow=${d.inWindow}`;
    } catch (err) {
      outcome = `threw ${err}`;
    }
    record(`timezone ${JSON.stringify(timezone)} counts as Stockholm`,
      outcome === "Europe/Stockholm inWindow=true", outcome);
  }
}

function unitEqualStartAndEndIsNeverQuiet(): void {
  const point = { hour: 22, minute: 0 };
  const hits = [
    { hour: 21, minute: 59 }, { hour: 22, minute: 0 }, { hour: 3, minute: 0 },
  ].filter((now) => isInWindow(now, point, point));
  record("start == end is never quiet", hits.length === 0, JSON.stringify(hits));
}

async function testDeliverAtIsTheWindowEnd(): Promise<void> {
  __resetRcFlagsCacheForTests();
  const state = makeState();
  const decision = await evaluateSendGate({
    userId: "u8",
    notificationType: "comment_posted",
    payload: { title: "t", body: "b", data: {} },
    now: new Date("2026-01-15T23:30:45Z"), // 00:30:45 Stockholm
    ...makeDeps(state, {
      start: { hour: 22, minute: 0 },
      end: { hour: 7, minute: 15 },
    }),
  });
  const want = "2026-01-16T06:15:00.000Z";
  const got = [decision.deliverAt, state.enqueues[0]?.deliverAt]
    .map((d) => d?.toISOString());
  record("a delayed push is queued for exactly the window end",
    got[0] === want && got[1] === want, got.join(" / "));
}

async function runAll(): Promise<void> {
  console.log("BUT-647: Quiet-hours server-side gate tests\n");
  console.log("============================================\n");
  await testCase1InsideWindowLowImportanceDrops();
  await testCase2InsideWindowHighImportanceDelays();
  await testCase3OutsideWindowProceeds();
  await testCase4DstBoundary();
  await testCase5MissingPrefsDefaultAllow();
  await testCase6UserTimezoneOverridesUtc();
  await testCase7RcFlagDisabledDrops();
  testBut2400AppTypes();
  await unitInWindowWrap();
  unitNextWindowEnd();
  await testMalformedStoredPoints();
  unitEqualStartAndEndIsNeverQuiet();
  await unitUnknownTimezoneIsStockholm();
  await testDeliverAtIsTheWindowEnd();

  console.log(
    `\n${totalRun - totalFailed}/${totalRun} passed` +
      (totalFailed ? `, ${totalFailed} failed` : "")
  );
  if (totalFailed > 0) process.exit(1);
}

runAll().catch((err) => {
  console.error(err);
  process.exit(1);
});
