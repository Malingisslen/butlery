/**
 * Invites people to a recipe of the caller's own: friends picked by name, and
 * everyone in a social group the caller is in (`friend_categories`, the groups
 * the app shows; a group chat is not one).
 *
 * The invitation is a `social_requests` row of type `recipeInvitation`, which
 * clients cannot create. Nothing on the recipe changes. Access starts when the
 * invited person accepts (`acceptRecipeInvitation`), which checks everything
 * here again.
 *
 * What the caller learns is kept narrow. A person picked by name who cannot be
 * invited is `unavailable`, whatever the reason. For a group the answer is a
 * number and never who, and a group's rows carry no `fromUserId`, the field
 * that lets a sender read a row: comparing the rows with the member list would
 * show who was left out, and so who is a minor, has blocked the caller or has
 * said no.
 *
 * A minor's group invitation reaches only those the minor is friends with.
 *
 * Region: inherits europe-west1 via `setGlobalOptions` in index.ts.
 */

import { onCall, HttpsError } from "firebase-functions/v2/https";
import { logger } from "firebase-functions/logger";
import {
  DocumentSnapshot,
  FieldPath,
  Firestore,
  Timestamp,
  getFirestore,
} from "firebase-admin/firestore";
import { enforceRateLimit } from "../middleware/rate_limiter";
import { pairIsOverDailyCap, writeInboxRow } from "../notifications/recipient-inbox";
import {
  NoticePush,
  buildInvitationNotice,
  noticeLocale,
  ownerDisplayName,
  pushInvitationNotice,
} from "../recipes/invitation-notices";
import { Data, buildInvitedCore } from "../recipes/invited-recipe-copy";
import {
  DECLINE_MEMORY_MS,
  INVITATION_EXPIRY_MS,
  MAX_INVITED_PER_RECIPE,
  RECIPE_INVITATION,
  invitationId,
  invitationRefs,
  isOpenInvitation,
  seatedIds,
} from "../recipes/recipe-invitation-store";
import { assertAccountMatured, assertAgeCompliant } from "../shared/caller-eligibility";
import { GroupRef, groupDocRef } from "../family/group-household";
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
import { recipeInvitationsOn } from "./recipe-invitation-switch";

export const MAX_GROUPS_PER_CALL = 10;
export const MAX_MESSAGE_LENGTH = 500;
const MAX_TITLE = 200;
const PEOPLE_PER_READ = 50;
const NOTICES_AT_ONCE = 10;

export type RecipeSkipReason =
  | "self"
  | "already_member"
  | "already_invited"
  | "full"
  | "unavailable";

export interface SendRecipeInvitationsRequest {
  recipeId: string;
  userIds?: string[];
  /** Social groups, each named by the account it lies under. */
  groups?: GroupRef[];
  message?: string | null;
}

export interface SendRecipeInvitationsResponse {
  /** People picked by name. */
  sent: { userId: string; invitationId: string }[];
  skipped: { userId: string; reason: RecipeSkipReason }[];
  /** Per group: how many were invited now, and how many did not fit. */
  groups: { groupId: string; sent: number; full: number }[];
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

export function parseSendInput(data: SendRecipeInvitationsRequest | undefined): SendInput {
  const recipeId = data?.recipeId;
  if (!isValidDocId(recipeId)) {
    throw new HttpsError("invalid-argument", "recipeId is required.");
  }
  const userIds = idList(data?.userIds, MAX_INVITED_PER_RECIPE, "userIds");
  const groups = groupList(data?.groups);
  if (userIds.length + groups.length === 0) {
    throw new HttpsError("invalid-argument", "Nobody to invite.");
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

export const sendRecipeInvitations = onCall<SendRecipeInvitationsRequest>(
  { enforceAppCheck: true },
  async (request): Promise<SendRecipeInvitationsResponse> => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Sign-in required.");
    }
    const input = parseSendInput(request.data);
    const db = getFirestore();
    assertAgeCompliant(request.auth);
    await assertAccountMatured(db, request.auth);
    await enforceRateLimit(request.auth.uid, "sendRecipeInvitations");
    return sendRecipeInvitationsWithDeps(db, request.auth.uid, input);
  },
);

interface SocialGroup {
  ref: GroupRef;
  name: string | null;
  members: string[];
}

/** Someone to invite; `group` null when picked by name. */
interface Candidate {
  userId: string;
  group: SocialGroup | null;
  friends: boolean;
}

/** Dependency-injected core, exposed for the emulator integration test. */
export async function sendRecipeInvitationsWithDeps(
  db: Firestore,
  callerUid: string,
  input: SendInput,
  push: NoticePush = pushInvitationNotice,
): Promise<SendRecipeInvitationsResponse> {
  if (!(await recipeInvitationsOn(db))) {
    throw new HttpsError("failed-precondition", "recipe-invitations-off");
  }
  const { recipeId } = input;
  const groups = await readGroups(db, callerUid, input.groups);
  const response: SendRecipeInvitationsResponse = {
    sent: [],
    skipped: [],
    groups: groups.map(({ ref }) => ({ groupId: ref.groupId, sent: 0, full: 0 })),
  };

  const named = input.userIds.filter((userId) => {
    if (userId !== callerUid) return true;
    response.skipped.push({ userId, reason: "self" });
    return false;
  });
  const inGroups = new Set(groups.flatMap((g) => g.members).filter((id) => id !== callerUid));
  const standing = await readEligibility(db, callerUid, [...new Set([...named, ...inGroups])]);
  const reached = await readReached(db, callerUid, groups, standing);
  const candidates: Candidate[] = [];
  for (const userId of named) {
    const s = standing.get(userId);
    if (s?.asFriend) candidates.push({ userId, group: null, friends: true });
    else response.skipped.push({ userId, reason: "unavailable" });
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

  const senderName = await ownerDisplayName(db, callerUid);
  const written = await writeInvitations(db, callerUid, senderName, input, candidates);

  for (const { candidate, outcome } of written.outcomes) {
    const { userId } = candidate;
    const group = response.groups.find((g) => g.groupId === candidate.group?.ref.groupId);
    if (group) {
      if (outcome === "sent") group.sent++;
      if (outcome === "full") group.full++;
    } else if (outcome === "sent") {
      response.sent.push({ userId, invitationId: invitationId(callerUid, recipeId, userId) });
    } else {
      response.skipped.push({ userId, reason: outcome });
    }
  }
  const sentTo = written.outcomes.filter((o) => o.outcome === "sent").map((o) => o.candidate.userId);
  await tellInvited(db, callerUid, senderName, recipeId, written.title, written.sentAt, sentTo, push);

  logger.info("[sendRecipeInvitations] done", {
    from_prefix: callerUid.slice(0, 6),
    recipeId,
    sent: sentTo.length,
    asked: candidates.length,
  });
  return response;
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

type WriteOutcome = "sent" | Exclude<RecipeSkipReason, "self">;

/**
 * Counts and writes in one transaction, so two calls at once cannot pass the
 * limit together or each invite the same person.
 */
async function writeInvitations(
  db: Firestore,
  callerUid: string,
  senderName: string,
  input: SendInput,
  candidates: Candidate[],
): Promise<{
  outcomes: { candidate: Candidate; outcome: WriteOutcome }[];
  title: string;
  sentAt: Timestamp;
}> {
  const { recipeId } = input;
  const refs = invitationRefs(db, callerUid, recipeId);
  const requests = db.collection(Collections.socialRequests);
  return db.runTransaction(async (tx) => {
    const [recipe, members] = await tx.getAll(refs.recipe, refs.members);
    if (!recipe.exists) throw new HttpsError("permission-denied", "Not allowed.");
    const waiting = await tx.get(
      requests
        .where("recipeOwnerId", "==", callerUid)
        .where("recipeId", "==", recipeId)
        .where("status", "==", "pending"),
    );
    const rows = candidates.length === 0 ? [] : await tx.getAll(
      ...candidates.map((c) => requests.doc(invitationId(callerUid, recipeId, c.userId))),
    );

    const now = Timestamp.now();
    const nowMs = now.toMillis();
    const seated = seatedIds(members);
    let taken = seated.length +
      waiting.docs.filter((d) => isOpenInvitation(d.data(), nowMs)).length;

    const core = buildInvitedCore(callerUid, recipe.data() as Data);
    const card = invitationCard(core);
    const perGroup = new Map<string, number>();
    const outcomes = candidates.map((candidate, i) => {
      const { userId, group } = candidate;
      const row = rows[i].data();
      const isOpen = isOpenInvitation(row, nowMs);
      const outcome = ((): WriteOutcome => {
        if (seated.includes(userId)) return "already_member";
        if (declinedRecently(row, nowMs)) return "unavailable";
        // Someone waiting through a group and now picked by name is invited
        // by name instead: "already invited" would say who the group reached.
        if (isOpen && !(group === null && typeof row?.viaGroupId === "string")) {
          return "already_invited";
        }
        if (!isOpen && taken >= MAX_INVITED_PER_RECIPE) return "full";
        return "sent";
      })();
      if (outcome === "sent") {
        if (!isOpen) taken++;
        if (group !== null) {
          const { groupId } = group.ref;
          perGroup.set(groupId, (perGroup.get(groupId) ?? 0) + 1);
        }
        tx.set(rows[i].ref, {
          type: RECIPE_INVITATION,
          ...(group === null ? { fromUserId: callerUid } : {}),
          recipeOwnerId: callerUid,
          toUserId: userId,
          status: "pending",
          sentAt: now,
          expiresAt: Timestamp.fromMillis(nowMs + INVITATION_EXPIRY_MS),
          respondedAt: null,
          // A stranger in a group does not get to read the sender's own words.
          message: candidate.friends ? input.message : null,
          recipeId,
          ...card,
          viaGroupId: group?.ref.groupId ?? null,
          viaGroupOwnerId: group?.ref.ownerId ?? null,
          viaGroupName: group?.name ?? null,
          fromUserName: senderName,
        });
      }
      return { candidate, outcome };
    });
    if (perGroup.size > 0) {
      writeGroupCounts(tx, members, refs.members, callerUid, recipeId, perGroup, now);
    }
    return { outcomes, title: card.recipeTitle, sentAt: now };
  });
}

/** Tells the owner's app how many a group invitation reached; the rows do not. */
function writeGroupCounts(
  tx: FirebaseFirestore.Transaction,
  members: DocumentSnapshot,
  ref: FirebaseFirestore.DocumentReference,
  ownerId: string,
  recipeId: string,
  perGroup: Map<string, number>,
  now: Timestamp,
): void {
  const entry = (count: number) => ({
    count,
    sentAt: now,
    expiresAt: Timestamp.fromMillis(now.toMillis() + INVITATION_EXPIRY_MS),
  });
  if (!members.exists) {
    tx.set(ref, {
      ownerId,
      recipeId,
      memberIds: [],
      seats: {},
      groupInvites: Object.fromEntries([...perGroup].map(([id, n]) => [id, entry(n)])),
    });
    return;
  }
  // A second round to the same group adds to the one still waiting.
  const before = (members.get("groupInvites") as Record<string, Data> | undefined) ?? {};
  for (const [groupId, count] of perGroup) {
    const last = before[groupId];
    const open = last?.expiresAt instanceof Timestamp && last.expiresAt.toMillis() > now.toMillis();
    const waiting = open && typeof last.count === "number" ? last.count : 0;
    tx.update(ref, new FieldPath("groupInvites", groupId), entry(waiting + count));
  }
}

function groupName(group: DocumentSnapshot): string | null {
  const name: unknown = group.get("name");
  return typeof name === "string" ? Array.from(name).slice(0, 100).join("") : null;
}

/** A no without a readable time counts as recent: the no is what this protects. */
function declinedRecently(row: Data | undefined, nowMs: number): boolean {
  if (row?.type !== RECIPE_INVITATION || row.status !== "rejected") return false;
  const at = row.respondedAt;
  return !(at instanceof Timestamp) || nowMs - at.toMillis() < DECLINE_MEMORY_MS;
}

/** What the invitation shows of the recipe before anyone has said yes. */
function invitationCard(core: Data): {
  recipeTitle: string;
  recipeImageUrl: string | null;
  timeMinutes: number | null;
  portions: number | null;
} {
  const images = Array.isArray(core.imageUrls) ? core.imageUrls : [];
  const image = [core.thumbnailUrl, ...images].find((u) => typeof u === "string" && u !== "");
  const count = (v: unknown) => (typeof v === "number" && Number.isFinite(v) ? v : null);
  return {
    recipeTitle: typeof core.title === "string"
      ? Array.from(core.title).slice(0, MAX_TITLE).join("")
      : "",
    recipeImageUrl: (image as string | undefined) ?? null,
    timeMinutes: count(core.timeMinutes),
    portions: count(core.portions),
  };
}

async function tellInvited(
  db: Firestore,
  callerUid: string,
  senderName: string,
  recipeId: string,
  title: string,
  sentAt: Timestamp,
  userIds: string[],
  push: NoticePush,
): Promise<void> {
  for (let i = 0; i < userIds.length; i += NOTICES_AT_ONCE) {
    await Promise.all(userIds.slice(i, i + NOTICES_AT_ONCE).map(async (userId) => {
      if (await pairIsOverDailyCap(callerUid, userId, db)) return;
      const notice = buildInvitationNotice({
        kind: "invited",
        userId,
        senderId: callerUid,
        senderName,
        recipeTitle: title,
        targetId: "",
        locale: await noticeLocale(userId),
        eventKey: `${callerUid}\n${recipeId}\n${sentAt.toMillis()}`,
      });
      await writeInboxRow(notice, db);
      await push(notice);
    }));
  }
}
