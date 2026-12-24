/**
 * Whom a recipe is sent to, when it is offered as an invitation or as a copy:
 * friends picked by name, and everyone reached through a social group.
 *
 * Callers tell the sender numbers for a group and never names, and one neutral
 * answer for a person picked by name.
 */

import { HttpsError } from "firebase-functions/v2/https";
import { DocumentSnapshot, Firestore } from "firebase-admin/firestore";
import { GroupRef, groupDocRef } from "../family/group-household";
import { MAX_INVITED_PER_RECIPE } from "../recipes/recipe-invitation-store";
import { Collections } from "../shared/collections";
import { isValidDocId } from "../shared/valid-doc-id";
import {
  ELIGIBILITY_READS,
  Eligibility,
  PEOPLE_PER_QUERY,
  acceptedGroupInvitations,
  eligibility,
  eligibilityRefs,
  groupMembers,
  isMinorAccount,
  proofHolder,
} from "./recipe-invitation-eligibility";

export const MAX_GROUPS_PER_CALL = 10;
export const MAX_MESSAGE_LENGTH = 500;
const PEOPLE_PER_READ = 50;

export interface RecipientsRequest {
  recipeId: string;
  userIds?: string[];
  /** Social groups, each named by the account it lies under. */
  groups?: GroupRef[];
  message?: string | null;
}

export interface SendInput {
  recipeId: string;
  userIds: string[];
  groups: GroupRef[];
  message: string | null;
}

function idList(value: unknown, max: number, name: string): string[] {
  const ids = Array.isArray(value) ? [...new Set(value)] : value == null ? [] : null;
  if (ids === null || !ids.every(isValidDocId) || ids.length > max) {
    throw new HttpsError("invalid-argument", `${name} is malformed.`);
  }
  return ids as string[];
}

/**
 * One entry per group id: the owner's own document counts a group's people by
 * its id alone, and `endRecipeInvitation` takes them back by it.
 */
function groupList(value: unknown): GroupRef[] {
  const groups = Array.isArray(value) ? value : value == null ? [] : null;
  const ok = groups !== null && groups.length <= MAX_GROUPS_PER_CALL &&
    groups.every((g) => isValidDocId(g?.ownerId) && isValidDocId(g?.groupId)) &&
    new Set(groups.map((g) => g.groupId)).size === groups.length;
  if (!ok) throw new HttpsError("invalid-argument", "groups is malformed.");
  return groups.map(({ ownerId, groupId }) => ({ ownerId, groupId }));
}

export function parseSendInput(data: RecipientsRequest | undefined): SendInput {
  const recipeId = data?.recipeId;
  if (!isValidDocId(recipeId)) {
    throw new HttpsError("invalid-argument", "recipeId is required.");
  }
  const userIds = idList(data?.userIds, MAX_INVITED_PER_RECIPE, "userIds");
  const groups = groupList(data?.groups);
  if (userIds.length + groups.length === 0) {
    throw new HttpsError("invalid-argument", "Nobody to send to.");
  }
  const raw: unknown = data?.message ?? null;
  if (raw !== null && typeof raw !== "string") {
    throw new HttpsError("invalid-argument", "message is malformed.");
  }
  const message = raw === null ? "" : raw.trim();
  if (message.length > MAX_MESSAGE_LENGTH) {
    throw new HttpsError("invalid-argument", "message is too long.");
  }
  return { recipeId, userIds, groups, message: message === "" ? null : message };
}

export interface SocialGroup {
  ref: GroupRef;
  name: string | null;
  members: string[];
}

/** Someone reached; `group` null when picked by name. */
export interface Candidate {
  userId: string;
  group: SocialGroup | null;
  friends: boolean;
}

export interface Reached {
  groups: SocialGroup[];
  candidates: Candidate[];
  /** The caller, when they picked themselves. */
  self: string[];
  /** People picked by name whom nothing may be sent to, for whatever reason. */
  refused: string[];
}

export async function whoIsReached(
  db: Firestore,
  callerUid: string,
  input: Pick<SendInput, "userIds" | "groups">,
): Promise<Reached> {
  const groups = await readGroups(db, callerUid, input.groups);
  const self = input.userIds.filter((id) => id === callerUid);
  const named = input.userIds.filter((id) => id !== callerUid);
  const inGroups = new Set(groups.flatMap((g) => g.members).filter((id) => id !== callerUid));
  const standing = await readEligibility(db, callerUid, [...new Set([...named, ...inGroups])]);
  const reached = await readReached(db, callerUid, groups, standing);
  const candidates: Candidate[] = [];
  const refused: string[] = [];
  for (const userId of named) {
    if (standing.get(userId)?.asFriend) candidates.push({ userId, group: null, friends: true });
    else refused.push(userId);
  }
  for (const userId of inGroups) {
    const s = standing.get(userId);
    // Only a name that was accepted leaves the group's number. One that was
    // refused must not move it, or the difference would say why.
    if (s?.asFriend && named.includes(userId)) continue;
    // The first group wins over the next.
    const group = groups.find((g) => reached.get(g)?.has(userId));
    if (group) candidates.push({ userId, group, friends: s?.friends === true });
  }
  return { groups, candidates, self, refused };
}

/** The caller must be in every group named; one answer for "no such group" and "not yours". */
async function readGroups(
  db: Firestore,
  callerUid: string,
  refs: GroupRef[],
): Promise<SocialGroup[]> {
  if (refs.length === 0) return [];
  const snaps = await db.getAll(...refs.map((ref) => groupDocRef(db, ref)));
  const groups = snaps.map((snap, i) => ({
    ref: refs[i], name: groupName(snap), members: groupMembers(snap),
  }));
  if (!groups.every((g) => g.members.includes(callerUid))) {
    throw new HttpsError("permission-denied", "Not allowed.");
  }
  return groups;
}

/**
 * Whom each group reaches: the caller's friends in it, those who accepted a
 * place in it, and its owner when the caller did.
 */
async function readReached(
  db: Firestore,
  callerUid: string,
  groups: SocialGroup[],
  standing: Map<string, Eligibility>,
): Promise<Map<SocialGroup, Set<string>>> {
  if (groups.length === 0) return new Map();
  const reached = new Map(groups.map((group) =>
    [group, new Set(group.members.filter((id) => standing.get(id)?.asFriend))]));
  if (isMinorAccount(await db.collection(Collections.users).doc(callerUid).get())) return reached;
  await Promise.all(groups.map(async (group) => {
    const strangers = group.members.filter((id) => {
      const s = standing.get(id);
      return s !== undefined && !s.friends && s.onGroupAlone;
    });
    const memberBehind = new Map(
      strangers.map((id) => [proofHolder(group.ref, callerUid, id), id]));
    const holders = [...memberBehind.keys()];
    for (let i = 0; i < holders.length; i += PEOPLE_PER_QUERY) {
      const accepted = await acceptedGroupInvitations(
        db, group.ref, holders.slice(i, i + PEOPLE_PER_QUERY),
      ).get();
      for (const row of accepted.docs) {
        const member = memberBehind.get(row.get("toUserId"));
        if (member) reached.get(group)?.add(member);
      }
    }
  }));
  return reached;
}

async function readEligibility(
  db: Firestore,
  callerUid: string,
  userIds: string[],
): Promise<Map<string, Eligibility>> {
  const result = new Map<string, Eligibility>();
  for (let i = 0; i < userIds.length; i += PEOPLE_PER_READ) {
    const chunk = userIds.slice(i, i + PEOPLE_PER_READ);
    const snaps = await db.getAll(...chunk.flatMap((uid) => eligibilityRefs(db, callerUid, uid)));
    chunk.forEach((uid, n) => {
      const at = n * ELIGIBILITY_READS;
      result.set(uid, eligibility(snaps.slice(at, at + ELIGIBILITY_READS)));
    });
  }
  return result;
}

function groupName(group: DocumentSnapshot): string | null {
  const name: unknown = group.get("name");
  return typeof name === "string" ? Array.from(name).slice(0, 100).join("") : null;
}
