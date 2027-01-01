/**
 * BUT-781's report anonymizer, in its own module.
 *
 * It lived in `cleanup/on-user-deleted.ts` until BUT-2046's legal hold needed
 * it from two directions: the trigger calls it through the hold guard, and
 * `liftErasureHold` calls it directly once the hold is released. With both the
 * guard and the lift in `moderation/erasure-hold.ts`, leaving the anonymizer in
 * the trigger module would close an import cycle — so the thing both sides need
 * moved to where neither owns it.
 */

import { FieldValue, Firestore } from "firebase-admin/firestore";
import { commitInChunks } from "../shared/batch-update";
import { stageCascadeAuditEntry } from "../cleanup/cascade-audit-log";
import { hashUid } from "../shared/hash-uid";

/**
 * BUT-781: anonymize /reports rows where the deleted user was the reported
 * `contentOwnerId`. The reports themselves are moderation evidence (and the
 * reporter retains read access to their own submissions), so deletion would
 * destroy a record the reporter is GDPR-entitled to access. Anonymizing
 * removes the linked PII (contentOwnerId → null, plus a `contentOwnerAnonymizedAt`
 * tombstone for audit) while keeping the rest of the row intact.
 *
 * Defaults to best-effort per chunk (`strict: false`) for legacy callers such
 * as `liftErasureHold`, which re-probes `reports` after calling this. Erasure
 * cascade callers pass `{ strict: "attempt-all" }` so every chunk is attempted
 * and any chunk failure surfaces loudly for retry / audit reporting.
 *
 * Takes an injected Firestore so callers can run it against a stub.
 */
export async function anonymizeReportsByContentOwnerWithDb(
  database: Firestore,
  userId: string,
  opts: { strict?: boolean | "attempt-all" } = {},
): Promise<number> {
  const snapshot = await database
    .collection("reports")
    .where("contentOwnerId", "==", userId)
    .get();
  if (snapshot.empty) return 0;

  return commitInChunks(
    database,
    snapshot.docs,
    (batch, doc) => {
      batch.update(doc.ref, {
        contentOwnerId: null,
        contentOwnerAnonymizedAt: FieldValue.serverTimestamp(),
      });
      // BUT-886: anonymize cascade — the deleted user's id is being scrubbed
      // from /reports rows authored by other users (reporters). The report
      // itself is moderation evidence retained for the reporter's GDPR
      // access right; targetUid is null since the reporter is not the
      // direct subject of the anonymization.
      stageCascadeAuditEntry(database, batch, {
        subjectUserId: userId,
        targetUid: null,
        operation: "cascade_anonymize",
        resourceType: "reports",
        resourceId: doc.id,
        extra: { field: "contentOwnerId" },
      });
    },
    {
      label: `BUT-781: report anonymize for ${hashUid(userId)}`,
      strict: opts.strict,
      // BUT-886: update + audit.
      opsPerItem: 2,
    }
  );
}
