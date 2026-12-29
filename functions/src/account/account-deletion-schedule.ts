/**
 * BUT-950: a grace period before an account is erased.
 *
 * `scheduleAccountDeletion` records the request and signs the account out
 * everywhere; nothing is erased yet. Signing in during the window shows the
 * app's pending-deletion page, which can `cancelAccountDeletion` or erase at
 * once through `requestAccountDeletion`. `runDueAccountDeletions` erases every
 * account whose window has passed, through the same `runAccountDeletionWithDeps`
 * as the immediate path.
 *
 * App versions from before BUT-950 still call `requestAccountDeletion` and
 * erase immediately.
 *
 * The pending state reaches the client as the custom claim
 * `deletionScheduledFor` (epoch ms), so the sign-in check costs no Firestore
 * read and needs no rules block. `account_deletion_requests` is Admin SDK only.
 */

import { onCall, HttpsError } from "firebase-functions/v2/https";
import { logger } from "firebase-functions/logger";
import { FieldValue, Timestamp, getFirestore } from "firebase-admin/firestore";
import { Auth, getAuth } from "firebase-admin/auth";
import { getStorage } from "firebase-admin/storage";
import { Collections } from "../shared/collections";
import { logErasureGaveUp } from "./erasure-alert-log";
import { isGuestCaller } from "../shared/caller-eligibility";
import {
  DeletionDeps,
  REAUTH_MAX_AGE_SECONDS,
  deleteAccountDeletionRequest,
  runAccountDeletionWithDeps,
  writeDeletionAuditLog,
} from "./request-account-deletion";
import { WEB_CALLABLE_ORIGINS } from "../shared/web-origins";
import { enforceRateLimit } from "../middleware/rate_limiter";

export const DELETION_GRACE_DAYS = 7;
const DAY_MS = 24 * 60 * 60 * 1000;

/** The custom claim the client reads to show the pending-deletion page. */
export const DELETION_CLAIM = "deletionScheduledFor";

/** Accounts erased per scheduler run; each erasure can take minutes. */
const MAX_PER_RUN = 5;

/** A claim older than this is taken to belong to a run that died. */
const LEASE_MS = 15 * 60 * 1000;

/** No new erasure starts after this much of the 540 s timeout has gone. */
export const RUN_BUDGET_MS = 400 * 1000;

/**
 * Runs that may start before the request is given up. A run is counted when it
 * claims the request, so one that throws or times out counts too (BUT-2514).
 */
export const MAX_ATTEMPTS = 3;

/** What the audit row and the alert say failed when a run left no result. */
export const ERASURE_CRASHED = "erasure_crashed";

const MAX_REASON_LENGTH = 1000;

export interface ScheduleAccountDeletionResponse {
  scheduledFor: number;
}

function requireRecentLogin(auth: {
  token: { auth_time?: unknown };
}): void {
  const authTimeSec = auth.token.auth_time;
  if (typeof authTimeSec !== "number") {
    throw new HttpsError(
      "unauthenticated",
      "Missing auth_time claim — re-authenticate.",
    );
  }
  if (Math.floor(Date.now() / 1000) - authTimeSec > REAUTH_MAX_AGE_SECONDS) {
    throw new HttpsError(
      "failed-precondition",
      "Recent sign-in required (re-authenticate within last 5 minutes).",
      { code: "requires-recent-login" },
    );
  }
}

async function setDeletionClaim(
  auth: Auth,
  uid: string,
  scheduledFor: number | null,
): Promise<void> {
  const user = await auth.getUser(uid);
  const claims: Record<string, unknown> = { ...(user.customClaims ?? {}) };
  if (scheduledFor === null) {
    if (!(DELETION_CLAIM in claims)) return;
    delete claims[DELETION_CLAIM];
  } else {
    claims[DELETION_CLAIM] = scheduledFor;
  }
  await auth.setCustomUserClaims(uid, claims);
}

export async function scheduleAccountDeletionWithDeps(
  deps: Pick<DeletionDeps, "db" | "auth">,
  uid: string,
  reason: string,
  nowMs: number,
): Promise<ScheduleAccountDeletionResponse> {
  const ref = deps.db.collection(Collections.accountDeletionRequests).doc(uid);
  // A repeated request inside the window keeps the first date, so asking
  // twice never pushes the erasure further away.
  const { scheduledFor, created } = await deps.db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const existing = snap.exists ? snap.get("scheduledFor") : null;
    if (existing instanceof Timestamp) {
      return { scheduledFor: existing.toMillis(), created: false };
    }
    const at = nowMs + DELETION_GRACE_DAYS * DAY_MS;
    tx.set(ref, {
      requestedAt: Timestamp.fromMillis(nowMs),
      scheduledFor: Timestamp.fromMillis(at),
      reason,
    });
    return { scheduledFor: at, created: true };
  });
  try {
    await setDeletionClaim(deps.auth, uid, scheduledFor);
  } catch (err) {
    // Without the claim a sign-in would never show the pending page, so the
    // user could not cancel: withdraw the request rather than erase unseen.
    // Only one this call created; an earlier request already has its claim.
    if (created) {
      try {
        await ref.delete();
      } catch (deleteErr) {
        logger.error("[scheduleAccountDeletion] withdrawing the request failed", {
          uid_prefix: uid.slice(0, 6),
          errCode: (deleteErr as { code?: string }).code ?? null,
        });
      }
    }
    throw err;
  }
  // Every device signs in again, so each one meets the pending page.
  await deps.auth.revokeRefreshTokens(uid);
  logger.info("[scheduleAccountDeletion] scheduled", {
    uid_prefix: uid.slice(0, 6),
    scheduledFor,
  });
  return { scheduledFor };
}

export async function cancelAccountDeletionWithDeps(
  deps: Pick<DeletionDeps, "db" | "auth">,
  uid: string,
): Promise<{ cancelled: boolean }> {
  const ref = deps.db.collection(Collections.accountDeletionRequests).doc(uid);
  const cancelled = await deps.db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) return false;
    // A run that has already started erasing cannot be called back.
    const attempts = snap.get("attempts");
    if (
      snap.get("processingStartedAt") != null ||
      (typeof attempts === "number" && attempts > 0)
    ) {
      throw new HttpsError(
        "failed-precondition",
        "Deletion already in progress.",
        { code: "deletion-in-progress" },
      );
    }
    tx.delete(ref);
    return true;
  });
  await setDeletionClaim(deps.auth, uid, null);
  logger.info("[cancelAccountDeletion] done", {
    uid_prefix: uid.slice(0, 6),
    cancelled,
  });
  return { cancelled };
}

export interface DueRunSummary {
  erased: number;
  skipped: number;
  failed: number;
}

export async function runDueAccountDeletionsWithDeps(
  deps: DeletionDeps,
  nowMs: number,
): Promise<DueRunSummary> {
  const due = await deps.db
    .collection(Collections.accountDeletionRequests)
    .where("scheduledFor", "<=", Timestamp.fromMillis(nowMs))
    .orderBy("scheduledFor")
    .limit(MAX_PER_RUN)
    .get();

  const summary: DueRunSummary = { erased: 0, skipped: 0, failed: 0 };
  const startedAt = Date.now();
  for (const doc of due.docs) {
    if (Date.now() - startedAt > RUN_BUDGET_MS) {
      summary.skipped++;
      continue;
    }
    const uid = doc.id;
    const claimed = await deps.db.runTransaction(async (tx) => {
      const snap = await tx.get(doc.ref);
      if (!snap.exists) return null;
      const started = snap.get("processingStartedAt");
      if (
        started instanceof Timestamp &&
        nowMs - started.toMillis() < LEASE_MS
      ) {
        return null;
      }
      const stored = snap.get("attempts");
      const attempt = (typeof stored === "number" ? stored : 0) + 1;
      tx.update(doc.ref, {
        processingStartedAt: Timestamp.fromMillis(nowMs),
        attempts: attempt,
      });
      const reason = snap.get("reason");
      return {
        reason:
          typeof reason === "string" && reason.length > 0
            ? reason
            : "user_request",
        attempt,
      };
    });
    if (claimed === null) {
      summary.skipped++;
      continue;
    }

    let email = "";
    let authAlreadyGone = false;
    try {
      email = (await deps.auth.getUser(uid)).email ?? "";
    } catch (err) {
      authAlreadyGone =
        (err as { code?: string }).code === "auth/user-not-found";
      // An Auth account already gone still has data to erase.
      logger.warn("[runDueAccountDeletions] auth user unavailable", {
        uid_prefix: uid.slice(0, 6),
        errCode: (err as { code?: string }).code ?? null,
      });
    }

    const { attempt } = claimed;
    // The last allowed run took the request and never came back: it timed out.
    if (attempt > MAX_ATTEMPTS) {
      summary.failed++;
      await giveUpWithoutResult(
        deps, uid, email, claimed.reason, MAX_ATTEMPTS,
      );
      continue;
    }

    try {
      const result = await runAccountDeletionWithDeps(
        deps,
        uid,
        email,
        claimed.reason,
        { keepRequest: true },
      );
      if (result.success || onlyAuthWasAlreadyGone(result, authAlreadyGone)) {
        summary.erased++;
        await closeRequest(deps, uid);
        continue;
      }
      summary.failed++;
      logger.error("[runDueAccountDeletions] erasure incomplete", {
        uid_prefix: uid.slice(0, 6),
        failedCollections: result.failedCollections,
        attempt,
      });
      if (attempt >= MAX_ATTEMPTS) {
        logErasureGaveUp(uid, result.failedCollections, attempt);
        await closeRequest(deps, uid);
      } else {
        await releaseRequest(deps, uid);
      }
    } catch (err) {
      summary.failed++;
      logger.error("[runDueAccountDeletions] erasure threw", {
        uid_prefix: uid.slice(0, 6),
        errName: err instanceof Error ? err.name : typeof err,
        attempt,
      });
      if (attempt >= MAX_ATTEMPTS) {
        await giveUpWithoutResult(deps, uid, email, claimed.reason, attempt);
      } else {
        await releaseRequest(deps, uid);
      }
    }
  }
  logger.info("[runDueAccountDeletions] run complete", summary);
  return summary;
}

/**
 * Removes a finished request. Kept until then, because it is what a run that
 * dies is retried from. Tried twice, since one left behind after the last
 * attempt is given up as a crash. Never throws.
 */
async function closeRequest(deps: DeletionDeps, uid: string): Promise<void> {
  try {
    await deleteAccountDeletionRequest(deps.db, uid).catch(() =>
      deleteAccountDeletionRequest(deps.db, uid),
    );
  } catch (err) {
    logger.error("[runDueAccountDeletions] closing the request failed", {
      uid_prefix: uid.slice(0, 6),
      errCode: (err as { code?: string }).code ?? null,
    });
  }
}

/** Drops the lease so the next run may take the request; `attempts` stays. */
async function releaseRequest(deps: DeletionDeps, uid: string): Promise<void> {
  try {
    await deps.db
      .collection(Collections.accountDeletionRequests)
      .doc(uid)
      .update({ processingStartedAt: FieldValue.delete() });
  } catch (err) {
    // The lease runs out on its own.
    logger.error("[runDueAccountDeletions] releasing the request failed", {
      uid_prefix: uid.slice(0, 6),
      errCode: (err as { code?: string }).code ?? null,
    });
  }
}

/**
 * Gives up on an erasure whose last run threw or timed out. That run left no
 * audit row of its own, so one is written here beside the alert.
 */
async function giveUpWithoutResult(
  deps: DeletionDeps,
  uid: string,
  email: string,
  reason: string,
  attempt: number,
): Promise<void> {
  const failedCollections = [ERASURE_CRASHED];
  logErasureGaveUp(uid, failedCollections, attempt);
  try {
    await writeDeletionAuditLog(deps.db, uid, email, reason, {
      deletedCollections: [],
      failedCollections,
      errors: [],
      retained: [],
    });
  } catch (err) {
    logger.error("[runDueAccountDeletions] audit-log write failed", {
      uid_prefix: uid.slice(0, 6),
      errCode: (err as { code?: string }).code ?? null,
    });
  }
  await closeRequest(deps, uid);
}

/**
 * BUT-2512: a re-run after an earlier run deleted the Auth account always
 * records `auth_deletion` failed, so without this a retry that erased
 * everything else could never count as done. Scheduler only: the callable's
 * `success` is unchanged (ACCEPTED_DEVIATIONS, BUT-2047 named residual).
 */
export function onlyAuthWasAlreadyGone(
  result: { failedCollections: readonly string[] },
  authAlreadyGone: boolean,
): boolean {
  return (
    authAlreadyGone &&
    result.failedCollections.length === 1 &&
    result.failedCollections[0] === "auth_deletion"
  );
}

export const scheduleAccountDeletion = onCall<{ reason?: string }>(
  {
    cors: WEB_CALLABLE_ORIGINS,
    enforceAppCheck: true,
  },
  async (request): Promise<ScheduleAccountDeletionResponse> => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Sign-in required.");
    }
    // BUT-920: scheduling revokes every session, and a guest cannot sign in
    // again to cancel, so a guest is sent to requestAccountDeletion instead.
    if (isGuestCaller(request.auth)) {
      throw new HttpsError(
        "failed-precondition",
        "guest-use-immediate-deletion",
        { code: "guest-use-immediate-deletion" },
      );
    }
    requireRecentLogin(request.auth);
    await enforceRateLimit(request.auth.uid, "scheduleAccountDeletion");
    const raw = request.data?.reason;
    const reason =
      typeof raw === "string" && raw.trim().length > 0
        ? raw.trim().slice(0, MAX_REASON_LENGTH)
        : "user_request";
    return scheduleAccountDeletionWithDeps(
      { db: getFirestore(), auth: getAuth() },
      request.auth.uid,
      reason,
      Date.now(),
    );
  },
);

export const cancelAccountDeletion = onCall(
  {
    cors: WEB_CALLABLE_ORIGINS,
    enforceAppCheck: true,
  },
  async (request): Promise<{ cancelled: boolean }> => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Sign-in required.");
    }
    await enforceRateLimit(request.auth.uid, "cancelAccountDeletion");
    return cancelAccountDeletionWithDeps(
      { db: getFirestore(), auth: getAuth() },
      request.auth.uid,
    );
  },
);

// Its own function rather than a task in `maintenance-dispatchers.ts`:
// erasure is a GDPR guarantee and needs its own time budget and failure
// isolation, the reasons that file gives for keeping the cleanup jobs out.
/** The body of `runDueAccountDeletionsTask`. */
export async function runDueAccountDeletionsJob(): Promise<void> {
  await runDueAccountDeletionsWithDeps(
    {
      db: getFirestore(),
      auth: getAuth(),
      storage: getStorage(),
    },
    Date.now(),
  );
}

