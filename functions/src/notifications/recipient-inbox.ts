/**
 * Rows in the recipient's notification list (`notification_history`).
 *
 * Only the server writes them: a row under someone else's uid is exactly what
 * `firestore.rules` must refuse from a client.
 */

import { Firestore, Timestamp, Transaction, getFirestore } from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";

export const NOTIFICATION_HISTORY = "notification_history";
const DAY_MS = 24 * 60 * 60 * 1000;

export const INBOX_RETENTION_DAYS = 90;
/** Rows one person may put in one other person's list per 24 hours. */
export const MAX_ROWS_PER_PAIR_PER_DAY = 20;
export const MAX_INBOX_TITLE = 200;
export const MAX_INBOX_BODY = 500;

export interface InboxRow {
  id: string;
  userId: string;
  /** Null when no person stands behind the notice, or their account is erased. */
  senderId: string | null;
  category: string;
  title: string;
  body: string;
  route: string;
  targetId: string;
  notificationType: string;
}

export function newInboxRowId(db: Firestore = getFirestore()): string {
  return db.collection(NOTIFICATION_HISTORY).doc().id;
}

/** False on a failed count: a missed limit is better than a lost notice. */
export async function pairIsOverDailyCap(
  senderId: string,
  userId: string,
  db: Firestore = getFirestore(),
  now: Date = new Date()
): Promise<boolean> {
  try {
    const snap = await db
      .collection(NOTIFICATION_HISTORY)
      .where("userId", "==", userId)
      .where("senderId", "==", senderId)
      .where("sentAt", ">", Timestamp.fromMillis(now.getTime() - DAY_MS))
      .count()
      .get();
    return snap.data().count >= MAX_ROWS_PER_PAIR_PER_DAY;
  } catch (err) {
    logger.error("[recipient-inbox] daily count failed; letting it through", { err });
    return false;
  }
}

/** The stored document, for a caller that writes it in its own transaction. */
export function inboxRowData(row: InboxRow, now: Date): Record<string, unknown> {
  return {
    userId: row.userId,
    senderId: row.senderId,
    notificationId: row.id,
    category: row.category,
    type: "immediate",
    data: {
      title: row.title.slice(0, MAX_INBOX_TITLE),
      body: row.body.slice(0, MAX_INBOX_BODY),
      route: row.route,
      targetId: row.targetId,
      notificationType: row.notificationType,
    },
    sentAt: Timestamp.fromDate(now),
    delivered: false,
    opened: false,
    expireAt: Timestamp.fromMillis(now.getTime() + INBOX_RETENTION_DAYS * DAY_MS),
  };
}

/**
 * Stages the row in [tx], so it exists exactly when what it tells of does.
 * `set` on an id the caller derives: a repeated run writes the same row again.
 */
export function stageInboxRow(
  db: Firestore,
  tx: Transaction,
  row: InboxRow,
  now: Date = new Date()
): void {
  tx.set(db.collection(NOTIFICATION_HISTORY).doc(row.id), inboxRowData(row, now));
}

/** Never throws: the push still goes when the row could not be saved. */
export async function writeInboxRow(
  row: InboxRow,
  db: Firestore = getFirestore(),
  now: Date = new Date()
): Promise<boolean> {
  try {
    await db.collection(NOTIFICATION_HISTORY).doc(row.id).set(inboxRowData(row, now));
    return true;
  } catch (err) {
    logger.error("[recipient-inbox] row not saved", {
      notificationType: row.notificationType,
      err,
    });
    return false;
  }
}

/** Removes what [senderId] put in [userId]'s list. Throws, so a trigger retries. */
export async function deleteRowsFromSender(
  db: Firestore,
  userId: string,
  senderId: string
): Promise<number> {
  const page = 400;
  let deleted = 0;
  for (;;) {
    const snap = await db
      .collection(NOTIFICATION_HISTORY)
      .where("userId", "==", userId)
      .where("senderId", "==", senderId)
      .limit(page)
      .get();
    if (snap.empty) return deleted;
    const batch = db.batch();
    snap.docs.forEach((doc) => batch.delete(doc.ref));
    await batch.commit();
    deleted += snap.size;
    if (snap.size < page) return deleted;
  }
}
