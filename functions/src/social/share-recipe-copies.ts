/**
 * "Dela en kopia": sends the caller's own recipe as it is now. Each recipient
 * gets a frozen copy to save as a recipe of their own; the caller's recipe is
 * neither changed nor opened to them, so later edits never reach it.
 *
 * The copy is a `shared_content` row of the recipient's own. It names the
 * sender in `copySenderId` and leaves out `sharedByUserId`, the field that
 * lets a sender read a row: comparing the rows with the people picked would
 * show who was left out, and so who is a minor or has blocked the caller. The
 * answer is numbers for the same reason, never names and never why.
 *
 * Whom it reaches is decided as for an invitation (`recipe-recipients.ts`).
 *
 * The row's id is made from the content, so a retry or a second tap finds the
 * copy already sent and tells nobody again.
 *
 * Region: inherits europe-west1 via `setGlobalOptions` in index.ts.
 */

import { createHash } from "crypto";
import { onCall, HttpsError } from "firebase-functions/v2/https";
import { WEB_CALLABLE_ORIGINS } from "../shared/web-origins";
import { logger } from "firebase-functions/logger";
import { DocumentReference, Firestore, Timestamp, getFirestore } from "firebase-admin/firestore";
import { enforceRateLimit } from "../middleware/rate_limiter";
import { InboxRow, pairIsOverDailyCap, stageInboxRow } from "../notifications/recipient-inbox";
import {
  NoticePush,
  buildInvitationNotice,
  noticeLocale,
  ownerDisplayName,
  pushInvitationNotice,
} from "../recipes/invitation-notices";
import { Data, buildInvitedCore, contentKey } from "../recipes/invited-recipe-copy";
import { blockRef } from "../recipes/recipe-invitation-store";
import { assertAccountMatured, assertAgeCompliant } from "../shared/caller-eligibility";
import { Collections } from "../shared/collections";
import { erasureUnderway } from "./hold-shares-on-block";
import { recipeInvitationsOn } from "./recipe-invitation-switch";
import {
  Candidate,
  RecipientsRequest,
  SendInput,
  parseSendInput,
  whoIsReached,
} from "./recipe-recipients";
import { invitationCard } from "./send-recipe-invitations";
import { COPY_SENDER_ID } from "./share-sender";

/** Everyone one call may reach, groups included: each is a write and a notice. */
export const MAX_COPIES_PER_CALL = 300;
const COPIES_AT_ONCE = 10;

export interface ShareRecipeCopiesResponse {
  /** How many of the people picked by name have the copy. */
  people: number;
  /** How many each group reached, those counted in `people` or an earlier group left out. */
  groups: { groupId: string; reached: number }[];
}

export const shareRecipeCopies = onCall<RecipientsRequest>(
  // The app waits as long (`_copiesTimeout` in `firebase_invited_recipe_repository.dart`).
  { cors: WEB_CALLABLE_ORIGINS, enforceAppCheck: true, timeoutSeconds: 300 },
  async (request): Promise<ShareRecipeCopiesResponse> => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Sign-in required.");
    }
    const input = parseSendInput(request.data);
    const db = getFirestore();
    assertAgeCompliant(request.auth);
    await assertAccountMatured(db, request.auth);
    await enforceRateLimit(request.auth.uid, "shareRecipeCopies");
    return shareRecipeCopiesWithDeps(db, request.auth.uid, input);
  },
);

/** Dependency-injected core, exposed for the emulator integration test. */
export async function shareRecipeCopiesWithDeps(
  db: Firestore,
  callerUid: string,
  input: SendInput,
  push: NoticePush = pushInvitationNotice,
): Promise<ShareRecipeCopiesResponse> {
  if (!(await recipeInvitationsOn(db))) {
    throw new HttpsError("failed-precondition", "recipe-invitations-off");
  }
  const recipe = await recipeRef(db, callerUid, input.recipeId).get();
  if (!recipe.exists) throw new HttpsError("permission-denied", "Not allowed.");
  const { groups, candidates } = await whoIsReached(db, callerUid, input);
  if (candidates.length > MAX_COPIES_PER_CALL) {
    throw new HttpsError("invalid-argument", "Too many recipients.");
  }

  const share: Share = {
    senderId: callerUid,
    senderName: await ownerDisplayName(db, callerUid),
    recipeId: input.recipeId,
    message: input.message,
    core: buildInvitedCore(callerUid, recipe.data() as Data),
  };
  const response: ShareRecipeCopiesResponse = {
    people: 0,
    groups: groups.map(({ ref }) => ({ groupId: ref.groupId, reached: 0 })),
  };
  let written = 0;
  for (let i = 0; i < candidates.length; i += COPIES_AT_ONCE) {
    await Promise.all(candidates.slice(i, i + COPIES_AT_ONCE).map(async (candidate) => {
      const outcome = await giveCopy(db, share, candidate, push);
      if (outcome === "not_reached") return;
      if (outcome === "sent") written++;
      const group = response.groups.find((g) => g.groupId === candidate.group?.ref.groupId);
      if (group) group.reached++;
      else response.people++;
    }));
  }

  logger.info("[shareRecipeCopies] done", {
    from_prefix: callerUid.slice(0, 6),
    recipeId: input.recipeId,
    sent: written,
    asked: candidates.length,
  });
  return response;
}

function recipeRef(db: Firestore, ownerId: string, recipeId: string): DocumentReference {
  return db.collection(Collections.users).doc(ownerId).collection(Collections.recipes).doc(recipeId);
}

interface Share {
  senderId: string;
  senderName: string;
  recipeId: string;
  message: string | null;
  core: Data;
}

/** The message a recipient reads: a stranger in a group does not get the sender's own words. */
function messageTo(share: Share, candidate: Candidate): string | null {
  return candidate.friends ? share.message : null;
}

export function copyId(
  share: Pick<Share, "senderId" | "recipeId" | "core">,
  userId: string,
  message: string | null,
): string {
  const parts = [share.senderId, share.recipeId, userId, message, contentKey(share.core)];
  return `rc_${createHash("sha256").update(JSON.stringify(parts)).digest("hex").slice(0, 40)}`;
}

/**
 * The copy, its member row and the notice in one transaction, so a copy that
 * exists has been told of exactly once. Blocks, account erasures and the recipe
 * itself are read there too: a block, an erasure or a deletion that starts
 * while the call runs either stops the copy or finds it.
 */
async function giveCopy(
  db: Firestore,
  share: Share,
  candidate: Candidate,
  push: NoticePush,
): Promise<"sent" | "already_there" | "not_reached"> {
  const { userId } = candidate;
  const { senderId } = share;
  const message = messageTo(share, candidate);
  const ref = db.collection(Collections.sharedContent).doc(copyId(share, userId, message));
  const { recipeTitle, recipeImageUrl, timeMinutes, portions } = invitationCard(share.core);
  const { description } = share.core;
  const notice: InboxRow | null = await pairIsOverDailyCap(senderId, userId, db)
    ? null
    : buildInvitationNotice({
      kind: "copied",
      userId,
      senderId,
      senderName: share.senderName,
      recipeTitle,
      targetId: ref.id,
      locale: await noticeLocale(userId),
      eventKey: ref.id,
    });
  const outcome = await db.runTransaction(async (tx) => {
    const [row, recipe, blockedBySender, blockedByRecipient, ...erasing] = await tx.getAll(
      ref,
      recipeRef(db, senderId, share.recipeId),
      blockRef(db, senderId, userId),
      blockRef(db, userId, senderId),
      db.collection(Collections.erasuresInProgress).doc(senderId),
      db.collection(Collections.erasuresInProgress).doc(userId),
    );
    if (!recipe.exists) return "not_reached" as const;
    if (blockedBySender.exists || blockedByRecipient.exists) return "not_reached" as const;
    if (erasing.some((marker) => erasureUnderway(marker))) return "not_reached" as const;
    if (row.exists) return "already_there" as const;
    const now = Timestamp.now();
    tx.create(ref, {
      contentType: "recipe",
      [COPY_SENDER_ID]: senderId,
      sharedByDisplayName: share.senderName,
      sharedAt: now,
      shareMessage: message,
      sharedToUserIds: [userId],
      ...(candidate.group === null ? {} : { groupIds: [candidate.group.ref.groupId] }),
      originalRecipeId: share.recipeId,
      recipeTitle,
      recipeImageUrl,
      recipeTimeMinutes: timeMinutes,
      recipePortions: portions,
      recipeDescription: typeof description === "string" ? description : null,
      recipeCopy: share.core,
    });
    tx.create(ref.collection("members").doc(userId), {
      userId, addedBy: senderId, addedAt: now, role: "viewer", displayName: "",
    });
    if (notice !== null) stageInboxRow(db, tx, notice, now.toDate());
    return "sent" as const;
  });
  if (outcome === "sent" && notice !== null) await push(notice);
  return outcome;
}
