import { DocumentReference, FieldValue, Firestore } from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import { ERASED_ADDER } from "../../groups/minor-membership-gate";
import { Collections } from "../../shared/collections";
import { isValidDocId } from "../../shared/valid-doc-id";
import { runLegs } from "./core";

/** Per query below; above it that query declines and the step fails. */
export const MAX_SEATED_GROUPS_PER_USER = 200;

/**
 * BUT-2605: takes [uid] out of `chat_groups.memberAddedBy`, where it says who
 * added a member. A value naming [uid] becomes `ERASED_ADDER` when that member
 * has them as a friend at that moment, so a child a friend added stays, and is
 * removed otherwise, which the child check reads as "nobody may vouch".
 *
 * Runs while the friend rows stand, before `eraseFriendships`. A run that
 * failed halfway is safe to repeat.
 *
 * `seatedByUserIds` can be queried and the map cannot. The other three fields
 * reach a group written before `seatedByUserIds` existed.
 */
export async function eraseSeatedBy(
  db: Firestore,
  uid: string,
): Promise<boolean> {
  const groups = db.collection(Collections.chatGroups);
  const refs = new Map<string, DocumentReference>();
  const found = await runLegs(
    "chat_group_seats find",
    uid,
    ([
      ["seatedByUserIds", "array-contains"],
      ["memberIds", "array-contains"],
      ["departedUserIds", "array-contains"],
      ["createdBy", "=="],
    ] as const).map(([field, op]) => async () => {
      const snap = await groups
        .where(field, op, uid)
        .limit(MAX_SEATED_GROUPS_PER_USER + 1)
        .get();
      if (snap.size > MAX_SEATED_GROUPS_PER_USER) {
        logger.error("[deletion-cascade] implausible seat count; declining", {
          uid_prefix: uid.slice(0, 6),
          field,
        });
        return false;
      }
      for (const doc of snap.docs) refs.set(doc.id, doc.ref);
      return true;
    }),
  );
  const rewritten = await runLegs(
    "chat_group_seats rewrite",
    uid,
    [...refs.values()].map((ref) => () => rewriteSeats(db, uid, ref)),
  );
  return found && rewritten;
}

async function rewriteSeats(
  db: Firestore,
  uid: string,
  ref: DocumentReference,
): Promise<void> {
  await db.runTransaction(async (tx) => {
    const data = (await tx.get(ref)).data();
    if (!data) return;
    const addedBy = (data.memberAddedBy ?? {}) as Record<string, unknown>;
    const seated = Object.keys(addedBy).filter(
      (m) => m !== uid && addedBy[m] === uid && isValidDocId(m),
    );
    const friendRows = await Promise.all(
      seated.map((m) =>
        tx.get(db.collection(Collections.users).doc(m)
          .collection("friends").doc(uid))),
    );
    const patch: Record<string, unknown> = {};
    seated.forEach((m, i) => {
      patch[`memberAddedBy.${m}`] = friendRows[i].exists
        ? ERASED_ADDER
        : FieldValue.delete();
    });
    if (
      Array.isArray(data.seatedByUserIds) &&
      data.seatedByUserIds.includes(uid)
    ) {
      patch.seatedByUserIds = FieldValue.arrayRemove(uid);
    }
    if (Object.keys(patch).length > 0) tx.update(ref, patch);
  });
}
