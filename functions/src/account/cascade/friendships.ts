import { FieldValue, Firestore } from "firebase-admin/firestore";
import { stageCascadeAuditEntry } from "../../cleanup/cascade-audit-log";
import { Collections } from "../../shared/collections";
import { isValidDocId } from "../../shared/valid-doc-id";
import { runLegs } from "./core";

/** Each friend costs two reads and up to five writes. */
const FRIENDS_PER_TRANSACTION = 90;

export interface FriendshipErasure {
  friendsRemoved: number;
  friendCountsUpdated: number;
  /** False when a chunk failed; its rows stand on both sides for a rerun. */
  complete: boolean;
}

/**
 * Everyone whose friend list may hold [uid]: their own list, and the other
 * person on each of their requests, since a friend who was removed on one side
 * only is not in the list. A friend row stores no uid besides its document id,
 * so it cannot be queried for: a one-sided row with no request left is not
 * found.
 *
 * Read before anything is deleted; the probe asks the same list afterwards.
 */
export async function collectFriendIds(
  db: Firestore,
  uid: string,
): Promise<string[]> {
  const requests = db.collection(Collections.socialRequests);
  const [own, sent, received] = await Promise.all([
    db.collection(Collections.users).doc(uid).collection("friends").get(),
    requests.where("fromUserId", "==", uid).get(),
    requests.where("toUserId", "==", uid).get(),
  ]);
  const ids = new Set<string>(own.docs.map((d) => d.id));
  for (const doc of sent.docs) ids.add(doc.data().toUserId);
  for (const doc of received.docs) ids.add(doc.data().fromUserId);
  ids.delete(uid);
  return [...ids].filter(isValidDocId);
}

/**
 * Takes [uid] out of each friend's list and lowers that friend's public
 * `friendsCount`, with the audit rows, and deletes the user's own row, all in
 * one transaction per chunk. The friend's row is what says "not done yet", so
 * the account deletion and `onUserDeleted` can both run this, also at once,
 * and a count is lowered once (BUT-1506).
 *
 * Runs only after `eraseSeatedBy`: the child check reads these rows to decide
 * whether a child may stay in a group chat.
 *
 * A friend without a public profile gets no count write: `update` would fail
 * the whole chunk (BUT-1582), and a merging `set` would bring the profile back.
 */
export async function eraseFriendships(
  db: Firestore,
  uid: string,
  friendIds: readonly string[],
): Promise<FriendshipErasure> {
  const users = db.collection(Collections.users);
  const profiles = db.collection("public_profiles");
  let friendsRemoved = 0;
  let friendCountsUpdated = 0;

  const chunks: string[][] = [];
  for (let i = 0; i < friendIds.length; i += FRIENDS_PER_TRANSACTION) {
    chunks.push(friendIds.slice(i, i + FRIENDS_PER_TRANSACTION));
  }

  const complete = await runLegs(
    "friendships",
    uid,
    chunks.map((chunk) => async () => {
      const done = await db.runTransaction(async (tx) => {
        const snaps = await tx.getAll(
          ...chunk.map((id) => users.doc(id).collection("friends").doc(uid)),
          ...chunk.map((id) => profiles.doc(id)),
        );
        let removed = 0;
        let counted = 0;
        chunk.forEach((friendId, i) => {
          tx.delete(users.doc(uid).collection("friends").doc(friendId));
          const theirRow = snaps[i];
          if (!theirRow.exists) return;
          tx.delete(theirRow.ref);
          stageCascadeAuditEntry(db, tx, {
            subjectUserId: uid,
            targetUid: friendId,
            operation: "cascade_delete",
            resourceType: "friends",
            resourceId: friendId,
            extra: { sourceCollection: `users/${friendId}/friends/${uid}` },
          });
          removed++;
          const profile = snaps[chunk.length + i];
          if (!profile.exists) return;
          tx.update(profile.ref, { friendsCount: FieldValue.increment(-1) });
          stageCascadeAuditEntry(db, tx, {
            subjectUserId: uid,
            targetUid: friendId,
            operation: "cascade_delete",
            resourceType: "public_profiles",
            resourceId: friendId,
            extra: { field: "friendsCount", op: "decrement" },
          });
          counted++;
        });
        return { removed, counted };
      });
      friendsRemoved += done.removed;
      friendCountsUpdated += done.counted;
    }),
  );
  return { friendsRemoved, friendCountsUpdated, complete };
}
