/**
 * Global per-user push notification rate cap.
 *
 * Tracks send-counts in `users/{uid}/notificationCounters/{YYYY-MM-DD}`
 * and rejects further sends once the cap is hit. Caps are read from
 * Remote Config / process env so they can be tuned without a redeploy:
 *
 *   - PUSH_CAP_TOTAL_PER_24H        (default 10)
 *   - PUSH_CAP_NONCRITICAL_PER_24H  (default 5)
 *   - PUSH_CAP_PERSONAL_PER_24H     (default 50)
 *
 * Personal pushes (BUT-2655) are ones a person is waiting for an answer to: a
 * chat message, a request, an invitation. They have a count and a cap of their
 * own, neither stopped by nor counted in the two others, so comments cannot
 * use up the day for a friend request. Their cap only stops a flood.
 *
 * Critical notifications (admin moderation, account-security alerts) bypass
 * the non-critical cap but still count against the total cap. The total
 * cap is the fatigue ceiling for everything that is not personal — friends comments + menu reminders +
 * win-back combined cannot exceed it.
 *
 * The increment + cap-check is a single Firestore transaction so concurrent
 * notification triggers don't race past the cap.
 */

import { logger } from "firebase-functions/logger";
import { FieldValue, Firestore, getFirestore } from "firebase-admin/firestore";

export const DEFAULT_TOTAL_CAP = 10;
export const DEFAULT_NONCRITICAL_CAP = 5;
export const DEFAULT_PERSONAL_CAP = 50;

export type Priority = "critical" | "noncritical" | "personal";

const PERSONAL_TYPES: ReadonlySet<string> = new Set([
  "new_message",
  "friend_request_received",
  "recipe_share_request",
  "recipe_invitation",
]);

/** How a push of `notificationType` is counted, unless its sender says otherwise. */
export function priorityOfType(notificationType: string | undefined): Priority {
  return notificationType !== undefined && PERSONAL_TYPES.has(notificationType)
    ? "personal"
    : "noncritical";
}

export interface PushCaps {
  total: number;
  noncritical: number;
  personal: number;
}

export interface RateCapResult {
  allowed: boolean;
  count: number;
  cap: number;
  reason: "ok" | "total_cap" | "noncritical_cap" | "personal_cap";
}

interface CountersDoc {
  count?: number;
  criticalCount?: number;
  personalCount?: number;
}

function positiveOr(value: string | undefined, fallback: number): number {
  const n = Number(value ?? fallback);
  return Number.isFinite(n) && n > 0 ? n : fallback;
}

/** Resolves caps from process env with defensive defaults. */
export function readCaps(env: NodeJS.ProcessEnv = process.env): PushCaps {
  return {
    total: positiveOr(env.PUSH_CAP_TOTAL_PER_24H, DEFAULT_TOTAL_CAP),
    noncritical: positiveOr(
      env.PUSH_CAP_NONCRITICAL_PER_24H,
      DEFAULT_NONCRITICAL_CAP,
    ),
    personal: positiveOr(env.PUSH_CAP_PERSONAL_PER_24H, DEFAULT_PERSONAL_CAP),
  };
}

/** Pure decision helper, exported for unit tests. */
export function evaluateCap(args: {
  totalCount: number;
  noncriticalCount: number;
  personalCount: number;
  priority: Priority;
  caps: PushCaps;
}): RateCapResult {
  const { totalCount, noncriticalCount, personalCount, priority, caps } = args;
  if (priority === "personal") {
    const allowed = personalCount < caps.personal;
    return {
      allowed,
      count: personalCount,
      cap: caps.personal,
      reason: allowed ? "ok" : "personal_cap",
    };
  }
  if (totalCount >= caps.total) {
    return {
      allowed: false,
      count: totalCount,
      cap: caps.total,
      reason: "total_cap",
    };
  }
  if (priority === "noncritical" && noncriticalCount >= caps.noncritical) {
    return {
      allowed: false,
      count: noncriticalCount,
      cap: caps.noncritical,
      reason: "noncritical_cap",
    };
  }
  return {
    allowed: true,
    count: totalCount,
    cap: caps.total,
    reason: "ok",
  };
}

function dayKey(now: Date): string {
  const yyyy = now.getUTCFullYear();
  const mm = String(now.getUTCMonth() + 1).padStart(2, "0");
  const dd = String(now.getUTCDate()).padStart(2, "0");
  return `${yyyy}-${mm}-${dd}`;
}

/** Lazy admin SDK accessor — keeps the module import-safe in unit tests. */
function db(): Firestore {
  return getFirestore();
}

/**
 * Atomically check + increment the per-user counter. If the cap is hit,
 * the counter is NOT incremented and `allowed: false` is returned.
 *
 * `priority` defaults to "noncritical" because the vast majority of
 * notifications (friend comments, win-back, digests) are non-critical;
 * callers must explicitly opt into critical for moderation / security.
 */
export async function checkAndIncrement(args: {
  userId: string;
  priority?: Priority;
  now?: Date;
  caps?: PushCaps;
}): Promise<RateCapResult> {
  const userId = args.userId;
  const priority: Priority = args.priority ?? "noncritical";
  const now = args.now ?? new Date();
  const caps = args.caps ?? readCaps();

  const counterRef = db()
    .collection("users")
    .doc(userId)
    .collection("notificationCounters")
    .doc(dayKey(now));

  return await db().runTransaction(async (tx) => {
    const snap = await tx.get(counterRef);
    const data: CountersDoc = (snap.exists ? snap.data() : {}) ?? {};
    const totalCount = data.count ?? 0;
    const criticalCount = data.criticalCount ?? 0;
    const noncriticalCount = totalCount - criticalCount;
    const personalCount = data.personalCount ?? 0;

    const decision = evaluateCap({
      totalCount,
      noncriticalCount,
      personalCount,
      priority,
      caps,
    });

    if (!decision.allowed) {
      logger.warn(
        `[notification-rate-cap] Capped ${priority} push to ${userId}: ` +
          `count=${totalCount}/${caps.total}, ` +
          `noncritical=${noncriticalCount}/${caps.noncritical}, ` +
          `personal=${personalCount}/${caps.personal}, ` +
          `reason=${decision.reason}`,
      );
      return decision;
    }

    tx.set(
      counterRef,
      {
        ...(priority === "personal"
          ? { personalCount: FieldValue.increment(1) }
          : {
            count: FieldValue.increment(1),
            criticalCount: FieldValue.increment(
              priority === "critical" ? 1 : 0,
            ),
          }),
        lastUpdated: FieldValue.serverTimestamp(),
      },
      { merge: true },
    );

    return decision;
  });
}
