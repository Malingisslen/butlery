/**
 * scheduled-task-subscribers tests — pure unit level, no emulator.
 *
 * Each scheduled task is a Pub/Sub subscriber (`<task>Task`) that the single
 * clock job `schedulerTick` publishes to. Its `onSchedule` export is retired;
 * `RETIRED_SCHEDULES` holds what those exports declared, dumped from their
 * `__endpoint`s before they were removed. What must hold:
 *
 * 1. COVERAGE. `schedulerTick` is the only `onSchedule` export, and the topic  claim-lint:ok asserted by testRegistryCoversEveryScheduleExport
 *    registry names exactly the retired schedules, so no task was left behind.
 * 2. WIRING. Each task subscribes to its own registry topic with retry off.
 * 3. PARITY. Each task has the timeout, memory and region of the schedule it
 *    replaced. Compared as JSON because an unset option is a sentinel object.
 * 4. NO INPUT. A message's payload never reaches the body.
 * 5. SAME TIMES. The clock's table gives every task the cron and time zone
 *    of the schedule it replaced (an interval keeps its step; its offset is
 *    the production job's, read from the console).
 * 6. ONCE A DAY. The two tasks whose repeat a user would see claim their day
 *    by the publish time, so a redelivery or a double publish runs once.
 *
 * Imports the ENTRY POINT, for the reason `deploy-manifest.test.ts` gives:
 * `setGlobalOptions` runs there and nowhere else.
 *
 * Run with: npx ts-node src/__tests__/scheduled-task-subscribers.test.ts
 */
process.env.GCLOUD_PROJECT = process.env.GCLOUD_PROJECT
  || "butlery-test-scheduled-tasks";
process.env.FIREBASE_CONFIG = process.env.FIREBASE_CONFIG
  || JSON.stringify({
    projectId: "butlery-test-scheduled-tasks",
    storageBucket: "butlery-test-scheduled-tasks.appspot.com",
  });

// eslint-disable-next-line @typescript-eslint/no-var-requires
const entryPoint = require("../index") as Record<string, unknown>;
// eslint-disable-next-line @typescript-eslint/no-var-requires
const { SCHEDULED_TASK_TOPICS } = require("../scheduled/scheduled-topics") as
  typeof import("../scheduled/scheduled-topics");
// eslint-disable-next-line @typescript-eslint/no-var-requires
const { SCHEDULED_TASKS } = require("../scheduled/scheduled-tasks") as
  typeof import("../scheduled/scheduled-tasks");
// eslint-disable-next-line @typescript-eslint/no-var-requires
const { CHAIN_DEADLINE_MS } = require("../scheduled/task-chain") as
  typeof import("../scheduled/task-chain");
// eslint-disable-next-line @typescript-eslint/no-var-requires
const { claimDay, claimInFirestore, taskSubscriber } = require("../scheduled/scheduled-task-subscribers") as
  typeof import("../scheduled/scheduled-task-subscribers");

interface Endpoint {
  region?: unknown;
  timeoutSeconds?: unknown;
  availableMemoryMb?: unknown;
  scheduleTrigger?: unknown;
  eventTrigger?: {
    eventType?: string;
    eventFilters?: { topic?: string };
    retry?: unknown;
  };
}

interface RetiredSchedule {
  schedule: string;
  timeZone: string | null;
  timeoutSeconds: number | null;
  availableMemoryMb: number | null;
}

/** The retired exports' declarations; every region was ["europe-west1"]. */
const RETIRED_SCHEDULES: Record<string, RetiredSchedule> = {
  activateHouseholdRecipeAccess: { schedule: "0 3 * * 1", timeZone: "Europe/Stockholm", timeoutSeconds: 540, availableMemoryMb: null },
  cleanupDeletedIngredients: { schedule: "0 4 * * 1", timeZone: "UTC", timeoutSeconds: null, availableMemoryMb: null },
  cleanupExpiredDeepLinks: { schedule: "30 3 * * *", timeZone: "UTC", timeoutSeconds: 540, availableMemoryMb: null },
  cleanupExpiredSocialRequests: { schedule: "0 4 * * 0", timeZone: "Europe/Stockholm", timeoutSeconds: null, availableMemoryMb: null },
  cleanupInactiveGuests: { schedule: "every 60 minutes", timeZone: "Europe/Stockholm", timeoutSeconds: 540, availableMemoryMb: 512 },
  cleanupOldAuditLogs: { schedule: "0 3 * * 0", timeZone: "UTC", timeoutSeconds: null, availableMemoryMb: null },
  cleanupOldNotifications: { schedule: "0 4 * * 0", timeZone: "UTC", timeoutSeconds: null, availableMemoryMb: null },
  cleanupOldRateLimits: { schedule: "0 3 * * 0", timeZone: "UTC", timeoutSeconds: null, availableMemoryMb: null },
  cleanupOldSystemEvents: { schedule: "0 4 * * 0", timeZone: "UTC", timeoutSeconds: 540, availableMemoryMb: null },
  cleanupSharedContentMetadata: { schedule: "0 4 * * 6", timeZone: "UTC", timeoutSeconds: 540, availableMemoryMb: null },
  dailyAnalytics: { schedule: "0 6 * * *", timeZone: "UTC", timeoutSeconds: 540, availableMemoryMb: 512 },
  deliverScheduledNotifications: { schedule: "every 5 minutes", timeZone: "UTC", timeoutSeconds: null, availableMemoryMb: null },
  drainAggregations: { schedule: "every 1 minutes", timeZone: null, timeoutSeconds: 120, availableMemoryMb: null },
  pingSweeper: { schedule: "every 10 minutes", timeZone: null, timeoutSeconds: 120, availableMemoryMb: null },
  purgeDormantFamilyData: { schedule: "30 3 * * 0", timeZone: "UTC", timeoutSeconds: 300, availableMemoryMb: null },
  purgeExpiredAuditLogs: { schedule: "0 5 * * 0", timeZone: "UTC", timeoutSeconds: null, availableMemoryMb: null },
  runDueAccountDeletions: { schedule: "every 60 minutes", timeZone: "Europe/Stockholm", timeoutSeconds: 540, availableMemoryMb: 512 },
  suppressLowPerformers: { schedule: "0 3 * * 0", timeZone: "UTC", timeoutSeconds: null, availableMemoryMb: null },
  weeklyReports: { schedule: "0 8 * * 1", timeZone: "UTC", timeoutSeconds: 540, availableMemoryMb: null },
};
const RETIRED_REGION = ["europe-west1"];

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

function endpointOf(name: string): Endpoint | undefined {
  const fn = entryPoint[name] as { __endpoint?: Endpoint } | undefined;
  return fn?.__endpoint;
}

const registry = Object.keys(SCHEDULED_TASK_TOPICS) as
  (keyof typeof SCHEDULED_TASK_TOPICS)[];

function testRegistryCoversEveryScheduleExport(): void {
  const scheduled = Object.keys(entryPoint)
    .filter((name) => endpointOf(name)?.scheduleTrigger !== undefined)
    .sort();
  record(
    "schedulerTick is the only onSchedule export",
    scheduled.length === 1 && scheduled[0] === "schedulerTick",
    `schedule exports: [${scheduled.join(", ")}]`,
  );
  const retired = Object.keys(RETIRED_SCHEDULES);
  const missing = retired.filter((n) => !registry.includes(n as never));
  const extra = registry.filter((n) => !retired.includes(n));
  record(
    "the topic registry names every retired schedule and nothing else",
    missing.length === 0 && extra.length === 0,
    `missing from registry: [${missing.join(", ")}], `
      + `not a retired schedule: [${extra.join(", ")}]`,
  );
}

function testEveryTwinSubscribesToItsTopic(): void {
  const topics = Object.values(SCHEDULED_TASK_TOPICS);
  record(
    "registry topics are unique",
    new Set(topics).size === topics.length,
  );
  const wrong: string[] = [];
  for (const name of registry) {
    const twin = endpointOf(`${name}Task`);
    const trigger = twin?.eventTrigger;
    const ok = trigger?.eventType === "google.cloud.pubsub.topic.v1.messagePublished"
      && trigger.eventFilters?.topic === SCHEDULED_TASK_TOPICS[name]
      && trigger.retry === false;
    if (!ok) wrong.push(`${name}Task=${JSON.stringify(trigger)}`);
  }
  record(
    "every twin is exported, subscribes to its registry topic and has retry off",
    wrong.length === 0,
    wrong.join("; "),
  );
}

function testTwinsMatchTheirSchedules(): void {
  const differ: string[] = [];
  for (const name of registry) {
    const old = { ...RETIRED_SCHEDULES[name], region: RETIRED_REGION };
    const twin = endpointOf(`${name}Task`);
    for (const key of ["timeoutSeconds", "availableMemoryMb", "region"] as const) {
      const a = JSON.stringify(old[key]);
      const b = JSON.stringify(twin?.[key]);
      if (a !== b) differ.push(`${name}.${key}: schedule ${a}, twin ${b}`);
    }
  }
  record(
    "every twin has its schedule's timeout, memory and region",
    differ.length === 0,
    differ.join("; "),
  );
}

function testChainDeadlineBelowDeployedTimeout(): void {
  for (const name of ["dailyAnalyticsTask", "weeklyReportsTask"]) {
    const seconds = endpointOf(name)?.timeoutSeconds;
    record(
      `${name}: the chain deadline sits below its declared timeout`,
      typeof seconds === "number" && CHAIN_DEADLINE_MS < seconds * 1000,
      `timeoutSeconds=${JSON.stringify(seconds)}`,
    );
  }
}

async function testMessageNeverReachesTheBody(): Promise<void> {
  const calls: unknown[][] = [];
  const twin = taskSubscriber("pingSweeper", async (...args: unknown[]) => {
    calls.push(args);
  }) as unknown as { run: (event: unknown) => Promise<unknown> };
  const payload = Buffer.from(JSON.stringify({ uid: "someone", task: "x" }))
    .toString("base64");
  await twin.run({
    specversion: "1.0",
    id: "1",
    source: "test",
    type: "google.cloud.pubsub.topic.v1.messagePublished",
    time: new Date(0).toISOString(),
    data: {
      message: { data: payload, attributes: { uid: "someone" }, messageId: "1" },
      subscription: "s",
    },
  });
  record(
    "a message runs the body once, with no arguments",
    calls.length === 1 && calls[0].length === 0,
    JSON.stringify(calls),
  );
}

type Runnable = { run: (event: unknown) => Promise<unknown> };

function testClockTableMatchesEverySchedule(): void {
  const differ: string[] = [];
  for (const name of registry) {
    const trigger = RETIRED_SCHEDULES[name];
    const when = SCHEDULED_TASKS[name];
    if (when.kind === "interval") {
      const want = `every ${when.everyMinutes} minutes`;
      if (trigger?.schedule !== want) differ.push(`${name}: ${trigger?.schedule} vs ${want}`);
      continue;
    }
    const dow = when.kind === "weekly" ? String(when.weekday) : "*";
    const want = `${when.minute} ${when.hour} * * ${dow}`;
    if (trigger?.schedule !== want || trigger?.timeZone !== when.zone) {
      differ.push(`${name}: ${trigger?.schedule} ${trigger?.timeZone} vs ${want} ${when.zone}`);
    }
  }
  record(
    "the clock's table keeps every schedule's cron and time zone",
    differ.length === 0,
    differ.join("; "),
  );
}

function publishedEvent(time: string | undefined, messageData: string): unknown {
  return {
    specversion: "1.0",
    id: "2",
    source: "test",
    type: "google.cloud.pubsub.topic.v1.messagePublished",
    ...(time === undefined ? {} : { time }),
    data: {
      message: {
        data: Buffer.from(messageData).toString("base64"),
        attributes: {},
        messageId: "2",
      },
      subscription: "s",
    },
  };
}

async function testOncePerDayClaimsTheDayOfThePublishTime(): Promise<void> {
  const claimed = new Set<string>();
  const keys: string[] = [];
  const claim = async (key: string): Promise<boolean> => {
    keys.push(key);
    if (claimed.has(key)) return false;
    claimed.add(key);
    return true;
  };
  let runs = 0;
  const twin = taskSubscriber("weeklyReports", async () => {
    runs++;
  }, { oncePerDay: true }, claim) as unknown as Runnable;

  await twin.run(publishedEvent("2026-12-21T08:00:03Z", JSON.stringify({ slot: "1999-01-01" })));
  await twin.run(publishedEvent("2026-12-21T08:09:41Z", JSON.stringify({ slot: "2030-05-05" })));
  record(
    "a second delivery on the same publish day does not run the body",
    runs === 1,
    `runs=${runs}`,
  );
  record(
    "the claim key is the task and the publish day, never the message's slot",
    keys.length === 2 && keys.every((k) => k === "weeklyReports_2026-12-21"),
    JSON.stringify(keys),
  );

  await twin.run(publishedEvent("2026-12-28T08:00:02Z", "{}"));
  record("the next week's publish runs again", runs === 2, `runs=${runs}`);

  let plainRuns = 0;
  let plainClaims = 0;
  const plain = taskSubscriber("pingSweeper", async () => {
    plainRuns++;
  }, {}, async () => {
    plainClaims++;
    return false;
  }) as unknown as Runnable;
  await plain.run(publishedEvent("2026-12-21T08:00:03Z", "{}"));
  await plain.run(publishedEvent("2026-12-21T08:00:03Z", "{}"));
  record(
    "a task without oncePerDay never claims and runs every delivery",
    plainRuns === 2 && plainClaims === 0,
    `runs=${plainRuns} claims=${plainClaims}`,
  );
}

function testOnlyTheTwoUserVisibleTasksClaim(): void {
  // eslint-disable-next-line @typescript-eslint/no-var-requires
  const fs = require("fs") as typeof import("fs");
  // eslint-disable-next-line @typescript-eslint/no-var-requires
  const path = require("path") as typeof import("path");
  const src = fs.readFileSync(
    path.join(__dirname, "../scheduled/scheduled-task-subscribers.ts"), "utf8");
  const claimers = [...src.matchAll(/taskSubscriber\(\s*"(\w+)"[^;]*oncePerDay: true/g)]
    .map((m) => m[1]).sort();
  record(
    "dailyAnalytics and weeklyReports claim their day, and no other task does",
    JSON.stringify(claimers) === JSON.stringify(["dailyAnalytics", "weeklyReports"]),
    JSON.stringify(claimers),
  );
}

async function testFirestoreClaimReadsAlreadyExistsAsTaken(): Promise<void> {
  const paths: string[] = [];
  const storeThat = (create: () => Promise<unknown>) => ({
    collection: (name: string) => ({
      doc: (id: string) => ({
        create: async () => {
          paths.push(`${name}/${id}`);
          return create();
        },
      }),
    }),
  });
  const fresh = await claimInFirestore("weeklyReports_2026-12-21", storeThat(async () => ({})));
  const taken = await claimInFirestore(
    "weeklyReports_2026-12-21", storeThat(async () => Promise.reject({ code: 6 })));
  let rethrown = false;
  try {
    await claimInFirestore("weeklyReports_2026-12-21",
      storeThat(async () => Promise.reject({ code: 14 })));
  } catch (error) {
    rethrown = (error as { code?: unknown }).code === 14;
  }
  record(
    "a new claim is taken, ALREADY_EXISTS reads as taken, any other error is rethrown",
    fresh === true && taken === false && rethrown,
    `fresh=${fresh} taken=${taken} rethrown=${rethrown}`,
  );
  record(
    "the claim is written to scheduled_task_claims under its key",
    paths.every((p) => p === "scheduled_task_claims/weeklyReports_2026-12-21") && paths.length === 3,
    JSON.stringify(paths),
  );
}

function testClaimDayFallsBackToNow(): void {
  const now = new Date("2026-12-21T23:59:59Z");
  record(
    "claimDay reads the publish time, and now when there is none or it is unreadable",
    claimDay(undefined, now) === "2026-12-21" && claimDay("nonsense", now) === "2026-12-21"
      && claimDay("2026-12-22T00:00:01Z", now) === "2026-12-22",
  );
}

async function main(): Promise<void> {
  console.log("scheduled-task-subscribers tests\n");
  testRegistryCoversEveryScheduleExport();
  testEveryTwinSubscribesToItsTopic();
  testTwinsMatchTheirSchedules();
  testChainDeadlineBelowDeployedTimeout();
  testClockTableMatchesEverySchedule();
  await testMessageNeverReachesTheBody();
  await testOncePerDayClaimsTheDayOfThePublishTime();
  testOnlyTheTwoUserVisibleTasksClaim();
  testClaimDayFallsBackToNow();
  await testFirestoreClaimReadsAlreadyExistsAsTaken();
  console.log(`\n${totalRun - totalFailed}/${totalRun} checks passed`);
  if (totalFailed > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
