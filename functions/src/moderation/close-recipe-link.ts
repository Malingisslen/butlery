/**
 * BUT-681: a moderator closes one open recipe link.
 *
 * Admin only. Someone who reports the page behind a link need not have an
 * account, so the report comes by mail and there is no case in the queue. The
 * moderator pastes the link here, sees which recipe it is, and closes it. That
 * files a case already closed, as the image check does (BUT-818), and the
 * decision, the owner's notice and the right to appeal then follow the
 * ordinary path. The case names the recipe and never the code, and who
 * reported it is not stored.
 *
 * Region: inherits europe-west1 via `setGlobalOptions` in index.ts.
 */

import { randomBytes } from "crypto";
import { Firestore, Timestamp, getFirestore } from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import { CallableRequest, HttpsError, onCall } from "firebase-functions/v2/https";
import { enforceRateLimit } from "../middleware/rate_limiter";
import {
  isLinkCode,
  linkRef,
  linkWorks,
  moderatorCaseOf,
  ownerLinkRef,
  stageModeratorStop,
} from "../recipes/recipe-link-store";
import { Collections } from "../shared/collections";
import { requireAdmin } from "../shared/require-admin";
import { WEB_CALLABLE_ORIGINS } from "../shared/web-origins";
import { erasureUnderway } from "../social/hold-shares-on-block";
import { stageStrike } from "./decision-revision";
import { defaultPushDeps, Notice, pushNotices } from "./moderation-notices";
import { MODERATION_DECISIONS, recordDecision } from "./report-decision";
import {
  isClosedReportStatus,
  RECIPE_LINK_CONTENT_TYPE,
  RECIPE_LINK_SOURCE,
  REPORTS,
} from "./report-status";
import { alertAtThreshold } from "./threshold-alert";

export const RATE_LIMIT_KEY = "closeReportedRecipeLink";

/** What a moderator can close a link for; the report form's own reasons. */
export const LINK_CLOSE_REASONS = [
  "spam", "abuse", "harassment", "csam", "copyright", "misinformation", "other",
] as const;

export interface CloseReportedLinkInput {
  code: string;
  /** Null only looks the link up. */
  reason: (typeof LINK_CLOSE_REASONS)[number] | null;
}

export interface ReportedLink {
  title: string;
  /** Whether the link works for a reader today, before anything is done. */
  open: boolean;
  /** Whether nothing is left to do: a moderator has stopped it and the decision is recorded. */
  closed: boolean;
}

export interface CloseReportedLinkDeps {
  rateLimit: (uid: string, operation: string) => Promise<void>;
  run: (adminUid: string, input: CloseReportedLinkInput) => Promise<ReportedLink & { notices: Notice[] }>;
  push: (notices: Notice[]) => Promise<void>;
}

/** The code in a pasted address, or a bare code. */
export function linkCodeIn(value: unknown): string | null {
  if (typeof value !== "string" || value.length > 500) return null;
  const text = value.trim();
  if (isLinkCode(text)) return text;
  const match = /^(?:https?:\/\/)?(?:www\.)?butlery\.se\/r\/([A-Za-z0-9]+)\/?(?:[?#]\S*)?$/i.exec(text);
  return match && isLinkCode(match[1]) ? match[1] : null;
}

export function parseCloseReportedLink(data: unknown): CloseReportedLinkInput {
  const raw = (data ?? {}) as Record<string, unknown>;
  const code = linkCodeIn(raw.link);
  if (!code) throw new HttpsError("invalid-argument", "invalid_link");
  const reason = raw.reason ?? null;
  if (reason !== null && !(LINK_CLOSE_REASONS as readonly unknown[]).includes(reason)) {
    throw new HttpsError("invalid-argument", "invalid_reason");
  }
  return { code, reason: reason as CloseReportedLinkInput["reason"] };
}

export async function handleCloseReportedLink(
  request: CallableRequest<unknown>,
  deps: CloseReportedLinkDeps,
): Promise<ReportedLink> {
  requireAdmin(request);
  const adminUid = request.auth!.uid;
  const input = parseCloseReportedLink(request.data);
  await deps.rateLimit(adminUid, RATE_LIMIT_KEY);
  const { notices, ...link } = await deps.run(adminUid, input);
  logger.info("recipe_link.moderated", { reason: input.reason, notified: notices.length });
  await deps.push(notices);
  return link;
}

export const closeReportedRecipeLink = onCall(
  {
    timeoutSeconds: 30,
    cors: WEB_CALLABLE_ORIGINS,
    enforceAppCheck: true,
  },
  (request) => {
    const db = getFirestore();
    return handleCloseReportedLink(request, {
      rateLimit: (uid, operation) => enforceRateLimit(uid, operation),
      run: (adminUid, input) => runCloseReportedLinkWithDb(db, adminUid, input),
      push: (notices) => pushNotices(notices, defaultPushDeps(db)),
    });
  },
);

/**
 * Test seam — accepts an injected Firestore and clock.
 *
 * The stop and the case are written together; the decision follows in its own
 * transaction. A run that dies between the two leaves the link stopped and its
 * case undecided, so a second try finds the case on the link and records the
 * decision it is missing.
 */
export async function runCloseReportedLinkWithDb(
  db: Firestore,
  adminUid: string,
  input: CloseReportedLinkInput,
  now: Date = new Date(),
): Promise<ReportedLink & { notices: Notice[] }> {
  const { code, reason } = input;
  const reports = db.collection(REPORTS);
  const newCase = reports.doc(`link_${randomBytes(12).toString("hex")}`);

  const found = await db.runTransaction(async (tx) => {
    const link = await tx.get(linkRef(db, code));
    const ownerId = link.get("ownerId");
    const recipeId = link.get("recipeId");
    if (typeof ownerId !== "string" || typeof recipeId !== "string") {
      throw new HttpsError("not-found", "no_link");
    }
    const [row, recipe, erasure] = await tx.getAll(
      ownerLinkRef(db, ownerId, recipeId),
      db.collection(Collections.users).doc(ownerId).collection(Collections.recipes).doc(recipeId),
      db.collection(Collections.erasuresInProgress).doc(ownerId),
    );
    // The erasure takes the link with it, and a case filed now could put a strike back after it.
    if (erasureUnderway(erasure)) throw new HttpsError("not-found", "no_link");
    const title = recipe.get("core.title");
    const answer = { title: typeof title === "string" ? title : "", open: linkWorks(link.data()) };
    const caseId = moderatorCaseOf(link.data());
    if (caseId) return { ...answer, caseId };
    if (!reason) return { ...answer, caseId: null };

    tx.create(newCase, {
      reporterId: null,
      contentOwnerId: ownerId,
      contentType: RECIPE_LINK_CONTENT_TYPE,
      contentId: recipeId,
      reason,
      source: RECIPE_LINK_SOURCE,
      status: "closed",
      moderatorAction: "link_closed",
      createdAt: Timestamp.fromDate(now),
    });
    stageModeratorStop(tx, [link, row], newCase.id);
    stageStrike(db, tx, ownerId, {
      reportId: newCase.id, reporterId: null, reason, contentType: RECIPE_LINK_CONTENT_TYPE,
      contentId: recipeId,
    }, now);
    return { ...answer, caseId: newCase.id };
  });
  const { caseId, ...answer } = found;
  if (!caseId) return { ...answer, closed: false, notices: [] };

  const [caseSnap, decision] = await db.getAll(
    reports.doc(caseId),
    db.collection(MODERATION_DECISIONS).doc(caseId),
  );
  const report = caseSnap.data();
  // Reopened: the case is in the queue and is decided there.
  if (!isClosedReportStatus(report?.status)) return { ...answer, closed: true, notices: [] };
  // A look-up that finds the decision missing says so, or the app would offer no way to finish.
  if (!reason) return { ...answer, closed: decision.exists, notices: [] };
  // The case is not seen by `on-report-created.ts` as a report, so its strike
  // passes no threshold there. A close already decided has been alerted for.
  const ownerId = report?.contentOwnerId;
  if (!decision.exists && typeof ownerId === "string") {
    const moderated = await db.collection("user_moderation").doc(ownerId).get();
    await alertAtThreshold(db, ownerId, (moderated.get("totalReports") as number | undefined) ?? 0);
  }
  const { notices } = await recordDecision(db, {
    reportId: caseId,
    report: report!,
    decidedAt: now,
    authType: "app_user",
    authId: adminUid,
  });
  return { ...answer, closed: true, notices };
}
