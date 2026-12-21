/**
 * The scheduled tasks as Pub/Sub subscribers (scheduler-tick plan, stage 1).
 *
 * Each `<task>Task` runs its `<task>Job` body when the clock job
 * (`scheduler-tick.ts`) publishes to its topic, with the timeout and memory
 * the retired `onSchedule` export of the same name had.
 *
 * The handlers take nothing from the message: the payload a publisher sends
 * cannot steer a retention or erasure run, and holds no personal data.
 *
 * `retry: false`, like the `retryCount: 0` and default no-retry schedules they
 * replace: a failed run waits for its next slot rather than being redelivered.
 *
 * Eventarc's subscriptions still carry a backoff retry policy, and the clock
 * may publish twice when a publish times out after it landed, so a task whose
 * second run a user would see (the weekly digest push, the daily analytics
 * rows) claims its day first. The day comes from the event's publish time,
 * which Pub/Sub sets, never from the message a publisher wrote. A claim is
 * taken before the body runs, so a failed run also spends its day.
 */
import {
  onMessagePublished,
  type MessagePublishedData,
} from "firebase-functions/v2/pubsub";
import type { CloudEvent, CloudFunction } from "firebase-functions/v2";
import { logger } from "firebase-functions/logger";
import { FieldValue, getFirestore } from "firebase-admin/firestore";
import { SCHEDULED_TASK_TOPICS, type ScheduledTaskName } from "./scheduled-topics";
import { drainAggregationsJob, dailyAnalyticsJob, weeklyReportsJob } from "./maintenance-dispatchers";
import { CHAIN_TIMEOUT_SECONDS } from "./task-chain";
import { pingSweeperJob } from "./ping_sweeper";
import { deliverScheduledNotificationsJob } from "../notifications/deliver-scheduled-notifications";
import { cleanupInactiveGuestsJob } from "../cleanup/cleanup-inactive-guests";
import { runDueAccountDeletionsJob } from "../account/account-deletion-schedule";
import { cleanupExpiredDeepLinksJob } from "../cleanup/cleanup-deep-links";
import { cleanupOldAuditLogsJob } from "../cleanup/cleanup-audit-logs";
import { cleanupOldRateLimitsJob } from "../cleanup/cleanup-rate-limits";
import { suppressLowPerformersJob } from "../analytics/suppress-low-performers";
import { purgeDormantFamilyDataJob } from "../family/purge-dormant-family-data";
import { cleanupOldNotificationsJob } from "../cleanup/cleanup-old-notifications";
import { cleanupOldSystemEventsJob } from "../cleanup/cleanup-system-events";
import { cleanupExpiredSocialRequestsJob } from "../cleanup/cleanup-expired-social-requests";
import { purgeExpiredAuditLogsJob } from "../audit_logs/purge-expired";
import { cleanupDeletedIngredientsJob } from "../cleanup/cleanup-deleted-ingredients";
import { activateHouseholdRecipeAccessJob } from "../family/activate-household-recipe-access";
import { cleanupSharedContentMetadataJob } from "../cleanup/cleanup-shared-content-metadata";

type TaskFunction = CloudFunction<CloudEvent<MessagePublishedData>>;

interface TaskOptions {
  timeoutSeconds?: number;
  memory?: "512MiB";
  oncePerDay?: boolean;
}

export const SCHEDULED_TASK_CLAIMS = "scheduled_task_claims";

/** Resolves false when the key was already claimed. */
export type ClaimKey = (key: string) => Promise<boolean>;

interface ClaimStore {
  collection(name: string): { doc(id: string): { create(data: object): Promise<unknown> } };
}

export async function claimInFirestore(
  key: string,
  db: ClaimStore = getFirestore(),
): Promise<boolean> {
  try {
    await db.collection(SCHEDULED_TASK_CLAIMS).doc(key)
      .create({ claimedAt: FieldValue.serverTimestamp() });
    return true;
  } catch (error) {
    if ((error as { code?: unknown }).code === 6) return false;
    throw error;
  }
}

/** The UTC day of the publish time, or of now when the event carries none. */
export function claimDay(eventTime: string | undefined, now: Date): string {
  const parsed = eventTime ? new Date(eventTime) : now;
  const at = Number.isNaN(parsed.getTime()) ? now : parsed;
  return at.toISOString().slice(0, 10);
}

/** Exported for the tests that prove a message cannot reach the body. */
export function taskSubscriber(
  name: ScheduledTaskName,
  job: () => Promise<void>,
  options: TaskOptions = {},
  claim: ClaimKey = (key) => claimInFirestore(key),
): TaskFunction {
  const { oncePerDay, ...runtime } = options;
  return onMessagePublished(
    { topic: SCHEDULED_TASK_TOPICS[name], retry: false, ...runtime },
    async (event) => {
      if (oncePerDay) {
        const key = `${name}_${claimDay(event.time, new Date())}`;
        if (!(await claim(key))) {
          logger.warn("scheduler.duplicate_skipped", {
            event: "scheduler.duplicate_skipped", task: name, key,
          });
          return;
        }
      }
      await job();
    },
  );
}

export const drainAggregationsTask = taskSubscriber(
  "drainAggregations", drainAggregationsJob, { timeoutSeconds: 120 });
export const deliverScheduledNotificationsTask = taskSubscriber(
  "deliverScheduledNotifications", deliverScheduledNotificationsJob);
export const pingSweeperTask = taskSubscriber(
  "pingSweeper", pingSweeperJob, { timeoutSeconds: 120 });
export const cleanupInactiveGuestsTask = taskSubscriber(
  "cleanupInactiveGuests", cleanupInactiveGuestsJob,
  { timeoutSeconds: 540, memory: "512MiB" });
export const runDueAccountDeletionsTask = taskSubscriber(
  "runDueAccountDeletions", runDueAccountDeletionsJob,
  { timeoutSeconds: 540, memory: "512MiB" });
export const cleanupExpiredDeepLinksTask = taskSubscriber(
  "cleanupExpiredDeepLinks", cleanupExpiredDeepLinksJob, { timeoutSeconds: 540 });
// 512MiB: `runRecipeMethodSnapshot` materialises up to RECIPE_SCAN_CAP (5000)
// recipe documents in the same process that `runDetectLapsedUsers` paged
// `users` in, and an OOM kill logs no error and loses the whole day's chain.
export const dailyAnalyticsTask = taskSubscriber(
  "dailyAnalytics", dailyAnalyticsJob,
  { timeoutSeconds: CHAIN_TIMEOUT_SECONDS, memory: "512MiB", oncePerDay: true });
export const cleanupOldAuditLogsTask = taskSubscriber(
  "cleanupOldAuditLogs", cleanupOldAuditLogsJob);
export const cleanupOldRateLimitsTask = taskSubscriber(
  "cleanupOldRateLimits", cleanupOldRateLimitsJob);
export const suppressLowPerformersTask = taskSubscriber(
  "suppressLowPerformers", suppressLowPerformersJob);
export const purgeDormantFamilyDataTask = taskSubscriber(
  "purgeDormantFamilyData", purgeDormantFamilyDataJob, { timeoutSeconds: 300 });
export const cleanupOldNotificationsTask = taskSubscriber(
  "cleanupOldNotifications", cleanupOldNotificationsJob);
export const cleanupOldSystemEventsTask = taskSubscriber(
  "cleanupOldSystemEvents", cleanupOldSystemEventsJob, { timeoutSeconds: 540 });
export const cleanupExpiredSocialRequestsTask = taskSubscriber(
  "cleanupExpiredSocialRequests", cleanupExpiredSocialRequestsJob);
export const purgeExpiredAuditLogsTask = taskSubscriber(
  "purgeExpiredAuditLogs", purgeExpiredAuditLogsJob);
export const cleanupDeletedIngredientsTask = taskSubscriber(
  "cleanupDeletedIngredients", cleanupDeletedIngredientsJob);
// Two budgets run one after the other: ACTIVATE_BUDGET_MS and
// SHARE_RECONCILE_BUDGET_MS, each with a page's room to finish.
export const activateHouseholdRecipeAccessTask = taskSubscriber(
  "activateHouseholdRecipeAccess", activateHouseholdRecipeAccessJob,
  { timeoutSeconds: 540 });
export const weeklyReportsTask = taskSubscriber(
  "weeklyReports", weeklyReportsJob,
  { timeoutSeconds: CHAIN_TIMEOUT_SECONDS, oncePerDay: true });
export const cleanupSharedContentMetadataTask = taskSubscriber(
  "cleanupSharedContentMetadata", cleanupSharedContentMetadataJob,
  { timeoutSeconds: 540 });
