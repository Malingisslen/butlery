/**
 * When each scheduled task runs, for the single clock job (scheduler-tick
 * plan, stage 2). Every row keeps the time its own Cloud Scheduler job had:
 * the same cron, the same time zone. The interval offsets are the minutes the
 * production jobs fire at, read from the console on 2026-12-19, because a job
 * created with "every N minutes" takes its offset from when it was created.
 *
 * No cron library: five shapes cover every row, and each is a few lines.
 */
import type { ScheduledTaskName } from "./scheduled-topics";

type Zone = "UTC" | "Europe/Stockholm";

export type When =
  /** Every `everyMinutes` minutes from minute `offset` of the hour. */
  | { kind: "interval"; everyMinutes: number; offset: number }
  | { kind: "daily"; hour: number; minute: number; zone: Zone }
  /** `weekday` 0 is Sunday, as in cron. */
  | { kind: "weekly"; weekday: number; hour: number; minute: number; zone: Zone };

export const SCHEDULED_TASKS: Record<ScheduledTaskName, When> = {
  drainAggregations: { kind: "interval", everyMinutes: 1, offset: 0 },
  deliverScheduledNotifications: { kind: "interval", everyMinutes: 5, offset: 0 },
  pingSweeper: { kind: "interval", everyMinutes: 10, offset: 7 },
  cleanupInactiveGuests: { kind: "interval", everyMinutes: 60, offset: 38 },
  runDueAccountDeletions: { kind: "interval", everyMinutes: 60, offset: 52 },
  cleanupExpiredDeepLinks: { kind: "daily", hour: 3, minute: 30, zone: "UTC" },
  dailyAnalytics: { kind: "daily", hour: 6, minute: 0, zone: "UTC" },
  cleanupOldAuditLogs: { kind: "weekly", weekday: 0, hour: 3, minute: 0, zone: "UTC" },
  cleanupOldRateLimits: { kind: "weekly", weekday: 0, hour: 3, minute: 0, zone: "UTC" },
  suppressLowPerformers: { kind: "weekly", weekday: 0, hour: 3, minute: 0, zone: "UTC" },
  purgeDormantFamilyData: { kind: "weekly", weekday: 0, hour: 3, minute: 30, zone: "UTC" },
  cleanupOldNotifications: { kind: "weekly", weekday: 0, hour: 4, minute: 0, zone: "UTC" },
  cleanupOldSystemEvents: { kind: "weekly", weekday: 0, hour: 4, minute: 0, zone: "UTC" },
  cleanupExpiredSocialRequests:
    { kind: "weekly", weekday: 0, hour: 4, minute: 0, zone: "Europe/Stockholm" },
  purgeExpiredAuditLogs: { kind: "weekly", weekday: 0, hour: 5, minute: 0, zone: "UTC" },
  cleanupDeletedIngredients: { kind: "weekly", weekday: 1, hour: 4, minute: 0, zone: "UTC" },
  activateHouseholdRecipeAccess:
    { kind: "weekly", weekday: 1, hour: 3, minute: 0, zone: "Europe/Stockholm" },
  weeklyReports: { kind: "weekly", weekday: 1, hour: 8, minute: 0, zone: "UTC" },
  cleanupSharedContentMetadata:
    { kind: "weekly", weekday: 6, hour: 4, minute: 0, zone: "UTC" },
};

const WEEKDAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];

function wallClock(at: Date, zone: Zone): { weekday: number; hour: number; minute: number } {
  const parts = new Intl.DateTimeFormat("en-GB", {
    timeZone: zone,
    weekday: "short",
    hour: "2-digit",
    minute: "2-digit",
    hourCycle: "h23",
  }).formatToParts(at);
  const part = (type: string): string => parts.find((p) => p.type === type)?.value ?? "";
  return {
    weekday: WEEKDAYS.indexOf(part("weekday")),
    hour: Number(part("hour")),
    minute: Number(part("minute")),
  };
}

export function isDue(when: When, at: Date): boolean {
  if (when.kind === "interval") {
    return at.getUTCMinutes() % when.everyMinutes === when.offset;
  }
  const clock = wallClock(at, when.zone);
  if (clock.hour !== when.hour || clock.minute !== when.minute) return false;
  return when.kind === "daily" || clock.weekday === when.weekday;
}

/** The tasks due in the minute that contains `at`, in registry order. */
export function dueTasks(at: Date): ScheduledTaskName[] {
  return (Object.keys(SCHEDULED_TASKS) as ScheduledTaskName[])
    .filter((name) => isDue(SCHEDULED_TASKS[name], at));
}
