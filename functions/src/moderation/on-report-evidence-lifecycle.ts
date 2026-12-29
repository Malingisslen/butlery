/**
 * BUT-1842: deletes a report's text copy when the report is deleted, closed or
 * loses its `contentOwnerId`. One trigger on the report rather than a delete in
 * each place that closes, deletes or anonymises one, so a new such path needs
 * no change here.
 *
 * BUT-2329: a copy a moderator has frozen (`freeze-report-evidence.ts`) is
 * kept by every one of those paths; only its own `expireAt` or a release ends
 * it. When the reporter leaves the report, a frozen copy loses the facts that
 * point at them.
 *
 * BUT-2566: a closed report that is deleted, by its TTL above all, takes its
 * `system_events` row with it, because that row names both people too.
 */

import { onDocumentWritten } from "firebase-functions/v2/firestore";
import { logger } from "firebase-functions/logger";
import { DocumentData, Firestore, getFirestore } from "firebase-admin/firestore";
import {
  deleteReportEvidence,
  evidenceShouldGo,
  reporterLeft,
  stripReporterFactsIfFrozen,
} from "./report-evidence";
import { isClosedReportStatus, REPORTS } from "./report-status";
import { logCascadeAbandoned } from "../shared/cascade-abandoned";
import { isCascadeEventExpired } from "../shared/with-timeout";

/**
 * Deletes the copy when [before] → [after] calls for it, and returns why.
 *
 * BUT-1528: a reopen takes a fresh copy, so a late delivery of the close
 * before it re-reads the report and leaves the copy of a case open again.
 */
export async function runEvidenceLifecycle(
  db: Firestore,
  reportId: string,
  before: DocumentData | undefined,
  after: DocumentData | undefined,
): Promise<string | null> {
  const left = reporterLeft(before, after);
  if (!evidenceShouldGo(before, after)) {
    if (!left) return null;
    return (await stripReporterFactsIfFrozen(db, reportId)) ? "reporter_left_frozen" : null;
  }
  const reason = !after ? "report_deleted" : after.contentOwnerId !== before?.contentOwnerId
    ? "owner_changed" : "report_closed";
  if (reason === "report_closed") {
    const stored = await db.collection(REPORTS).doc(reportId).get();
    if (stored.exists && !isClosedReportStatus(stored.get("status"))) return null;
  }
  const outcome = await deleteReportEvidence(db, reportId, { reporterLeft: left });
  if (outcome === "absent") return null;
  return outcome === "kept_frozen" ? `${reason}_kept_frozen` : reason;
}

/**
 * Deletes the `content_report_{reportId}` row of a report deleted while
 * closed. The row of an open one is left: it can sit under a legal hold.
 */
export async function deleteClosedReportEvent(
  db: Firestore,
  reportId: string,
  before: DocumentData | undefined,
  after: DocumentData | undefined,
): Promise<boolean> {
  if (after || !isClosedReportStatus(before?.status)) return false;
  await db.collection("system_events").doc(`content_report_${reportId}`).delete();
  return true;
}

// retry:true — the delete is idempotent, and without a retry a transient
// failure would leave the copy until its TTL.
export const onReportEvidenceLifecycle = onDocumentWritten(
  { document: "reports/{reportId}", retry: true },
  async (event) => {
    if (isCascadeEventExpired(event.time)) {
      logCascadeAbandoned("onReportEvidenceLifecycle", event.time);
      return;
    }
    const reportId = event.params.reportId;
    const db = getFirestore();
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    await deleteClosedReportEvent(db, reportId, before, after);
    const reason = await runEvidenceLifecycle(db, reportId, before, after);
    if (!reason) return;
    logger.info("report_evidence_lifecycle", { report_prefix: reportId.slice(0, 6), reason });
  },
);
