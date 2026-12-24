/**
 * Deletes the photo files a suggestion no longer shows.
 *
 * Someone who suggests a new picture uploads it to their own folder as
 * `suggestion_*`. The file lives as long as a version of the suggestion shows
 * it: it goes when a newer version leaves it out and when the row is deleted,
 * by the TTL or by an erasure. A decided row keeps its photos, since the app
 * still lists it to the person who made it.
 *
 * The links are client-written. A link counts only when it names a
 * `suggestion_*` file among the suggester's own recipe photos in the app's own
 * bucket; everything else in the map, the owner's photos included, is left.
 */

import { Firestore } from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import { OPEN_REPORT_STATUSES, REPORTS } from "../moderation/report-status";
import { Data } from "../recipes/invited-recipe-copy";
import { parseDownloadUrl } from "../recipes/public-recipe-images";
import { suggestedRecipe } from "../recipes/suggested-recipe";
import { Collections } from "../shared/collections";
import {
  deleteUnsharedRecipePhotos,
  PhotoReferenceDb,
  ReadablePhotoBucket,
} from "./photo-references";
import { recipePhotoPath, recipePhotoUrls, recipeThumbnailPaths } from "./storage-path-guard";

const PHOTO_PREFIX = "suggestion_";
const CALLER = "suggestionPhotos";

/** Files handled per write, since the map is client-written. */
export const MAX_SUGGESTION_PHOTOS = 20;

/** Rows of one suggester read to see what else shows a file. A full page counts as no answer. */
export const MAX_SUGGESTION_ROWS = 50;

export interface SuggestionPhotoDeps {
  db: Firestore;
  bucket: ReadablePhotoBucket & { name: string };
}

export type SuggestionPhotoOutcome = "none" | "reported" | "too_many_rows" | "handled";

/** Thrown so the trigger runs again: the row may be gone, and nothing asks later. */
export class SuggestionPhotosLeftError extends Error {
  constructor() {
    super("suggestion photos not deleted");
    this.name = "SuggestionPhotosLeftError";
  }
}

/** Object path to link, for the suggester's own suggestion photos in [row]. */
export function suggestionPhotos(row: Data | null, bucketName: string): Map<string, string> {
  const photos = new Map<string, string>();
  const recipe = row ? suggestedRecipe(row) : null;
  const uid: unknown = row?.suggesterId;
  if (!recipe || typeof uid !== "string") return photos;
  for (const url of recipePhotoUrls(recipe)) {
    const source = parseDownloadUrl(url);
    const path = recipePhotoPath(url, uid);
    if (!source || source.bucket !== bucketName || path === null || path !== source.path) continue;
    if (!path.slice(path.lastIndexOf("/") + 1).startsWith(PHOTO_PREFIX)) continue;
    if (!photos.has(path)) photos.set(path, url);
  }
  return photos;
}

async function hasOpenReport(db: Firestore, suggestionId: string): Promise<boolean> {
  const snap = await db
    .collection(REPORTS)
    .where("contentType", "==", "recipe_suggestion")
    .where("contentId", "==", suggestionId)
    .where("status", "in", [...OPEN_REPORT_STATUSES])
    .limit(1)
    .get();
  return !snap.empty;
}

/** Everything a delete of [path] takes. */
function filesOf(path: string): string[] {
  return [path, ...recipeThumbnailPaths(path)];
}

/**
 * Deletes what [before] showed and [after] does not. The suggester's rows are
 * read as they are now, so a photo that is back in this one, or in another,
 * stays. Costs no read for a write that drops no such photo.
 */
export async function deleteDroppedSuggestionPhotos(
  deps: SuggestionPhotoDeps,
  suggestionId: string,
  before: Data | null,
  after: Data | null,
): Promise<SuggestionPhotoOutcome> {
  const { db, bucket } = deps;
  const kept = suggestionPhotos(after, bucket.name);
  const all = [...suggestionPhotos(before, bucket.name)].filter(([path]) => !kept.has(path));
  const dropped = all.slice(0, MAX_SUGGESTION_PHOTOS);
  if (all.length > dropped.length) {
    logger.warn(`[${CALLER}] photos over the limit left in place`, {
      suggestionId, left: all.length - dropped.length,
    });
  }
  if (!before || dropped.length === 0) return "none";

  if (await hasOpenReport(db, suggestionId)) {
    logger.info(`[${CALLER}] kept, a report is open`, { suggestionId, photos: dropped.length });
    return "reported";
  }

  const uid = before.suggesterId as string;
  const rows = await db
    .collection(Collections.recipeSuggestions)
    .where("suggesterId", "==", uid)
    .limit(MAX_SUGGESTION_ROWS)
    .get();
  if (rows.size >= MAX_SUGGESTION_ROWS) {
    logger.warn(`[${CALLER}] kept, too many suggestions to check`, { suggestionId });
    return "too_many_rows";
  }
  const shown = new Set(
    rows.docs.flatMap((row) => [...suggestionPhotos(row.data(), bucket.name).keys()]),
  );
  const urls = dropped
    .filter(([path]) => !filesOf(path).some((file) => shown.has(file)))
    .map(([, url]) => url);
  if (urls.length === 0) return "none";

  const result = await deleteUnsharedRecipePhotos(
    db as unknown as PhotoReferenceDb, bucket, uid, urls, CALLER,
  );
  logger.info(`[${CALLER}] handled`, { suggestionId, ...result });
  if (result.checkFailed || result.failed > 0) throw new SuggestionPhotosLeftError();
  return "handled";
}
