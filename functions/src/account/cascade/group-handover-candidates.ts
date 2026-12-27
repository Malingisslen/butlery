/**
 * Hushållet (villkor 13): who may take over a household group whose owner
 * erases their account, and whether the group may be handed over at all.
 * Everything is read here, before `group-handover.ts` writes anything, so the
 * diner profiles are moved only to the person who then becomes the owner.
 */

import {
  DocumentData,
  Firestore,
  QueryDocumentSnapshot,
} from "firebase-admin/firestore";
import { Collections } from "../../shared/collections";
import { isValidDocId } from "../../shared/valid-doc-id";
import { OPEN_REPORT_STATUSES, REPORTS } from "../../moderation/report-status";
import { MODERATION_THRESHOLD } from "../../moderation/threshold-alert";
import { groupDocRef, memberIdsOf } from "../../family/group-household";
import { USER_MODERATION } from "./moderation";
import {
  AuthLookup,
  byTenure,
  currentUtcYear,
  isAdultProfile,
  readAuthFacts,
} from "./household-successor";

/** At most this many members are checked as the new owner. */
export const MAX_HANDOVER_CANDIDATES = 5;

/**
 * The report count at which a person is flagged for review.
 */
export const HANDOVER_MODERATION_THRESHOLD = MODERATION_THRESHOLD;

/**
 * Open message reports against the erased owner read to tell whether one is
 * in the household's chat. Above it the group is not handed over.
 */
export const MAX_OPEN_MESSAGE_REPORTS = 50;

export type HandoverRefusal =
  | "no-group-link"
  | "group-gone"
  | "not-household"
  | "default-group"
  | "owner-mismatch"
  | "open-report"
  | "no-candidate";

export type HandoverChoice =
  | {
      newOwner: string;
      groupId: string;
      chats: QueryDocumentSnapshot[];
    }
  | { newOwner: null; refusal: HandoverRefusal };

function stringList(value: unknown): string[] {
  return Array.isArray(value)
    ? value.filter((v): v is string => typeof v === "string")
    : [];
}

function refuse(refusal: HandoverRefusal): HandoverChoice {
  return { newOwner: null, refusal };
}

/** The chats `ensureCategoryChat` made for [groupId] of [ownerId]. */
export async function groupChats(
  db: Firestore,
  ownerId: string,
  groupId: string,
): Promise<QueryDocumentSnapshot[]> {
  return (await db.collection(Collections.chatGroups)
    .where("sourceCategoryId", "==", groupId)
    .where("sourceCategoryOwnerId", "==", ownerId)
    .get()).docs;
}

/**
 * An open report on the group, or on a message [ownerId] wrote in one of
 * [conversationIds]. A message report whose message cannot be read counts as
 * one in the chat, as does more than `MAX_OPEN_MESSAGE_REPORTS`: a handover
 * must not move a group out from under a case it could not rule out.
 */
export async function hasOpenReportOnGroupOrChat(
  db: Firestore,
  ownerId: string,
  groupId: string,
  conversationIds: string[],
): Promise<boolean> {
  const open = [...OPEN_REPORT_STATUSES];
  const onGroup = await db.collection(REPORTS)
    .where("contentType", "==", "group")
    .where("contentId", "==", groupId)
    .where("contentOwnerId", "==", ownerId)
    .where("status", "in", open)
    .limit(1)
    .get();
  if (!onGroup.empty) return true;
  if (conversationIds.length === 0) return false;

  const onMessages = await db.collection(REPORTS)
    .where("contentType", "==", "message")
    .where("contentOwnerId", "==", ownerId)
    .where("status", "in", open)
    .limit(MAX_OPEN_MESSAGE_REPORTS + 1)
    .get();
  if (onMessages.size > MAX_OPEN_MESSAGE_REPORTS) return true;
  const messageIds = onMessages.docs.map((report) => report.get("contentId"));
  if (!messageIds.every(isValidDocId)) return true;
  if (messageIds.length === 0) return false;
  const messages = await db.getAll(...messageIds.map((id) =>
    db.collection(Collections.messages).doc(id)));
  return messages.some((message) => !message.exists ||
    conversationIds.includes(message.data()?.conversationId));
}

/**
 * Whether [candidate] may become the owner of [groupId]: an adult whose
 * account is active and not itself being deleted, not hidden, not flagged by
 * moderation or under an open report, with no block either way with
 * [others], and with no group of their own under the same id.
 */
export async function isEligibleNewOwner(
  db: Firestore,
  auth: AuthLookup,
  candidate: string,
  groupId: string,
  others: string[],
  currentYear: number = currentUtcYear(),
): Promise<boolean> {
  const users = db.collection(Collections.users);
  const [facts, user, pendingDeletion, profile, moderation, idTaken, reports] =
    await Promise.all([
      readAuthFacts(auth, candidate),
      users.doc(candidate).get(),
      db.collection(Collections.accountDeletionRequests).doc(candidate).get(),
      db.collection(Collections.publicProfiles).doc(candidate).get(),
      db.collection(USER_MODERATION).doc(candidate).get(),
      groupDocRef(db, { ownerId: candidate, groupId }).get(),
      db.collection(REPORTS)
        .where("contentOwnerId", "==", candidate)
        .where("status", "in", [...OPEN_REPORT_STATUSES])
        .limit(1)
        .get(),
    ]);
  if (!facts.exists || facts.disabled || !facts.ageCompliant) return false;
  if (!isAdultProfile(user.data(), currentYear)) return false;
  if (pendingDeletion.exists) return false;
  const shown = profile.data();
  if (shown?.isHidden === true || shown?.hiddenAt != null) {
    return false;
  }
  const totalReports = moderation.data()?.totalReports;
  if (typeof totalReports === "number" &&
      totalReports >= HANDOVER_MODERATION_THRESHOLD) {
    return false;
  }
  if (idTaken.exists) return false;
  if (!reports.empty) return false;

  const blocks = db.collection(Collections.blocks);
  const blockSnaps = await Promise.all(others.flatMap((other) => [
    blocks.doc(`${candidate}_${other}`).get(),
    blocks.doc(`${other}_${candidate}`).get(),
  ]));
  return blockSnaps.every((snap) => !snap.exists);
}

/**
 * The member who takes over the group [household] is linked to, or why
 * nobody does. Candidates are in the group, the household and every chat of
 * the group, longest household membership first; at most
 * `MAX_HANDOVER_CANDIDATES` are checked.
 */
export async function chooseNewOwner(
  db: Firestore,
  auth: AuthLookup,
  erasedUid: string,
  household: DocumentData | undefined,
): Promise<HandoverChoice> {
  const groupId = household?.sourceGroupId;
  if (!isValidDocId(groupId)) return refuse("no-group-link");
  const groupSnap = await groupDocRef(db, { ownerId: erasedUid, groupId }).get();
  const group = groupSnap.data();
  if (!groupSnap.exists) return refuse("group-gone");
  if (group?.isHousehold !== true) return refuse("not-household");
  if (group?.isDefault === true) return refuse("default-group");
  if (group?.ownerId !== erasedUid) return refuse("owner-mismatch");

  const chats = await groupChats(db, erasedUid, groupId);
  const conversationIds = chats
    .map((c) => c.get("conversationId"))
    .filter(isValidDocId);
  if (await hasOpenReportOnGroupOrChat(db, erasedUid, groupId, conversationIds)) {
    return refuse("open-report");
  }

  const inGroup = stringList(group?.friendUserIds);
  const householdIds = memberIdsOf(household);
  const pool = householdIds.filter((id) =>
    id !== erasedUid &&
    inGroup.includes(id) &&
    chats.every((c) => stringList(c.get("memberIds")).includes(id)));
  const others = householdIds.filter((id) => id !== erasedUid);
  const year = currentUtcYear();
  for (const candidate of byTenure(household, pool)
    .slice(0, MAX_HANDOVER_CANDIDATES)) {
    const rest = others.filter((id) => id !== candidate);
    if (await isEligibleNewOwner(db, auth, candidate, groupId, rest, year)) {
      return { newOwner: candidate, groupId, chats };
    }
  }
  return refuse("no-candidate");
}
