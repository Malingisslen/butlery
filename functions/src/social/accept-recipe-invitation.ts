/**
 * The invited person says yes to a recipe invitation and gets their reading
 * copy.
 *
 * Nothing on the invitation is trusted beyond its id and what the server wrote
 * there. One transaction reads the row, the recipe, the seats, the friendship,
 * the blocks, the group it came through and any erasure under way, and writes
 * the copy, the seat and the answer together. The copy is built from the
 * recipe as read there, so an edit at the same moment is either in it or
 * arrives through the recipe's trigger, which then finds the seat.
 *
 * Every refusal is the same word, so the person learns nothing about whether
 * they were blocked. A repeated tap by someone already seated is a success.
 *
 * Region: inherits europe-west1 via `setGlobalOptions` in index.ts.
 */

import { onCall, HttpsError } from "firebase-functions/v2/https";
import { WEB_CALLABLE_ORIGINS } from "../shared/web-origins";
import { logger } from "firebase-functions/logger";
import { FieldPath, FieldValue, Firestore, Timestamp, getFirestore } from "firebase-admin/firestore";
import { enforceRateLimit } from "../middleware/rate_limiter";
import { ownerDisplayName } from "../recipes/invitation-notices";
import { Data, buildInvitedCore, emptyMine } from "../recipes/invited-recipe-copy";
import {
  MAX_INVITED_PER_RECIPE,
  MAX_INVITED_RECIPES_PER_PERSON,
  RECIPE_INVITATION,
  copyRef,
  fewerInGroup,
  invitationRefs,
  invitedCopies,
  isOpenInvitation,
  readSeat,
  seatDocId,
  seatedIds,
} from "../recipes/recipe-invitation-store";
import { assertAccountMatured, assertAgeCompliant } from "../shared/caller-eligibility";
import { GroupRef, groupDocRef } from "../family/group-household";
import { Collections } from "../shared/collections";
import { isValidDocId } from "../shared/valid-doc-id";
import { erasureUnderway } from "./hold-shares-on-block";
import {
  acceptedGroupInvitations,
  eligibility,
  eligibilityRefs,
  groupMembers,
  isMinorAccount,
  proofHolder,
} from "./recipe-invitation-eligibility";
import { recipeInvitationsOn } from "./recipe-invitation-switch";

export interface AcceptRecipeInvitationRequest {
  invitationId: string;
}

export interface AcceptRecipeInvitationResponse {
  success: boolean;
  /** The document in the caller's `invited_recipes`. */
  copyId: string;
  ownerId: string;
  recipeId: string;
}

export const acceptRecipeInvitation = onCall<AcceptRecipeInvitationRequest>(
  { cors: WEB_CALLABLE_ORIGINS, enforceAppCheck: true },
  async (request): Promise<AcceptRecipeInvitationResponse> => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Sign-in required.");
    }
    const id = request.data?.invitationId;
    if (!isValidDocId(id)) {
      throw new HttpsError("invalid-argument", "invitationId is required.");
    }
    const db = getFirestore();
    assertAgeCompliant(request.auth);
    await assertAccountMatured(db, request.auth);
    await enforceRateLimit(request.auth.uid, "acceptRecipeInvitation");
    return acceptRecipeInvitationWithDeps(db, request.auth.uid, id);
  },
);

/** How a group invitation stands when it is answered. */
interface GroupStanding {
  /** Both are still in the group. */
  bothIn: boolean;
  /** The group would let the caller in without a friendship. */
  alone: boolean;
}

async function readGroupStanding(
  tx: FirebaseFirestore.Transaction,
  db: Firestore,
  group: GroupRef,
  ownerId: string,
  callerUid: string,
): Promise<GroupStanding> {
  const [groupSnap, ownerAccount] = await tx.getAll(
    groupDocRef(db, group), db.collection(Collections.users).doc(ownerId),
  );
  const members = groupMembers(groupSnap);
  const bothIn = members.includes(ownerId) && members.includes(callerUid);
  if (!bothIn || isMinorAccount(ownerAccount)) return { bothIn, alone: false };
  const holder = proofHolder(group, ownerId, callerUid);
  const accepted = await tx.get(acceptedGroupInvitations(db, group, [holder]).limit(1));
  return { bothIn, alone: !accepted.empty };
}

function unavailable(): HttpsError {
  return new HttpsError("failed-precondition", "Invitation is not available.");
}

/** Dependency-injected core, exposed for the emulator integration test. */
export async function acceptRecipeInvitationWithDeps(
  db: Firestore,
  callerUid: string,
  id: string,
): Promise<AcceptRecipeInvitationResponse> {
  if (!(await recipeInvitationsOn(db))) throw unavailable();
  const rowRef = db.collection(Collections.socialRequests).doc(id);
  // The owner never changes on a row, so the name can be read ahead of the
  // transaction; everything that decides is read inside it.
  const ownerId: unknown = (await rowRef.get()).get("recipeOwnerId");
  if (!isValidDocId(ownerId)) throw unavailable();
  const ownerName = await ownerDisplayName(db, ownerId);

  const recipeId = await db.runTransaction(async (tx) => {
    const rowSnap = await tx.get(rowRef);
    const row = rowSnap.data() ?? {};
    const recipe: unknown = row.recipeId;
    if (
      row.type !== RECIPE_INVITATION ||
      row.toUserId !== callerUid ||
      row.recipeOwnerId !== ownerId ||
      !isValidDocId(recipe)
    ) {
      throw unavailable();
    }
    const viaGroup = row.viaGroupId != null;
    const { viaGroupId: groupId, viaGroupOwnerId } = row;
    const refs = invitationRefs(db, ownerId, recipe);
    const copy = copyRef(db, callerUid, ownerId, recipe);
    const [members, recipeSnap, ownerMarker, userMarker, ...standing] = await tx.getAll(
      refs.members,
      refs.recipe,
      db.collection(Collections.erasuresInProgress).doc(ownerId),
      db.collection(Collections.erasuresInProgress).doc(callerUid),
      ...eligibilityRefs(db, ownerId, callerUid),
    );
    const accepted = { status: "accepted", respondedAt: FieldValue.serverTimestamp() };

    // Only a seat that exists answers a repeated tap: a row a client flipped
    // to `accepted` itself seats nobody.
    if (readSeat(members, callerUid)) {
      if (row.status === "pending") tx.update(rowRef, accepted);
      return recipe;
    }

    const who = eligibility(standing);
    const inGroup = isValidDocId(groupId) && isValidDocId(viaGroupOwnerId)
      ? await readGroupStanding(tx, db, { ownerId: viaGroupOwnerId, groupId }, ownerId, callerUid)
      : { bothIn: false, alone: false };
    const onGroupAlone = inGroup.alone && who.onGroupAlone;
    const held = await tx.get(invitedCopies(db, callerUid).count());
    if (
      !isOpenInvitation(row, Date.now()) ||
      !recipeSnap.exists ||
      !(viaGroup ? inGroup.bothIn && (who.asFriend || onGroupAlone) : who.asFriend) ||
      erasureUnderway(ownerMarker) ||
      erasureUnderway(userMarker) ||
      seatedIds(members).length >= MAX_INVITED_PER_RECIPE ||
      held.data().count >= MAX_INVITED_RECIPES_PER_PERSON
    ) {
      throw unavailable();
    }

    const now = Timestamp.now();
    // A seat rests on the group only where the group would have been enough. A
    // minor's never is, on either side, and such a seat must not outlive the
    // friendship.
    const seat = { since: now, viaGroupId: onGroupAlone ? groupId : null };
    tx.set(copy, {
      ownerId,
      recipeId: recipe,
      ownerDisplayName: ownerName,
      state: "active",
      core: buildInvitedCore(ownerId, recipeSnap.data() as Data),
      mine: emptyMine(),
      acceptedAt: now,
      syncedAt: now,
    });
    if (members.exists) {
      tx.update(
        refs.members,
        "memberIds", FieldValue.arrayUnion(callerUid),
        new FieldPath("seats", callerUid), seat,
        // The person now stands there by name. By the row, not the seat: a
        // minor's seat names no group, and a number that stayed put would tell
        // the owner who is one.
        ...((viaGroup && fewerInGroup(members, groupId)) || []),
      );
    } else {
      tx.set(refs.members, {
        ownerId, recipeId: recipe, memberIds: [callerUid], seats: { [callerUid]: seat }, groupInvites: {},
      });
    }
    tx.update(rowRef, accepted);
    return recipe;
  });

  logger.info("[acceptRecipeInvitation] done", { to_prefix: callerUid.slice(0, 6), recipeId });
  return { success: true, copyId: seatDocId(ownerId, recipeId), ownerId, recipeId };
}
