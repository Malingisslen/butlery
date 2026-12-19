/**
 * The scheduled tasks as Pub/Sub subscribers (scheduler-tick plan, stage 1).
 *
 * Each `<task>Task` runs the same `<task>Job` body as the `onSchedule` export
 * of the same name, with the same timeout and memory; a parity test compares
 * the two endpoints. Nothing publishes to these topics until the clock job
 * (stage 2) is deployed, so adding them changes nothing that runs.
 *
 * The handlers take nothing from the message: the payload a publisher sends
 * cannot steer a retention or erasure run, and holds no personal data.
 *
 * `retry: false`, like the `retryCount: 0` and default no-retry schedules they
 * replace: a failed run waits for its next slot rather than being redelivered.
 */
import {
  onMessagePublished,
  type MessagePublishedData,
} from "firebase-functions/v2/pubsub";
import type { CloudEvent, CloudFunction } from "firebase-functions/v2";
import { SCHEDULED_TASK_TOPICS, type ScheduledTaskName } from "./scheduled-topics";
import { drainAggregationsJob, dailyAnalyticsJob, weeklyReportsJob } from "./maintenance-dispatchers";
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
}

/** Exported for the test that proves a message cannot reach the body. */
export function taskSubscriber(
  name: ScheduledTaskName,
  job: () => Promise<void>,
  options: TaskOptions = {},
): TaskFunction {
  return onMessagePublished(
    { topic: SCHEDULED_TASK_TOPICS[name], retry: false, ...options },
    async () => {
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
export const dailyAnalyticsTask = taskSubscriber(
  "dailyAnalytics", dailyAnalyticsJob, { timeoutSeconds: 540, memory: "512MiB" });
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
export const activateHouseholdRecipeAccessTask = taskSubscriber(
  "activateHouseholdRecipeAccess", activateHouseholdRecipeAccessJob,
  { timeoutSeconds: 540 });
export const weeklyReportsTask = taskSubscriber(
  "weeklyReports", weeklyReportsJob, { timeoutSeconds: 540 });
export const cleanupSharedContentMetadataTask = taskSubscriber(
  "cleanupSharedContentMetadata", cleanupSharedContentMetadataJob,
  { timeoutSeconds: 540 });
