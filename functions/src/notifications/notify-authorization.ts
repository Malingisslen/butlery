/**
 * Who may push to whom, for `sendNotification` and `sendNotificationBatch`.
 */

import { Firestore, getFirestore } from "firebase-admin/firestore";
import type { NotifiableRequestType } from "./client-notification-types";

/**
 * True when [callerUid] may send a push to [targetUid]: neither has blocked the
 * other, and either the TARGET has the caller as a friend, or the caller has an
 * unanswered request to the target of the kind [request] names. An answered
 * request says nothing: it outlives the friendship it led to (BUT-2623).
 *
 * [request] is the request the notification's type belongs to, absent for a
 * type only friends may send. Other pending rows (a group or list invitation)
 * open nothing, since those go to people who are not friends.
 *
 * The friendship is read from the target's own list: the caller's list is
 * writable by the caller, so a row in it proves nothing.
 */
export async function mayNotify(
  callerUid: string,
  targetUid: string,
  request?: NotifiableRequestType,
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
  if (!request) return false;

  const sent = await db.collection("social_requests")
    .where("fromUserId", "==", callerUid)
    .where("toUserId", "==", targetUid)
    .where("status", "==", "pending")
    .where("type", "==", request)
    .limit(1).get();
  return !sent.empty;
}
