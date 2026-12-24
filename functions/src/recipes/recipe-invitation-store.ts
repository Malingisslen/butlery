/**
 * Where a recipe invitation lives, shared by everything that sends, accepts,
 * follows and ends one.
 *
 * - `users/{invited}/invited_recipes/{owner}_{recipe}`: the reading copy. Its
 *   existence is the access.
 * - `recipe_invite_members/{owner}_{recipe}`: who holds one. Changed only in
 *   the transaction that changes the copy it answers for.
 * - `social_requests/{invitationId}`: the invitation itself, one fixed id per
 *   person and recipe, so a double tap cannot make two and a no is remembered.
 */

import { createHash } from "crypto";
import {
  CollectionReference,
  DocumentReference,
  DocumentSnapshot,
  FieldPath,
  FieldValue,
  Firestore,
  Timestamp,
} from "firebase-admin/firestore";
import { Collections } from "../shared/collections";
import type { Data } from "./invited-recipe-copy";

export const RECIPE_INVITATION = "recipeInvitation";

/** Seated and waiting together, per recipe. */
export const MAX_INVITED_PER_RECIPE = 50;

/** Copies one person can hold. */
export const MAX_INVITED_RECIPES_PER_PERSON = 100;

/** Mirrors `SocialRequest._expiryDuration` in the app. */
export const INVITATION_EXPIRY_MS = 7 * 24 * 60 * 60 * 1000;

export const DECLINE_MEMORY_MS = 30 * 24 * 60 * 60 * 1000;

/** A public display name as invitations store it, "?" when there is none. */
export function shownName(value: unknown): string {
  return typeof value === "string" && value.length > 0
    ? Array.from(value).slice(0, 100).join("")
    : "?";
}

export interface Seat {
  since: Timestamp;
  /** The social group the seat rests on, null when it rests on the friendship. */
  viaGroupId: string | null;
}

function digest(...parts: string[]): string {
  return createHash("sha256").update(parts.join("\n")).digest("hex").slice(0, 40);
}

export function seatDocId(ownerId: string, recipeId: string): string {
  return `${ownerId}_${recipeId}`;
}

export function invitationId(ownerId: string, recipeId: string, userId: string): string {
  return `ri_${digest(ownerId, recipeId, userId)}`;
}

/**
 * The id of the recipe a seat becomes. `since` is part of it: a person invited
 * a second time must not have the recipe they kept the first time overwritten.
 */
export function convertedRecipeId(
  ownerId: string,
  recipeId: string,
  userId: string,
  since: Timestamp,
): string {
  return `inv_${digest(ownerId, recipeId, userId, String(since.toMillis()))}`;
}

export interface InvitationRefs {
  recipe: DocumentReference;
  trash: DocumentReference;
  members: DocumentReference;
}

export function invitationRefs(db: Firestore, ownerId: string, recipeId: string): InvitationRefs {
  const owner = db.collection(Collections.users).doc(ownerId);
  return {
    recipe: owner.collection(Collections.recipes).doc(recipeId),
    trash: owner.collection("trash").doc(recipeId),
    members: db.collection(Collections.recipeInviteMembers).doc(seatDocId(ownerId, recipeId)),
  };
}

export function invitedCopies(db: Firestore, userId: string): CollectionReference {
  return db.collection(Collections.users).doc(userId).collection(Collections.invitedRecipes);
}

export function copyRef(
  db: Firestore,
  userId: string,
  ownerId: string,
  recipeId: string,
): DocumentReference {
  return invitedCopies(db, userId).doc(seatDocId(ownerId, recipeId));
}

export function friendRef(db: Firestore, uid: string, friendId: string): DocumentReference {
  return db.collection(Collections.users).doc(uid).collection("friends").doc(friendId);
}

export function blockRef(db: Firestore, blockerId: string, blockedId: string): DocumentReference {
  return db.collection(Collections.blocks).doc(`${blockerId}_${blockedId}`);
}

export function seatedIds(members: DocumentSnapshot): string[] {
  const ids = members.exists ? members.get("memberIds") : null;
  return Array.isArray(ids) ? ids.filter((v): v is string => typeof v === "string") : [];
}

/** The seat [userId] holds, or null when they hold none. */
export function readSeat(members: DocumentSnapshot, userId: string): Seat | null {
  if (!seatedIds(members).includes(userId)) return null;
  const seat = (members.data()?.seats as Data | undefined)?.[userId] as Data | undefined;
  return {
    since: seat?.since instanceof Timestamp ? seat.since : Timestamp.fromMillis(0),
    viaGroupId: typeof seat?.viaGroupId === "string" ? seat.viaGroupId : null,
  };
}

/** Whether a group invitation on [members] can still be answered. */
export function hasOpenGroupInvite(members: DocumentSnapshot, nowMs: number): boolean {
  const invites = members.data()?.groupInvites as Data | undefined;
  return Object.values(invites ?? {}).some((v) => {
    const expiresAt = (v as Data | null)?.expiresAt;
    return expiresAt instanceof Timestamp && expiresAt.toMillis() > nowMs;
  });
}

/** What the owner is shown of one group: how many, never who. */
export interface GroupNumber {
  count: number;
  /** When the number started from zero. */
  since: Timestamp;
}

/** The number of [groupId] while its invitation is open, otherwise null. */
export function openGroupNumber(
  members: DocumentSnapshot,
  groupId: string,
  nowMs: number,
): GroupNumber | null {
  const entry = (members.data()?.groupInvites as Record<string, Data> | undefined)?.[groupId];
  const { count, since, expiresAt } = entry ?? {};
  if (typeof count !== "number" || !(since instanceof Timestamp)) return null;
  return expiresAt instanceof Timestamp && expiresAt.toMillis() > nowMs ? { count, since } : null;
}

/**
 * The group whose number already holds the person [row] was sent to, or null.
 * A no keeps them in it: a number that dropped would tell the owner.
 */
export function countedInGroup(
  row: Data | undefined,
  members: DocumentSnapshot,
  nowMs: number,
): string | null {
  if (row?.type !== RECIPE_INVITATION || row.status === "accepted") return null;
  const { viaGroupId, sentAt } = row;
  if (typeof viaGroupId !== "string" || !(sentAt instanceof Timestamp)) return null;
  const number = openGroupNumber(members, viaGroupId, nowMs);
  return number !== null && sentAt.toMillis() >= number.since.toMillis() ? viaGroupId : null;
}

/**
 * The update that takes [people] off the number of [groupId]. The entry goes
 * when nobody is left in it.
 */
export function fewerInGroup(
  members: DocumentSnapshot,
  groupId: string,
  people = 1,
): [FieldPath, unknown] | null {
  const count = (members.data()?.groupInvites as Record<string, Data> | undefined)?.[groupId]?.count;
  if (typeof count !== "number") return null;
  return count > people
    ? [new FieldPath("groupInvites", groupId, "count"), count - people]
    : [new FieldPath("groupInvites", groupId), FieldValue.delete()];
}

/**
 * What a block leaves of a group's waiting invitation: enough to know that the
 * number already holds the person. It has neither `toUserId` nor `fromUserId`,
 * so neither of the two can read it.
 */
export function blockedTrace(row: Data): Data {
  const { type, recipeOwnerId, recipeId, viaGroupId, sentAt, expiresAt } = row;
  return { type, recipeOwnerId, recipeId, viaGroupId, sentAt, expiresAt, status: "expired" };
}

/** Whether [row] is a [blockedTrace] of an invitation that would still be open. */
export function isBlockedTrace(row: Data | undefined, nowMs: number): boolean {
  return (
    row?.type === RECIPE_INVITATION &&
    row.status === "expired" &&
    row.toUserId === undefined &&
    row.expiresAt instanceof Timestamp &&
    row.expiresAt.toMillis() > nowMs
  );
}

/** Whether a `social_requests` row can still be answered. */
export function isOpenInvitation(row: Data | undefined, nowMs: number): boolean {
  return (
    row?.type === RECIPE_INVITATION &&
    row.status === "pending" &&
    row.expiresAt instanceof Timestamp &&
    row.expiresAt.toMillis() > nowMs
  );
}
