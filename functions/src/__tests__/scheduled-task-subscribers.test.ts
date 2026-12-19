/**
 * scheduled-task-subscribers tests — pure unit level, no emulator.
 *
 * Stage 1 of the scheduler-tick plan adds a Pub/Sub twin (`<task>Task`) for
 * every `onSchedule` export. What must hold before a clock publishes to them:
 *
 * 1. COVERAGE. The topic registry names every `onSchedule` export the entry
 *    point ships, and nothing else, so the clock cannot leave a task behind.
 * 2. WIRING. Each twin subscribes to its own registry topic with retry off.
 * 3. PARITY. Each twin has the timeout, memory and region of the schedule it
 *    replaces. Compared as JSON because an unset option is a sentinel object.
 * 4. NO INPUT. A message's payload never reaches the body.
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
const { taskSubscriber } = require("../scheduled/scheduled-task-subscribers") as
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
    "the entry point ships schedule exports at all",
    scheduled.length > 0,
  );
  const missing = scheduled.filter((n) => !registry.includes(n as never));
  const extra = registry.filter((n) => !scheduled.includes(n));
  record(
    "the topic registry names every onSchedule export and nothing else",
    missing.length === 0 && extra.length === 0,
    `missing from registry: [${missing.join(", ")}], `
      + `not a schedule export: [${extra.join(", ")}]`,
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
    const old = endpointOf(name);
    const twin = endpointOf(`${name}Task`);
    for (const key of ["timeoutSeconds", "availableMemoryMb", "region"] as const) {
      const a = JSON.stringify(old?.[key]);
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

async function main(): Promise<void> {
  console.log("scheduled-task-subscribers tests\n");
  testRegistryCoversEveryScheduleExport();
  testEveryTwinSubscribesToItsTopic();
  testTwinsMatchTheirSchedules();
  await testMessageNeverReachesTheBody();
  console.log(`\n${totalRun - totalFailed}/${totalRun} checks passed`);
  if (totalFailed > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
