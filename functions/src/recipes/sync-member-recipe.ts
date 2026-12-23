/**
 * Keeps `users/{uid}/member_recipes/{recipeId}`, the copy the people a recipe
 * is shared with read, in step with the owner's recipe (BUT-2651). Runs as a
 * step of the trigger on `users/{uid}/recipes/{recipeId}`.
 *
 * The event only decides whether there is work. What the copy becomes is
 * decided on the recipe as it is now, read in the transaction, so a late or
 * repeated delivery ends in the same state: shared, the copy is written; not
 * shared or gone, or its owner's account being erased, it is deleted.
 */

import { FieldValue, Firestore } from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import { Collections } from "../shared/collections";
import { erasureUnderway } from "../social/hold-shares-on-block";
import { MEMBER_RECIPES, buildMemberCopy } from "./member-recipe-copy";

export type MemberSyncAction = "written" | "deleted";

export async function reconcileMemberRecipe(
  db: Firestore,
  uid: string,
  recipeId: string,
): Promise<MemberSyncAction> {
  const owner = db.collection(Collections.users).doc(uid);
  const recipeRef = owner.collection(Collections.recipes).doc(recipeId);
  const copyRef = owner.collection(MEMBER_RECIPES).doc(recipeId);
  const markerRef = db.collection(Collections.erasuresInProgress).doc(uid);
  return db.runTransaction(async (tx) => {
    const [recipe, marker] = await Promise.all([tx.get(recipeRef), tx.get(markerRef)]);
    const copy = buildMemberCopy(uid, recipe.exists ? recipe.data() : null);
    if (!copy || erasureUnderway(marker)) {
      tx.delete(copyRef);
      return "deleted";
    }
    // set() without merge: a key that left the recipe leaves the copy.
    tx.set(copyRef, { ...copy, syncedAt: FieldValue.serverTimestamp() });
    return "written";
  });
}

export async function syncMemberCopy(
  db: Firestore,
  uid: string,
  recipeId: string,
): Promise<void> {
  try {
    const action = await reconcileMemberRecipe(db, uid, recipeId);
    logger.info("member_recipe.sync", { event: "member_recipe.sync", recipeId, action });
  } catch (err) {
    const e = err as { code?: unknown; name?: unknown };
    logger.error("member_recipe.sync_failed", {
      event: "member_recipe.sync_failed",
      recipeId,
      errCode: typeof e?.code === "string" || typeof e?.code === "number" ? e.code : null,
      errName: typeof e?.name === "string" ? e.name : null,
    });
    throw err;
  }
}
