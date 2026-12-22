/**
 * Trash Storage Cleanup Cloud Function (BUT-907)
 *
 * Triggered when a copy in `users/{userId}/trash/{itemId}` is deleted: by the
 * TTL policy after 30 days, by "Radera för gott" or "Töm", by a restore, by a
 * moderator, or by the account deletion cascade. The photos of a recipe in the
 * trash were left in place by `onRecipeDeleted`; this removes them, unless the
 * recipe came back. The recipe's stored page text goes with them, and so do the
 * owner's fields parked while it was shared (`parked-owner-fields`).
 *
 * Trigger path: users/{userId}/trash/{itemId}
 * Event: onDelete
 */

import { onDocumentDeleted } from "firebase-functions/v2/firestore";
import { logger } from "firebase-functions/logger";
import { getFirestore } from "firebase-admin/firestore";
import { getStorage } from "firebase-admin/storage";
import { CleanupDb, deleteRecipeSourceText } from "./cleanup-recipe-storage";
import { deleteParkedOwnerFields } from "./parked-owner-fields";
import {
  deleteRecipePhotos,
  PhotoBucket,
  recipePhotoUrls,
} from "./storage-path-guard";
import {
  clearSharedEventImages,
  SharedEventDb,
} from "./clear-shared-event-images";

export interface TrashCleanupDeps {
  db: CleanupDb;
  bucket: PhotoBucket;
  /** Share events whose copied picture goes with the photos. */
  feed: SharedEventDb;
  /** BUT-2619: deletes the owner's parked fields. Logs, never throws. */
  dropParkedFields?: (userId: string, recipeId: string) => Promise<unknown>;
}

export type TrashCleanupOutcome =
  | "restored"
  | "superseded"
  | "deleted"
  | "no-data";

/**
 * Deletes the photos in the deleted copy's payload only when
 *   - the recipe does not exist (it was not restored), and
 *   - no copy with the same id exists now.
 * The second check covers delete → restore → delete with the first trigger
 * arriving late: the recipe is gone again, but the new copy still needs the
 * photos, and its own delete trigger removes them later.
 */
export async function handleTrashItemDeleted(
  deps: TrashCleanupDeps,
  userId: string,
  itemId: string,
  data: Record<string, unknown> | undefined,
): Promise<TrashCleanupOutcome> {
  if (!data) {
    logger.warn("[onTrashItemDeleted] copy had no data on delete", { itemId });
    return "no-data";
  }
  const sourceId =
    typeof data.sourceId === "string" && data.sourceId.length > 0
      ? data.sourceId
      : itemId;

  const recipe = await deps.db.doc(`users/${userId}/recipes/${sourceId}`).get();
  if (recipe.exists) {
    logger.info("[onTrashItemDeleted] recipe restored; photos kept", { itemId });
    return "restored";
  }

  const current = await deps.db.doc(`users/${userId}/trash/${itemId}`).get();
  if (current.exists) {
    logger.info("[onTrashItemDeleted] a newer copy holds the photos", {
      itemId,
    });
    return "superseded";
  }

  await deleteRecipeSourceText(deps.db, userId, sourceId, "onTrashItemDeleted");
  await deps.dropParkedFields?.(userId, sourceId);
  const urls = recipePhotoUrls(data.payload);
  if (typeof data.thumbnailUrl === "string") urls.push(data.thumbnailUrl);
  const result = await deleteRecipePhotos(
    deps.bucket,
    userId,
    urls,
    "onTrashItemDeleted",
  );
  logger.info("[onTrashItemDeleted] photos deleted", { itemId, ...result });
  await clearSharedEventImages(deps.feed, userId, urls, "onTrashItemDeleted");
  return "deleted";
}

export const onTrashItemDeleted = onDocumentDeleted(
  "users/{userId}/trash/{itemId}",
  async (event) => {
    const { userId, itemId } = event.params;
    const db = getFirestore();
    const bucket = getStorage().bucket();
    await handleTrashItemDeleted(
      {
        db: db as unknown as CleanupDb,
        bucket,
        feed: db,
        dropParkedFields: (owner, recipe) =>
          deleteParkedOwnerFields(db, bucket, owner, recipe, "onTrashItemDeleted"),
      },
      userId,
      itemId,
      event.data?.data(),
    );
  },
);
