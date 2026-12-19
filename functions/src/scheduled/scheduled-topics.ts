/**
 * One Pub/Sub topic per scheduled task (scheduler-tick plan, stage 1).
 *
 * Cloud Scheduler bills per job, so the task schedules are moving onto a
 * single clock job that publishes to these topics. Each task keeps its own
 * function, timeout and memory; only its trigger changes. The subscribers in
 * `scheduled-task-subscribers.ts` and the clock read their topic names from
 * here and nowhere else.
 */
export const SCHEDULED_TASK_TOPICS = {
  drainAggregations: "sched-drain-aggregations",
  deliverScheduledNotifications: "sched-deliver-scheduled-notifications",
  pingSweeper: "sched-ping-sweeper",
  cleanupInactiveGuests: "sched-cleanup-inactive-guests",
  runDueAccountDeletions: "sched-run-due-account-deletions",
  cleanupExpiredDeepLinks: "sched-cleanup-expired-deep-links",
  dailyAnalytics: "sched-daily-analytics",
  cleanupOldAuditLogs: "sched-cleanup-old-audit-logs",
  cleanupOldRateLimits: "sched-cleanup-old-rate-limits",
  suppressLowPerformers: "sched-suppress-low-performers",
  purgeDormantFamilyData: "sched-purge-dormant-family-data",
  cleanupOldNotifications: "sched-cleanup-old-notifications",
  cleanupOldSystemEvents: "sched-cleanup-old-system-events",
  cleanupExpiredSocialRequests: "sched-cleanup-expired-social-requests",
  purgeExpiredAuditLogs: "sched-purge-expired-audit-logs",
  cleanupDeletedIngredients: "sched-cleanup-deleted-ingredients",
  activateHouseholdRecipeAccess: "sched-activate-household-recipe-access",
  weeklyReports: "sched-weekly-reports",
  cleanupSharedContentMetadata: "sched-cleanup-shared-content-metadata",
} as const;

export type ScheduledTaskName = keyof typeof SCHEDULED_TASK_TOPICS;
