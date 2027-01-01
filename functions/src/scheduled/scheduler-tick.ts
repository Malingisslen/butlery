/**
 * The single clock job (scheduler-tick plan, stage 2): one Cloud Scheduler
 * job per project instead of one per task, since Cloud Scheduler bills per
 * job. Every minute it publishes one message to each task due that minute;
 * each task then runs in its own function (`scheduled-task-subscribers.ts`)
 * with its own timeout.
 *
 * A publish that fails is retried inside the run rather than by a
 * Scheduler retry, which would publish again to the tasks that already got
 * theirs. A run that still could not reach every topic throws once at the
 * end, naming them, after the rest went out.
 *
 * The message is `{task, slot}` only. The subscribers do not read it.
 */
import { onSchedule } from "firebase-functions/v2/scheduler";
import { logger } from "firebase-functions/logger";
import { getApp } from "firebase-admin/app";
import { SCHEDULED_TASK_TOPICS, type ScheduledTaskName } from "./scheduled-topics";
import { dueTasks } from "./scheduled-tasks";

const PUBLISH_ATTEMPTS = 3;
// One attempt is bounded at TOKEN_TIMEOUT_MS + FETCH_TIMEOUT_MS. No retry
// starts after RETRY_WINDOW_MS, so the last attempt ends inside the 60 s
// timeout and its failure is still logged and thrown.
const TOKEN_TIMEOUT_MS = 5_000;
const FETCH_TIMEOUT_MS = 10_000;
const RETRY_WINDOW_MS = 35_000;

export interface TickDeps {
  projectId: string;
  publish: (projectId: string, topic: string, data: string) => Promise<number>;
  sleep: (ms: number) => Promise<void>;
  now?: () => number;
}

interface PublishFailure {
  status: number;
  errName?: string;
  errCode?: unknown;
}

/** Truncates to the minute so a late start still names the slot it was for. */
export function slotOf(scheduleTime: string | undefined, now: Date): Date {
  const parsed = scheduleTime ? new Date(scheduleTime) : now;
  const at = Number.isNaN(parsed.getTime()) ? now : parsed;
  return new Date(Math.floor(at.getTime() / 60_000) * 60_000);
}

async function publishWithRetry(
  deps: TickDeps,
  task: ScheduledTaskName,
  slot: string,
  retryUntil: number,
): Promise<PublishFailure | null> {
  const topic = SCHEDULED_TASK_TOPICS[task];
  const data = Buffer.from(JSON.stringify({ task, slot })).toString("base64");
  const now = deps.now ?? Date.now;
  let failure: PublishFailure = { status: 0 };
  for (let attempt = 1; attempt <= PUBLISH_ATTEMPTS; attempt++) {
    try {
      const status = await deps.publish(deps.projectId, topic, data);
      if (status >= 200 && status < 300) return null;
      failure = { status };
    } catch (error) {
      // The cause's name and code only: its message could echo the request.
      failure = {
        status: -1,
        errName: (error as { name?: string } | undefined)?.name,
        errCode: (error as { code?: unknown } | undefined)?.code,
      };
    }
    if (attempt === PUBLISH_ATTEMPTS) break;
    await deps.sleep(attempt * 1000);
    if (now() >= retryUntil) break;
  }
  return failure;
}

export async function runSchedulerTick(slot: Date, deps: TickDeps): Promise<void> {
  const slotIso = slot.toISOString();
  const due = dueTasks(slot);
  const retryUntil = (deps.now ?? Date.now)() + RETRY_WINDOW_MS;
  const outcomes = await Promise.all(due.map(async (task) => {
    const failure = await publishWithRetry(deps, task, slotIso, retryUntil);
    if (failure === null) {
      logger.info("scheduler.published", { event: "scheduler.published", task, slot: slotIso });
      return null;
    }
    logger.error("scheduler.publish_failed", {
      event: "scheduler.publish_failed",
      task,
      topic: SCHEDULED_TASK_TOPICS[task],
      ...failure,
      slot: slotIso,
    });
    return task;
  }));
  const failed = outcomes.filter((t): t is ScheduledTaskName => t !== null);
  if (failed.length > 0) {
    throw new Error(`schedulerTick ${slotIso}: could not publish to ${failed.join(", ")}`);
  }
}

/** Publishes through the Pub/Sub REST API with the runtime's own credential. */
async function publishViaRest(projectId: string, topic: string, data: string): Promise<number> {
  const credential = getApp().options.credential;
  if (!credential) throw new Error("no application credential");
  let timer: NodeJS.Timeout | undefined;
  const { access_token: token } = await Promise.race([
    credential.getAccessToken(),
    new Promise<never>((_, reject) => {
      timer = setTimeout(() => reject(new Error("token timeout")), TOKEN_TIMEOUT_MS);
    }),
  ]).finally(() => clearTimeout(timer));
  const res = await fetch(
    `https://pubsub.googleapis.com/v1/projects/${projectId}/topics/${topic}:publish`,
    {
      method: "POST",
      headers: { "Authorization": `Bearer ${token}`, "Content-Type": "application/json" },
      body: JSON.stringify({ messages: [{ data }] }),
      signal: AbortSignal.timeout(FETCH_TIMEOUT_MS),
    },
  );
  return res.status;
}

export const schedulerTick = onSchedule(
  {
    schedule: "*/5 * * * *",
    timeZone: "UTC",
    timeoutSeconds: 60,
    retryCount: 0,
    maxInstances: 3,
    // Its own account, which runs nothing else and alone may publish to the
    // `sched-*` topics (plan condition 1). Written out in full: firebase-tools
    // 15.13.0 passes this value unexpanded to the Cloud Scheduler job, which
    // refuses the short "scheduler-tick@" form with a 400.
    serviceAccount: `scheduler-tick@${process.env.GCLOUD_PROJECT}.iam.gserviceaccount.com`,
  },
  async (event) => {
    const projectId = process.env.GCLOUD_PROJECT ?? getApp().options.projectId ?? "";
    await runSchedulerTick(slotOf(event.scheduleTime, new Date()), {
      projectId,
      publish: publishViaRest,
      sleep: (ms) => new Promise((resolve) => setTimeout(resolve, ms)),
    });
  },
);
