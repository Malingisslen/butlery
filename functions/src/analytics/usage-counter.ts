/**
 * Counts how often the app asks whether it understood an allergy or a diet in
 * the week's wish, and how often the answer is yes or no (Malin 2026-12-27).
 *
 * The question can reveal health data, so the call has a neutral name (request
 * logs hold an IP address), no log line names the caller or the answer, and the
 * reply is the same whatever happened. The day document holds totals only.
 */

import { onCall, HttpsError } from "firebase-functions/v2/https";
import { WEB_CALLABLE_ORIGINS } from "../shared/web-origins";
import { logger } from "firebase-functions/logger";
import { FieldValue, Firestore, getFirestore } from "firebase-admin/firestore";
import { assertNotGuest } from "../shared/caller-eligibility";
import { dailyDocRef, formatUtcDate } from "./daily-snapshots";

// Kill switch: false makes the deployed callable count nothing.
export const USAGE_COUNTER_ENABLED = true;

/** Counts one account may add per day on one server instance. */
export const DAILY_CAP = 40;

let capDay = "";
const countedToday = new Map<string, number>();

/**
 * Kept in memory on purpose, not in `enforceRateLimit`: its bucket stores the
 * uid with the time of the call, which on a day with one question would tie
 * the stored answer to that account.
 */
function withinDailyCap(uid: string, date: string): boolean {
  if (capDay !== date) {
    capDay = date;
    countedToday.clear();
  }
  const used = countedToday.get(uid) ?? 0;
  if (used >= DAILY_CAP) return false;
  countedToday.set(uid, used + 1);
  return true;
}

const ANSWERS = ["yes", "no", "none"] as const;
export type UsageAnswer = (typeof ANSWERS)[number];

/**
 * Accepts the fixed values only, so no client text can reach the store. An
 * unknown key is refused rather than dropped: a caller that sends more than
 * this is sending something the policy says is never sent.
 */
export function parseUsageAnswer(data: unknown): UsageAnswer {
  const invalid = () => new HttpsError("invalid-argument", "Unknown count.");
  if (typeof data !== "object" || data === null || Array.isArray(data)) {
    throw invalid();
  }
  const { question, answer, ...rest } = data as Record<string, unknown>;
  if (Object.keys(rest).length > 0) throw invalid();
  if (question !== "allergyDoubt") throw invalid();
  const known = ANSWERS.find((a) => a === answer);
  if (known === undefined) throw invalid();
  return known;
}

/** Test seam: the count itself, with Firestore and the time injected. */
export async function countUsageWithDeps(
  db: Firestore,
  uid: string,
  answer: UsageAnswer,
  nowMs: number,
): Promise<void> {
  const consent = await db.doc(`users/${uid}/consent/current`).get();
  if (consent.data()?.purposes?.analytics !== true) return;

  const date = formatUtcDate(nowMs);
  // A literal group, so the reset's writer scan can name the series.
  await dailyDocRef(db, "allergyQuestions", date).set(
    {
      date,
      asked: FieldValue.increment(1),
      ...(answer === "none" ? {} : { [answer]: FieldValue.increment(1) }),
    },
    { merge: true },
  );
}

export const countUsage = onCall(
  { cors: WEB_CALLABLE_ORIGINS, enforceAppCheck: true },
  async (request): Promise<Record<string, never>> => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Sign-in required.");
    }
    assertNotGuest(request.auth);
    const uid = request.auth.uid;
    const answer = parseUsageAnswer(request.data);
    const now = Date.now();
    if (!USAGE_COUNTER_ENABLED || !withinDailyCap(uid, formatUtcDate(now))) {
      return {};
    }
    try {
      await countUsageWithDeps(getFirestore(), uid, answer, now);
    } catch (e) {
      logger.warn("[countUsage] a count was not stored", {
        code: (e as { code?: unknown }).code ?? "unknown",
      });
    }
    return {};
  },
);
