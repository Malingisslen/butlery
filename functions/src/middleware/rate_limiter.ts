/**
 * Server-Side Rate Limiting Middleware for Cloud Functions
 *
 * Validates rate limits before processing requests to prevent abuse.
 *
 * Features:
 * - Token bucket algorithm validation
 * - Reads/writes server-side buckets at system_rate_limits/{userId}_{operation}
 *   (top-level, NOT a user subcollection — so clients can't reset their own
 *   limits by deleting docs; cleaned up weekly by cleanupOldRateLimits)
 * - Per-user DAILY cap (BUT-1477) on operations that declare `dailyLimit` —
 *   the per-minute bucket alone lets a patient abuser make thousands of LLM
 *   calls/day; the daily counter (same doc, same transaction) bounds worst-case
 *   per-user spend. Resets at UTC midnight, matching checkGlobalLimit's day key.
 * - Returns HTTP 429 with Retry-After header when exceeded
 * - Fails CLOSED on Firestore errors (denies the request — see the
 *   checkRateLimit catch block, not a graceful allow)
 *
 * Usage:
 * ```typescript
 * export const myFunction = onCall(
 *   { ...options },
 *   withRateLimit('operationName', async (request) => {
 *     // handler logic
 *   })
 * );
 * ```
 */

import { DocumentReference, FieldValue, Firestore, Timestamp, getFirestore as getAdminFirestore } from "firebase-admin/firestore";
import { HttpsError, CallableRequest } from "firebase-functions/v2/https";
import { logger } from "firebase-functions/logger";
import { hashUid } from "../shared/hash-uid";
import { recordViolation } from "./violation_alert";
import { signalIfCrossed } from "./ai_cap_signal";

// =============================================================================
// Types
// =============================================================================

export interface RateLimitConfig {
  /** Maximum tokens in bucket */
  maxTokens: number;
  /** Tokens refilled per interval */
  refillRate: number;
  /** Refill interval in milliseconds */
  refillIntervalMs: number;
  /**
   * BUT-1477: optional per-user daily request cap (UTC day). Set on expensive
   * operations — LLM-backed ones, and since BUT-1838 the write-amplified
   * `createChatGroup`; omitted → no daily enforcement. Counted per request, not
   * per token.
   */
  dailyLimit?: number;
}

export interface RateLimitCheckResult {
  allowed: boolean;
  remainingTokens: number;
  retryAfterMs?: number;
  reason?: string;
  /**
   * Set when the check itself failed. `allowed` is still false (callers fail
   * closed); a caller that must not lose work to an outage can tell the two
   * apart with this.
   */
  unavailable?: true;
  /** Today's count including this call, on an allowed call. */
  dailyCount?: number;
}

interface StoredRateLimit {
  tokens: number;
  lastRefill: Timestamp;
  operationType: string;
  updatedAt: Timestamp;
  /** BUT-1477: UTC day key the daily counter belongs to (optional — absent on
   * docs written before the daily cap shipped; treated as a fresh day). */
  dayKey?: string;
  /** BUT-1477: requests made during `dayKey`. */
  dailyCount?: number;
}

// =============================================================================
// Rate Limit Configurations (Mirror client-side)
// =============================================================================

const AI_OPERATIONS = new Set(["structureRecipe", "ocrRecipeImage"]);

/**
 * Rate limit configurations per operation type.
 * These mirror the client-side configurations for consistency.
 *
 * Exported (BUT-1573) so the production `dailyLimit` values are pinned by a
 * test — deleting or weakening one now regresses rate-limiter-daily-cap.test.ts
 * instead of shipping silently. EVERY entry carrying a `dailyLimit` is pinned
 * there, and adding one without its pin is what the test's own coverage check
 * fails on. The previous wording counted them ("All FOUR"), which went stale by
 * addition with its own bytes untouched — twice.
 */
export const RATE_LIMIT_CONFIGS: Record<string, RateLimitConfig> = {
  // LLM Operations (expensive - strict limits)
  // BUT-1477 dailyLimit rationale: the minute bucket alone permits ~4300
  // structureRecipe calls/day (3/min sustained). Daily caps bound a single
  // account's worst-case LLM spend while staying far above real usage (a
  // heavy user imports a few dozen recipes/day at most).
  structureRecipe: {
    maxTokens: 10,
    refillRate: 3,
    refillIntervalMs: 60000, // 1 minute
    dailyLimit: 100,
  },
  ocrRecipeImage: {
    maxTokens: 5,
    refillRate: 2,
    refillIntervalMs: 60000,
    dailyLimit: 50,
  },
  // The parser shadow comparison spends its own bucket, so a sampled import
  // never takes room from the user's real structureRecipe calls.
  shadowCompareImport: {
    maxTokens: 3,
    refillRate: 1,
    refillIntervalMs: 60000,
    dailyLimit: 20,
  },

  // BUT-1838: chat-group membership callables. These replace CLIENT writes whose
  // create rules carried `rateLimitWrite('conversations', 10)` and
  // `('conversation_membership', 5)` — conjuncts that never actually bound.
  // The Admin SDK
  // bypasses rules either way, so this token bucket ESTABLISHES the first real
  // bound on these operations rather than restoring one — which is a stronger
  // reason to keep it, not a weaker one. Denominated in CALLS, not members — a single add-members call
  // is capped separately by MAX_CHAT_GROUP_MEMBERS.
  //
  // Creating groups carries a daily cap as well: a group create writes a group
  // document, a conversation and a system message, so it is
  // write-amplified and an obvious one to abuse.
  createChatGroup: {
    maxTokens: 5,
    refillRate: 5,
    refillIntervalMs: 60000,
    dailyLimit: 50,
  },
  // Add and remove churn a group's members. Higher burst than create because
  // building a group's roster is a legitimate rapid sequence, and because
  // remove is also how you LEAVE — a user must never be rate-limited out of
  // leaving a group they want out of.
  addChatGroupMembers: {
    maxTokens: 20,
    refillRate: 10,
    refillIntervalMs: 60000,
  },
  removeChatGroupMember: {
    maxTokens: 20,
    refillRate: 10,
    refillIntervalMs: 60000,
  },
  // BUT-2490. A group admin saves the whole rule list; each save also fires
  // `enforceGroupMinorMembership` once.
  setGroupRecurringDayRules: {
    maxTokens: 10,
    refillRate: 10,
    refillIntervalMs: 60000,
  },
  // BUT-2264. Each call answers whether one address is findable, so the
  // daily cap is what limits trying a list of addresses.
  findUserByEmail: {
    maxTokens: 10,
    refillRate: 10,
    refillIntervalMs: 60000,
    dailyLimit: 100,
  },
  // BUT-2483. One call per food a person says something about; the daily cap
  // is what bounds one account's weight in the counts.
  submitFoodCorrection: {
    maxTokens: 10,
    refillRate: 10,
    refillIntervalMs: 60000,
    dailyLimit: 40,
  },
  // BUT-2270. One call carries up to 50 invitations, which the client path
  // could only send one per 10 s.
  sendGroupInvitations: {
    maxTokens: 5,
    refillRate: 5,
    refillIntervalMs: 60000,
    dailyLimit: 50,
  },
  // BUT-2089. One call carries up to 50 list invitations; same numbers as
  // the group invitations above.
  sendListInvitations: {
    maxTokens: 5,
    refillRate: 5,
    refillIntervalMs: 60000,
    dailyLimit: 50,
  },
  // BUT-2089. An accept seats at most the caller, once per invitation.
  acceptListInvitation: {
    maxTokens: 10,
    refillRate: 10,
    refillIntervalMs: 60000,
  },
  // One call carries up to 50 people and 10 groups; same numbers as the list
  // invitations above.
  sendRecipeInvitations: {
    maxTokens: 5,
    refillRate: 5,
    refillIntervalMs: 60000,
    dailyLimit: 50,
  },
  // One call per recipe, and several recipes can be picked and shared at once.
  shareRecipeCopies: {
    maxTokens: 20,
    refillRate: 20,
    refillIntervalMs: 60000,
    dailyLimit: 100,
  },
  // An accept seats at most the caller.
  acceptRecipeInvitation: {
    maxTokens: 10,
    refillRate: 10,
    refillIntervalMs: 60000,
  },
  // No daily cap: taking an invitation back must not run out.
  endRecipeInvitation: {
    maxTokens: 20,
    refillRate: 20,
    refillIntervalMs: 60000,
  },
  // BUT-681. One call per link.
  createRecipeLink: {
    maxTokens: 10,
    refillRate: 10,
    refillIntervalMs: 60000,
    dailyLimit: 50,
  },
  // One call per opened link, six reads each.
  getLinkedRecipe: {
    maxTokens: 20,
    refillRate: 20,
    refillIntervalMs: 60000,
    dailyLimit: 200,
  },
  // No daily cap: turning a link off must not run out.
  closeRecipeLink: {
    maxTokens: 20,
    refillRate: 20,
    refillIntervalMs: 60000,
  },
  // BUT-2267. Joining is idempotent and writes one household document, so a
  // burst bucket without a daily cap.
  joinGroupHousehold: {
    maxTokens: 5,
    refillRate: 5,
    refillIntervalMs: 60000,
  },
  // Hushållet del 1c. Runs once per household (it stamps the household), so
  // a burst bucket without a daily cap, like joinGroupHousehold.
  startHouseholdWeek: {
    maxTokens: 5,
    refillRate: 5,
    refillIntervalMs: 60000,
  },
  // Hushållet del 4. A call moves at most `DEFAULT_MAX_ROWS` own pantry rows
  // and is called again while rows remain, so the bucket leaves room for that.
  mergeOwnPantryIntoHousehold: {
    maxTokens: 10,
    refillRate: 10,
    refillIntervalMs: 60000,
    dailyLimit: 50,
  },
  // Hushållet del 5c, "Mitt hem". A switch can copy up to 26 household weeks
  // into the caller's own weeks and is made a few times a year, so a tight
  // bucket with a daily cap.
  setHomeHousehold: {
    maxTokens: 5,
    refillRate: 5,
    refillIntervalMs: 60000,
    dailyLimit: 20,
  },
  // The meal boxes' own merge, called beside the pantry's from the same
  // tap, so it gets its own bucket with the same numbers.
  mergeOwnMealBoxesIntoHousehold: {
    maxTokens: 10,
    refillRate: 10,
    refillIntervalMs: 60000,
    dailyLimit: 50,
  },
  // Hushållet del 3b. Turning sharing on reads every recipe the caller has to
  // build the index, so the toggle gets a daily cap besides its burst bucket.
  setHouseholdRecipeShare: {
    maxTokens: 5,
    refillRate: 5,
    refillIntervalMs: 60000,
    dailyLimit: 20,
  },
  // BUT-2321. A handover moves one group.
  handOverGroup: {
    maxTokens: 5,
    refillRate: 5,
    refillIntervalMs: 60000,
  },
  // BUT-1856. Same numbers as `createChatGroup` on purpose: this callable can
  // create a group and does so through `createChatGroupWithDeps`, bypassing the
  // create bucket entirely, so anything looser here would quietly raise the
  // real ceiling on group creation.
  ensureCategoryChat: {
    maxTokens: 5,
    refillRate: 5,
    refillIntervalMs: 60000,
    dailyLimit: 50,
  },

  // BUT-1747 panel condition 1: five per hour, ten per day.
  exportSharedResidue: {
    maxTokens: 5,
    refillRate: 5,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 10,
  },
  // BUT-2318: the same numbers as `exportSharedResidue`.
  exportCommentReactions: {
    maxTokens: 5,
    refillRate: 5,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 10,
  },
  // BUT-2353: the same numbers as `exportSharedResidue`.
  exportModerationAppeals: {
    maxTokens: 5,
    refillRate: 5,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 10,
  },
  // BUT-2414: the same numbers as `exportSharedResidue`.
  exportErasureResidue: {
    maxTokens: 5,
    refillRate: 5,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 10,
  },

  // BUT-2481: "Logga ut från alla enheter", three per hour, ten per day. Its
  // own entry on purpose: `withRateLimit` would also draw on the shared AI budget.
  revokeOtherSessions: {
    maxTokens: 3,
    refillRate: 3,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 10,
  },

  // BUT-2590: one per password re-check on an unverified account, so a few
  // mistyped passwords fit.
  issueSignInPass: {
    maxTokens: 10,
    refillRate: 10,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 30,
  },

  // BUT-2222: called once each time "Mina anmälningar" loads.
  getMyReportOutcomes: {
    maxTokens: 20,
    refillRate: 20,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 100,
  },
  // BUT-2353: the owner's twin of `getMyReportOutcomes`, the same numbers.
  getMyContentDecisions: {
    maxTokens: 20,
    refillRate: 20,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 100,
  },
  // BUT-2353: one appeal per party per decision, so a handful a day is ample.
  submitAppeal: {
    maxTokens: 5,
    refillRate: 5,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 10,
  },
  // BUT-2353: the moderator's appeal queue and answers (admin only).
  listOpenAppeals: {
    maxTokens: 30,
    refillRate: 30,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 200,
  },
  answerAppeal: {
    maxTokens: 30,
    refillRate: 30,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 200,
  },
  // BUT-818: the moderator views a stopped image before answering (admin only).
  // One view can take several pages.
  getQuarantinedImages: {
    maxTokens: 60,
    refillRate: 60,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 400,
  },
  // BUT-1528: the moderator's closed-report list and reopening (admin only).
  listClosedReports: {
    maxTokens: 60,
    refillRate: 60,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 400,
  },
  // BUT-681: each closed link takes a look-up and a close.
  closeReportedRecipeLink: {
    maxTokens: 30,
    refillRate: 30,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 200,
  },
  reopenReport: {
    maxTokens: 30,
    refillRate: 30,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 200,
  },
  // BUT-1517: admin pool inspection and quarantine.
  adminInspectPool: {
    maxTokens: 30,
    refillRate: 30,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 200,
  },
  adminSetPoolQuarantine: {
    maxTokens: 30,
    refillRate: 30,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 200,
  },
  // BUT-2329: freeze, extend or release a report's text copy (admin only).
  freezeReportEvidence: {
    maxTokens: 30,
    refillRate: 30,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 200,
  },
  // Admin-vy "Skapa granskning": each run rebuilds the bot branch and PR on
  // GitHub, per admin and across all admins (subject `all-admins`).
  createIngredientChangePr: {
    maxTokens: 10,
    refillRate: 10,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 30,
  },
  createIngredientChangePrGlobal: {
    maxTokens: 20,
    refillRate: 20,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 60,
  },

  // BUT-2331: reports, charged by `onReportCreated` per report filed.
  reportContent: {
    maxTokens: 10,
    refillRate: 10,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 20,
  },
  // BUT-2331: `csam` reports get their own bucket, so other reports cannot use
  // up the room these need.
  reportContentCsam: {
    maxTokens: 10,
    refillRate: 10,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 50,
  },
  // BUT-2339: "Det här är inte min rätt" gets its own bucket, so a person
  // whose name was forged onto many dishes does not spend the room their
  // other reports need (ADR-0029).
  reportContentMisattribution: {
    maxTokens: 20,
    refillRate: 20,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 50,
  },

  // Notification Operations
  sendNotification: {
    maxTokens: 60,
    refillRate: 30,
    refillIntervalMs: 60000,
  },
  // BUT-1664: denominated in NOTIFICATIONS, not calls. The callable charges
  // one token per notification in the batch, so `maxTokens` must cover one
  // full-size batch (the callable caps at 100) or every large batch would be
  // denied outright. `refillRate` matches sendNotification's 30/min so the
  // sustained per-notification budget is the same whichever path a caller uses.
  sendNotificationBatch: {
    maxTokens: 100,
    refillRate: 30,
    refillIntervalMs: 60000,
  },

  // Import Operations (LLM-backed downstream — carries a daily cap too)
  importRecipe: {
    maxTokens: 10,
    refillRate: 3,
    refillIntervalMs: 60000,
    dailyLimit: 100,
  },

  // BUT-2609: a YouTube video's title and description, per caller and then
  // across all callers (subject `all-users`). The shared bucket is charged once
  // per request to YouTube, retries included. YouTube's day starts at midnight
  // in California and ours at midnight UTC, so two of our days can fall in one
  // of theirs: the shared cap stays under half of YouTube's 10 000.
  fetchYoutubeVideo: {
    maxTokens: 10,
    refillRate: 5,
    refillIntervalMs: 60000,
    dailyLimit: 30,
  },
  fetchYoutubeVideoGlobal: {
    maxTokens: 300,
    refillRate: 300,
    refillIntervalMs: 60000,
    dailyLimit: 4500,
  },

  // BUT-1386: signup age-verification callable. A user calls it ~once at
  // onboarding; a tight per-user bucket plus the per-IP audit cap in the CF
  // bound a retry storm or a single-account abuse loop.
  verifySignupAge: {
    maxTokens: 5,
    refillRate: 5,
    refillIntervalMs: 60000,
  },

  // BUT-920: the guest-to-account upgrade runs the same age core once per
  // upgrade, so it takes verifySignupAge's bound.
  finishGuestUpgrade: {
    maxTokens: 5,
    refillRate: 5,
    refillIntervalMs: 60000,
  },

  // BUT-1629: minor searchability opt-in callable. A privacy toggle is flipped
  // a handful of times ever, so this is purely an abuse/retry-storm bound —
  // tight enough that a scripted loop can't hammer the Admin-SDK write path,
  // loose enough that a user flipping the switch back and forth never notices.
  setProfileSearchability: {
    maxTokens: 10,
    refillRate: 5,
    refillIntervalMs: 60000,
  },

  // Analytics/Logging Operations (moderate limits)
  logParseEvent: {
    maxTokens: 30,
    refillRate: 10,
    refillIntervalMs: 60000,
  },
  // BUT-1378: parse corrections fire on every recipe save. Declared explicitly
  // (was silently falling through to `default`'s 30/10, contradicting the
  // call-site's documented 60/min). 60 burst, refilling 60/min ≈ 1/sec.
  logParseCorrection: {
    maxTokens: 60,
    refillRate: 60,
    refillIntervalMs: 60000,
  },
  // BUT-449: Web error reporting. Slightly tighter than logParseEvent —
  // a runaway error loop could otherwise flood Cloud Logging cheaply.
  logWebError: {
    maxTokens: 20,
    refillRate: 5,
    refillIntervalMs: 60000,
  },
  // BUT-2800: unauthenticated sign-in failure telemetry, keyed by hashed IP.
  logSignInFailure: {
    maxTokens: 20,
    refillRate: 10,
    refillIntervalMs: 60000,
    dailyLimit: 100,
  },
  // BUT-2800: read-heavy Art. 15 audit-log export (paginated, so higher burst
  // than single-doc exports).
  exportAuditLogs: {
    maxTokens: 10,
    refillRate: 10,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 20,
  },
  // BUT-2800: Art. 15 MFA recovery-data export (matches other Art. 15 exports).
  exportMfaRecoveryData: {
    maxTokens: 5,
    refillRate: 5,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 10,
  },
  // BUT-2800: notification open telemetry.
  recordNotificationOpened: {
    maxTokens: 30,
    refillRate: 15,
    refillIntervalMs: 60000,
  },
  // BUT-2800: friend and group-invitation accept (matches acceptListInvitation).
  acceptFriendRequest: {
    maxTokens: 10,
    refillRate: 10,
    refillIntervalMs: 60000,
  },
  acceptGroupInvitation: {
    maxTokens: 10,
    refillRate: 10,
    refillIntervalMs: 60000,
  },
  // BUT-2800: account-deletion scheduling and cancellation write Firestore +
  // Auth custom claims (+ session revocation on schedule).
  scheduleAccountDeletion: {
    maxTokens: 5,
    refillRate: 5,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 10,
  },
  cancelAccountDeletion: {
    maxTokens: 10,
    refillRate: 10,
    refillIntervalMs: 3600000, // 1 hour
    dailyLimit: 20,
  },

  // Default for unspecified operations
  default: {
    maxTokens: 30,
    refillRate: 10,
    refillIntervalMs: 60000,
  },
};

// =============================================================================
// Rate Limit Functions
// =============================================================================

/**
 * Get rate limit configuration for an operation.
 */
function getConfig(operationType: string): RateLimitConfig {
  return RATE_LIMIT_CONFIGS[operationType] || RATE_LIMIT_CONFIGS["default"];
}

/**
 * Test seam: overrides the Firestore handle used by checkRateLimit so the
 * transaction wiring (daily-cap deny-before-consume, counter persistence) can
 * be exercised without an emulator. Production never sets this; pass null to
 * restore the real Admin SDK handle. Mirrors __resetGlobalLimitsCacheForTest.
 */
let firestoreForTest: Firestore | null = null;

export function __setFirestoreForTest(
  db: Firestore | null
): void {
  firestoreForTest = db;
}

function getFirestore(): Firestore {
  return firestoreForTest ?? getAdminFirestore();
}

/**
 * Get Firestore reference for rate limit document.
 * Stored under system_rate_limits/ (not user subcollection) so clients cannot
 * reset their own limits by deleting documents.
 */
function getRateLimitRef(
  userId: string,
  operationType: string
): DocumentReference {
  return getFirestore()
    .collection("system_rate_limits")
    .doc(`${userId}_${operationType}`);
}

/**
 * Result of refilling a bucket up to `now`.
 *
 * `effectiveRefill` is the timestamp that must be persisted as the new
 * `lastRefill`. It is NOT simply `now`: when only a fraction of a refill
 * interval has elapsed we credit the corresponding fraction of a token and
 * carry the unused remainder forward by advancing `lastRefill` only by the
 * time we actually consumed. Persisting `now` instead would discard that
 * sub-interval progress, so a user requesting faster than one interval would
 * never refill and stay locked out far longer than the configured rate.
 */
interface RefillResult {
  tokens: number;
  effectiveRefill: Date;
}

/**
 * Calculate current available tokens based on time elapsed, crediting
 * fractional-interval progress instead of flooring it away.
 *
 * Exported as a test seam (the refill math is the BUT bug-35 fix); not part
 * of the public middleware contract.
 */
export function calculateCurrentTokens(
  storedTokens: number,
  lastRefill: Date,
  config: RateLimitConfig
): RefillResult {
  const now = Date.now();
  const elapsed = Math.max(0, now - lastRefill.getTime());

  // Continuous refill: tokens accrue at refillRate per refillIntervalMs.
  const tokensPerMs = config.refillRate / config.refillIntervalMs;
  const refilled = storedTokens + elapsed * tokensPerMs;
  const tokens = Math.min(config.maxTokens, refilled);

  // If the bucket capped out, anchor lastRefill at `now` (all elapsed time is
  // accounted for). Otherwise advance it by the whole-millisecond span of the
  // tokens we actually credited, leaving the sub-token remainder of time to
  // accrue on the next call.
  let effectiveRefill: Date;
  if (tokens >= config.maxTokens) {
    effectiveRefill = new Date(now);
  } else {
    const creditedMs = Math.floor((tokens - storedTokens) / tokensPerMs);
    effectiveRefill = new Date(lastRefill.getTime() + creditedMs);
  }

  return { tokens, effectiveRefill };
}

/** UTC day key — same shape as checkGlobalLimit's dayKey (month is 0-based;
 * only used for equality, never parsed back). */
function utcDayKey(now: Date): string {
  return `${now.getUTCFullYear()}-${now.getUTCMonth()}-${now.getUTCDate()}`;
}

/** Outcome of the per-user daily-cap evaluation (BUT-1477). */
export interface DailyCapResult {
  allowed: boolean;
  /** Requests already made today (0 after a UTC-day rollover). */
  priorDailyCount: number;
  /** Day key to persist alongside the incremented counter. */
  dayKey: string;
  /** Set when denied: ms until the counter resets (next UTC midnight). */
  retryAfterMs?: number;
}

/**
 * Evaluate the per-user daily cap against the stored counter.
 *
 * Pure function, exported as a test seam (mirrors calculateCurrentTokens);
 * not part of the public middleware contract. A stored counter from an
 * earlier UTC day (or a pre-BUT-1477 doc with no counter) reads as 0.
 */
export function evaluateDailyCap(
  stored: { dayKey?: string; dailyCount?: number } | undefined,
  config: RateLimitConfig,
  now: Date
): DailyCapResult {
  const dayKey = utcDayKey(now);
  const priorDailyCount =
    stored?.dayKey === dayKey ? (stored.dailyCount ?? 0) : 0;

  if (config.dailyLimit !== undefined && priorDailyCount >= config.dailyLimit) {
    const nextUtcMidnight = Date.UTC(
      now.getUTCFullYear(),
      now.getUTCMonth(),
      now.getUTCDate() + 1
    );
    return {
      allowed: false,
      priorDailyCount,
      dayKey,
      retryAfterMs: nextUtcMidnight - now.getTime(),
    };
  }

  return { allowed: true, priorDailyCount, dayKey };
}

/**
 * Check if a rate limit allows the request.
 *
 * @param userId - User making the request
 * @param operationType - Type of operation (e.g., 'structureRecipe')
 * @param tokensRequired - Number of tokens to consume (default: 1)
 * @returns RateLimitCheckResult with allowed status and details
 */
export async function checkRateLimit(
  userId: string,
  operationType: string,
  tokensRequired: number = 1
): Promise<RateLimitCheckResult> {
  const config = getConfig(operationType);
  const docRef = getRateLimitRef(userId, operationType);

  try {
    // Use transaction for atomic read-update
    const result = await getFirestore().runTransaction(async (transaction) => {
      const doc = await transaction.get(docRef);
      const now = new Date();

      let currentTokens: number;
      // Timestamp to persist as the new lastRefill. Preserves sub-interval
      // refill progress (see calculateCurrentTokens) rather than resetting to
      // `now`, which would strand fractional accrual and lock users out early.
      let refillAnchor: Date;
      let storedData: StoredRateLimit | undefined;

      if (doc.exists) {
        storedData = doc.data() as StoredRateLimit;
        const refill = calculateCurrentTokens(
          storedData.tokens,
          storedData.lastRefill.toDate(),
          config
        );
        currentTokens = refill.tokens;
        refillAnchor = refill.effectiveRefill;
      } else {
        // First request - start with full bucket
        currentTokens = config.maxTokens;
        refillAnchor = now;
      }

      // BUT-1477: per-user daily cap, checked before consuming minute-bucket
      // tokens (a denied request must not eat bucket capacity). Same
      // transaction, same doc — no extra reads.
      const dailyCap = evaluateDailyCap(storedData, config, now);
      if (!dailyCap.allowed) {
        const retryAfterMs = dailyCap.retryAfterMs ?? 24 * 60 * 60 * 1000;
        return {
          allowed: false,
          remainingTokens: currentTokens,
          retryAfterMs,
          reason:
            `Daily limit reached for ${operationType}. ` +
            `Resets in ${Math.ceil(retryAfterMs / 1000)} seconds (midnight UTC).`,
        };
      }

      // Check if enough tokens available
      if (currentTokens < tokensRequired) {
        // Calculate when tokens will be available
        const tokensNeeded = tokensRequired - currentTokens;
        const intervalsNeeded = Math.ceil(tokensNeeded / config.refillRate);
        const retryAfterMs = intervalsNeeded * config.refillIntervalMs;

        return {
          allowed: false,
          remainingTokens: currentTokens,
          retryAfterMs,
          reason: `Rate limit exceeded for ${operationType}. Try again in ${Math.ceil(retryAfterMs / 1000)} seconds.`,
        };
      }

      // Consume tokens and update Firestore. The daily counter is tracked for
      // every operation (observability); it's only ENFORCED when the config
      // declares a dailyLimit.
      const newTokens = currentTokens - tokensRequired;
      const updateData: Partial<StoredRateLimit> = {
        tokens: newTokens,
        lastRefill: Timestamp.fromDate(refillAnchor),
        operationType,
        updatedAt: Timestamp.now(),
        dayKey: dailyCap.dayKey,
        dailyCount: dailyCap.priorDailyCount + 1,
      };

      if (doc.exists) {
        transaction.update(docRef, updateData);
      } else {
        transaction.set(docRef, updateData);
      }

      return {
        allowed: true,
        remainingTokens: newTokens,
        dailyCount: updateData.dailyCount,
      };
    });

    // Here rather than in withRateLimit, so the OCR retry's direct call is
    // counted too. Only the AI operations: they are what the morning koll
    // reports on.
    if (
      AI_OPERATIONS.has(operationType) &&
      config.dailyLimit !== undefined &&
      result.dailyCount !== undefined
    ) {
      signalIfCrossed({
        cap: "user_day",
        count: result.dailyCount,
        limit: config.dailyLimit,
        operationType,
        userIdHash: hashUid(userId),
      });
    }
    return result;
  } catch (error) {
    // Fail closed — deny on Firestore errors to prevent abuse
    logger.error(
      `Rate limit check failed for ${operationType}, denying request:`,
      error
    );

    return {
      allowed: false,
      remainingTokens: 0,
      retryAfterMs: 30000,
      reason: "Rate limit check unavailable. Please try again shortly.",
      // ABORTED is contention on this caller's own bucket, which a burst of
      // its own requests produces; that stays a plain denial.
      ...((error as { code?: number }).code === 10 ? {} : { unavailable: true }),
    };
  }
}

/**
 * Log rate limit violation for monitoring.
 */
async function logRateLimitViolation(
  userId: string,
  operationType: string,
  result: RateLimitCheckResult
): Promise<void> {
  // A denial from our own failed check is not the caller's doing (BUT-2138).
  // Counted beside the row write, not after it, so a denial waits for one
  // round trip rather than two; neither can throw.
  const now = new Date();
  const counted = result.unavailable
    ? Promise.resolve()
    : recordViolation(getFirestore(), userId, operationType, utcDayKey(now), now);

  try {
    // BUT-1692: `getFirestore()`, not `getAdminFirestore()` directly. This row is
    // the whole reason callers must go through `enforceRateLimit` rather than
    // `checkRateLimit` + a local throw, so a test has to be able to observe it;
    // bypassing the seam made the audit write assertable only against a live
    // emulator, which is why the batch path shipped without that assertion.
    await getFirestore().collection("system_events").add({
      type: "rate_limit_violation",
      userIdHash: hashUid(userId),
      operationType,
      remainingTokens: result.remainingTokens,
      retryAfterMs: result.retryAfterMs,
      timestamp: FieldValue.serverTimestamp(),
    });
  } catch (error) {
    // Don't fail the request if logging fails
    logger.warn("Failed to log rate limit violation:", error);
  }
  await counted;
}

// =============================================================================
// Global Aggregate Limits
// =============================================================================

/**
 * Hardcoded defaults for the global aggregate caps. Used as fallback when
 * `system/config` is missing the override fields, malformed, or unreachable.
 *
 * BUT-687: live values come from `system/config.globalHourlyLimit` /
 * `system/config.globalDailyLimit` (same Firestore doc as the BUT-439 kill
 * switch). Module-scope cache lasts the entire warm-instance lifetime —
 * which under sustained traffic can be 30+ minutes. Operator overrides
 * propagate on the *next cold start*, not within the cache TTL. Acceptable
 * because these caps are a soft cost-shaping lever; the master kill
 * (`aiEnabled`) is the authoritative emergency brake.
 */
const DEFAULT_GLOBAL_HOURLY_LIMIT = 1000;
const DEFAULT_GLOBAL_DAILY_LIMIT = 10000;

interface GlobalLimits {
  hourly: number;
  daily: number;
}

let cachedGlobalLimits: GlobalLimits | null = null;

/**
 * Optional override of the Firestore loader for unit tests. When set, takes
 * precedence over the default `system/config` read. Reset between tests with
 * `__resetGlobalLimitsCacheForTest()`.
 */
let globalLimitsLoaderForTest:
  | (() => Promise<Partial<GlobalLimits> | null>)
  | null = null;

function readPositiveNumber(
  data: unknown,
  key: string,
  fallback: number
): number {
  const v = (data as Record<string, unknown> | null | undefined)?.[key];
  return typeof v === "number" && Number.isFinite(v) && v > 0 ? v : fallback;
}

async function loadGlobalLimits(): Promise<GlobalLimits> {
  if (cachedGlobalLimits) return cachedGlobalLimits;
  try {
    const data = globalLimitsLoaderForTest
      ? await globalLimitsLoaderForTest()
      : (await getAdminFirestore().doc("system/config").get()).data();
    cachedGlobalLimits = {
      hourly: readPositiveNumber(
        data,
        "globalHourlyLimit",
        DEFAULT_GLOBAL_HOURLY_LIMIT
      ),
      daily: readPositiveNumber(
        data,
        "globalDailyLimit",
        DEFAULT_GLOBAL_DAILY_LIMIT
      ),
    };
  } catch (err) {
    logger.warn("Failed to load global rate limits, using defaults", err);
    cachedGlobalLimits = {
      hourly: DEFAULT_GLOBAL_HOURLY_LIMIT,
      daily: DEFAULT_GLOBAL_DAILY_LIMIT,
    };
  }
  return cachedGlobalLimits;
}

/**
 * Test seam: clear the module-scope cache so a subsequent `checkGlobalLimit`
 * re-reads from the Firestore stub. Production code never calls this.
 */
export function __resetGlobalLimitsCacheForTest(
  loader?: () => Promise<Partial<GlobalLimits> | null>
): void {
  cachedGlobalLimits = null;
  globalLimitsLoaderForTest = loader ?? null;
}

/**
 * Check global aggregate LLM call limits.
 * Uses Firestore atomic increments on system/llmLimits document.
 * Limits themselves come from `system/config` (BUT-687), with hardcoded
 * fallbacks if the doc / fields are missing.
 *
 * @returns true if within limits, false if exceeded
 */
export async function checkGlobalLimit(): Promise<boolean> {
  // Load limits first (loader may be a test seam that doesn't touch Firestore).
  const { hourly: hourlyLimit, daily: dailyLimit } = await loadGlobalLimits();

  try {
    const limitsRef = getAdminFirestore().doc("system/llmLimits");
    const result = await getAdminFirestore().runTransaction(async (tx) => {
      const doc = await tx.get(limitsRef);
      const now = new Date();
      const currentHour = `${now.getUTCFullYear()}-${now.getUTCMonth()}-${now.getUTCDate()}-${now.getUTCHours()}`;
      const currentDay = `${now.getUTCFullYear()}-${now.getUTCMonth()}-${now.getUTCDate()}`;

      const data = doc.exists ? doc.data()! : {};

      // Reset counters if period changed
      const hourlyCount = data.hourKey === currentHour ? (data.hourlyCount ?? 0) : 0;
      const dailyCount = data.dayKey === currentDay ? (data.dailyCount ?? 0) : 0;

      if (hourlyCount >= hourlyLimit || dailyCount >= dailyLimit) {
        return null;
      }

      tx.set(limitsRef, {
        hourKey: currentHour,
        hourlyCount: hourlyCount + 1,
        dayKey: currentDay,
        dailyCount: dailyCount + 1,
        updatedAt: FieldValue.serverTimestamp(),
      });

      return { hourly: hourlyCount + 1, daily: dailyCount + 1 };
    });

    if (!result) return false;
    signalIfCrossed({ cap: "global_hour", count: result.hourly, limit: hourlyLimit });
    signalIfCrossed({ cap: "global_day", count: result.daily, limit: dailyLimit });
    return true;
  } catch (error) {
    // Fail closed on error — deny request to prevent abuse bypass
    logger.error("Global limit check failed, denying request:", error);
    return false;
  }
}

// =============================================================================
// Middleware Wrapper
// =============================================================================

/**
 * Higher-order function that wraps a callable handler with rate limiting.
 *
 * @param operationType - Type of operation for rate limiting
 * @param handler - The original request handler
 * @param tokensRequired - Number of tokens to consume per request (default: 1)
 * @returns Wrapped handler that enforces rate limits
 *
 * @example
 * ```typescript
 * export const structureRecipe = onCall<StructureRecipeRequest>(
 *   { secrets: [...], memory: "512MiB" },
 *   withRateLimit('structureRecipe', async (request) => {
 *     // Original handler logic
 *   })
 * );
 * ```
 */
export function withRateLimit<TRequest, TResponse>(
  operationType: string,
  handler: (request: CallableRequest<TRequest>) => Promise<TResponse>,
  tokensRequired: number = 1
): (request: CallableRequest<TRequest>) => Promise<TResponse> {
  return async (request: CallableRequest<TRequest>): Promise<TResponse> => {
    // Must be authenticated
    if (!request.auth) {
      throw new HttpsError(
        "unauthenticated",
        "Du måste vara inloggad för att använda denna funktion."
      );
    }

    const userId = request.auth.uid;

    // BUT-1577: check the PER-USER limit before touching the global counter.
    // checkGlobalLimit atomically *increments* the shared hourly/daily LLM
    // budget, so running it first let a user whose own limit denies the request
    // still inflate that shared counter — a single abuser could exhaust the
    // global budget for everyone with requests that never ran. The per-user
    // gate runs first; the global increment happens only once the per-user
    // check has allowed the request.
    const rateLimitResult = await checkRateLimit(userId, operationType, tokensRequired);

    if (!rateLimitResult.allowed) {
      // Log violation for monitoring
      await logRateLimitViolation(userId, operationType, rateLimitResult);

      // Return 429 with Retry-After
      const retryAfterSeconds = Math.ceil((rateLimitResult.retryAfterMs || 60000) / 1000);

      logger.warn(
        `Rate limit exceeded for user ${hashUid(userId)} on ${operationType}. ` +
        `Remaining: ${rateLimitResult.remainingTokens}, Retry after: ${retryAfterSeconds}s`
      );

      throw new HttpsError(
        "resource-exhausted",
        `Du har gjort för många förfrågningar. Försök igen om ${retryAfterSeconds} sekunder.`,
        {
          retryAfterSeconds,
          remainingTokens: rateLimitResult.remainingTokens,
        }
      );
    }

    // Per-user check passed — now consume the global aggregate budget.
    const globalAllowed = await checkGlobalLimit();
    if (!globalAllowed) {
      logger.warn(
        `Global LLM limit exceeded for ${operationType} by user ${hashUid(userId)}`
      );
      throw new HttpsError(
        "resource-exhausted",
        "Systemets kapacitetsgräns har nåtts. Försök igen senare."
      );
    }

    // Both limits passed - execute handler
    logger.info(
      `Rate limit passed for ${operationType}: ${rateLimitResult.remainingTokens} tokens remaining`
    );

    return handler(request);
  };
}

/**
 * Standalone rate limit check without middleware wrapping.
 * Useful for checking limits before expensive operations.
 *
 * @throws HttpsError if rate limit exceeded
 */
export async function enforceRateLimit(
  userId: string,
  operationType: string,
  tokensRequired: number = 1
): Promise<void> {
  const result = await checkRateLimit(userId, operationType, tokensRequired);

  if (!result.allowed) {
    await logRateLimitViolation(userId, operationType, result);

    const retryAfterSeconds = Math.ceil((result.retryAfterMs || 60000) / 1000);

    throw new HttpsError(
      "resource-exhausted",
      `Rate limit exceeded for ${operationType}. Try again in ${retryAfterSeconds} seconds.`,
      {
        retryAfterSeconds,
        remainingTokens: result.remainingTokens,
      }
    );
  }
}
