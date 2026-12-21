/**
 * When Google may stop serving each model the server calls, and the check that
 * warns in time. A retired model answers 404 (BUT-1187 took every import down
 * that way).
 *
 * Read by `src/admin/check-model-shutdown.ts` on a weekly schedule.
 */

export interface ModelShutdown {
  /** Earliest shutdown (YYYY-MM-DD) on Google's model-versions page. */
  shutdownOn: string;
  /** No warning through this day (YYYY-MM-DD), because the date is known and
   * a decision is in progress. Needs `snoozeReason`. */
  snoozedUntil?: string;
  snoozeReason?: string;
}

/** Source: https://cloud.google.com/vertex-ai/generative-ai/docs/learn/model-versions,
 * read 2026-12-21. */
export const MODEL_SHUTDOWN_DATES: Readonly<Record<string, ModelShutdown>> = {
  "gemini-2.5-flash-lite": {
    shutdownOn: "2026-10-20",
    snoozedUntil: "2027-01-18",
    snoozeReason:
      "Still answered on 2026-12-21; the replacement waits for a Claude Haiku test (BUT-2596).",
  },
  "gemini-3.1-flash-lite": { shutdownOn: "2027-05-07" },
};

export const WARN_DAYS_BEFORE = 90;

const DAY_MS = 86_400_000;

export interface ShutdownWarning {
  modelId: string;
  shutdownOn: string;
  /** Negative once the date has passed. */
  daysLeft: number;
}

function utcDay(date: string): number {
  const ms = Date.parse(`${date}T00:00:00Z`);
  if (Number.isNaN(ms)) throw new Error(`Not a YYYY-MM-DD date: "${date}"`);
  return ms;
}

/** Models whose shutdown is at most WARN_DAYS_BEFORE days away and that are
 * not snoozed today, soonest first. */
export function shutdownWarnings(
  now: Date,
  dates: Readonly<Record<string, ModelShutdown>> = MODEL_SHUTDOWN_DATES,
): ShutdownWarning[] {
  const today = utcDay(now.toISOString().slice(0, 10));
  return Object.entries(dates)
    .filter(([, d]) => !d.snoozedUntil || today > utcDay(d.snoozedUntil))
    .map(([modelId, d]) => ({
      modelId,
      shutdownOn: d.shutdownOn,
      daysLeft: Math.round((utcDay(d.shutdownOn) - today) / DAY_MS),
    }))
    .filter((w) => w.daysLeft <= WARN_DAYS_BEFORE)
    .sort((a, b) => a.daysLeft - b.daysLeft);
}
