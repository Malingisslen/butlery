/**
 * BUT-780: Cloud Storage `onObjectFinalized` trigger that verifies uploaded
 * objects match a known image format by magic-byte signature.
 *
 * Why magic-byte over Content-Type alone:
 * - The Storage rule already restricts `contentType` to a whitelist
 *   (image/jpeg|png|webp|heic|heif), but a malicious client can spoof
 *   Content-Type. The bytes themselves don't lie.
 * - SVG-with-embedded-script is the canonical XSS vector here; the rule
 *   layer rejects `image/svg+xml`, this CF rejects bytes that LOOK like SVG
 *   regardless of declared MIME.
 *
 * BUT-818: an image that passes the byte gate under `users/` then goes through
 * Vision SafeSearch (`safe-search.ts`); an explicit one is moved to the
 * client-unreachable `quarantine/` prefix.
 *
 * Behavior on mismatch:
 * - Delete the object via Admin SDK (bypasses rules).
 * - Write an `audit_logs` entry with `operation: 'storage_upload_rejected'`
 *   and the rejection reason. Subject = uploader UID (read from object
 *   metadata `uploadedBy` when present, falls back to inferring from the
 *   object name path `users/{uid}/...`).
 */

import { onObjectFinalized, StorageEvent } from "firebase-functions/v2/storage";
import { logger } from "firebase-functions/logger";
import { FieldValue, Firestore, getFirestore } from "firebase-admin/firestore";
import { getStorage } from "firebase-admin/storage";
import type { Bucket } from "@google-cloud/storage";
import { deleteIfOwnerErased } from "./erased-owner-upload";
import { QUARANTINE_PREFIX } from "../account/cascade/storage";
import {
  SafeSearchAnnotate,
  SafeSearchScores,
  scanOnce,
  shouldScan,
  visionAnnotate,
} from "./safe-search";
import { chooseReportId, fileImageDecision, newImageReportId } from "./image-decision";
import { defaultPushDeps, Notice, pushNotices } from "../moderation/moderation-notices";
import { isCascadeEventExpired } from "../shared/with-timeout";
import { logCascadeAbandoned } from "../shared/cascade-abandoned";

// First few bytes of supported formats. Source:
// - JPEG:  FF D8 FF
// - PNG:   89 50 4E 47 0D 0A 1A 0A
// - WebP:  RIFF........WEBP  (52 49 46 46 .. 57 45 42 50 at bytes 0-3 + 8-11)
// - HEIC/HEIF: bytes 4-11 = "ftypheic" / "ftypheix" / "ftypmif1" / "ftypmsf1" / "ftyphevc" / "ftyphevx"
//
// Keep this set in sync with `storage.rules` `isValidImage()` allow-list.
const SUPPORTED = ["jpeg", "png", "webp", "heic"] as const;
type SupportedFormat = typeof SUPPORTED[number];

// Read enough to cover the longest signature we check (HEIF ftyp box at
// bytes 4-11 needs 12 bytes; round up to 32 for headroom against future
// additions like AVIF if we ever opt back in).
const HEAD_BYTES = 32;

/**
 * Returns the format detected from the magic bytes, or null when the
 * payload doesn't match any supported format. Public for unit tests.
 */
export function detectFormat(head: Buffer): SupportedFormat | null {
  if (head.length < 4) return null;

  // JPEG — FF D8 FF
  if (head[0] === 0xff && head[1] === 0xd8 && head[2] === 0xff) return "jpeg";

  // PNG — 89 50 4E 47 0D 0A 1A 0A
  if (
    head.length >= 8 &&
    head[0] === 0x89 &&
    head[1] === 0x50 &&
    head[2] === 0x4e &&
    head[3] === 0x47 &&
    head[4] === 0x0d &&
    head[5] === 0x0a &&
    head[6] === 0x1a &&
    head[7] === 0x0a
  ) {
    return "png";
  }

  // WebP — RIFF....WEBP (size in bytes 4-7, format marker at bytes 8-11)
  if (
    head.length >= 12 &&
    head.toString("ascii", 0, 4) === "RIFF" &&
    head.toString("ascii", 8, 12) === "WEBP"
  ) {
    return "webp";
  }

  // HEIC / HEIF — ftyp box at bytes 4-11. Several brand codes count as HEIC.
  if (head.length >= 12 && head.toString("ascii", 4, 8) === "ftyp") {
    const brand = head.toString("ascii", 8, 12);
    if (
      brand === "heic" ||
      brand === "heix" ||
      brand === "mif1" ||
      brand === "msf1" ||
      brand === "hevc" ||
      brand === "hevx"
    ) {
      return "heic";
    }
  }

  return null;
}

/** Map a content-type to the SupportedFormat label used by `detectFormat`. */
function contentTypeToFormat(ct: string | undefined): SupportedFormat | null {
  switch (ct) {
    case "image/jpeg":
    case "image/jpg":
      return "jpeg";
    case "image/png":
      return "png";
    case "image/webp":
      return "webp";
    case "image/heic":
    case "image/heif":
      return "heic";
    default:
      return null;
  }
}

/**
 * Infer the uploader uid from the object metadata or the object path.
 * Object path conventions in storage.rules:
 *   users/{uid}/avatars/...
 *   users/{uid}/recipes/...
 *   feedback/{uid}/...
 */
export function resolveUploaderUid(
  metadata: Record<string, string> | undefined,
  objectName: string | undefined
): string | null {
  if (metadata?.uploadedBy) return metadata.uploadedBy;
  if (!objectName) return null;
  const parts = objectName.split("/");
  if (parts[0] === "users" && parts.length >= 2) return parts[1] || null;
  if (parts[0] === "feedback" && parts.length >= 2) return parts[1] || null;
  return null;
}

interface RejectArgs {
  bucket: string;
  name: string;
  contentType: string | undefined;
  uploaderUid: string | null;
  reason: string;
}

async function rejectAndAudit(
  args: RejectArgs,
  bucketHandle: Bucket,
  db: Firestore
): Promise<void> {
  const file = bucketHandle.file(args.name);
  try {
    await file.delete({ ignoreNotFound: true });
  } catch (err) {
    logger.error("[moderateUpload] failed to delete rejected object", {
      bucket: args.bucket,
      name: args.name,
      err,
    });
    // Continue to audit anyway — the rejection record is more important than
    // the cleanup; ops can re-run a sweep if delete fails.
  }

  // Log at error level so the alert pipeline catches a sustained spike.
  if (!args.uploaderUid) {
    logger.error("[moderateUpload] rejected upload with unresolvable uploader", {
      bucket: args.bucket,
      name: args.name,
      reason: args.reason,
    });
  }

  await db.collection("audit_logs").add({
    userId: args.uploaderUid ?? "unknown",
    operation: "storage_upload_rejected",
    resourceType: "storage_object",
    resourceId: args.name,
    granted: false,
    timestamp: FieldValue.serverTimestamp(),
    metadata: {
      bucket: args.bucket,
      contentType: args.contentType ?? null,
      reason: args.reason,
    },
  });

  logger.warn("[moderateUpload] rejected upload", {
    bucket: args.bucket,
    name: args.name,
    contentType: args.contentType,
    uploaderUid: args.uploaderUid,
    reason: args.reason,
  });
}

function errorCodeOf(err: unknown): number | string | null {
  const code = (err as { code?: unknown } | null)?.code;
  return typeof code === "number" || typeof code === "string" ? code : null;
}

/** What the handler reads and writes through, so the unit suite can fake it. */
export interface ModerateUploadDeps {
  db: Firestore;
  bucket: (name: string) => Bucket;
  /** Seam: the unit suite has no Auth emulator. */
  ownerExists?: (uid: string) => Promise<boolean>;
  annotate: SafeSearchAnnotate;
  push: (notices: Notice[]) => Promise<void>;
  /** Seam: the decision's time and its grouping window. */
  now?: () => Date;
  /** Seams: the unit suite's Firestore fake has no `reports`; the emulator suite runs the real ones. */
  chooseCase?: typeof chooseReportId;
  fileDecision?: typeof fileImageDecision;
  /** Event emission time from CloudEvents, used to bound retries. */
  eventTime?: string;
}

/**
 * The prefixes storage.rules lets a client write. Anything else was written
 * by the server (e.g. `ops/resets/*.json`, `models/`, our own `quarantine/`
 * copies) and is not a client's to be judged — before this list the byte gate
 * deleted the reset script's JSON record as a non-image.
 */
const CLIENT_WRITABLE_PREFIXES = ["users/", "feedback/", "corpus/"];

/** The object's first download token, so a granted appeal restores the same URL. */
function firstToken(metadata: Record<string, string> | undefined): string | null {
  const token = String(metadata?.firebaseStorageDownloadTokens ?? "").split(",")[0];
  return token.length > 0 ? token : null;
}

/** True once the image is in quarantine; false when it was left in place or was already gone. */
async function quarantine(
  args: {
    bucket: string;
    name: string;
    ownerUid: string;
    scores: SafeSearchScores;
    reportId: string;
    originalToken: string | null;
  },
  bucketHandle: Bucket,
  db: Firestore
): Promise<boolean> {
  const source = bucketHandle.file(args.name);
  const dest = bucketHandle.file(QUARANTINE_PREFIX + args.name);
  // Takes a copy out of its case, so neither the owner's decision nor the
  // sweep is filed about an image that is still visible. The copy itself stays
  // as evidence until the sweep deletes it.
  const detach = () =>
    dest.setMetadata({ metadata: { reportId: null } }).then(() => undefined, () => undefined);
  let copied = false;
  try {
    await source.copy(dest, {
      metadata: {
        originalPath: args.name,
        ownerUid: args.ownerUid,
        reportId: args.reportId,
        // The quarantine copy is unreachable to clients, so keeping the
        // token here exposes nothing; restoring it keeps the app's stored URL.
        ...(args.originalToken ? { originalToken: args.originalToken } : {}),
        ...args.scores,
      },
    });
    copied = true;
    await dest.setMetadata({ metadata: { firebaseStorageDownloadTokens: null } });
  } catch (err) {
    if (copied) await detach();
    // Object names carry the uid, and the raw error repeats them.
    const errorCode = errorCodeOf(err);
    if (errorCode === 404 || errorCode === "404") {
      logger.info("[moderateUpload] explicit object deleted before quarantine", {
        bucket: args.bucket,
      });
      return false;
    }
    logger.error("[moderateUpload] quarantine copy failed; will retry", {
      bucket: args.bucket,
      errorCode,
    });
    throw err;
  }
  // Copy before delete: a failed delete leaves a visible image plus evidence,
  // a delete without the copy would leave nothing to restore on appeal.
  try {
    await source.delete({ ignoreNotFound: true });
  } catch (err) {
    logger.error("[moderateUpload] quarantined original could not be deleted; will retry", {
      bucket: args.bucket,
      errorCode: errorCodeOf(err),
    });
    await detach();
    throw err;
  }

  await db.collection("audit_logs").add({
    userId: args.ownerUid,
    operation: "storage_upload_quarantined",
    resourceType: "storage_object",
    resourceId: args.name,
    granted: false,
    timestamp: FieldValue.serverTimestamp(),
    metadata: { bucket: args.bucket, reason: "safe_search", ...args.scores },
  });
  logger.warn("[moderateUpload] quarantined explicit upload", {
    bucket: args.bucket,
    report_prefix: args.reportId.slice(0, 16),
    ...args.scores,
  });
  return true;
}

export async function handleFinalizedObject(
  obj: StorageEvent["data"],
  deps: ModerateUploadDeps
): Promise<void> {
  // With retry: true, abandon events past the retry age window so a
  // deterministic failure cannot spin for the full 7-day Eventarc horizon.
  if (isCascadeEventExpired(deps.eventTime)) {
    logCascadeAbandoned("moderateUpload", deps.eventTime);
    return;
  }

  const name = obj.name;
  if (!name) return; // pathologically empty event; nothing to act on.

  if (!CLIENT_WRITABLE_PREFIXES.some((prefix) => name.startsWith(prefix))) return;

  const bucketName = obj.bucket;

  // BUT-2294: an upload that lands after its owner's erasure is deleted
  // before anything else runs — before the byte download, which would read
  // a doomed object, and before `rejectAndAudit`, whose row would carry the
  // erased uid. The owner comes from the PATH alone (no metadata), because
  // `uploadedBy` is client-written.
  const pathOwner = name.startsWith("users/")
    ? resolveUploaderUid(undefined, name)
    : null;
  if (
    pathOwner !== null &&
    (await deleteIfOwnerErased(
      { bucketName, name, uid: pathOwner },
      {
        db: deps.db,
        bucket: deps.bucket(bucketName),
        ownerExists: deps.ownerExists,
      },
    ))
  ) {
    return;
  }

  const contentType = obj.contentType;
  const uploaderUid = resolveUploaderUid(obj.metadata, name);

  const declared = contentTypeToFormat(contentType);
  if (declared === null) {
    // The Storage rule should have rejected this at write time. If we
    // see it here, either the rule was bypassed (admin SDK upload) or
    // the rule changed without the CF being updated. Reject in both
    // cases — keep the two layers in agreement.
    await rejectAndAudit(
      {
        bucket: bucketName,
        name,
        contentType,
        uploaderUid,
        reason: "unsupported_content_type",
      },
      deps.bucket(bucketName),
      deps.db
    );
    return;
  }

  const bucket = deps.bucket(bucketName);
  let head: Buffer;
  try {
    const [downloaded] = await bucket
      .file(name)
      .download({ start: 0, end: HEAD_BYTES - 1 });
    head = downloaded;
  } catch (err) {
    // The object name carries the uploader's uid, and the full error repeats it.
    const errorCode = errorCodeOf(err);
    if (errorCode === 404 || errorCode === "404") {
      // The owner may delete an image before this trigger reads it; with
      // nothing left to review there is nothing to report.
      logger.info("[moderateUpload] object deleted before it was read", {
        bucket: bucketName,
      });
      return;
    }
    logger.error("[moderateUpload] failed to read head bytes; will retry", {
      bucket: bucketName,
      errorCode,
    });
    // Fail closed via retry: throw so Eventarc retries transient Storage/SDK
    // read errors instead of silently leaving an unverified object live.
    throw err;
  }

  const detected = detectFormat(head);
  if (detected === null) {
    await rejectAndAudit(
      {
        bucket: bucketName,
        name,
        contentType,
        uploaderUid,
        reason: "magic_byte_unrecognized",
      },
      bucket,
      deps.db
    );
    return;
  }

  if (detected !== declared) {
    await rejectAndAudit(
      {
        bucket: bucketName,
        name,
        contentType,
        uploaderUid,
        reason: `magic_byte_mismatch_declared_${declared}_actual_${detected}`,
      },
      bucket,
      deps.db
    );
    return;
  }

  // shouldScan admits only users/, so the path owner is set. The owner comes
  // from the PATH, never `uploadedBy`, which the client writes.
  if (!shouldScan(name) || pathOwner === null) return;
  const scan = await scanOnce(
    { bucketName, name, md5Hash: obj.md5Hash, crc32c: obj.crc32c, size: obj.size },
    { db: deps.db, annotate: deps.annotate }
  );
  if (!scan?.explicit) return;
  const now = deps.now?.() ?? new Date();
  let reportId: string;
  try {
    reportId = await (deps.chooseCase ?? chooseReportId)(deps.db, bucket, pathOwner, now);
  } catch (err) {
    // Grouping is a convenience; the quarantine is not.
    logger.warn("[moderateUpload] case pointer unavailable; filing a case of its own", {
      bucket: bucketName,
      errorCode: errorCodeOf(err),
    });
    reportId = newImageReportId();
  }
  const moved = await quarantine(
    {
      bucket: bucketName,
      name,
      ownerUid: pathOwner,
      scores: scan.scores,
      reportId,
      originalToken: firstToken(obj.metadata),
    },
    bucket,
    deps.db
  );
  if (!moved) return;
  // After the move, so the owner is never told about an image still visible.
  try {
    await (deps.fileDecision ?? fileImageDecision)(
      { reportId, ownerUid: pathOwner, now },
      { db: deps.db, push: deps.push },
    );
  } catch (err) {
    // This trigger has no retries; the weekly quarantine sweep files any
    // decision a quarantined image is still missing.
    logger.error("[moderateUpload] image decision not filed; the sweep will retry", {
      report_prefix: reportId.slice(0, 16),
      errorCode: errorCodeOf(err),
    });
  }
}

export const moderateUpload = onObjectFinalized(
  {
    region: "europe-west1",
    memory: "256MiB",
    timeoutSeconds: 60,
    retry: true,
  },
  async (event: StorageEvent) =>
    handleFinalizedObject(event.data, {
      db: getFirestore(),
      bucket: (name) => getStorage().bucket(name),
      annotate: visionAnnotate,
      push: (notices) => pushNotices(notices, defaultPushDeps(getFirestore())),
      eventTime: event.time,
    })
);
