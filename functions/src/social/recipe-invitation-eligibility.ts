/**
 * Who may be invited to a recipe. Asked when the invitation is sent and again,
 * on fresh reads, when it is accepted.
 *
 * A friend on both sides may always be invited. Someone who only shares a
 * group with the owner may too (Malin, 2026-12-22), unless they are a
 * minor. A block in either direction refuses both.
 */

import { DocumentReference, DocumentSnapshot, Firestore } from "firebase-admin/firestore";
import { blockRef, friendRef } from "../recipes/recipe-invitation-store";
import { Collections } from "../shared/collections";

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
  /** As a member of a group the owner is in. */
  viaGroup: boolean;
}

export function eligibility(snaps: DocumentSnapshot[]): Eligibility {
  const [ownerSide, userSide, blockedByOwner, blockedByUser, account] = snaps;
  const open = !blockedByOwner.exists && !blockedByUser.exists && account.exists;
  const friends = ownerSide.exists && userSide.exists;
  const isMinor = account.get("isMinor") === true;
  return {
    friends,
    isMinor,
    asFriend: open && friends,
    viaGroup: open && (friends || !isMinor),
  };
}

export function groupMembers(group: DocumentSnapshot): string[] {
  const ids = group.exists ? group.get("memberIds") : null;
  return Array.isArray(ids) ? ids.filter((v): v is string => typeof v === "string") : [];
}
