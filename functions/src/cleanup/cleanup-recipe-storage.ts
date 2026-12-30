/**
 * Recipe Storage Cleanup Cloud Function
 *
 * Triggered when a recipe document is deleted from a user's recipe collection.
 * Deletes the recipe's Storage photos (full-size and thumbnails) so orphaned
 * files do not accumulate, except while the recipe sits in the trash
 * (BUT-907): the app moves a deleted recipe to `users/{uid}/trash/{recipeId}`
 * in the same batch that deletes it, and the photos stay for "Återställ".
 * `onTrashItemDeleted` removes them once that copy is gone. A photo another of
 * the owner's records shows stays too (`photo-references`). Other people's
 * comments, ratings, cook snaps and shares go too (`recipe-reference-cleanup`).
 * The recipe's stored page text (`users/{uid}/recipe_source_texts/{recipeId}`)
 * follows the photos: kept while the recipe is in the trash, deleted when
 * they are. The owner's fields parked while the recipe was shared go once
 * neither the recipe nor a trash copy exists (`parked-owner-fields`).
 *
 * Trigger path: users/{userId}/recipes/{recipeId}
 * Event: onDelete
 */

import { onDocumentDeleted } from "firebase-functions/v2/firestore";
import { logger } from "firebase-functions/logger";
import { getFirestore } from "firebase-admin/firestore";
import { getStorage } from "firebase-admin/storage";
import { deleteRecipeGrant } from "../family/household-recipe-access-store";
import { markRecipeDirty } from "../family/household-recipe-index-store";
import { OPEN_REPORT_STATUSES, REPORTS } from "../moderation/report-status";
import { LastVersion } from "../recipes/end-invited-seat";
import { endSeatsOfDeletedRecipe } from "../recipes/sync-invited-recipes";
import { deleteParkedOwnerFields } from "./parked-owner-fields";
import {
  deleteUnsharedRecipePhotos,
  PhotoReferenceDb,
  ReadablePhotoBucket,
} from "./photo-references";
import { deleteRecipePhotos, recipePhotoUrls } from "./storage-path-guard";
import {
  cleanupRecipeReferences,
  ReferenceCleanupDb,
} from "./recipe-reference-cleanup";
import {
  clearSharedEventImages,
  SharedEventDb,
} from "./clear-shared-event-images";
import { logCascadeAbandoned } from "../shared/cascade-abandoned";
import { isCascadeEventExpired } from "../shared/with-timeout";

/**
 * How close the trash copy's `deletedAt` must be to the recipe's deletion for
 * the copy to keep the photos. `deletedAt` is the phone's clock, which the
 * trash rule lets sit up to an hour off the server's, so the window is that
 * hour plus slack; an old copy left from an earlier delete is outside it.
 */
export const FRESH_COPY_WINDOW_MS = 70 * 60 * 1000;

/** The Firestore calls the handler makes, so tests can fake them. */
export interface CleanupDb {
  doc(path: string): {
    get(): Promise<{ exists: boolean; get(field: string): unknown }>;
    delete(): Promise<unknown>;
  };
  collection(path: string): {
    where(field: string, op: string, value: unknown): CleanupQuery;
  };
}

export interface CleanupQuery {
  where(field: string, op: string, value: unknown): CleanupQuery;
  limit(n: number): CleanupQuery;
  get(): Promise<{ empty: boolean }>;
}

export interface CleanupDeps {
  db: CleanupDb & PhotoReferenceDb;
  bucket: ReadablePhotoBucket;
  /** Share events whose copied picture goes with the photos. */
  feed: SharedEventDb;
  /** Gives the people invited to the recipe their own copy, photos included. */
  endInvitedSeats?: (userId: string, recipeId: string, last: LastVersion) => Promise<unknown>;
}

/** Epoch millis of a Firestore Timestamp, a Date or a number; else null. */
export function millisOf(value: unknown): number | null {
  if (value === null || value === undefined) return null;
  if (typeof value === "number" && Number.isFinite(value)) return value;
  if (value instanceof Date) return value.getTime();
  const toMillis = (value as { toMillis?: unknown }).toMillis;
  if (typeof toMillis === "function") {
    const ms = (toMillis as () => unknown).call(value);
    return typeof ms === "number" && Number.isFinite(ms) ? ms : null;
  }
  return null;
}

/**
 * Deletes the stored page text of recipe [recipeId] (källtext). A text that
 * is not there is fine, so a redelivery deletes nothing twice. A failure is
 * logged and not thrown, so the photos are deleted all the same; the text is
 * then left until the account is deleted.
 */
export async function deleteRecipeSourceText(
  db: CleanupDb,
  userId: string,
  recipeId: string,
  caller: string,
): Promise<boolean> {
  try {
    await db.doc(`users/${userId}/recipe_source_texts/${recipeId}`).delete();
    return true;
  } catch (err) {
    logger.error(`[${caller}] page text not deleted`, {
      recipeId,
      errName: err instanceof Error ? err.name : typeof err,
      errCode: (err as { code?: unknown }).code,
    });
    return false;
  }
}

/** Whether a report on this recipe is still open (anything but `closed`). */
export async function hasOpenRecipeReport(
  db: CleanupDb,
  recipeId: string,
): Promise<boolean> {
  const snap = await db
    .collection(REPORTS)
    .where("contentType", "==", "recipe")
    .where("contentId", "==", recipeId)
    .where("status", "in", [...OPEN_REPORT_STATUSES])
    .limit(1)
    .get();
  return !snap.empty;
}

export type RecipeCleanupOutcome =
  | "reported"
  | "kept-for-trash"
  | "restored"
  | "deleted"
  | "no-data";

/**
 * (a) An open report: the recipe does not go to the trash. Any copy is
 *     deleted and the photos with it, as before BUT-907, also a photo another
 *     of the owner's recipes shows.
 * (b) A trash copy whose `deletedAt` lies within FRESH_COPY_WINDOW_MS of the
 *     deletion: the photos stay.
 * (c) Otherwise (no copy, or an old one): the photos nothing else of the
 *     owner's shows are deleted.
 * The page text goes wherever the photos go, (a) and (c), and stays in (b).
 * A copy older than the window, from an earlier delete of the same recipe,
 * reads as (c): the text goes although that copy is still in the trash, and a
 * restore from it brings the recipe back without it. The photos that copy
 * shows stay until it goes.
 * Before either delete the recipe is read again: a restore that won the race
 * (or a redelivery after one) means the photos belong to the live recipe. A
 * restore needs the copy (restoreRecipe's transaction), so the read comes
 * after the copy was deleted or seen missing.
 */
export async function handleRecipeDeleted(
  deps: CleanupDeps,
  userId: string,
  recipeId: string,
  data: Record<string, unknown> | undefined,
  deletedAtMs: number,
): Promise<RecipeCleanupOutcome> {
  if (!data) {
    logger.warn("[onRecipeDeleted] recipe had no data on delete", { recipeId });
    return "no-data";
  }
  const liveAgain = async (): Promise<boolean> => {
    const live = await deps.db.doc(`users/${userId}/recipes/${recipeId}`).get();
    if (live.exists) {
      logger.info("[onRecipeDeleted] recipe is live again; photos kept", {
        recipeId,
      });
    }
    return live.exists;
  };

  const trashRef = deps.db.doc(`users/${userId}/trash/${recipeId}`);
  const urls = recipePhotoUrls(data);

  if (await hasOpenRecipeReport(deps.db, recipeId)) {
    await trashRef.delete();
    if (await liveAgain()) return "restored";
    await deleteRecipeSourceText(deps.db, userId, recipeId, "onRecipeDeleted");
    const result = await deleteRecipePhotos(
      deps.bucket,
      userId,
      urls,
      "onRecipeDeleted",
    );
    logger.info("[onRecipeDeleted] reported recipe: copy and photos deleted", {
      recipeId,
      ...result,
    });
    await clearSharedEventImages(deps.feed, userId, urls, "onRecipeDeleted");
    // Last: nobody keeps a copy of a reported recipe, so nothing here needs
    // the photos, and a failure must not leave them standing.
    await deps.endInvitedSeats?.(userId, recipeId, { doc: data, deletedAtMs });
    return "reported";
  }

  const copy = await trashRef.get();
  if (copy.exists) {
    const copyDeletedAt = millisOf(copy.get("deletedAt"));
    if (
      copyDeletedAt !== null &&
      Math.abs(deletedAtMs - copyDeletedAt) <= FRESH_COPY_WINDOW_MS
    ) {
      logger.info("[onRecipeDeleted] recipe is in the trash; photos kept", {
        recipeId,
      });
      return "kept-for-trash";
    }
  }

  if (await liveAgain()) return "restored";
  await deleteRecipeSourceText(deps.db, userId, recipeId, "onRecipeDeleted");
  // Before the photos go: the invited people's copies are made from them. A
  // failure leaves the photos, and `syncPublicRecipe` makes the copies on its
  // own retry.
  await deps.endInvitedSeats?.(userId, recipeId, { doc: data, deletedAtMs });
  const result = await deleteUnsharedRecipePhotos(
    deps.db,
    deps.bucket,
    userId,
    urls,
    "onRecipeDeleted",
  );
  logger.info("[onRecipeDeleted] photos deleted", { recipeId, ...result });
  await clearSharedEventImages(deps.feed, userId, urls, "onRecipeDeleted");
  return "deleted";
}

/**
 * The trigger's body: the photos, then other people's content on the recipe.
 * Each step runs independently so a failure in one does not skip the rest;
 * returns the first step error (or null) so the trigger wrapper can throw to
 * trigger retry while unit callers stay non-throwing.
 */
export async function onRecipeDeletedEvent(
  deps: CleanupDeps & {
    refs: ReferenceCleanupDb;
    /** Hushållet del 3a: removes the recipe's household read grant. */
    dropHouseholdGrant?: (userId: string, recipeId: string) => Promise<void>;
    /** Hushållet del 3b: marks the recipe so the minute pass drops its index row. */
    markHouseholdIndex?: (userId: string, recipeId: string) => Promise<unknown>;
    /** BUT-2619: deletes the owner's parked fields. Logs, never throws. */
    dropParkedFields?: (userId: string, recipeId: string) => Promise<unknown>;
  },
  userId: string,
  recipeId: string,
  data: Record<string, unknown> | undefined,
  deletedAtMs: number,
  nowMs: number,
): Promise<unknown> {
  let outcome: RecipeCleanupOutcome | undefined;
  let firstError: unknown = null;
  try {
    outcome = await handleRecipeDeleted(deps, userId, recipeId, data, deletedAtMs);
  } catch (err) {
    firstError ??= err;
    logger.error("[onRecipeDeleted] photo cleanup failed", {
      recipeId,
      errName: err instanceof Error ? err.name : typeof err,
    });
  }
  try {
    await cleanupRecipeReferences(deps.refs, userId, recipeId, nowMs);
  } catch (err) {
    firstError ??= err;
    logger.error("[onRecipeDeleted] reference cleanup failed", {
      recipeId,
      errName: err instanceof Error ? err.name : typeof err,
    });
  }
  // The minute pass reads the recipe live: a restored recipe keeps its row,
  // one in the trash loses it until a restore writes it back. The mark is
  // also made by `syncPublicRecipe`; this one covers a lost mark there.
  if (deps.markHouseholdIndex !== undefined) {
    try {
      await deps.markHouseholdIndex(userId, recipeId);
    } catch (err) {
      firstError ??= err;
      logger.error("[onRecipeDeleted] household index mark failed", {
        recipeId,
        errName: err instanceof Error ? err.name : typeof err,
      });
    }
  }
  // A recipe in the trash, back in the list, or whose photo-cleanup check
  // failed (`outcome === undefined`) keeps its parked fields and grant: we
  // cannot know if it is in the trash or restored, and the trigger retries.
  if (outcome === undefined || outcome === "kept-for-trash" || outcome === "restored") {
    return firstError;
  }
  await deps.dropParkedFields?.(userId, recipeId);
  if (deps.dropHouseholdGrant === undefined) return firstError;
  try {
    await deps.dropHouseholdGrant(userId, recipeId);
  } catch (err) {
    firstError ??= err;
    logger.error("[onRecipeDeleted] household grant cleanup failed", {
      recipeId,
      errName: err instanceof Error ? err.name : typeof err,
    });
  }
  return firstError;
}

// The existing delete trigger stays deployed until the combined writer has
// been verified in production. Its retirement must follow that deployment.
export async function cleanupDeletedRecipe(
  userId: string,
  recipeId: string,
  data: Record<string, unknown> | undefined,
  deletedAtMs: number,
  finishInvitations?: () => Promise<unknown>,
): Promise<void> {
  const db = getFirestore();
  const bucket = getStorage().bucket();
  const stepError = await onRecipeDeletedEvent(
    {
      db: db as unknown as CleanupDeps["db"],
      bucket,
      feed: db,
      endInvitedSeats: finishInvitations ??
        ((owner, recipe, last) => endSeatsOfDeletedRecipe(db, owner, recipe, last)),
      refs: db as unknown as ReferenceCleanupDb,
      dropHouseholdGrant: (owner, recipe) => deleteRecipeGrant(db, owner, recipe),
      // A combined write already marks the household index, even on failure.
      markHouseholdIndex: finishInvitations ? undefined :
        (owner, recipe) => markRecipeDirty(db, owner, recipe),
      dropParkedFields: (owner, recipe) =>
        deleteParkedOwnerFields(db, bucket, owner, recipe, "onRecipeDeleted"),
    },
    userId, recipeId, data, deletedAtMs, Date.now(),
  );
  if (stepError !== null) throw stepError;
}

export const onRecipeDeleted = onDocumentDeleted(
  // Room for `MAX_REFERENCE_PAGES` of every collection, which the 60 s
  // default is not. retry:true ensures transient storage/Firestore failures
  // are retried rather than leaving orphaned photos or references.
  { document: "users/{userId}/recipes/{recipeId}", retry: true, timeoutSeconds: 300 },
  async (event) => {
    if (isCascadeEventExpired(event.time)) {
      logCascadeAbandoned("onRecipeDeleted", event.time);
      return;
    }
    const { userId, recipeId } = event.params;
    const deletedAtMs = Date.parse(event.time);
    await cleanupDeletedRecipe(
      userId, recipeId, event.data?.data(),
      Number.isFinite(deletedAtMs) ? deletedAtMs : Date.now(),
    );
  },
);
