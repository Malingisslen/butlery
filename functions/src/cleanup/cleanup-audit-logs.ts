/**
 * BUT-808: Reconciled to single-source retention. The `audit_logs` collection
 * is now exclusively purged by `purgeExpiredAuditLogs` in
 * `audit_logs/purge-expired.ts` (730d for consent_* operations, 180d general).
 * This CF formerly also purged `audit_logs` on a 90d Remote-Config default,
 * which silently DEFEATED the BUT-665 730d consent retention because it ran
 * 2 hours earlier on the same Sunday schedule.
 *
 * What's left here: cleanup of the `deletion_audit_logs` collection via its
 * `expireAt` TTL field (GDPR Art. 5). That collection has its own schema
 * (records of erasure events keyed by deletedUid) and is unrelated to the
 * `audit_logs` actor history.
 */

import { onCall, CallableRequest, HttpsError } from "firebase-functions/v2/https";
import { WEB_CALLABLE_ORIGINS } from "../shared/web-origins";
import { logger } from "firebase-functions/logger";
import { FieldValue, Firestore, Timestamp, getFirestore } from "firebase-admin/firestore";
import { batchDeleteDocs } from "../shared/batch-delete";
import { requireAdmin } from "../shared/require-admin";

/**
 * Reap `deletion_audit_logs` entries whose `expireAt` TTL is in the past.
 *
 * GDPR Art. 5: each doc carries an `expireAt` Timestamp set at write time
 * (BUT-1544 stamps it 180 days out); this helper deletes every doc already
 * past that TTL. `now` is injectable so a test
 * can pin the cutoff.
 *
 * Returns the number of expired docs deleted.
 */
export async function purgeExpiredDeletionAuditLogs(
  db: Firestore,
  now: Timestamp = Timestamp.now()
): Promise<number> {
  const snapshot = await db
    .collection("deletion_audit_logs")
    .where("expireAt", "<", now)
    .limit(10000)
    .get();

  return snapshot.empty ? 0 : await batchDeleteDocs(db, snapshot);
}

/** The body of `cleanupOldAuditLogsTask`. */
export async function cleanupOldAuditLogsJob(): Promise<void> {
  const db = getFirestore();

  logger.info("Starting deletion_audit_logs TTL cleanup...");

  try {
    const deletionAuditCount = await purgeExpiredDeletionAuditLogs(db);

    if (deletionAuditCount > 0) {
      logger.info(
        `deletion_audit_logs cleanup: deleted ${deletionAuditCount} expired entries`
      );
    }

    // Observability — one row per run.
    await db.collection("system_events").add({
      type: "deletion_audit_log_cleanup",
      deletionAuditDeletedCount: deletionAuditCount,
      executedAt: FieldValue.serverTimestamp(),
    });

    logger.info(
      `deletion_audit_logs cleanup complete: deleted ${deletionAuditCount} expired entries`
    );
  } catch (e) {
    logger.error("deletion_audit_logs cleanup failed", e);
    throw e;
  }
}

/**
 * Get audit log statistics (callable for admin dashboard)
 *
 * Returns:
 * - Total audit log count
 * - Oldest log timestamp
 * - Storage estimate
 * - Logs by resource type
 */
export const getAuditLogStats = onCall(
  { cors: WEB_CALLABLE_ORIGINS },
  async (request: CallableRequest) => {
    requireAdmin(request);

    const db = getFirestore();
    const auditLogsRef = db.collection("audit_logs");

    try {
      // Get total count (limited sampling for performance)
      const countSnapshot = await auditLogsRef.count().get();
      const totalCount = countSnapshot.data().count;

      // Get oldest log
      const oldestSnapshot = await auditLogsRef
        .orderBy("timestamp", "asc")
        .limit(1)
        .get();

      let oldestTimestamp: string | null = null;
      if (!oldestSnapshot.empty) {
        const oldest = oldestSnapshot.docs[0].data();
        oldestTimestamp = oldest.timestamp?.toDate().toISOString() || null;
      }

      // Get breakdown by resource type (sample-based)
      const recentSnapshot = await auditLogsRef
        .orderBy("timestamp", "desc")
        .limit(1000)
        .get();

      const resourceTypeCounts: { [key: string]: number } = {};
      recentSnapshot.docs.forEach((doc) => {
        const resourceType = doc.data().resourceType || "unknown";
        resourceTypeCounts[resourceType] = (resourceTypeCounts[resourceType] || 0) + 1;
      });

      return {
        totalCount,
        oldestTimestamp,
        resourceTypeCounts,
        sampleSize: recentSnapshot.size,
        estimatedStorageMB: Math.round((totalCount * 0.5) / 1024), // ~500 bytes per log
      };
    } catch (e) {
      logger.error("Failed to get audit log stats", e);
      throw new HttpsError("internal", "Failed to get stats");
    }
  }
);
