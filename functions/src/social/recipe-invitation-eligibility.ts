/**
 * Who may be invited to a recipe. Asked when the invitation is sent and again,
 * on fresh reads, when it is accepted.
 *
 * A friend on both sides may always be invited. Someone who only shares a
 * group with the owner may too (Malin, 2026-12-22), unless they are a
 * minor or the owner is (Malin, 2026-12-23). A block in either direction
 * refuses both.
 *
 * The group's owner writes its member list alone, so the list says who might
 * be reached and never that somebody agreed to be in the group. For a person
 * who is not a friend, that takes a group invitation they accepted, sent by
 * the group's present owner. That owner has none to their own group and is
 * reached on the sender's.
 */

import { DocumentReference, DocumentSnapshot, Firestore, Query } from "firebase-admin/firestore";
import { GroupRef } from "../family/group-household";
import { blockRef, friendRef } from "../recipes/recipe-invitation-store";
import { Collections } from "../shared/collections";
import { isValidDocId } from "../shared/valid-doc-id";

/** The documents [eligibility] reads, in the order it reads them. */
export function eligibilityRefs(
  db: Firestore,
  ownerId: string,
  userId: string,
): DocumentReference[] {
  return [
    friendRef(db, ownerId, userId),
    friendRef(db, userId, ownerId),
    blockRef(db, ownerId, userId),
    blockRef(db, userId, ownerId),
    db.collection(Collections.users).doc(userId),
  ];
}

export const ELIGIBILITY_READS = 5;

export interface Eligibility {
  friends: boolean;
  isMinor: boolean;
  /** As someone picked by name. */
  asFriend: boolean;
  /**
   * Through a group alone, given an accepted invitation to it
   * ([acceptedGroupInvitations]) and an owner who is not a minor.
   */
  onGroupAlone: boolean;
}

export function eligibility(snaps: DocumentSnapshot[]): Eligibility {
  const [ownerSide, userSide, blockedByOwner, blockedByUser, account] = snaps;
  const open = !blockedByOwner.exists && !blockedByUser.exists && account.exists;
  const friends = ownerSide.exists && userSide.exists;
  const isMinor = isMinorAccount(account);
  return {
    friends,
    isMinor,
    asFriend: open && friends,
    onGroupAlone: open && !isMinor,
  };
}

/** The cap `firestore.rules` and `acceptGroupInvitation` hold a group to. */
const MAX_GROUP_MEMBERS = 200;

/**
 * The members of a social group (`users/{owner}/friend_categories/{group}`),
 * its owner first. Nobody when there is no such group, or when the list is
 * longer than the app can make it: its owner's own writes are not capped.
 */
export function groupMembers(group: DocumentSnapshot): string[] {
  const listed: unknown = group.exists ? group.get("friendUserIds") : null;
  if (!Array.isArray(listed)) return [];
  const ownerId = group.ref.parent.parent?.id;
  const members = [...new Set([ownerId, ...listed])].filter(isValidDocId);
  return members.length > MAX_GROUP_MEMBERS + 1 ? [] : members;
}

/** Most values Firestore takes in one `in` filter. */
export const PEOPLE_PER_QUERY = 30;

/**
 * Whose accepted invitation lets [senderId] reach [memberId] through [group].
 * For the group's owner it is the sender's own: the owner sent it, so they
 * agreed to share the group with the sender.
 */
export function proofHolder(group: GroupRef, senderId: string, memberId: string): string {
  return memberId === group.ownerId ? senderId : memberId;
}

/**
 * The accepted invitations to [group], from its present owner, of [userIds] (at
 * most [PEOPLE_PER_QUERY]). Only the invited person can turn a row `accepted`,
 * and `spendGroupInvitations` turns it back when they are no longer in the
 * group.
 */
export function acceptedGroupInvitations(
  db: Firestore,
  group: GroupRef,
  userIds: string[],
): Query {
  // Equality filters only, so the automatic single-field indexes serve it.
  return db
    .collection(Collections.socialRequests)
    .where("type", "==", "groupInvitation")
    .where("groupId", "==", group.groupId)
    .where("fromUserId", "==", group.ownerId)
    .where("status", "==", "accepted")
    .where("toUserId", "in", userIds);
}

export function isMinorAccount(account: DocumentSnapshot): boolean {
  return account.get("isMinor") === true;
}
