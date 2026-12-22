/**
 * Who may push to whom, for `sendNotification` and `sendNotificationBatch`.
 */

import { Firestore, getFirestore } from "firebase-admin/firestore";

/**
 * True when [callerUid] may send a push to [targetUid]: the TARGET has the
 * caller as a friend, or one of them has a request from the other that is still
 * unanswered; and neither has blocked the other. An answered request says
 * nothing: it outlives the friendship it led to (BUT-2623).
 *
 * The friendship is read from the target's own list: the caller's list is
 * writable by the caller, so a row in it proves nothing.
 */
export async function mayNotify(
  callerUid: string,
  targetUid: string,
  db: Firestore = getFirestore()
): Promise<boolean> {
  // A slash would name some other document, and match no account.
  if (typeof targetUid !== "string" || targetUid.includes("/")) return false;

  const [friend, blockedByTarget, blockedByCaller] = await Promise.all([
    db.collection("users").doc(targetUid)
      .collection("friends").doc(callerUid).get(),
    db.collection("blocks").doc(`${targetUid}_${callerUid}`).get(),
    db.collection("blocks").doc(`${callerUid}_${targetUid}`).get(),
  ]);

  if (blockedByTarget.exists || blockedByCaller.exists) return false;
  if (friend.exists) return true;

  const requests = db.collection("social_requests");
  const [sent, received] = await Promise.all([
    requests
      .where("fromUserId", "==", callerUid)
      .where("toUserId", "==", targetUid)
      .where("status", "==", "pending")
      .limit(1).get(),
    requests
      .where("fromUserId", "==", targetUid)
      .where("toUserId", "==", callerUid)
      .where("status", "==", "pending")
      .limit(1).get(),
  ]);
  return !sent.empty || !received.empty;
}
