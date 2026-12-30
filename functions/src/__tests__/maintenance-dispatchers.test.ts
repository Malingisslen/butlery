/**
 * maintenance-dispatchers tests — pure unit level, no emulator.
 *
 * Two things are being guarded here, and only one of them is obvious.
 *
 * 1. `runTaskChain`'s failure semantics. A THROWING task must not stop the
 *    chain; a TIMED-OUT task must stop it (`withTimeout` is a `Promise.race`,
 *    so the raced-out task keeps running and keeps writing Firestore —
 *    continuing would put two tasks writing concurrently in one process). A
 *    task with too little remaining budget is skipped, not started and cut off.
 *    The aggregate error must name every failed task.
 *
 * 2. The ONE real producer→consumer ordering in the daily chain: the snapshot
 *    tasks produce what `detectAnomalies` consumes, so it must run last
 *    (`cloud-functions-specialist.knowledge.md:826-828`).
 *
 * A NOTE ON WHAT IS *NOT* TESTED HERE, deliberately. An earlier draft of this
 * suite asserted "opsSnapshot runs after every `system_events` writer in the
 * daily chain". That test was VACUOUS: every scheduled `system_events` writer
 * in this repo is a WEEKLY cleanup job, so no daily task writes there and the
 * assertion held under any ordering. The real constraint is CROSS-CHAIN —
 * `dailyAnalytics` fires at 06:00 UTC, after the last weekly cleanup job at
 * 05:00 Sunday — and it lives in two cron strings, which a unit test cannot
 * see. It is documented at the schedule definitions instead. Do not "restore"
 * the vacuous test; it guards nothing.
 *
 * Both ordering assertions below were mutation-tested: moving `detectAnomalies`
 * ahead of the snapshots reddens (2), and dropping a task from the registry
 * reddens the membership check.
 *
 * Run with: npx ts-node src/__tests__/maintenance-dispatchers.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import { getApps, initializeApp } from "firebase-admin/app";
import { logger } from "firebase-functions/logger";
import { printedErrorLines } from "./_printed-error-lines";

if (getApps().length === 0) {
  initializeApp({ projectId: "butlery-test-maintenance-dispatchers" });
}

import {
  DAILY_ANALYTICS_TASKS,
  WEEKLY_REPORT_TASKS,
  SNAPSHOT_PRODUCER_TASKS,
  SHORT_TASK_TIMEOUT_MS,
  deadDrainQueues,
} from "../scheduled/maintenance-dispatchers";
import {
  runTaskChain,
  MaintenanceTask,
  CHAIN_DEADLINE_MS,
  CHAIN_TIMEOUT_SECONDS,
  CHAIN_RESERVE_MS,
  TASK_TIMEOUT_MS,
} from "../scheduled/task-chain";
import { LAPSED_RUN_BUDGET_MS } from "../analytics/detect-lapsed-users";

let totalRun = 0;
let totalFailed = 0;

function record(name: string, ok: boolean, detail?: string): void {
  totalRun++;
  if (ok) {
    console.log(`  PASS  ${name}`);
  } else {
    totalFailed++;
    console.error(`  FAIL  ${name}${detail ? ` — ${detail}` : ""}`);
  }
}

function task(
  name: string,
  run: () => Promise<unknown>,
  timeoutMs = 1000,
): MaintenanceTask {
  return { name, run, timeoutMs };
}

const ok = (name: string, sink: string[]) =>
  task(name, async () => {
    sink.push(name);
  });

async function testRegistryMembership(): Promise<void> {
  const expectedDaily = [
    // BUT-2046 follow-up: FIRST, and this test is the only thing pinning that.
    // A legal hold ends nowhere else, and a tail task is the first one dropped
    // under budget pressure.
    "sweepErasureHolds",
    // Ends a kept report from an erased reporter.
    "sweepRetainedReporterReports",
    // User-facing (win-back push) — ahead of the reporting tasks on purpose.
    "detectLapsedUsers",
    "importHealthSnapshot",
    "parsingCorrectionsSnapshot",
    "feedbackSnapshot",
    "opsSnapshot",
    "acquisitionEligibleSnapshot",
    "detectAnomalies",
    // Consumed by nobody — last, so a timeout in it takes
    // nothing else down with it.
    "correlateNotificationEffectiveness",
  ];
  const actualDaily = DAILY_ANALYTICS_TASKS.map((t) => t.name);
  record("no unbounded retention or recipe scans before launch",
    ["trackDayNRetention", "computeFeatureRetention", "recipeMethodSnapshot"]
      .every(name => !actualDaily.includes(name)));
  record(
    "DAILY_ANALYTICS_TASKS holds exactly the merged daily jobs, in order",
    JSON.stringify(actualDaily) === JSON.stringify(expectedDaily),
    `got ${JSON.stringify(actualDaily)}`,
  );

  // BUT-2800: safety and GDPR sweeps run ahead of the weekly reports, and
  // `weeklyActivityDigest` runs LAST so a digest timeout or crash cannot
  // abort `purgePassedPartyNeeds`, `reconcileBlockMirrors`,
  // `quarantineSweep`, or `releaseGrownUpMinors`.
  const expectedWeekly = [
    "purgePassedPartyNeeds",
    "reconcileBlockMirrors",
    "quarantineSweep",
    "releaseGrownUpMinors",
    "northStarWeekly",
    "importTierWeekly",
    "weeklyActivityDigest",
  ];
  const actualWeekly = WEEKLY_REPORT_TASKS.map((t) => t.name);
  record(
    "WEEKLY_REPORT_TASKS puts safety/GDPR sweeps before reports and weeklyActivityDigest last",
    JSON.stringify(actualWeekly) === JSON.stringify(expectedWeekly),
    `got ${JSON.stringify(actualWeekly)}`,
  );
  const digestIdx = actualWeekly.indexOf("weeklyActivityDigest");
  const safetyTasks = [
    "purgePassedPartyNeeds",
    "reconcileBlockMirrors",
    "quarantineSweep",
    "releaseGrownUpMinors",
  ];
  record(
    "BUT-2800: every safety/GDPR sweep precedes weeklyActivityDigest",
    digestIdx === actualWeekly.length - 1 &&
      safetyTasks.every((name) => actualWeekly.indexOf(name) >= 0 && actualWeekly.indexOf(name) < digestIdx),
    `order: ${actualWeekly.join(" -> ")}`,
  );

  // BUT-1671: the lapsed-user sweep checks its paging budget only between
  // pages, so its chain budget must leave room past it.
  const lapsed = DAILY_ANALYTICS_TASKS.find((t) => t.name === "detectLapsedUsers");
  record(
    "detectLapsedUsers' chain budget exceeds its paging budget by at least 10 s",
    lapsed != null && lapsed.timeoutMs >= LAPSED_RUN_BUDGET_MS + 10_000,
    `task ${lapsed?.timeoutMs}ms vs paging ${LAPSED_RUN_BUDGET_MS}ms`,
  );

  record(
    "every task declares a positive timeout budget",
    [...DAILY_ANALYTICS_TASKS, ...WEEKLY_REPORT_TASKS].every(
      (t) => typeof t.timeoutMs === "number" && t.timeoutMs > 0,
    ),
  );
}

async function testProducerBeforeConsumer(): Promise<void> {
  const names = DAILY_ANALYTICS_TASKS.map((t) => t.name);
  const consumerIndex = names.indexOf("detectAnomalies");
  record(
    "detectAnomalies is present in the daily chain",
    consumerIndex >= 0,
  );

  // Pin the producer set to a LITERAL. Asserting only "every declared producer
  // runs first" would stay green if someone deleted an entry from
  // SNAPSHOT_PRODUCER_TASKS — fewer producers to check is not fewer producers.
  record(
    "SNAPSHOT_PRODUCER_TASKS names all four active snapshot tasks",
    JSON.stringify(SNAPSHOT_PRODUCER_TASKS) ===
      JSON.stringify([
        "importHealthSnapshot",
        "parsingCorrectionsSnapshot",
        "feedbackSnapshot",
        "opsSnapshot",
      ]),
    JSON.stringify(SNAPSHOT_PRODUCER_TASKS),
  );

  const producersPresent = SNAPSHOT_PRODUCER_TASKS.every((p) =>
    names.includes(p),
  );
  record(
    "every declared snapshot producer is in the daily chain",
    producersPresent,
    `missing: ${SNAPSHOT_PRODUCER_TASKS.filter((p) => !names.includes(p)).join(", ")}`,
  );

  const allProducersBefore = SNAPSHOT_PRODUCER_TASKS.every(
    (p) => names.indexOf(p) >= 0 && names.indexOf(p) < consumerIndex,
  );
  record(
    "every snapshot producer runs BEFORE detectAnomalies",
    allProducersBefore,
    `order: ${names.join(" -> ")}`,
  );
}

async function testTimeoutBudgetsFitTheChain(): Promise<void> {
  record(
    "in-code chain deadline stays below the declared platform timeout",
    CHAIN_DEADLINE_MS < CHAIN_TIMEOUT_SECONDS * 1000,
    `${CHAIN_DEADLINE_MS}ms vs ${CHAIN_TIMEOUT_SECONDS * 1000}ms`,
  );

  // BUT-1814: a chain whose budgets sum past its deadline relies on tasks
  // finishing early, and its tail is skipped when they do not.
  for (const [chain, tasks] of [
    ["daily", DAILY_ANALYTICS_TASKS],
    ["weekly", WEEKLY_REPORT_TASKS],
  ] as const) {
    const sum = tasks.reduce((acc, t) => acc + t.timeoutMs, 0);
    record(
      `the ${chain} chain's task budgets plus the reserve fit its deadline`,
      sum + CHAIN_RESERVE_MS <= CHAIN_DEADLINE_MS,
      `${sum}ms + ${CHAIN_RESERVE_MS}ms vs ${CHAIN_DEADLINE_MS}ms`,
    );
  }

  record(
    "no task's budget exceeds the 60 s v2 default these jobs ran under",
    TASK_TIMEOUT_MS === 60_000 &&
      [...DAILY_ANALYTICS_TASKS, ...WEEKLY_REPORT_TASKS].every(
        (t) => t.timeoutMs <= TASK_TIMEOUT_MS,
      ),
  );

  // The two sweeps stop themselves at a 45 s wall clock, and the reporting scans
  // have none.
  const fullBudget = [
    "sweepErasureHolds",
    "sweepRetainedReporterReports",
    "correlateNotificationEffectiveness",
    "detectAnomalies",
  ];
  const full = DAILY_ANALYTICS_TASKS.filter((t) => fullBudget.includes(t.name));
  record(
    "the sweeps and the unbounded scans keep the full task budget",
    full.length === fullBudget.length &&
      full.every((t) => t.timeoutMs === TASK_TIMEOUT_MS),
    JSON.stringify(full.map((t) => [t.name, t.timeoutMs])),
  );

  record(
    "every other daily task gets the short budget",
    DAILY_ANALYTICS_TASKS.filter(
      (t) => ![...fullBudget, "detectLapsedUsers"].includes(t.name),
    ).every((t) => t.timeoutMs === SHORT_TASK_TIMEOUT_MS),
  );
}

async function testFailureContinuesChain(): Promise<void> {
  const sink: string[] = [];
  const tasks: MaintenanceTask[] = [
    ok("a", sink),
    ok("b", sink),
    task("boom", async () => {
      throw new Error("synthetic failure");
    }),
    ok("d", sink),
    ok("e", sink),
  ];

  let thrown: Error | null = null;
  try {
    await runTaskChain(tasks, "testChain");
  } catch (err) {
    thrown = err as Error;
  }

  record(
    "a throwing task does not stop the tasks after it",
    JSON.stringify(sink) === JSON.stringify(["a", "b", "d", "e"]),
    `ran ${JSON.stringify(sink)}`,
  );
  record(
    "the chain still throws afterwards so the run records as failed",
    thrown != null,
  );
  record(
    "the aggregate error names the failed task",
    thrown != null && thrown.message.includes("boom"),
    thrown?.message,
  );
}

async function testTimeoutAbortsChain(): Promise<void> {
  const sink: string[] = [];
  const tasks: MaintenanceTask[] = [
    ok("a", sink),
    task(
      "hangs",
      () =>
        new Promise((resolve) => {
          // unref: `withTimeout` races rather than cancels, so this timer
          // outlives the assertion. Without unref every green run holds the
          // Node process open for 5s on top of the suite.
          setTimeout(resolve, 5_000).unref();
        }),
      50,
    ),
    ok("never-runs", sink),
  ];

  let thrown: Error | null = null;
  try {
    await runTaskChain(tasks, "testChain");
  } catch (err) {
    thrown = err as Error;
  }

  record(
    "a timed-out task ABORTS the chain (the raced-out task is still writing)",
    JSON.stringify(sink) === JSON.stringify(["a"]),
    `ran ${JSON.stringify(sink)}`,
  );
  record(
    "the aggregate error reports where the chain aborted",
    thrown != null && thrown.message.includes("aborted at hangs"),
    thrown?.message,
  );
}

async function testBudgetExhaustionSkips(): Promise<void> {
  const sink: string[] = [];
  // A fake clock that jumps past the deadline after the first task.
  let clock = 0;
  const nowFn = () => clock;
  const tasks: MaintenanceTask[] = [
    task("first", async () => {
      sink.push("first");
      clock = CHAIN_DEADLINE_MS; // budget consumed
    }),
    ok("second", sink),
    ok("third", sink),
  ];

  let thrown: Error | null = null;
  try {
    await runTaskChain(tasks, "testChain", CHAIN_DEADLINE_MS, nowFn);
  } catch (err) {
    thrown = err as Error;
  }

  record(
    "tasks with no remaining budget are SKIPPED, not started and cut off",
    JSON.stringify(sink) === JSON.stringify(["first"]),
    `ran ${JSON.stringify(sink)}`,
  );
  record(
    "a skipped task is not reported as a failure",
    thrown == null,
    thrown?.message,
  );
}

async function testBudgetBoundarySkipsRatherThanStarts(): Promise<void> {
  // A slice that fits the task's own 1 s budget but is under the 5 s floor:
  // only the floor skips it.
  const sink: string[] = [];
  let clock = 0;
  const nowFn = () => clock;
  const tasks: MaintenanceTask[] = [
    task("first", async () => {
      sink.push("first");
      clock = CHAIN_DEADLINE_MS - CHAIN_RESERVE_MS - 3_000; // 3 s available
    }),
    ok("boundary", sink),
    ok("after", sink),
  ];

  let result: Awaited<ReturnType<typeof runTaskChain>> | null = null;
  let thrown: Error | null = null;
  try {
    result = await runTaskChain(tasks, "testChain", CHAIN_DEADLINE_MS, nowFn);
  } catch (err) {
    thrown = err as Error;
  }

  record(
    "a slice below the floor skips a task even when the task's budget fits it",
    JSON.stringify(sink) === JSON.stringify(["first"]) &&
      result?.skipReasons["boundary"] === "chain_budget_exhausted",
    `ran ${JSON.stringify(sink)}, reasons ${JSON.stringify(result?.skipReasons)}`,
  );
  record(
    "that boundary skip does not abort the chain as a timeout",
    thrown == null,
    thrown?.message,
  );
}

async function testInsufficientSliceSkipsAndContinues(): Promise<void> {
  // BUT-1814: a slice above the floor but below the task's own budget skips
  // that task instead of starting it on a cut budget, and a later task that
  // fits the same slice still runs.
  const sink: string[] = [];
  let clock = 0;
  const nowFn = () => clock;
  const tasks: MaintenanceTask[] = [
    task("first", async () => {
      sink.push("first");
      clock = CHAIN_DEADLINE_MS - CHAIN_RESERVE_MS - 10_000; // 10 s available
    }),
    task(
      "needs20s",
      async () => {
        sink.push("needs20s");
      },
      20_000,
    ),
    ok("fits", sink),
  ];

  let result: Awaited<ReturnType<typeof runTaskChain>> | null = null;
  let thrown: Error | null = null;
  try {
    result = await runTaskChain(tasks, "testChain", CHAIN_DEADLINE_MS, nowFn);
  } catch (err) {
    thrown = err as Error;
  }

  record(
    "a task whose budget exceeds the slice is skipped and a later task that fits runs",
    JSON.stringify(sink) === JSON.stringify(["first", "fits"]) &&
      JSON.stringify(result?.skipped) === JSON.stringify(["needs20s"]) &&
      result?.skipReasons["needs20s"] === "insufficient_budget",
    `ran ${JSON.stringify(sink)}, reasons ${JSON.stringify(result?.skipReasons)}`,
  );
  record(
    "that skip is not a failure",
    thrown == null,
    thrown?.message,
  );
}

async function testCleanChainReportsCompleted(): Promise<void> {
  const sink: string[] = [];
  const result = await runTaskChain(
    [ok("a", sink), ok("b", sink)],
    "testChain",
  );
  record(
    "a clean chain reports every task completed and nothing failed",
    result.completed.length === 2 &&
      result.failed.length === 0 &&
      result.skipped.length === 0 &&
      result.abortedAt === null,
    JSON.stringify(result),
  );
}

async function testMaintenanceLogShapesMatchMeasureProduction(): Promise<void> {
  const workflow = fs.readFileSync(
    path.resolve(__dirname, "../../../.github/workflows/measure-production.yml"),
    "utf8",
  );
  const expectedFilter =
    'jsonPayload.message:("maintenance.task_complete" OR "maintenance.task_failed" OR "maintenance.task_skipped" OR "maintenance.chain_complete")';
  record(
    "BUT-2763: measure-production.yml filters maintenance messages with ':' so legacy and clean error lines both match",
    workflow.includes(expectedFilter),
  );
  const expectedJqDef =
    'def is_msg(m): (.message == m) or ((.message | type) == "string" and (.message | startswith("Error: " + m + "\\n")));';
  record(
    "BUT-2763: measure-production.yml jq selects task_failed and task_skipped with is_msg",
    workflow.includes(expectedJqDef) &&
      workflow.includes('is_msg("maintenance.task_failed")') &&
      workflow.includes('is_msg("maintenance.task_skipped")'),
  );

  // Mirror of the jq `is_msg` rule to check against real printed stderr lines.
  const isMsg = (msg: unknown, target: string): boolean =>
    msg === target ||
    (typeof msg === "string" && msg.startsWith(`Error: ${target}\n`));

  const failedRun = await printedErrorLines(() =>
    runTaskChain(
      [
        task("boom", async () => {
          throw Object.assign(new Error("users/secret-uid/doc"), {
            code: "UNAVAILABLE",
          });
        }),
      ],
      "dailyAnalytics",
    ),
  );
  const failedLine = failedRun.lines.find(
    (l) => l.message === "maintenance.task_failed",
  );
  record(
    "BUT-2763: throwing task writes exact maintenance.task_failed without stack trace or error message",
    failedLine != null &&
      failedLine.severity === "ERROR" &&
      failedLine.chain === "dailyAnalytics" &&
      failedLine.task === "boom" &&
      failedLine.timedOut === false &&
      failedLine.errCode === "UNAVAILABLE" &&
      !JSON.stringify(failedRun.lines).includes("secret-uid") &&
      isMsg(failedLine.message, "maintenance.task_failed"),
    JSON.stringify(failedRun.lines),
  );

  const timeoutRun = await printedErrorLines(() =>
    runTaskChain(
      [
        task(
          "slow",
          () =>
            new Promise((resolve) => {
              setTimeout(resolve, 5_000).unref();
            }),
          30,
        ),
        task("afterSlow", async () => {}),
      ],
      "dailyAnalytics",
    ),
  );
  const timedOutLine = timeoutRun.lines.find(
    (l) => l.message === "maintenance.task_failed" && l.task === "slow",
  );
  record(
    "BUT-2763: timed-out task writes exact maintenance.task_failed with timedOut=true",
    timedOutLine != null &&
      timedOutLine.severity === "ERROR" &&
      timedOutLine.timedOut === true &&
      isMsg(timedOutLine.message, "maintenance.task_failed"),
    JSON.stringify(timeoutRun.lines),
  );

  let clock = 0;
  const skippedRun = await printedErrorLines(() =>
    runTaskChain(
      [
        task("first", async () => {
          clock = CHAIN_DEADLINE_MS;
        }),
        task("neverStarted", async () => {}),
      ],
      "dailyAnalytics",
      CHAIN_DEADLINE_MS,
      () => clock,
    ),
  );
  const skippedLine = skippedRun.lines.find(
    (l) => l.message === "maintenance.task_skipped",
  );
  record(
    "BUT-2763: budget-skipped task writes exact maintenance.task_skipped without stack trace",
    skippedLine != null &&
      skippedLine.severity === "ERROR" &&
      skippedLine.chain === "dailyAnalytics" &&
      skippedLine.task === "neverStarted" &&
      skippedLine.reason === "chain_budget_exhausted" &&
      isMsg(skippedLine.message, "maintenance.task_skipped"),
    JSON.stringify(skippedRun.lines),
  );

  // Verify the legacy `logger.error` shape produced live by firebase-functions
  // also matches `is_msg`, while a different message name does not.
  const legacyRun = await printedErrorLines(() => {
    logger.error("maintenance.task_failed", { chain: "dailyAnalytics", task: "old" });
  });
  const legacyMsg = legacyRun.lines[0]?.message;
  record(
    "BUT-2763: legacy logger.error output matches is_msg and unrelated names do not",
    typeof legacyMsg === "string" &&
      legacyMsg.startsWith("Error: maintenance.task_failed\n") &&
      isMsg(legacyMsg, "maintenance.task_failed") &&
      !isMsg("Error: maintenance.task_failed_other\n    at x", "maintenance.task_failed") &&
      !isMsg("maintenance.task_failed_other", "maintenance.task_failed"),
    JSON.stringify(legacyMsg),
  );
}

async function testDrainFailureIsNeverSilent(): Promise<void> {
  // The defect this pins: merging the two per-minute rating drains into one
  // job made it possible to swallow a whole-queue failure. Each queue is the
  // SOLE producer of its stats collection, so ONE rejecting must fail the run
  // — an earlier draft only threw when BOTH rejected, i.e. a persistently
  // broken rating drain would have returned success every minute forever.
  record(
    "both queues fine → run is not failed",
    deadDrainQueues("fulfilled", "fulfilled", "fulfilled").length === 0,
  );
  record(
    "rating queue alone rejecting fails the run",
    JSON.stringify(deadDrainQueues("rejected", "fulfilled", "fulfilled")) ===
      JSON.stringify(["rating"]),
    JSON.stringify(deadDrainQueues("rejected", "fulfilled", "fulfilled")),
  );
  record(
    "pool queue alone rejecting fails the run",
    JSON.stringify(deadDrainQueues("fulfilled", "rejected", "fulfilled")) ===
      JSON.stringify(["pool"]),
    JSON.stringify(deadDrainQueues("fulfilled", "rejected", "fulfilled")),
  );
  record(
    "both rejecting names both queues",
    JSON.stringify(deadDrainQueues("rejected", "rejected", "fulfilled")) ===
      JSON.stringify(["rating", "pool"]),
    JSON.stringify(deadDrainQueues("rejected", "rejected", "fulfilled")),
  );
  record(
    "household index pass alone rejecting fails the run",
    JSON.stringify(deadDrainQueues("fulfilled", "fulfilled", "rejected")) ===
      JSON.stringify(["household"]),
    JSON.stringify(deadDrainQueues("fulfilled", "fulfilled", "rejected")),
  );
}

async function main(): Promise<void> {
  console.log("maintenance-dispatchers tests\n");
  await testRegistryMembership();
  await testProducerBeforeConsumer();
  await testTimeoutBudgetsFitTheChain();
  await testFailureContinuesChain();
  await testTimeoutAbortsChain();
  await testBudgetExhaustionSkips();
  await testBudgetBoundarySkipsRatherThanStarts();
  await testInsufficientSliceSkipsAndContinues();
  await testDrainFailureIsNeverSilent();
  await testCleanChainReportsCompleted();
  await testMaintenanceLogShapesMatchMeasureProduction();

  console.log(`\n${totalRun - totalFailed}/${totalRun} checks passed`);
  if (totalFailed > 0) {
    process.exit(1);
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
