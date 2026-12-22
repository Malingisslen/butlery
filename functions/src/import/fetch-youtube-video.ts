/**
 * BUT-2609: the title and description of one YouTube video, read through the
 * YouTube Data API.
 *
 * The client names a video by id, never by address, so it cannot point the
 * server at another host. Nothing read from YouTube is stored here, and the
 * log line carries neither the text, the video id nor the user.
 *
 * Not `withRateLimit`: that also draws on the shared AI budget, and no AI is
 * called here.
 */

import { getFirestore } from "firebase-admin/firestore";
import { onCall, HttpsError, type CallableRequest } from "firebase-functions/v2/https";
import { logger } from "firebase-functions/logger";
import { withGuestImportQuota } from "../llm/guest-import-quota";
import {
  checkRateLimit,
  enforceRateLimit,
  type RateLimitCheckResult,
} from "../middleware/rate_limiter";
import { WEB_CALLABLE_ORIGINS } from "../shared/web-origins";

export const RATE_LIMIT_KEY = "fetchYoutubeVideo";
export const GLOBAL_RATE_LIMIT_KEY = "fetchYoutubeVideoGlobal";
// The subject the shared bucket is kept under; no uid is this string.
export const GLOBAL_RATE_LIMIT_SUBJECT = "all-users";

const VIDEO_ID = /^[A-Za-z0-9_-]{11}$/;
const ENDPOINT = "https://www.googleapis.com/youtube/v3/videos";
export const REQUEST_TIMEOUT_MS = 8000;
export const MAX_ATTEMPTS = 2;

export interface FetchYoutubeVideoRequest {
  videoId?: unknown;
  /** Names the import a guest's call belongs to (guest-import-quota.ts). */
  guestImportId?: string;
}

export type FetchYoutubeVideoResponse =
  | { success: true; estimatedCost: 0; status: "ok"; title: string; description: string }
  | { success: false; estimatedCost: 0; status: "not_found" | "quota" | "unavailable" };

type FailureStatus = Exclude<FetchYoutubeVideoResponse["status"], "ok">;

export interface FetchYoutubeVideoDeps {
  /** Charges the caller's own bucket; throws when it is empty. */
  chargeUser: (uid: string) => Promise<void>;
  /** Charges the bucket all callers share, once per request to YouTube. */
  chargeShared: () => Promise<RateLimitCheckResult>;
  /** `system/config.youtubeFetchEnabled`; anything but `false` is on. */
  isEnabled: () => Promise<boolean>;
  /** Empty when the secret is missing. */
  apiKey: () => string;
  fetch: typeof fetch;
  timeoutMs: number;
}

/** What one call came to. `cause` is a fixed code for the log, never text
 *  from an error: a rejected header or address can quote the key. */
type Outcome =
  | { status: "ok"; title: string; description: string; httpStatus: number }
  | { status: FailureStatus; cause: string; httpStatus?: number };

export async function handleFetchYoutubeVideo(
  request: CallableRequest<FetchYoutubeVideoRequest>,
  deps: FetchYoutubeVideoDeps,
): Promise<FetchYoutubeVideoResponse> {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Du måste vara inloggad för att använda denna funktion.");
  }
  const videoId = request.data?.videoId;
  if (typeof videoId !== "string" || !VIDEO_ID.test(videoId)) {
    throw new HttpsError("invalid-argument", "invalid-video-id");
  }
  await deps.chargeUser(request.auth.uid);

  const startMs = Date.now();
  const outcome = await lookUp(videoId, deps);
  logger.info("fetch_youtube_video.complete", {
    event: "fetch_youtube_video.complete",
    status: outcome.status,
    durationMs: Date.now() - startMs,
    ...(outcome.status === "ok" ? {} : { cause: outcome.cause }),
    ...(outcome.httpStatus === undefined ? {} : { httpStatus: outcome.httpStatus }),
  });
  return outcome.status === "ok"
    ? {
        success: true,
        estimatedCost: 0,
        status: "ok",
        title: outcome.title,
        description: outcome.description,
      }
    : { success: false, estimatedCost: 0, status: outcome.status };
}

async function lookUp(videoId: string, deps: FetchYoutubeVideoDeps): Promise<Outcome> {
  let enabled: boolean;
  try {
    enabled = await deps.isEnabled();
  } catch {
    // An unreadable switch may be an off switch.
    return { status: "unavailable", cause: "config_unreadable" };
  }
  if (!enabled) return { status: "unavailable", cause: "switched_off" };

  const key = deps.apiKey().trim();
  if (!key) return { status: "unavailable", cause: "no_api_key" };

  let outcome: Outcome = { status: "unavailable", cause: "no_attempt" };
  for (let attempt = 1; attempt <= MAX_ATTEMPTS; attempt++) {
    // Charged before every request, the retry included: YouTube counts both.
    const shared = await deps.chargeShared();
    if (!shared.allowed) {
      return shared.unavailable
        ? { status: "unavailable", cause: "shared_cap_unreadable" }
        : { status: "quota", cause: "shared_cap" };
    }
    outcome = await requestOnce(videoId, key, deps);
    const retryable = outcome.httpStatus !== undefined && outcome.httpStatus >= 500;
    if (!retryable) return outcome;
  }
  return outcome;
}

async function requestOnce(
  videoId: string,
  key: string,
  deps: FetchYoutubeVideoDeps,
): Promise<Outcome> {
  const url = new URL(ENDPOINT);
  url.searchParams.set("part", "snippet");
  url.searchParams.set("id", videoId);
  url.searchParams.set("fields", "items(id,snippet(title,description))");

  // Held until the body is read, so a stalled body is cut off as well.
  const abort = new AbortController();
  const timer = setTimeout(() => abort.abort(), deps.timeoutMs);
  let httpStatus: number | undefined;
  try {
    const response = await deps.fetch(url.toString(), {
      headers: { "x-goog-api-key": key },
      // fetch keeps a custom header across a redirect, so following one could
      // hand the key to another host.
      redirect: "error",
      signal: abort.signal,
    });
    httpStatus = response.status;
    if (response.status === 403 && isQuotaExceeded(await response.json())) {
      return { status: "quota", cause: "youtube_quota", httpStatus };
    }
    if (!response.ok) return { status: "unavailable", cause: "http_error", httpStatus };
    return { ...readVideo(await response.json()), httpStatus };
  } catch {
    return {
      status: "unavailable",
      cause: abort.signal.aborted ? "timeout" : "request_failed",
      ...(httpStatus === undefined ? {} : { httpStatus }),
    };
  } finally {
    clearTimeout(timer);
  }
}

const isObject = (v: unknown): v is Record<string, unknown> =>
  typeof v === "object" && v !== null && !Array.isArray(v);

function isQuotaExceeded(body: unknown): boolean {
  const error = isObject(body) ? body.error : undefined;
  const errors = isObject(error) ? error.errors : undefined;
  return Array.isArray(errors) && errors.some((e) => isObject(e) && e.reason === "quotaExceeded");
}

function readVideo(
  body: unknown,
):
  | { status: "ok"; title: string; description: string }
  | { status: "not_found" | "unavailable"; cause: string } {
  // The `fields` mask asks for nothing but `items`, so an object without it is
  // read as the empty list.
  const items = isObject(body) ? body.items ?? [] : undefined;
  if (!Array.isArray(items)) return { status: "unavailable", cause: "bad_body" };
  if (items.length === 0) return { status: "not_found", cause: "no_items" };
  const snippet = isObject(items[0]) ? items[0].snippet : undefined;
  if (!isObject(snippet) || typeof snippet.title !== "string") {
    return { status: "unavailable", cause: "bad_body" };
  }
  return {
    status: "ok",
    title: snippet.title,
    description: typeof snippet.description === "string" ? snippet.description : "",
  };
}

export const fetchYoutubeVideo = onCall<FetchYoutubeVideoRequest>(
  {
    // Two attempts of eight seconds, plus the Firestore round trips.
    timeoutSeconds: 30,
    cors: WEB_CALLABLE_ORIGINS,
    enforceAppCheck: true,
    // By name, not defineSecret: that one stops every functions deploy while the secret is missing.
    secrets: ["YOUTUBE_API_KEY"],
  },
  withGuestImportQuota(async (request) =>
    handleFetchYoutubeVideo(request, {
      chargeUser: (uid) => enforceRateLimit(uid, RATE_LIMIT_KEY),
      chargeShared: () => checkRateLimit(GLOBAL_RATE_LIMIT_SUBJECT, GLOBAL_RATE_LIMIT_KEY),
      isEnabled: async () =>
        (await getFirestore().doc("system/config").get()).get("youtubeFetchEnabled") !== false,
      apiKey: () => process.env.YOUTUBE_API_KEY ?? "",
      fetch,
      timeoutMs: REQUEST_TIMEOUT_MS,
    }),
  ),
);
