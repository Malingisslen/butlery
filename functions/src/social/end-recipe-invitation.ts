/**
 * Ends a recipe invitation on request.
 *
 * The owner takes back one person's (`userId`), waiting or accepted, or all
 * that still wait in a group (`groupId`). An accepted one leaves the person
 * their own copy and a notice; a waiting one just goes. The answer is the same
 * whether there was anything to end, since a group's waiting people are not
 * named to the owner.
 *
 * The invited person leaves by naming the owner (`ownerId`). They keep
 * nothing: the app offers "Skapa kopia" first.
 *
 * No age or maturity gate: getting out of something must always work.
 *
 * Region: inherits europe-west1 via `setGlobalOptions` in index.ts.
 */

import { onCall, HttpsError } from "firebase-functions/v2/https";
import { WEB_CALLABLE_ORIGINS } from "../shared/web-origins";
import { FieldPath, FieldValue, Firestore, getFirestore } from "firebase-admin/firestore";
import { enforceRateLimit } from "../middleware/rate_limiter";
import { EndSeatDeps, defaultEndSeatDeps, endSeat } from "../recipes/end-invited-seat";
import { invitationRefs } from "../recipes/recipe-invitation-store";
import { deletePendingInvitations } from "../recipes/sync-invited-recipes";
import { isValidDocId } from "../shared/valid-doc-id";

export interface EndRecipeInvitationRequest {
  recipeId: string;
  /** Set by the invited person, who leaves. */
  ownerId?: string;
  /** Set by the owner: one person. */
  userId?: string;
  /** Set by the owner: everyone still waiting in this group. */
  groupId?: string;
}

export const endRecipeInvitation = onCall<EndRecipeInvitationRequest>(
  // A copy of a recipe with many photos takes longer than the default.
  { cors: WEB_CALLABLE_ORIGINS, enforceAppCheck: true, timeoutSeconds: 120 },
  async (request): Promise<{ success: boolean }> => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Sign-in required.");
    }
    const input = parseEndInput(request.auth.uid, request.data);
    await enforceRateLimit(request.auth.uid, "endRecipeInvitation");
    await endRecipeInvitationWithDeps(getFirestore(), request.auth.uid, input);
    return { success: true };
  },
);

export type EndInput =
  | { recipeId: string; leaveOwner: string }
  | { recipeId: string; userId: string }
  | { recipeId: string; groupId: string };

export function parseEndInput(
  callerUid: string,
  data: EndRecipeInvitationRequest | undefined,
): EndInput {
  const recipeId = data?.recipeId;
  if (!isValidDocId(recipeId)) {
    throw new HttpsError("invalid-argument", "recipeId is required.");
  }
  const { ownerId, userId, groupId } = data as EndRecipeInvitationRequest;
  // Exactly one: two at once would leave it to this file which was meant.
  const given = [ownerId, userId, groupId].filter((v) => v != null);
  if (given.length !== 1 || !isValidDocId(given[0]) || given[0] === callerUid) {
    throw new HttpsError("invalid-argument", "Name one of ownerId, userId and groupId.");
  }
  if (ownerId != null) return { recipeId, leaveOwner: ownerId };
  if (userId != null) return { recipeId, userId };
  return { recipeId, groupId: groupId as string };
}

/** Dependency-injected core, exposed for the emulator integration test. */
export async function endRecipeInvitationWithDeps(
  db: Firestore,
  callerUid: string,
  input: EndInput,
  deps: EndSeatDeps = defaultEndSeatDeps,
): Promise<void> {
  const { recipeId } = input;
  if ("leaveOwner" in input) {
    await endSeat(db, { ownerId: input.leaveOwner, recipeId, userId: callerUid }, "left", deps);
    return;
  }
  if ("userId" in input) {
    // The waiting row first: an accept that wins the race leaves a seat, which
    // the next line then ends.
    // By name only: taking one person out of a waiting group would let the
    // owner tell from what follows whether that person was reached.
    await deletePendingInvitations(db, {
      ownerId: callerUid, recipeId, userId: input.userId, namedOnly: true,
    });
    await endSeat(db, { ownerId: callerUid, recipeId, userId: input.userId }, "withdrawn", deps);
    return;
  }
  await deletePendingInvitations(db, { ownerId: callerUid, recipeId, groupId: input.groupId });
  const { members } = invitationRefs(db, callerUid, recipeId);
  await db.runTransaction(async (tx) => {
    const now = await tx.get(members);
    if (!now.exists) return;
    const invites = Object.keys((now.get("groupInvites") as object | undefined) ?? {});
    const seated = (now.get("memberIds") as unknown[] | undefined) ?? [];
    if (seated.length === 0 && invites.every((id) => id === input.groupId)) {
      tx.delete(members);
    } else {
      tx.update(members, new FieldPath("groupInvites", input.groupId), FieldValue.delete());
    }
  });
}
