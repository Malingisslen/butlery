/**
 * I5: Clean up expired social requests.
 *
 * Social requests (renamed from friend_requests in BUT-761; CF refs migrated
 * in BUT-772) have a 7-day expiry matching the isExpired getter on the
 * SocialRequest model. This scheduled function expires requests that have
 * been pending for more than 7 days.
 */

import { logger } from "firebase-functions/logger";
import { FieldValue, Timestamp, getFirestore } from "firebase-admin/firestore";
import { batchUpdateQuery } from "../shared/batch-update";
import { Collections } from "../shared/collections";

/** The body of `cleanupExpiredSocialRequestsTask`. */
export async function cleanupExpiredSocialRequestsJob(): Promise<void> {
  const db = getFirestore();
  logger.info("Starting expired social request cleanup");

  const sevenDaysAgo = Timestamp.fromDate(
    new Date(Date.now() - 7 * 24 * 60 * 60 * 1000)
  );

  try {
    const query = db
      .collection(Collections.socialRequests)
      .where("status", "==", "pending")
      .where("sentAt", "<", sevenDaysAgo)
      .orderBy("sentAt")
      .limit(450);

    // Each batch removes its own rows from the pending query. Re-read the
    // first page instead of paging past equal timestamps. Leave room to log.
    const until = Date.now() + 8 * 60 * 1000;
    let totalExpired = 0;
    while (Date.now() < until) {
      const updated = await batchUpdateQuery(
        query,
        {
          status: "expired",
          expiredAt: FieldValue.serverTimestamp(),
        },
        db
      );
      totalExpired += updated;
      if (updated < 450) break;
    }

    logger.info(
      `Expired ${totalExpired} social requests older than 7 days`
    );

    // Log cleanup event
    await db.collection("system_events").add({
      type: "cleanup_expired_social_requests",
      executedAt: FieldValue.serverTimestamp(),
      details: { expiredCount: totalExpired },
    });
  } catch (error) {
    logger.error("Failed to cleanup expired social requests:", error);
    throw error;
  }
}
