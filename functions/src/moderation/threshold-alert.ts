/**
 * The alert a moderator gets when someone has collected many strikes. Shared
 * by every path that adds one, so no path can pass the threshold in silence
 * (BUT-2731).
 */

import { FieldValue, Firestore } from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";

export const MODERATION_THRESHOLD = 5;

export async function alertAtThreshold(
  db: Firestore,
  ownerId: string,
  totalReports: number,
): Promise<void> {
  if (totalReports < MODERATION_THRESHOLD) return;
  // Structured + uid-prefix only — never interpolate a full UID (PII) into
  // a log string (lands unredactable in Cloud Logging textPayload).
  logger.warn("moderation_threshold_reached", {
    owner_prefix: ownerId.slice(0, 6),
    totalReports,
  });
  // Deterministic id → retries (or repeated threshold crossings) update one
  // alert doc instead of spamming duplicates.
  await db
    .collection("system_events")
    .doc(`moderation_threshold_${ownerId}`)
    .set(
      {
        type: "moderation_threshold_reached",
        severity: "critical",
        timestamp: FieldValue.serverTimestamp(),
        details: {
          userId: ownerId,
          totalReports,
          action: "review_required",
        },
      },
      { merge: true },
    );
}
