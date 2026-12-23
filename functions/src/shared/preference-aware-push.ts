/**
 * Preference-Aware Push Helper (BUT-438)
 *
 * Wraps `sendPushToUser` with two gates that the raw FCM helper does not
 * apply:
 *   1. Notification preferences — master `enabled` flag + per-category
 *      opt-out (e.g. re-engagement / win-back pings).
 *   2. Quiet hours — skips delivery when the current Stockholm wall-clock
 *      time falls inside the user's configured window.
 *
 * Reads from `user_notification_preferences/{userId}` (root collection),
 * matching `FirebaseNotificationsRepository` on the client side. The
 * client-side `NotificationPreferences` model writes:
 *   - enabled: bool                         (master toggle)
 *   - quietHoursStart: { hour, minute }     (nullable)
 *   - quietHoursEnd:   { hour, minute }     (nullable)
 *   - categorySettings: { [Enum.toString]: bool }
 *
 * `reEngagement` is not yet a first-class field in the client model, so we
 * accept the value through TWO paths so we honor both the spec and any
 * future client schema:
 *   1. A top-level boolean `reEngagement` on the prefs doc (preferred).
 *   2. The closest existing category — `NotificationCategory.system` —
 *      since win-back is a system-driven, non-social ping and shares the
 *      same opt-in semantics.
 * If neither is set, we treat re-engagement as ENABLED (default-on),
 * matching the rest of the repo's permissive defaults. Users who have
 * never touched settings are not silently muted.
 *
 * BUT-1427: the `digest` category was added so the weekly activity-digest
 * push is gated on its OWN preference instead of riding on `reEngagement`
 * (two distinct lifecycle channels — a retention summary for active users
 * vs. a win-back ping for lapsed users — were collapsed into one toggle).
 * Digest is gated the same default-on way (optional top-level `digest`
 * boolean; missing → enabled) so adding it cannot silently mute the
 * channel for existing users. The per-frequency opt-out
 * (`digestFrequency !== "never"`) is applied by the scheduler before this
 * helper runs.
 */

import { logger } from "firebase-functions/logger";
import { getFirestore } from "firebase-admin/firestore";
import { sendPushToUser } from "./fcm-tokens";
import { quietHourPoint } from "./quiet-hours";
import {
  checkAndIncrement,
  Priority,
  priorityOfType,
  RateCapResult,
} from "../notifications/notification-rate-cap";

export type PushSkipReason =
  | "sent"
  | "opted_out"
  | "quiet_hours"
  | "no_token"
  | "master_disabled"
  | "rate_capped"; // BUT-651: per-user 24h fatigue cap

/**
 * The app's own categories, as the settings screen lists them. Defaults are the
 * app's (`NotificationPreferences.defaults`), pinned by
 * `notification_types_contract_test.dart`.
 */
export const CLIENT_CATEGORY_DEFAULTS = {
  recipes: true,
  friends: true,
  collaboration: true,
  shopping: false,
  social: false,
  system: true,
  messaging: true,
} as const;

export type ClientNotificationCategory = keyof typeof CLIENT_CATEGORY_DEFAULTS;

/** Notification categories the helper currently knows how to gate. */
export type NotificationCategory =
  | "reEngagement"
  | "digest"
  | ClientNotificationCategory;

export function isClientCategory(
  value: unknown
): value is ClientNotificationCategory {
  return (
    typeof value === "string" &&
    Object.prototype.hasOwnProperty.call(CLIENT_CATEGORY_DEFAULTS, value)
  );
}

export interface PreferenceAwarePushResult {
  sent: boolean;
  reason: PushSkipReason;
  successCount?: number;
  failureCount?: number;
}

interface QuietHourPoint {
  hour: number;
  minute: number;
}

interface PreferencesShape {
  enabled?: boolean;
  reEngagement?: boolean;
  digest?: boolean;
  quietHoursStart?: QuietHourPoint | null;
  quietHoursEnd?: QuietHourPoint | null;
  categorySettings?: Record<string, boolean>;
}

/** Injected by tests; production resolves via getFirestore() lazily. */
export interface Deps {
  getPreferences: (userId: string) => Promise<PreferencesShape | null>;
  getNow: () => Date;
  send: typeof sendPushToUser;
  /**
   * BUT-1223: rate-cap seam. The real `checkAndIncrement` opens a Firestore
   * transaction via `getFirestore()` — tests without an initialized app
   * MUST inject a stub here (same convention as the gate/recordEvent seams
   * on DispatchOptions in send-notification.ts).
   */
  checkRateCap: (args: {
    userId: string;
    priority?: Priority;
    now?: Date;
  }) => Promise<RateCapResult>;
}

const STOCKHOLM_TZ = "Europe/Stockholm";

const _stockholmFmt = new Intl.DateTimeFormat("en-GB", {
  timeZone: STOCKHOLM_TZ,
  hour: "2-digit",
  minute: "2-digit",
  hour12: false,
});

/**
 * Returns `{hour, minute}` for the given UTC Date, expressed in Stockholm
 * wall-clock time. Uses Intl rather than a date library to keep this
 * helper dependency-free.
 */
export function stockholmHourMinute(now: Date): QuietHourPoint {
  const parts = _stockholmFmt.formatToParts(now);
  const hour = Number(parts.find((p) => p.type === "hour")?.value ?? "0");
  const minute = Number(parts.find((p) => p.type === "minute")?.value ?? "0");
  // "24:00" appears on some ICU builds — normalize.
  return { hour: hour === 24 ? 0 : hour, minute };
}

/**
 * Returns true when `nowMinutes` falls in the [start, end) window. Handles
 * windows that wrap midnight (e.g. 22:00 → 08:00 means 22:00–23:59 OR
 * 00:00–07:59). Equal start/end → empty window (never quiet).
 */
export function isInQuietWindow(
  now: QuietHourPoint,
  start: QuietHourPoint,
  end: QuietHourPoint
): boolean {
  const n = now.hour * 60 + now.minute;
  const s = start.hour * 60 + start.minute;
  const e = end.hour * 60 + end.minute;
  if (s === e) return false;
  if (s < e) return n >= s && n < e;
  // Wraps midnight.
  return n >= s || n < e;
}

function isCategoryAllowed(
  prefs: PreferencesShape,
  category: NotificationCategory
): boolean {
  if (category === "reEngagement") {
    if (typeof prefs.reEngagement === "boolean") return prefs.reEngagement;
    // Fallback: the closest existing client-side category. The Dart enum
    // serializes as `NotificationCategory.system`.
    const fromCategory = prefs.categorySettings?.["NotificationCategory.system"];
    if (typeof fromCategory === "boolean") return fromCategory;
    return true; // default-on, matching client defaults
  }
  if (category === "digest") {
    // BUT-1427: dedicated digest push-channel toggle, decoupled from
    // reEngagement. Read an optional top-level `digest` boolean; a missing
    // field means ENABLED (default-on) so adding this category never mutes
    // the channel for users whose prefs doc predates it. The per-frequency
    // gate (digestFrequency) is applied upstream in the scheduler.
    if (typeof prefs.digest === "boolean") return prefs.digest;
    return true;
  }
  const stored = prefs.categorySettings?.[`NotificationCategory.${category}`];
  return typeof stored === "boolean"
    ? stored
    : CLIENT_CATEGORY_DEFAULTS[category];
}

async function defaultGetPreferences(
  userId: string
): Promise<PreferencesShape | null> {
  const snap = await getFirestore()
    .collection("user_notification_preferences")
    .doc(userId)
    .get();
  if (!snap.exists) return null;
  return (snap.data() as PreferencesShape) ?? null;
}

/**
 * Sends a push only if the user has not opted out and is not currently
 * in a quiet-hours window.
 */
export async function sendPushToUserRespectingPreferences(
  userId: string,
  notification: { title: string; body: string },
  category: NotificationCategory,
  data?: Record<string, string>,
  deps: Partial<Deps> = {}
): Promise<PreferenceAwarePushResult> {
  const getPreferences = deps.getPreferences ?? defaultGetPreferences;
  const getNow = deps.getNow ?? (() => new Date());
  const send = deps.send ?? sendPushToUser;
  const checkRateCap = deps.checkRateCap ?? checkAndIncrement;

  const prefs = (await getPreferences(userId)) ?? {};

  // Master toggle. If the doc is missing or `enabled` is undefined, treat
  // as opted-in (matches client defaults).
  if (prefs.enabled === false) {
    logger.info(
      `Skipping push to ${userId}: master notifications disabled`
    );
    return { sent: false, reason: "master_disabled" };
  }

  if (!isCategoryAllowed(prefs, category)) {
    logger.info(
      `Skipping push to ${userId}: opted out of ${category}`
    );
    return { sent: false, reason: "opted_out" };
  }

  const start = quietHourPoint(prefs.quietHoursStart);
  const end = quietHourPoint(prefs.quietHoursEnd);
  if (start && end) {
    const stockholmNow = stockholmHourMinute(getNow());
    if (isInQuietWindow(stockholmNow, start, end)) {
      logger.info(
        `Skipping push to ${userId}: quiet hours ` +
          `(${start.hour}:${String(start.minute).padStart(2, "0")} - ` +
          `${end.hour}:${String(end.minute).padStart(2, "0")} Europe/Stockholm)`
      );
      return { sent: false, reason: "quiet_hours" };
    }
  }

  // BUT-651: global per-user 24h fatigue cap. The type decides what a push
  // counts as (BUT-2655), read from `data` so that one held for quiet hours is
  // counted the same when it is delivered. None is critical; critical sends
  // (security alerts, admin moderation) call sendPushToUser directly and
  // therefore bypass this gate intentionally.
  const capDecision = await checkRateCap({
    userId,
    priority: priorityOfType(data?.notificationType),
    now: getNow(),
  });
  if (!capDecision.allowed) {
    return { sent: false, reason: "rate_capped" };
  }

  const result = await send(userId, notification, data);
  if (result.successCount === 0) {
    return {
      sent: false,
      reason: "no_token",
      successCount: 0,
      failureCount: result.failureCount,
    };
  }
  return {
    sent: true,
    reason: "sent",
    successCount: result.successCount,
    failureCount: result.failureCount,
  };
}
