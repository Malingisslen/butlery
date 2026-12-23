/**
 * Gives the person who keeps an ended invitation their own photo files, so the
 * owner deleting the recipe does not take the pictures from them (BUT-2618's
 * call for saved copies).
 */

import { randomUUID } from "crypto";
import { getStorage } from "firebase-admin/storage";
import { logger } from "firebase-functions/logger";
import { parseDownloadUrl } from "./public-recipe-images";

const TOKEN_KEY = "firebaseStorageDownloadTokens";

export interface CopiedPhoto {
  /** The new link, or the old one when it is not the owner's file. Null when the file is gone. */
  url: string | null;
  /** The object to delete if no recipe came out of it. */
  path: string | null;
}

export interface InvitedPhotoStore {
  copy(ownerId: string, userId: string, sourceUrl: string): Promise<CopiedPhoto>;
  remove(paths: readonly string[]): Promise<void>;
}

/**
 * The `shared_` prefix keeps the file off the new owner's public profile
 * (`COPIED_FROM_ANOTHER` in `public-recipe-copy.ts`). [stem] is new for every
 * copy, so two runs ending the same seat never share a file, and the one that
 * lost can delete its own.
 */
export function invitedPhotoPath(userId: string, sourcePath: string, stem: string): string {
  const file = sourcePath.split("/").pop() ?? "";
  const ext = /\.[A-Za-z0-9]{1,5}$/.exec(file)?.[0] ?? "";
  return sourcePath.includes("/recipes/thumbnails/")
    ? `users/${userId}/recipes/thumbnails/shared_${stem}_thumb${ext}`
    : `users/${userId}/recipes/shared_${stem}${ext}`;
}

/**
 * The owner's own file in the app's bucket, or null. The link is
 * owner-written and the service account reads everyone's files, so a link to
 * somebody else's object is left as the link it is, never copied.
 */
export function ownerPhotoPath(url: string, ownerId: string, bucketName: string): string | null {
  const source = parseDownloadUrl(url);
  if (!source || source.bucket !== bucketName) return null;
  if (!source.path.startsWith(`users/${ownerId}/`) || source.path.includes("..")) return null;
  return source.path;
}

export const storageInvitedPhotos: InvitedPhotoStore = {
  async copy(ownerId, userId, sourceUrl) {
    const bucket = getStorage().bucket();
    const sourcePath = ownerPhotoPath(sourceUrl, ownerId, bucket.name);
    if (!sourcePath) return { url: sourceUrl, path: null };
    const source = bucket.file(sourcePath);
    const [exists] = await source.exists();
    if (!exists) return { url: null, path: null };
    const path = invitedPhotoPath(userId, sourcePath, randomUUID());
    const token = randomUUID();
    await source.copy(bucket.file(path), { metadata: { [TOKEN_KEY]: token } });
    return {
      url:
        `https://firebasestorage.googleapis.com/v0/b/${encodeURIComponent(bucket.name)}` +
        `/o/${encodeURIComponent(path)}?alt=media&token=${token}`,
      path,
    };
  },

  async remove(paths) {
    const bucket = getStorage().bucket();
    await Promise.all(
      paths.map(async (path) => {
        try {
          await bucket.file(path).delete({ ignoreNotFound: true });
        } catch (err) {
          logger.error("[recipe-invitations] unused photo copy not deleted", {
            errCode: (err as { code?: unknown } | null)?.code ?? null,
          });
        }
      }),
    );
  },
};
