/**
 * Hushållet (villkor 13, Malin 2026-12-07): when the owner of a household
 * group erases their account, the household lives on. The adult who has been
 * a member longest takes the group over, and the group's chat and the
 * household's weeks go with it. With nobody to take over, the household is
 * kept without its group.
 *
 * Runs before tier 1, for each household the erased user created and linked
 * to their own group:
 *  1. Choose the new owner; every check is read first
 *     (`group-handover-candidates.ts`).
 *  2. Take the erased user out of the group's chat, and hand the children
 *     they seated there to the new owner where the new owner is the child's
 *     friend.
 *  3. Erase their traces in the household (`scrubErasedUidFromHousehold`),
 *     every write attempted and any failure thrown.
 *  4. Hand the group over with `handOverGroupWithDeps`, writing no system
 *     message. That moves the group, re-points the chat and the household and
 *     takes the erased user out of the household with their allergen share.
 *
 * In this order, `onHouseholdGroupWritten` on the new path finds nobody to
 * remove, and tier 1's `family_data` finds the uid in no household.
 *
 * Anything that stops 1-4 unlinks the household instead, in one transaction:
 * no group link, no chat link on either side, `createdBy` by the successor
 * rule (`household-successor.ts`), admin only for an adult. The erased user
 * stays in `memberUserIds`, so `deleteFamilyData` in tier 1 erases them as
 * from any household. The unlink runs whatever failed, so tier 2's delete of
 * the group never meets a household still linked to the erased owner.
 */

import { logger } from "firebase-functions/logger";
import {
  DocumentData,
  FieldValue,
  Firestore,
  QueryDocumentSnapshot,
  Timestamp,
} from "firebase-admin/firestore";
import { Collections } from "../../shared/collections";
import { isValidDocId } from "../../shared/valid-doc-id";
import { memberIdsOf, membersOf } from "../../family/group-household";
import {
  linkConversationSide,
  linkHouseholdSide,
  planHouseholdChatLink,
  stageHouseholdChatLink,
} from "../../family/household-chat-link";
import { stageMemberRemoval } from "../../groups/chat-group-writes";
import { handOverGroupWithDeps } from "../../groups/hand-over-group";
import { logLegFailure } from "./core";
import { scrubErasedUidFromHousehold } from "./family";
import { chooseNewOwner } from "./group-handover-candidates";
import {
  AuthLookup,
  NO_HOUSEHOLD_OWNER,
  Successor,
  byTenure,
  householdSuccessor,
  readAuthFacts,
} from "./household-successor";

/** At most this many households are handled per run. */
export const MAX_OWNED_GROUP_HOUSEHOLDS = 20;

export interface GroupHandoverDeps {
  auth: AuthLookup;
  /** The handover core; replaced in tests. */
  handOver?: typeof handOverGroupWithDeps;
}

function stringList(value: unknown): string[] {
  return Array.isArray(value)
    ? value.filter((v): v is string => typeof v === "string")
    : [];
}

/** Created by [uid] and linked to [uid]'s own group. */
function isErasedOwnersLink(
  data: DocumentData | undefined,
  uid: string,
): boolean {
  return data?.createdBy === uid && data?.sourceGroupOwnerId === uid;
}

/**
 * The step. False when a household's cleanup or unlink failed; a refused or
 * failed handover that was unlinked instead is not a failure of the erasure.
 */
export async function handOverErasedOwnersHouseholdGroups(
  db: Firestore,
  uid: string,
  deps: GroupHandoverDeps,
): Promise<boolean> {
  const owned = await db.collection(Collections.households)
    .where("createdBy", "==", uid)
    .where("sourceGroupOwnerId", "==", uid)
    .limit(MAX_OWNED_GROUP_HOUSEHOLDS + 1)
    .get();
  // Over the cap the first ones are still handed over or unlinked, and the
  // step fails.
  const overCap = owned.size > MAX_OWNED_GROUP_HOUSEHOLDS;
  if (overCap) {
    logger.error(
      "[deletion-cascade] implausible owned group-household count",
      { uid_prefix: uid.slice(0, 6), households: owned.size },
    );
  }
  let ok = !overCap;
  for (const household of owned.docs.slice(0, MAX_OWNED_GROUP_HOUSEHOLDS)) {
    if (!(await handOverOne(db, uid, household, deps))) ok = false;
  }
  return ok;
}

async function handOverOne(
  db: Firestore,
  uid: string,
  household: QueryDocumentSnapshot,
  deps: GroupHandoverDeps,
): Promise<boolean> {
  const data = household.data();
  // A sole member's household is torn down by `deleteFamilyData`.
  if (!memberIdsOf(data).some((id) => id !== uid)) return true;

  let choice;
  try {
    choice = await chooseNewOwner(db, deps.auth, uid, data);
  } catch (err) {
    logLegFailure("household_group_handover choose", uid, err);
    return unlinkHousehold(db, deps.auth, uid, household.id, null);
  }
  if (choice.newOwner === null) {
    logger.info("[deletion-cascade] household group not handed over", {
      uid_prefix: uid.slice(0, 6),
      refusal: choice.refusal,
    });
    return unlinkHousehold(db, deps.auth, uid, household.id, null);
  }

  const { newOwner, groupId, chats } = choice;
  // From here on the diner profiles may already name [newOwner], so an
  // unlink makes them `createdBy` too.
  const successor: Successor = { uid: newOwner, adult: true };
  try {
    await removeErasedFromGroupChats(db, uid, newOwner, chats);
    await scrubErasedUidFromHousehold(db, household.id, uid,
      async () => newOwner);
  } catch (err) {
    logLegFailure("household_group_handover cleanup", uid, err);
    await unlinkHousehold(db, deps.auth, uid, household.id, successor);
    await settleChatAfterFailedHandover(db, uid, chats, data, successor.uid);
    return false;
  }

  const handOver = deps.handOver ?? handOverGroupWithDeps;
  try {
    await handOver(
      db,
      uid,
      { groupId, newOwnerId: newOwner },
      {
        isAgeCompliant: async (id) =>
          (await readAuthFacts(deps.auth, id)).ageCompliant,
      },
      { writeSystemMessage: false },
    );
    return true;
  } catch (err) {
    logLegFailure("household_group_handover handover", uid, err);
    const unlinked =
      await unlinkHousehold(db, deps.auth, uid, household.id, successor);
    await settleChatAfterFailedHandover(db, uid, chats, data, successor.uid);
    return unlinked;
  }
}

/**
 * After a handover that did not happen, the erased owner may already be out
 * of the chat, and then tier 1's `chat_groups` leg, which finds chats by
 * `memberIds`, no longer reaches it. A chat they alone administered gets an
 * admin: the household's new `createdBy` when they are in the chat, else the
 * chat member who has been in the household longest (`byTenure`). A
 * `createdBy` naming them moves to an admin. A failure is logged and the
 * step still reports what the erasure did.
 */
export async function settleChatAfterFailedHandover(
  db: Firestore,
  uid: string,
  chats: QueryDocumentSnapshot[],
  household: DocumentData | undefined,
  createdBy: string,
): Promise<void> {
  for (const chat of chats) {
    try {
      await db.runTransaction(async (tx) => {
        const fresh = await tx.get(chat.ref);
        const data = fresh.data();
        if (!fresh.exists) return;
        const members = stringList(data?.memberIds);
        if (members.includes(uid) || members.length === 0) return;
        let admins = stringList(data?.adminIds).filter((a) => members.includes(a));
        const update: Record<string, unknown> = {};
        if (admins.length === 0) {
          admins = [members.includes(createdBy) ?
            createdBy :
            byTenure(household, members)[0]];
          update.adminIds = admins;
        }
        if (data?.createdBy === uid) update.createdBy = admins[0];
        if (Object.keys(update).length > 0) tx.update(chat.ref, update);
      });
    } catch (err) {
      logLegFailure("household_group_handover chat settle", uid, err);
    }
  }
}

/**
 * Takes [uid] out of each chat of the group through the one membership
 * writer, and moves `memberAddedBy` of every minor [uid] seated to
 * [newOwner] when [newOwner] is that minor's friend, the question
 * `enforceGroupMinorMembership` asks. Other seats are left to `eraseSeatedBy`,
 * which finds the chat through `seatedByUserIds`.
 * Re-running finds nothing left to write.
 */
export async function removeErasedFromGroupChats(
  db: Firestore,
  uid: string,
  newOwner: string,
  chats: QueryDocumentSnapshot[],
): Promise<void> {
  const removedAt = Timestamp.now();
  for (const chat of chats) {
    await db.runTransaction(async (tx) => {
      const fresh = await tx.get(chat.ref);
      if (!fresh.exists) return;
      const data = fresh.data() ?? {};
      const conversationId = data.conversationId;
      if (!isValidDocId(conversationId)) {
        throw new Error("household group chat has no conversationId");
      }
      const members = stringList(data.memberIds);
      const addedBy = data.memberAddedBy && typeof data.memberAddedBy === "object"
        ? data.memberAddedBy as Record<string, unknown>
        : {};
      const seated = members.filter((m) => m !== uid && addedBy[m] === uid);
      const users = db.collection(Collections.users);
      const [profiles, friendships] = await Promise.all([
        Promise.all(seated.map((m) => tx.get(users.doc(m)))),
        Promise.all(seated.map((m) =>
          tx.get(users.doc(m).collection("friends").doc(newOwner)))),
      ]);
      const rewrite: Record<string, unknown> = {};
      seated.forEach((m, i) => {
        if (profiles[i].data()?.isMinor === true && friendships[i].exists) {
          rewrite[`memberAddedBy.${m}`] = newOwner;
        }
      });

      const departed = stringList(data.departedUserIds).includes(uid);
      if (members.includes(uid)) {
        stageMemberRemoval(tx, {
          db,
          groupId: chat.id,
          conversationId,
          uid,
          removedAt,
        });
      }
      if (seated.length > 0 || departed) {
        tx.update(chat.ref, {
          ...rewrite,
          ...(seated.length > 0
            ? { seatedByUserIds: FieldValue.arrayUnion(uid, newOwner) }
            : {}),
          ...(departed ? { departedUserIds: FieldValue.arrayRemove(uid) } : {}),
        });
      }
    });
  }
}

/**
 * Drops the group link and the chat link of [householdId] in one transaction,
 * if it is still the erased owner's link. [preferred] is who `createdBy`
 * becomes when the diner profiles may already name them; otherwise the
 * successor rule decides. The unlink does not wait on Auth: when the rule
 * cannot be read, `createdBy` is left for `deleteFamilyData` to re-point,
 * nobody is made admin, and the result is false. True when the household
 * was left unlinked.
 */
export async function unlinkHousehold(
  db: Firestore,
  auth: AuthLookup,
  uid: string,
  householdId: string,
  preferred: Successor | null,
): Promise<boolean> {
  const ref = db.collection(Collections.households).doc(householdId);
  const nobody: Successor = { uid: NO_HOUSEHOLD_OWNER, adult: false };
  let complete = true;
  try {
    const before = (await ref.get()).data();
    if (!isErasedOwnersLink(before, uid)) return true;
    let candidate = preferred;
    if (candidate === null) {
      try {
        candidate = await householdSuccessor(db, auth, before, uid);
      } catch (err) {
        logLegFailure("household_group_handover successor", uid, err);
        complete = false;
      }
    }
    const chosen = candidate;

    await db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      const data = snap.data();
      if (!snap.exists || !isErasedOwnersLink(data, uid)) return;
      const memberIds = memberIdsOf(data);
      const successor = chosen === null ? null :
        chosen.uid !== uid && memberIds.includes(chosen.uid) ? chosen : nobody;
      const side = linkHouseholdSide(data, memberIds, false);
      const conversation = side.conversationId === null ? null :
        await tx.get(db.collection(Collections.conversations)
          .doc(side.conversationId));
      const plan = planHouseholdChatLink({
        householdId,
        household: side,
        chat: null,
        previous: conversation?.exists ?
          linkConversationSide(side.conversationId as string,
            conversation.data()) :
          null,
      });
      stageHouseholdChatLink(tx, db, householdId, plan,
        new Set(conversation?.exists ? [side.conversationId as string] : []),
        true);

      const admin = successor?.adult === true ? {
        members: membersOf(data).map((m) =>
          m.userId === successor.uid ? { ...m, permission: "admin" } : m),
        [`memberPermissions.${successor.uid}`]: "admin",
      } : {};
      tx.update(ref, {
        sourceGroupId: FieldValue.delete(),
        sourceGroupOwnerId: FieldValue.delete(),
        ...(successor === null ? {} : { createdBy: successor.uid }),
        ...admin,
      });
    });
    return complete;
  } catch (err) {
    logLegFailure("household_group_handover unlink", uid, err);
    return false;
  }
}
