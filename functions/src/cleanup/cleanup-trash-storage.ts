/**
 * Trash Storage Cleanup Cloud Function (BUT-907)
 *
 * Triggered when a copy in `users/{userId}/trash/{itemId}` is deleted: by the
 * TTL policy after 30 days, by "Radera för gott" or "Töm", by a restore, by a
 * moderator, or by the account deletion cascade. The photos of a recipe in the
 * trash were left in place by `onRecipeDeleted`; this removes them, unless the
 * recipe came back or another of the owner's records shows them. The recipe's
 * stored page text goes too, and so do the owner's fields parked while it was
 * shared (`parked-owner-fields`).
 *
 * Trigger path: users/{userId}/trash/{itemId}
 * Event: onDelete
 */

import { onDocumentDeleted } from "firebase-functions/v2/firestore";
import { logger } from "firebase-functions/logger";
import { getFirestore } from "firebase-admin/firestore";
import { getStorage } from "firebase-admin/storage";
import {
  CleanupDeps,
  deleteRecipeSourceText,
  hasOpenRecipeReport,
} from "./cleanup-recipe-storage";
import { deleteParkedOwnerFields } from "./parked-owner-fields";
import { deleteUnsharedRecipePhotos } from "./photo-references";
import { deleteRecipePhotos, recipePhotoUrls } from "./storage-path-guard";
import { removeEndedLink } from "../recipes/recipe-link-store";
import { isData } from "../recipes/invited-recipe-copy";
import { endSeatsOfDeletedRecipe, eventMillis } from "../recipes/sync-invited-recipes";
import { clearSharedEventImages } from "./clear-shared-event-images";
import { logCascadeAbandoned } from "../shared/cascade-abandoned";
import { isCascadeEventExpired } from "../shared/with-timeout";

export interface TrashCleanupDeps extends CleanupDeps {
  /** BUT-2619: deletes the owner's parked fields. Logs, never throws. */
  dropParkedFields?: (userId: string, recipeId: string) => Promise<unknown>;
  /** BUT-681: removes what is left of the recipe's open link. */
  endLink?: (userId: string, recipeId: string) => Promise<unknown>;
  /** Gives the people invited to the recipe their own copy, photos included. */
  endInvitedSeats?: (userId: string, recipeId: string, lastDoc: unknown) => Promise<unknown>;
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
 * A photo another of the owner's records shows stays (`photo-references`),
 * unless the recipe has an open report: a moderator's delete of a copy in the
 * trash takes its photos whoever shows them.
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
  // Before the photos go: the invited people's copies are made from them. A
  // failure stops here and the trigger runs again.
  await deps.endInvitedSeats?.(userId, sourceId, data.payload);
  await deps.dropParkedFields?.(userId, sourceId);
  await deps.endLink?.(userId, sourceId);
  const urls = recipePhotoUrls(data.payload);
  if (typeof data.thumbnailUrl === "string") urls.push(data.thumbnailUrl);
  let result = await deleteUnsharedRecipePhotos(
    deps.db,
    deps.bucket,
    userId,
    urls,
    "onTrashItemDeleted",
  );
  if (result.kept > 0 && (await isReported(deps, sourceId))) {
    const rest = await deleteRecipePhotos(
      deps.bucket,
      userId,
      urls,
      "onTrashItemDeleted",
    );
    result = { ...rest, deleted: result.deleted + rest.deleted, kept: 0 };
  }
  logger.info("[onTrashItemDeleted] photos deleted", { itemId, ...result });
  await clearSharedEventImages(deps.feed, userId, urls, "onTrashItemDeleted");
  return "deleted";
}

/**
 * Looked up twice before a failure counts as no report, which leaves the kept
 * photos in place.
 */
async function isReported(
  deps: TrashCleanupDeps,
  recipeId: string,
): Promise<boolean> {
  try {
    return await hasOpenRecipeReport(deps.db, recipeId).catch(() =>
      hasOpenRecipeReport(deps.db, recipeId),
    );
  } catch (err) {
    logger.error("[onTrashItemDeleted] report check failed; photos kept", {
      recipeId,
      errName: err instanceof Error ? err.name : typeof err,
      errCode: (err as { code?: unknown } | null)?.code,
    });
    return false;
  }
}

export const onTrashItemDeleted = onDocumentDeleted(
  // retry: the invited people's copies are made here, and nothing makes them later.
  { document: "users/{userId}/trash/{itemId}", retry: true, timeoutSeconds: 300 },
  async (event) => {
    if (isCascadeEventExpired(event.time)) {
      logCascadeAbandoned("onTrashItemDeleted", event.time);
      return;
    }
    const { userId, itemId } = event.params;
    const db = getFirestore();
    const bucket = getStorage().bucket();
    await handleTrashItemDeleted(
      {
        db: db as unknown as TrashCleanupDeps["db"],
        bucket,
        feed: db,
        dropParkedFields: (owner, recipe) =>
          deleteParkedOwnerFields(db, bucket, owner, recipe, "onTrashItemDeleted"),
        endLink: (owner, recipe) =>
          removeEndedLink(db, owner, recipe, eventMillis(event.time)),
        endInvitedSeats: (owner, recipe, lastDoc) =>
          endSeatsOfDeletedRecipe(
            db,
            owner,
            recipe,
            isData(lastDoc) ? { doc: lastDoc, deletedAtMs: eventMillis(event.time) } : null,
          ),
      },
      userId,
      itemId,
      event.data?.data(),
    );
  },
);
