/**
 * BUT-2635: deletes a gone recipe's photo files, except those another of the
 * owner's recipes, trash copies or parked owner fields still shows. Two
 * records can point at one file when a copied recipe kept the original's links
 * (BUT-2618).
 *
 * Copies of the deleted recipe itself in shares, menus, week plans and the
 * feed do not count: they would keep a deleted photo visible to others.
 */

import { logger } from "firebase-functions/logger";
import {
  deleteRecipePhotos,
  isNotFound,
  PhotoBucket,
  PhotoDeleteResult,
  recipePhotoPath,
  recipePhotoUrls,
  recipeThumbnailPaths,
} from "./storage-path-guard";

/** The Firestore calls the check makes, so tests can fake them. */
export interface PhotoReferenceDb {
  collection(path: string): {
    where(field: string, op: "in" | "array-contains-any", value: unknown): {
      limit(n: number): {
        get(): Promise<{ docs: { data(): Record<string, unknown> | undefined }[] }>;
      };
    };
  };
}

export interface ReadablePhotoBucket extends PhotoBucket {
  file(path: string): {
    delete(): Promise<unknown>;
    getMetadata(): Promise<unknown>;
  };
}

/**
 * Where the owner's records keep photo links: nested and legacy flat recipes,
 * the same two shapes inside a trash copy, and the heirloom scan parked while
 * a recipe is shared (`RecipeOwnerFields`).
 */
const LINK_FIELDS: Record<string, readonly string[]> = {
  recipes: [
    "core.imageUrls",
    "core.thumbnailUrl",
    "core.heirloom.sourceImageUrl",
    "imageUrls",
    "thumbnailUrl",
    "heirloom.sourceImageUrl",
  ],
  trash: [
    "payload.core.imageUrls",
    "payload.core.thumbnailUrl",
    "payload.core.heirloom.sourceImageUrl",
    "payload.imageUrls",
    "payload.thumbnailUrl",
    "payload.heirloom.sourceImageUrl",
    "thumbnailUrl",
  ],
  settings: ["core.heirloom.sourceImageUrl"],
};

/** Firestore's limit on the values of one `in` or `array-contains-any`. */
const VALUES_PER_QUERY = 30;

/** Bounds the read on hostile input. A full page counts as no answer. */
export const MAX_HOLDERS = 50;

// The same address with and without its port.
const HOSTS = [
  "https://firebasestorage.googleapis.com",
  "https://firebasestorage.googleapis.com:443",
];

function bucketNameIn(url: string): string {
  const name = /^(?:gs:\/\/([^/]+)\/|https?:\/\/[^/]+\/v0\/b\/([^/]+)\/o\/)/.exec(url);
  const found = name?.[1] ?? name?.[2];
  if (found === undefined) throw new Error("photo link names no bucket");
  return found;
}

/** The file's download tokens, or null when there is no such file. */
async function downloadTokens(
  bucket: ReadablePhotoBucket,
  path: string,
): Promise<string[] | null> {
  try {
    const [meta] = (await bucket.file(path).getMetadata()) as [
      { metadata?: Record<string, unknown> } | undefined,
    ];
    const tokens = meta?.metadata?.firebaseStorageDownloadTokens;
    return typeof tokens === "string" ? tokens.split(",").filter(Boolean) : [];
  } catch (err) {
    if (isNotFound(err)) return null;
    throw err;
  }
}

/**
 * Every link that can show a file the delete of [urls] would remove. A
 * download link works only with one of the file's own tokens, so links that
 * differ in their query string are covered without reading every recipe.
 */
async function linksToFiles(
  bucket: ReadablePhotoBucket,
  uid: string,
  urls: string[],
): Promise<string[]> {
  const links = new Set<string>();
  const files = new Map<string, Set<string>>();
  for (const url of urls) {
    const photo = recipePhotoPath(url, uid);
    if (photo === null) continue;
    links.add(url);
    for (const path of [photo, ...recipeThumbnailPaths(photo)]) {
      const buckets = files.get(path) ?? new Set<string>();
      files.set(path, buckets.add(bucketNameIn(url)));
    }
  }
  let anyFile = false;
  await Promise.all(
    [...files].map(async ([path, buckets]) => {
      const tokens = await downloadTokens(bucket, path);
      if (tokens === null) return;
      anyFile = true;
      for (const name of buckets) {
        for (const host of HOSTS) {
          for (const token of tokens) {
            links.add(
              `${host}/v0/b/${name}/o/${encodeURIComponent(path)}?alt=media&token=${token}`,
            );
          }
        }
      }
    }),
  );
  return anyFile ? [...links] : [];
}

/** The photo links of a recipe, trash copy or parked document, in any shape. */
function linksIn(data: Record<string, unknown> | undefined): string[] {
  const payload = data?.payload as Record<string, unknown> | null | undefined;
  return [data, data?.core, payload, payload?.core].flatMap((core) =>
    recipePhotoUrls({ core }),
  );
}

/** The files of [uid] that the records holding one of [links] show. */
async function filesShown(
  db: PhotoReferenceDb,
  uid: string,
  links: string[],
): Promise<Set<string>> {
  const queries: Promise<{ docs: { data(): Record<string, unknown> | undefined }[] }>[] = [];
  for (let i = 0; i < links.length; i += VALUES_PER_QUERY) {
    const values = links.slice(i, i + VALUES_PER_QUERY);
    for (const [collection, fields] of Object.entries(LINK_FIELDS)) {
      for (const field of fields) {
        const op = field.endsWith("imageUrls") ? "array-contains-any" : "in";
        queries.push(
          db.collection(`users/${uid}/${collection}`)
            .where(field, op, values).limit(MAX_HOLDERS).get(),
        );
      }
    }
  }
  const shown = new Set<string>();
  for (const { docs } of await Promise.all(queries)) {
    if (docs.length >= MAX_HOLDERS) throw new Error("too many records to check");
    for (const link of docs.flatMap((doc) => linksIn(doc.data()))) {
      const photo = recipePhotoPath(link, uid);
      if (photo === null) continue;
      for (const path of [photo, ...recipeThumbnailPaths(photo)]) shown.add(path);
    }
  }
  return shown;
}

export interface UnsharedDeleteResult extends PhotoDeleteResult {
  /**
   * Links whose photo or thumbnail was left, as shown elsewhere or because of a
   * failed check.
   */
  kept: number;
  /** Set when nothing was deleted because the check itself failed. */
  checkFailed?: true;
}

/**
 * [deleteRecipePhotos] without the files another record of [uid]'s shows. Call
 * it once the record being cleaned up is gone, or that record keeps them. When
 * the check fails, every file is kept and the error logged.
 */
export async function deleteUnsharedRecipePhotos(
  db: PhotoReferenceDb,
  bucket: ReadablePhotoBucket,
  uid: string,
  urls: string[],
  caller: string,
): Promise<UnsharedDeleteResult> {
  let shown: Set<string>;
  try {
    const links = await linksToFiles(bucket, uid, urls);
    shown = links.length === 0 ? new Set() : await filesShown(db, uid, links);
  } catch (err) {
    logger.error(`[${caller}] photos kept, could not check who shows them`, {
      uid_prefix: uid.slice(0, 6),
      errName: err instanceof Error ? err.name : typeof err,
      errCode: (err as { code?: unknown } | null)?.code,
    });
    return { deleted: 0, failed: 0, kept: urls.length, checkFailed: true };
  }
  const kept = urls.filter((url) => {
    const photo = recipePhotoPath(url, uid);
    return (
      photo !== null &&
      [photo, ...recipeThumbnailPaths(photo)].some((path) => shown.has(path))
    );
  });
  const result = await deleteRecipePhotos(bucket, uid, urls, caller, shown);
  return { ...result, kept: kept.length };
}
