/**
 * scheduler-tick tests — pure unit level, no emulator.
 *
 * The clock replaces 19 Cloud Scheduler jobs, so what must hold is that each
 * task still fires exactly when its own job did, and that a publish failure
 * for one task neither stops the others nor goes unreported.
 *
 * Run with: npx ts-node src/__tests__/scheduler-tick.test.ts
 */
import { SCHEDULED_TASKS, dueTasks, isDue } from "../scheduled/scheduled-tasks";
import { SCHEDULED_TASK_TOPICS } from "../scheduled/scheduled-topics";
import { runSchedulerTick, slotOf } from "../scheduled/scheduler-tick";

let totalRun = 0;
let totalFailed = 0;

function record(name: string, ok: boolean, detail = ""): void {
  totalRun++;
  if (ok) {
    console.log(`  PASS ${name}`);
  } else {
    totalFailed++;
    console.log(`  FAIL ${name}${detail ? ` — ${detail}` : ""}`);
  }
}

const MINUTE = 60_000;

/** Every minute of the week from Sunday 2026-12-20 00:00 UTC (winter time). */
function weekOfSlots(): Date[] {
  const start = Date.UTC(2026, 11, 20, 0, 0);
  return Array.from({ length: 7 * 24 * 60 }, (_, i) => new Date(start + i * MINUTE));
}

function testEachTaskFiresAsOftenAsItsJob(): void {
  const expectedPerWeek: Record<string, number> = {
    drainAggregations: 7 * 24 * 60,
    deliverScheduledNotifications: 7 * 24 * 12,
    pingSweeper: 7 * 24 * 6,
    cleanupInactiveGuests: 7 * 24,
    runDueAccountDeletions: 7 * 24,
    cleanupExpiredDeepLinks: 7,
    dailyAnalytics: 7,
  };
  const slots = weekOfSlots();
  const wrong: string[] = [];
  for (const [name, when] of Object.entries(SCHEDULED_TASKS)) {
    const count = slots.filter((s) => isDue(when, s)).length;
    const expected = expectedPerWeek[name] ?? 1;
    if (count !== expected) wrong.push(`${name}: ${count}, expected ${expected}`);
  }
  record("each task fires as many times a week as its job did", wrong.length === 0,
    wrong.join("; "));
}

function testExactTimesInWinter(): void {
  // UTC instants in the week above; Stockholm is UTC+1 in December.
  const at = (day: number, h: number, m: number): Date =>
    new Date(Date.UTC(2026, 11, day, h, m));
  const expected: Record<string, Date> = {
    cleanupExpiredDeepLinks: at(20, 3, 30),
    dailyAnalytics: at(20, 6, 0),
    cleanupOldAuditLogs: at(20, 3, 0),
    cleanupOldRateLimits: at(20, 3, 0),
    suppressLowPerformers: at(20, 3, 0),
    purgeDormantFamilyData: at(20, 3, 30),
    cleanupOldNotifications: at(20, 4, 0),
    cleanupOldSystemEvents: at(20, 4, 0),
    cleanupExpiredSocialRequests: at(20, 3, 0),
    purgeExpiredAuditLogs: at(20, 5, 0),
    cleanupDeletedIngredients: at(21, 4, 0),
    activateHouseholdRecipeAccess: at(21, 2, 0),
    weeklyReports: at(21, 8, 0),
    cleanupSharedContentMetadata: at(26, 4, 0),
  };
  const wrong: string[] = [];
  for (const [name, instant] of Object.entries(expected)) {
    const when = SCHEDULED_TASKS[name as keyof typeof SCHEDULED_TASKS];
    if (!isDue(when, instant)) wrong.push(`${name} not due at ${instant.toISOString()}`);
  }
  record("daily and weekly tasks fire at their job's time (winter)", wrong.length === 0,
    wrong.join("; "));
  record("an interval task fires at its production offset",
    isDue(SCHEDULED_TASKS.pingSweeper, at(20, 10, 17))
      && !isDue(SCHEDULED_TASKS.pingSweeper, at(20, 10, 10))
      && isDue(SCHEDULED_TASKS.runDueAccountDeletions, at(20, 10, 52))
      && isDue(SCHEDULED_TASKS.cleanupInactiveGuests, at(20, 10, 38)));
}

function testStockholmFollowsSummerTime(): void {
  const social = SCHEDULED_TASKS.cleanupExpiredSocialRequests;
  const household = SCHEDULED_TASKS.activateHouseholdRecipeAccess;
  const utc = (y: number, mo: number, d: number, h: number): Date =>
    new Date(Date.UTC(y, mo, d, h, 0));
  record("Sun 04:00 Stockholm is 03:00 UTC before the March change",
    isDue(social, utc(2026, 2, 22, 3)) && !isDue(social, utc(2026, 2, 22, 2)));
  record("Sun 04:00 Stockholm is 02:00 UTC on the March change day",
    isDue(social, utc(2026, 2, 29, 2)) && !isDue(social, utc(2026, 2, 29, 3)));
  record("Sun 04:00 Stockholm is 03:00 UTC on the October change day",
    isDue(social, utc(2026, 9, 25, 3)) && !isDue(social, utc(2026, 9, 25, 2)));
  record("Mon 03:00 Stockholm is 01:00 UTC in summer",
    isDue(household, utc(2026, 5, 15, 1)) && !isDue(household, utc(2026, 5, 15, 2)));
  record("a UTC task does not move with summer time",
    isDue(SCHEDULED_TASKS.weeklyReports, utc(2026, 5, 15, 8)));
}

function testSlot(): void {
  record("the slot is the schedule time cut to the minute",
    slotOf("2026-12-20T03:00:41.120Z", new Date(0)).toISOString()
      === "2026-12-20T03:00:00.000Z");
  record("a run without a schedule time (console Force run) uses now",
    slotOf(undefined, new Date("2026-12-20T03:30:12Z")).toISOString()
      === "2026-12-20T03:30:00.000Z");
}

async function testTick(): Promise<void> {
  const slot = new Date("2026-12-20T03:00:00Z");
  const due = dueTasks(slot);
  record("Sunday 03:00 UTC has its four tasks plus the minute ones",
    ["drainAggregations", "deliverScheduledNotifications", "cleanupOldAuditLogs",
      "cleanupOldRateLimits", "suppressLowPerformers", "cleanupExpiredSocialRequests"]
      .every((t) => due.includes(t as never)) && due.length === 6, due.join(","));

  const published: { topic: string; body: unknown }[] = [];
  const attempts = new Map<string, number>();
  const failing = SCHEDULED_TASK_TOPICS.cleanupOldRateLimits;
  let thrown: unknown = null;
  try {
    await runSchedulerTick(slot, {
      projectId: "p",
      sleep: async () => undefined,
      publish: async (_p, topic, data) => {
        attempts.set(topic, (attempts.get(topic) ?? 0) + 1);
        if (topic === failing) return 503;
        published.push({ topic, body: JSON.parse(Buffer.from(data, "base64").toString()) });
        return 200;
      },
    });
  } catch (e) {
    thrown = e;
  }
  record("one failing topic does not stop the others",
    published.length === 5 && !published.some((p) => p.topic === failing));
  record("a failing publish is tried three times, a good one once",
    attempts.get(failing) === 3
      && attempts.get(SCHEDULED_TASK_TOPICS.cleanupOldAuditLogs) === 1);
  record("the run throws at the end naming the task it could not reach",
    thrown instanceof Error && thrown.message.includes("cleanupOldRateLimits"),
    String(thrown));
  record("a message carries only the task and the slot",
    published.every((p) => JSON.stringify(Object.keys(p.body as object).sort())
      === JSON.stringify(["slot", "task"])));

  let transient = 0;
  let ok = true;
  try {
    await runSchedulerTick(new Date("2026-12-20T03:01:00Z"), {
      projectId: "p",
      sleep: async () => undefined,
      publish: async () => (++transient === 1 ? Promise.reject(new Error("net")) : 200),
    });
  } catch {
    ok = false;
  }
  record("a publish that fails once and then succeeds does not fail the run", ok);
}

async function testRetryWindowAndFailureCause(): Promise<void> {
  let clock = 0;
  let attempts = 0;
  const lines: string[] = [];
  const write = process.stderr.write.bind(process.stderr);
  const writeOut = process.stdout.write.bind(process.stdout);
  const capture = (chunk: unknown): boolean => {
    lines.push(String(chunk));
    return true;
  };
  process.stderr.write = capture as typeof process.stderr.write;
  process.stdout.write = capture as typeof process.stdout.write;
  let threw = false;
  try {
    // Wednesday 12:01 UTC: only drainAggregations is due.
    await runSchedulerTick(new Date("2026-12-23T12:01:00Z"), {
      projectId: "p",
      now: () => clock,
      sleep: async () => {
        clock += 40_000;
      },
      publish: async () => {
        attempts++;
        const error = Object.assign(new Error("secret request detail"), { code: "ETIMEDOUT" });
        error.name = "TimeoutError";
        throw error;
      },
    });
  } catch {
    threw = true;
  } finally {
    process.stderr.write = write;
    process.stdout.write = writeOut;
  }
  const failedLine = lines.find((l) => l.includes("scheduler.publish_failed")) ?? "";
  record("no retry starts once the retry window has passed, and the run still throws",
    attempts === 1 && threw, `attempts=${attempts} threw=${threw}`);
  record("a thrown publish logs the cause's name and code, never its message",
    failedLine.includes("TimeoutError") && failedLine.includes("ETIMEDOUT")
      && !failedLine.includes("secret request detail"),
    failedLine);
}

/** Cloud Scheduler refuses the short "name@" account form with a 400 (staging, 2026-12-19). */
function testFullServiceAccountEmail(): void {
  const before = process.env.GCLOUD_PROJECT;
  process.env.GCLOUD_PROJECT = "demo-project";
  const path = require.resolve("../scheduled/scheduler-tick");
  delete require.cache[path];
  try {
    // eslint-disable-next-line @typescript-eslint/no-var-requires
    const mod = require(path) as { schedulerTick: { __endpoint: { serviceAccountEmail?: unknown } } };
    const email = mod.schedulerTick.__endpoint.serviceAccountEmail;
    record("the clock job's account is a full email in the deploy manifest",
      email === "scheduler-tick@demo-project.iam.gserviceaccount.com", String(email));
  } finally {
    if (before === undefined) delete process.env.GCLOUD_PROJECT;
    else process.env.GCLOUD_PROJECT = before;
    delete require.cache[path];
  }
}

async function main(): Promise<void> {
  console.log("scheduler-tick tests\n");
  testFullServiceAccountEmail();
  testEachTaskFiresAsOftenAsItsJob();
  testExactTimesInWinter();
  testStockholmFollowsSummerTime();
  testSlot();
  await testTick();
  await testRetryWindowAndFailureCause();
  console.log(`\n${totalRun - totalFailed}/${totalRun} checks passed`);
  if (totalFailed > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
