/**
 * Ends the recipe invitations between two people, both ways: when they stop
 * being friends, and when one blocks the other.
 */

import { Firestore } from "firebase-admin/firestore";
import { Collections } from "../shared/collections";
import { EndCause, EndSeatDeps, defaultEndSeatDeps, endSeat } from "./end-invited-seat";
import { readSeat } from "./recipe-invitation-store";
import { SeatsLeftError, deletePendingInvitations, logSeatFailure } from "./sync-invited-recipes";

export async function endInvitationsBetween(
  db: Firestore,
  a: string,
  b: string,
  cause: Extract<EndCause, "unfriended" | "blocked">,
  deps: EndSeatDeps = defaultEndSeatDeps,
): Promise<number> {
  let ended = 0;
  let failed = 0;
  for (const [ownerId, userId] of [[a, b], [b, a]]) {
    // Pending first: an invitation accepted while the seats are walked would
    // otherwise be missed, and accepting reads the friendship and the block.
    await deletePendingInvitations(db, {
      ownerId,
      userId,
      namedOnly: cause === "unfriended",
      blocked: cause === "blocked",
    });
    const rows = await db
      .collection(Collections.recipeInviteMembers)
      .where("ownerId", "==", ownerId)
      .where("memberIds", "array-contains", userId)
      .get();
    for (const row of rows.docs) {
      const recipeId: unknown = row.get("recipeId");
      if (typeof recipeId !== "string") continue;
      // A seat from a group does not rest on the friendship.
      if (cause === "unfriended" && readSeat(row, userId)?.viaGroupId != null) continue;
      try {
        if ((await endSeat(db, { ownerId, recipeId, userId }, cause, deps)).ended) ended++;
      } catch (err) {
        failed++;
        logSeatFailure(recipeId, err);
      }
    }
  }
  if (failed > 0) throw new SeatsLeftError(failed);
  return ended;
}
