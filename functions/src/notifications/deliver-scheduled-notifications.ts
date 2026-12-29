/**
 * Drainer for the delayed-notification queue (BUT-647).
 *
 * Runs every 5 minutes, picks up `scheduled_notifications` docs whose
 * `deliverAt` is past, sends each via the same FCM path as live pushes,
 * then flips `status` to `delivered`.
 *
 * Idempotency: a transaction reads the doc and, if still `pending`,
 * marks it `delivered`. A retry that picks up an already-delivered doc
 * is a no-op. We mark BEFORE the send, so a partial failure mid-batch
 * does not deliver twice. Pushes are at-most-once-ish anyway (FCM
 * doesn't promise exactly-once); a missed delivery here is acceptable.
 *
 * **Poison-pill protection (M1 fix)**: a permanently-failing FCM token
 * (expired, invalid recipient) would otherwise loop pending → delivered
 * → pending → ... forever. After `MAX_ATTEMPTS` rollback retries we
 * mark `status: "failed"` and stop, emitting a
 * `scheduled_notification_max_attempts_exceeded` analytics event so ops
 * sees the doc is parked.
 *
 * **Composite index required (H1)**: the driving query
 * `where('status', '==', 'pending').where('deliverAt', '<=', now)` is a
 * composite that needs an index in `firestore.indexes.json`. Missing
 * index ⇒ `FAILED_PRECONDITION` on first run.
 *
 * Scale: processes up to 200 due-notifications per run. At 5-min cadence
 * that's 2400/hour — comfortably above any realistic delayed-push rate
 * for our beta size.
 */

import { logger } from "firebase-functions/logger";
import { DocumentReference, Firestore, Timestamp, getFirestore } from "firebase-admin/firestore";
import {
  isClientCategory,
  sendPushToUserRespectingPreferences,
} from "../shared/preference-aware-push";
import { CLIENT_NOTIFICATION_TYPES } from "./client-notification-types";
import { mayNotify } from "./notify-authorization";
import { logAnalyticsEvent } from "../shared/analytics-server";
import { hashUid } from "../shared/hash-uid";

const MAX_PER_RUN = 200;
/** After this many delivery attempts a doc is parked at `failed`. */
export const MAX_ATTEMPTS = 5;

export interface DeliverDeps {
  db?: Firestore;
  now?: Date;
  /** Test seam — defaults to the prefs-aware FCM helper. */
  send?: typeof sendPushToUserRespectingPreferences;
  /** Test seam — defaults to the sender check the callables use. */
  mayStillNotify?: (
    senderId: string,
    userId: string,
    notificationType: string
  ) => Promise<boolean>;
}

export interface DeliverResult {
  delivered: number;
  skipped: number;
  failed: number;
  parked: number;
  total: number;
}

const GRPC_NOT_FOUND = 5;

/**
 * An account deletion can remove the document after this run claimed it. There
 * is then nothing left to mark, and throwing would drop the rest of the run.
 */
async function settle(
  ref: DocumentReference,
  fields: Record<string, string>
): Promise<void> {
  try {
    await ref.update(fields);
  } catch (err) {
    if ((err as { code?: unknown }).code !== GRPC_NOT_FOUND) throw err;
  }
}

export async function runDeliverScheduledNotifications(
  deps: DeliverDeps = {}
): Promise<DeliverResult> {
  const db = deps.db ?? getFirestore();
  const now = deps.now ?? new Date();
  const send = deps.send ?? sendPushToUserRespectingPreferences;
  const mayStillNotify =
    deps.mayStillNotify ??
    ((senderId, userId, notificationType) =>
      mayNotify(
        senderId,
        userId,
        CLIENT_NOTIFICATION_TYPES[notificationType]?.request,
        db
      ));
  const nowTs = Timestamp.fromDate(now);

  const dueSnap = await db
    .collection("scheduled_notifications")
    .where("status", "==", "pending")
    .where("deliverAt", "<=", nowTs)
    .limit(MAX_PER_RUN)
    .get();

  if (dueSnap.empty) {
    logger.info("deliver_scheduled_notifications: nothing due");
    return { delivered: 0, skipped: 0, failed: 0, parked: 0, total: 0 };
  }

  let delivered = 0;
  let skipped = 0;
  let failed = 0;
  let parked = 0;

  for (const doc of dueSnap.docs) {
    // Transaction-flip pending → delivered to claim the doc and bump
    // the attempt counter atomically. Returns the pre-increment attempt
    // count so the post-send rollback path can decide whether to park.
    const claimResult = await db.runTransaction(async (tx) => {
      const fresh = await tx.get(doc.ref);
      if (!fresh.exists) return null;
      const d = fresh.data() ?? {};
      if (d.status !== "pending") return null;
      const attemptsBefore = (d.attempts as number | undefined) ?? 0;
      tx.update(doc.ref, {
        status: "delivered",
        deliveredAt: Timestamp.fromDate(now),
        attempts: attemptsBefore + 1,
      });
      return { attemptsBefore };
    });

    if (!claimResult) {
      skipped++;
      continue;
    }

    const data = doc.data() ?? {};
    const userId = data.userId as string | undefined;
    const notificationType = (data.notificationType as string | undefined) ?? "unknown";
    const payload = data.payload as
      | {
          title: string;
          body: string;
          data: Record<string, string>;
        }
      | undefined;

    if (!userId || !payload) {
      logger.warn("deliver_scheduled_notifications: malformed doc", {
        docId: doc.id,
      });
      // Park immediately — malformed docs will never succeed.
      await doc.ref.update({ status: "failed", failureReason: "malformed" });
      failed++;
      parked++;
      continue;
    }

    const senderId = data.senderId as string | undefined;
    const category = payload.data?.category;

    try {
      // Hours may have passed: a block or an ended friendship since then stops it.
      if (
        senderId &&
        senderId !== userId &&
        !(await mayStillNotify(senderId, userId, notificationType))
      ) {
        await settle(doc.ref, { status: "cancelled" });
        skipped++;
        continue;
      }
      await send(
        userId,
        { title: payload.title, body: payload.body },
        isClientCategory(category) ? category : "reEngagement",
        payload.data
      );
      delivered++;
    } catch (err) {
      // Already-incremented attempt count: the transaction above stamped
      // `attemptsBefore + 1`. We compare that against MAX_ATTEMPTS to
      // decide rollback-vs-park.
      const attemptsAfter = claimResult.attemptsBefore + 1;
      logger.error("deliver_scheduled_notifications: send failed", {
        docId: doc.id,
        userIdHash: hashUid(userId),
        notificationType,
        attempts: attemptsAfter,
        errName: err instanceof Error ? err.name : typeof err,
        errCode: (err as { code?: unknown } | null)?.code,
      });

      if (attemptsAfter >= MAX_ATTEMPTS) {
        // Park. No rollback to `pending` — leave at `failed` so the
        // drainer never picks this up again.
        await settle(doc.ref, {
          status: "failed",
          failureReason: "max_attempts_exceeded",
        });
        logAnalyticsEvent("scheduled_notification_max_attempts_exceeded", {
          userIdHash: hashUid(userId),
          notificationType,
          attempts: attemptsAfter,
        });
        parked++;
      } else {
        // Roll back so a future run can retry. Attempt count stays
        // bumped — that's the loop guard.
        await settle(doc.ref, { status: "pending" });
      }
      failed++;
    }
  }

  logger.info("deliver_scheduled_notifications: complete", {
    delivered,
    skipped,
    failed,
    parked,
    total: dueSnap.size,
  });

  return { delivered, skipped, failed, parked, total: dueSnap.size };
}

/** The body of `deliverScheduledNotificationsTask`. */
export async function deliverScheduledNotificationsJob(): Promise<void> {
  await runDeliverScheduledNotifications();
}

