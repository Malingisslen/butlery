/**
 * BUT-2619: the owner's own fields of a shared recipe, parked in
 * `users/{uid}/settings/shared_recipe_{recipeId}` while "Samarbete" is on
 * (BUT-2607, recipe_sharing_state_operations.dart), go when the recipe is gone
 * for good.
 */

import { Firestore } from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import { deleteRecipePhotos, PhotoBucket } from "./storage-path-guard";

/** `none`: nothing was parked. `kept`: the recipe or a trash copy still exists. */
export type ParkedFieldsOutcome = "none" | "kept" | "deleted" | "failed";

/**
 * Deletes the parked fields of [recipeId] when neither the recipe nor a trash
 * copy exists, then the heirloom scan they name when nothing else of the
 * owner's shows it.
 *
 * A trash copy of any age keeps them: a copy an older app made lacks these
 * fields. The reads are one
 * transaction because a restore writes the recipe and deletes the copy
 * together; read one after the other, both could look gone.
 *
 * A failure is logged and not thrown. The document or the scan is then left
 * until the account is deleted.
 */
export async function deleteParkedOwnerFields(
  db: Firestore,
  bucket: PhotoBucket,
  userId: string,
  recipeId: string,
  caller: string,
): Promise<ParkedFieldsOutcome> {
  let outcome: ParkedFieldsOutcome = "failed";
  try {
    // Whole paths, here and below: the cascade suite's source scan reads a
    // collection reached through a `user` handle as a top-level one.
    const parkedRef = db
      .collection("users").doc(userId)
      .collection("settings").doc(`shared_recipe_${recipeId}`);
    const result = await db.runTransaction(async (tx) => {
      const [recipe, copy, parked] = await tx.getAll(
        db.collection("users").doc(userId).collection("recipes").doc(recipeId),
        db.collection("users").doc(userId).collection("trash").doc(recipeId),
        parkedRef,
      );
      if (!parked.exists) return { outcome: "none" as const, scan: null };
      if (recipe.exists || copy.exists) {
        return { outcome: "kept" as const, scan: null };
      }
      tx.delete(parkedRef);
      const scan: unknown = parked.get("core.heirloom.sourceImageUrl");
      return {
        outcome: "deleted" as const,
        scan: typeof scan === "string" && scan.length > 0 ? scan : null,
      };
    });
    outcome = result.outcome;
    if (outcome === "none") return outcome;
    logger.info(`[${caller}] parked owner fields: ${outcome}`, { recipeId });
    if (result.scan === null) return outcome;
    if (await scanShownElsewhere(db, userId, result.scan)) {
      logger.info(`[${caller}] heirloom scan kept, another recipe shows it`, {
        recipeId,
      });
      return outcome;
    }
    await deleteRecipePhotos(bucket, userId, [result.scan], caller);
  } catch (err) {
    logger.error(`[${caller}] parked owner fields not fully deleted`, {
      recipeId,
      outcome,
      errName: err instanceof Error ? err.name : typeof err,
      errCode: (err as { code?: unknown } | null)?.code,
    });
  }
  return outcome;
}

/**
 * Whether one of the owner's recipes, trash copies or other parked fields has
 * the scan [url]. A copy of a recipe can keep the original's link when its
 * own file could not be made (BUT-2618).
 */
async function scanShownElsewhere(
  db: Firestore,
  userId: string,
  url: string,
): Promise<boolean> {
  const field = "core.heirloom.sourceImageUrl";
  const found = await Promise.all([
    db.collection("users").doc(userId).collection("recipes")
      .where(field, "==", url).limit(1).get(),
    db.collection("users").doc(userId).collection("trash")
      .where(`payload.${field}`, "==", url).limit(1).get(),
    db.collection("users").doc(userId).collection("settings")
      .where(field, "==", url).limit(1).get(),
  ]);
  return found.some((snap) => !snap.empty);
}
