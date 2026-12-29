/**
 * BUT-2788: deletes the Storage screenshot when a `feedback/{feedbackId}`
 * document is removed (whether by the 12-month Firestore TTL policy on
 * `expireAt` or by an explicit delete).
 *
 * Without this trigger, Firestore TTL removes only the document and leaves
 * `feedback/{uid}/{timestamp}.png` orphaned in Storage past the 12-month
 * retention promised in the privacy policy.
 */

import { onDocumentDeleted } from "firebase-functions/v2/firestore";
import { logger } from "firebase-functions/logger";
import { getStorage } from "firebase-admin/storage";
import {
  feedbackScreenshotPath,
  isNotFound,
  PhotoBucket,
} from "../cleanup/storage-path-guard";
import { hashUid } from "../shared/hash-uid";
import { logCascadeAbandoned } from "../shared/cascade-abandoned";
import {
  CASCADE_TIMEOUT_SECONDS,
  isCascadeEventExpired,
} from "../shared/with-timeout";

export type FeedbackScreenshotDeleteOutcome =
  | "no-data"
  | "no-screenshot"
  | "missing-owner"
  | "refused-path"
  | "deleted"
  | "already-gone";

/**
 * Core handler for a deleted feedback document.
 *
 * Validates that `screenshotUrl` decodes strictly inside `feedback/{userId}/`
 * so a corrupted or forged document field can never delete another folder or
 * another user's files. Treats Storage 404 as idempotent success; rethrows
 * transient Storage errors so the trigger's `retry: true` policy retries.
 */
export async function handleFeedbackDeleted(
  bucket: PhotoBucket,
  feedbackId: string,
  data: Record<string, unknown> | undefined,
): Promise<FeedbackScreenshotDeleteOutcome> {
  if (!data) return "no-data";
  const screenshotUrl = data.screenshotUrl;
  if (typeof screenshotUrl !== "string" || screenshotUrl.length === 0) {
    return "no-screenshot";
  }

  const userId = data.userId;
  if (typeof userId !== "string" || userId.length === 0) {
    logger.warn("[onFeedbackDeleted] screenshot present without owner; skipped", {
      feedbackId,
    });
    return "missing-owner";
  }

  const uidHash = hashUid(userId);
  const filePath = feedbackScreenshotPath(screenshotUrl, userId);
  if (filePath === null) {
    logger.warn("[onFeedbackDeleted] refused screenshot path outside feedback/{uid}/", {
      feedbackId,
      uidHash,
    });
    return "refused-path";
  }

  try {
    await bucket.file(filePath).delete();
    logger.info("[onFeedbackDeleted] deleted feedback screenshot", {
      feedbackId,
      uidHash,
    });
    return "deleted";
  } catch (err) {
    if (isNotFound(err)) {
      logger.info("[onFeedbackDeleted] feedback screenshot already absent", {
        feedbackId,
        uidHash,
      });
      return "already-gone";
    }
    const e = err as { code?: unknown; name?: unknown } | null;
    logger.error("[onFeedbackDeleted] failed to delete feedback screenshot", {
      feedbackId,
      uidHash,
      errCode: e?.code ?? null,
      errName: e?.name ?? typeof err,
    });
    throw err;
  }
}

export const onFeedbackDeleted = onDocumentDeleted(
  {
    document: "feedback/{feedbackId}",
    region: "europe-west1",
    retry: true,
    timeoutSeconds: CASCADE_TIMEOUT_SECONDS,
  },
  async (event) => {
    if (isCascadeEventExpired(event.time)) {
      logCascadeAbandoned("onFeedbackDeleted", event.time);
      return;
    }
    await handleFeedbackDeleted(
      getStorage().bucket(),
      event.params.feedbackId,
      event.data?.data(),
    );
  },
);
