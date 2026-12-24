/**
 * Spends the accepted invitations of people who are no longer in a social
 * group (`users/{owner}/friend_categories/{group}`).
 *
 * An accepted `groupInvitation` is what shows that a person agreed to be in
 * the group, since the list itself is the owner's to write. It counts until
 * the person leaves or is taken off: put back by the owner alone, they have
 * agreed to nothing. `recipe-invitation-eligibility.ts` reads it.
 *
 * A handover deletes the group from one account and creates it under another.
 * Only its old owner leaves by that.
 *
 * Called by `onHouseholdGroupWritten`, whose runs may repeat or arrive late.
 * The time of the write decides which acceptances it ends, so one given after
 * it, for a new round in the group, stands.
 */

import { DocumentData, Firestore, Timestamp } from "firebase-admin/firestore";
import { GroupRef, groupDocRef } from "../family/group-household";
import { Collections } from "../shared/collections";
import { isValidDocId } from "../shared/valid-doc-id";

const ROWS_PER_BATCH = 400;

export interface GroupWrite {
  before: DocumentData | undefined;
  after: DocumentData | undefined;
  /** When the document this write changed or deleted was made. */
  createdAtMs: number;
  writtenAtMs: number;
}

function listed(group: DocumentData | undefined): string[] {
  const ids: unknown = group?.friendUserIds;
  return Array.isArray(ids) ? [...new Set(ids)].filter(isValidDocId) : [];
}

async function departed(db: Firestore, ref: GroupRef, write: GroupWrite): Promise<string[]> {
  const before = listed(write.before);
  if (write.after !== undefined) {
    const now = new Set(listed(write.after));
    return before.filter((id) => !now.has(id));
  }
  if (before.length === 0) return [];
  const movedAt: unknown = (
    await db.collection(Collections.groupMoves).doc(ref.groupId).get()
  ).get("movedAt");
  // The mark stays after a handover, so it speaks of this delete only when it
  // is younger than the document.
  const handedOver = movedAt instanceof Timestamp && movedAt.toMillis() >= write.createdAtMs;
  return handedOver ? [ref.ownerId] : before;
}

/** Returns how many were spent. Reads nothing for a write nobody left by. */
export async function spendGroupInvitations(
  db: Firestore,
  ref: GroupRef,
  write: GroupWrite,
): Promise<number> {
  const gone = new Set<unknown>(await departed(db, ref, write));
  if (gone.size === 0) return 0;
  // Whoever sent it: a group handed back would otherwise find the
  // acceptance of someone who left under the owner in between.
  // Equality filters only, so the automatic single-field indexes serve it.
  const accepted = await db
    .collection(Collections.socialRequests)
    .where("type", "==", "groupInvitation")
    .where("groupId", "==", ref.groupId)
    .where("status", "==", "accepted")
    .get();
  const rows = accepted.docs.filter((row) => {
    const at: unknown = row.get("respondedAt");
    return gone.has(row.get("toUserId")) &&
      (!(at instanceof Timestamp) || at.toMillis() <= write.writtenAtMs);
  });
  const otherGroups = await sendersWithTheirOwn(db, ref, rows.map((r) => r.get("fromUserId")));
  const ending = rows.filter((row) => !otherGroups.has(row.get("fromUserId")));
  let spent = 0;
  for (let i = 0; i < ending.length; i += ROWS_PER_BATCH) {
    const batch = db.batch();
    for (const row of ending.slice(i, i + ROWS_PER_BATCH)) {
      // Refused if the row changed since it was read; the trigger then retries.
      batch.update(
        row.ref,
        { status: "expired", expiredAt: Timestamp.now() },
        { lastUpdateTime: row.updateTime },
      );
      spent++;
    }
    await batch.commit();
  }
  return spent;
}

/**
 * Senders who hold a group of the same id themselves. A group id is chosen by
 * a client, so that is another group, and leaving this one says nothing of it.
 */
async function sendersWithTheirOwn(
  db: Firestore,
  ref: GroupRef,
  senders: unknown[],
): Promise<Set<unknown>> {
  const others = [...new Set(senders)].filter(isValidDocId).filter((id) => id !== ref.ownerId);
  if (others.length === 0) return new Set();
  const snaps = await db.getAll(
    ...others.map((ownerId) => groupDocRef(db, { ownerId, groupId: ref.groupId })),
  );
  return new Set(others.filter((_, i) => snaps[i].exists));
}
