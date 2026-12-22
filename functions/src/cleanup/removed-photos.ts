/**
 * BUT-2640: deletes the photo files a user took off a recipe, except those
 * another of the owner's records still shows (`photo-references`).
 *
 * The app names the removed photos in the recipe's top-level
 * `removedPhotoUrls`, in the write that takes them off. Only that field leads
 * to a delete. A link that is merely missing proves nothing: a save from a
 * device with an old copy, a chosen conflict version and a re-import all drop
 * links the user never removed.
 */

import { FieldValue } from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import {
  deleteUnsharedRecipePhotos,
  PhotoReferenceDb,
  ReadablePhotoBucket,
} from "./photo-references";
import { recipePhotoPath } from "./storage-path-guard";

export const REMOVED_PHOTOS_FIELD = "removedPhotoUrls";

/**
 * Links handled per write, since the field is client-written. Taking them out
 * is itself a write, whose event handles the rest.
 */
export const MAX_REMOVED_PHOTOS = 20;

const CALLER = "removedPhotos";

export interface RemovedPhotosDeps {
  db: PhotoReferenceDb & {
    doc(path: string): { update(data: Record<string, unknown>): Promise<unknown> };
  };
  bucket: ReadablePhotoBucket;
}

export type RemovedPhotosOutcome = "none" | "handled" | "kept-for-retry";

/**
 * Handles the photos [recipe], the recipe as the event wrote it, names as
 * removed. The recipe itself counts as a holder, read as it is now, so a photo
 * that is back on it stays. When a check or a delete fails, the links stay in
 * the field and the recipe's next write tries again.
 */
export async function deleteRemovedPhotos(
  deps: RemovedPhotosDeps,
  uid: string,
  recipeId: string,
  recipe: Record<string, unknown> | null,
): Promise<RemovedPhotosOutcome> {
  const field = recipe?.[REMOVED_PHOTOS_FIELD];
  if (!Array.isArray(field)) return "none";
  const links = [...new Set(field.filter((l): l is string => typeof l === "string"))]
    .slice(0, MAX_REMOVED_PHOTOS);
  if (links.length === 0) return "none";

  const own = links.filter((link) => recipePhotoPath(link, uid) !== null);
  if (own.length > 0) {
    const attempt = () =>
      deleteUnsharedRecipePhotos(deps.db, deps.bucket, uid, own, CALLER);
    let result = await attempt();
    if (result.checkFailed) result = await attempt();
    logger.info(`[${CALLER}] handled`, { recipeId, ...result });
    if (result.checkFailed || result.failed > 0) return "kept-for-retry";
  }

  try {
    // update() never creates: a recipe deleted meanwhile stays deleted.
    await deps.db.doc(`users/${uid}/recipes/${recipeId}`).update({
      [REMOVED_PHOTOS_FIELD]: FieldValue.arrayRemove(...links),
    });
  } catch (err) {
    const code = (err as { code?: unknown } | null)?.code;
    // 5 is gRPC NOT_FOUND.
    if (code !== 5 && code !== "not-found") {
      logger.error(`[${CALLER}] links not taken out of the recipe`, {
        recipeId,
        errName: err instanceof Error ? err.name : typeof err,
        errCode: code,
      });
      return "kept-for-retry";
    }
  }
  return "handled";
}
