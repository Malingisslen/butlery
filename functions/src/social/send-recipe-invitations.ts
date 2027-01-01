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
import { WEB_CALLABLE_ORIGINS } from "../shared/web-origins";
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
  countedInGroup,
  fewerInGroup,
  invitationId,
  invitationRefs,
  isBlockedTrace,
  isOpenInvitation,
  openGroupNumber,
  seatedIds,
} from "../recipes/recipe-invitation-store";
import { assertAccountMatured, assertAgeCompliant } from "../shared/caller-eligibility";
import { GroupRef } from "../family/group-household";
import { Collections } from "../shared/collections";
import { recipeInvitationsOn } from "./recipe-invitation-switch";
import { Candidate, SendInput, parseSendInput, whoIsReached } from "./recipe-recipients";

export { MAX_GROUPS_PER_CALL, MAX_MESSAGE_LENGTH, SendInput, parseSendInput } from "./recipe-recipients";

const MAX_TITLE = 200;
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

export const sendRecipeInvitations = onCall<SendRecipeInvitationsRequest>(
  { cors: WEB_CALLABLE_ORIGINS, enforceAppCheck: true },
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
  const { groups, candidates, self, refused } = await whoIsReached(db, callerUid, input);
  const response: SendRecipeInvitationsResponse = {
    sent: [],
    skipped: [
      ...self.map((userId) => ({ userId, reason: "self" as const })),
      ...refused.map((userId) => ({ userId, reason: "unavailable" as const })),
    ],
    groups: groups.map(({ ref }) => ({ groupId: ref.groupId, sent: 0, full: 0 })),
  };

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
    // Per group sent to: how many its number does not hold yet.
    const added = new Map<string, number>();
    // Per other group: how many leave its number for one of those.
    const moved = new Map<string, number>();
    const outcomes = candidates.map((candidate, i) => {
      const { userId, group } = candidate;
      const row = rows[i].data();
      const isOpen = isOpenInvitation(row, nowMs);
      const countedIn = countedInGroup(row, members, nowMs);
      const outcome = ((): WriteOutcome => {
        if (seated.includes(userId)) return "already_member";
        if (declinedRecently(row, nowMs)) return "unavailable";
        // Someone waiting through a group and now picked by name is invited
        // by name instead: "already invited" would say who the group reached.
        if (isOpen && !(group === null && typeof row?.viaGroupId === "string")) {
          return "already_invited";
        }
        // Sent now, with the number standing still, would tell the owner that
        // an invitation ended early, and only a block does that unseen.
        if (group !== null && countedIn !== null && isBlockedTrace(row, nowMs)) {
          return "already_invited";
        }
        if (!isOpen && taken >= MAX_INVITED_PER_RECIPE) return "full";
        return "sent";
      })();
      if (outcome === "sent") {
        if (!isOpen) taken++;
        if (group !== null) {
          const { groupId } = group.ref;
          added.set(groupId, (added.get(groupId) ?? 0) + (countedIn === groupId ? 0 : 1));
          if (countedIn !== null && countedIn !== groupId) {
            moved.set(countedIn, (moved.get(countedIn) ?? 0) + 1);
          }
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
    if (added.size > 0) {
      writeGroupCounts(tx, members, refs.members, callerUid, recipeId, { added, moved }, now);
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
  { added, moved }: { added: Map<string, number>; moved: Map<string, number> },
  now: Timestamp,
): void {
  const entry = (count: number, since = now) => ({
    count,
    since,
    sentAt: now,
    expiresAt: Timestamp.fromMillis(now.toMillis() + INVITATION_EXPIRY_MS),
  });
  if (!members.exists) {
    tx.set(ref, {
      ownerId,
      recipeId,
      memberIds: [],
      seats: {},
      groupInvites: Object.fromEntries([...added].map(([id, n]) => [id, entry(n)])),
    });
    return;
  }
  // A second round to the same group adds to the one still waiting.
  for (const [groupId, count] of added) {
    const last = openGroupNumber(members, groupId, now.toMillis());
    const waiting = (last?.count ?? 0) - (moved.get(groupId) ?? 0);
    tx.update(ref, new FieldPath("groupInvites", groupId), entry(waiting + count, last?.since));
  }
  for (const [groupId, people] of moved) {
    const update = added.has(groupId) ? null : fewerInGroup(members, groupId, people);
    if (update) tx.update(ref, ...update);
  }
}

/** A no without a readable time counts as recent: the no is what this protects. */
function declinedRecently(row: Data | undefined, nowMs: number): boolean {
  if (row?.type !== RECIPE_INVITATION || row.status !== "rejected") return false;
  const at = row.respondedAt;
  return !(at instanceof Timestamp) || nowMs - at.toMillis() < DECLINE_MEMORY_MS;
}

/** What the invitation shows of the recipe before anyone has said yes. */
export function invitationCard(core: Data): {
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
