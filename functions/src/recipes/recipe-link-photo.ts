/**
 * The photo behind an open recipe link (BUT-681): the owner's own photo, made
 * small and written anew, so nothing the camera stored in it (place, time,
 * device) goes along.
 */

import { getStorage } from "firebase-admin/storage";
import pLimit from "p-limit";
import { StorageObject } from "./public-recipe-images";

export const PHOTO_WIDTH = 1200;
export const PHOTO_HEIGHT = 630;
/** `storage.rules` takes photos under 10 MB; more is not one of them. */
const MAX_BYTES = 10 * 1024 * 1024;
/**
 * What the app uploads. An SVG says its own size and can hold far larger
 * pictures, so the bounds below would not hold for it.
 */
const FORMATS = new Set(["jpeg", "png", "webp"]);
/** The app scales photos down before upload; this leaves room for a full one. */
const MAX_PIXELS = 25_000_000;
/**
 * Interlaced, progressive and turned photos are held whole in memory, however
 * small the file is, so what they unpack to is bounded too.
 */
const MAX_UNPACKED_BYTES = 150 * 1024 * 1024;

/** A decoded photo is large, so an instance works on one at a time. */
const oneAtATime = pLimit(1);

/** Null for a file that is no picture of [FORMATS], such as an iPhone HEIC. */
export async function shrinkPhoto(file: Buffer): Promise<Buffer | null> {
  // Loaded here so the other functions of this codebase never start it.
  const { default: sharp } = await import("sharp");
  sharp.cache(false);
  try {
    const { format, width, height, channels, depth } = await sharp(file).metadata();
    if (!FORMATS.has(format ?? "")) return null;
    const pixels = (width ?? Infinity) * (height ?? Infinity);
    const unpacked = pixels * (channels ?? 4) * (depth === "uchar" ? 1 : 2);
    if (pixels > MAX_PIXELS || unpacked > MAX_UNPACKED_BYTES) return null;
    return await sharp(file, { limitInputPixels: MAX_PIXELS, failOn: "error" })
      .rotate()
      .resize(PHOTO_WIDTH, PHOTO_HEIGHT, { fit: "cover" })
      .flatten({ background: "#24382c" })
      .jpeg({ quality: 78, mozjpeg: true })
      .toBuffer();
  } catch {
    return null;
  }
}

/** Null when the photo is gone or unreadable. Throws when Storage fails. */
export function loadLinkPhoto(object: StorageObject): Promise<Buffer | null> {
  return oneAtATime(async () => {
    let file: Buffer;
    try {
      [file] = await getStorage()
        .bucket(object.bucket)
        .file(object.path)
        .download({ start: 0, end: MAX_BYTES });
    } catch (error) {
      // 416 is an empty file.
      if ([404, 416].includes(Number((error as { code?: unknown }).code))) return null;
      throw error;
    }
    return file.length > MAX_BYTES ? null : shrinkPhoto(file);
  });
}
