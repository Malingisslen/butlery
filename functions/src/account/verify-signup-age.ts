/**
 * BUT-1386 (ADR-0002): authoritative server-side age enforcement.
 *
 * Butlery's minimum age is **15** — grounded in Sweden's Dataskyddslag
 * 2 kap. 4 § (information-society services with a social component), NOT
 * GDPR Art 8 (whose Swedish floor is 13). See ADR-0001 (the number + basis)
 * and ADR-0002 (this dual-layer enforcement design). BUT-1384 aligned every
 * client-visible age number to 15 and tightened the `settings/preferences`
 * rule floor; it left a real bypass: the client could skip / null-out
 * `birthYear` and still reach the gated collections.
 *
 * This callable closes that bypass. It is the **authoritative and only
 * writer of `birthYear`** and the only writer of the age-enforcement audit
 * event. Firestore rules (this same commit) reject any client write that
 * carries `birthYear`, and gate the four UGC create paths
 * (`recipe_comments`, `messages`, `social_requests`, `recipe_ratings`) on
 * an `ageCompliant` custom claim that only this function can set.
 *
 * **Why a custom claim, not a Firestore doc the rules `get()`** — the full
 * stakeholder panel (2026-06-27) was unanimous: a claim is bound to the
 * Firebase-issued token (unspoofable), and costs *zero* extra Firestore
 * reads on every UGC write, where a `get()` would bill one read per comment /
 * message / friend-request / rating forever. Cost is the price of the gate
 * being on a hot write path.
 *
 * **Under-15 sequencing** (decided by Malin 2026-06-27): the Auth account
 * already exists by the time onboarding collects `birthYear`, so a rejected
 * minor's account is **deleted synchronously** here and only a non-identifying
 * "a signup was blocked" record is kept — no uid / email / birth year tied to
 * the fact that a person is under 15 (Legal: do not create that link). The
 * stronger pre-Auth Identity-Platform intercept is filed as a post-launch
 * follow-up.
 *
 * **Token-refresh contract** — `setCustomUserClaims` does not change a token
 * already in the client's hand. The onboarding client MUST
 * `getIdToken(forceRefresh: true)` after a compliant result, before it lets
 * the user reach any UGC-capable screen, or `isAgeCompliant()` will deny the
 * first write off a stale token.
 */

import { onCall, HttpsError } from "firebase-functions/v2/https";
import { logger } from "firebase-functions/logger";
import { FieldValue, Firestore, Timestamp, getFirestore } from "firebase-admin/firestore";
import { Auth, getAuth } from "firebase-admin/auth";
import { hashUid } from "../shared/hash-uid";
import { enforceRateLimit } from "../middleware/rate_limiter";
import { isGuestCaller } from "../shared/caller-eligibility";
import { WEB_CALLABLE_ORIGINS } from "../shared/web-origins";


/** ADR-0001. Kept in sync with `OnboardingViewModel.minAgeYears` (Dart) and
 *  `UserProfile`'s birthYear invariant. */
export const MIN_AGE_YEARS = 15;

/** BUT-674: a compliant user (≥15) who `ageVerdict` calls a minor gets
 *  extra protections downstream (default-private profile, DM restrictions,
 *  analytics minimization). 18 is the age-of-majority line, independent of the
 *  15-year service-eligibility floor above. */
export const AGE_OF_MAJORITY_YEARS = 18;

/** Lower plausibility bound for a self-declared birth year. Mirrors the
 *  Firestore rule + `UserProfile` validation. */
const MIN_PLAUSIBLE_BIRTH_YEAR = 1900;

/** Per-IP audit-write ceiling, FinOps condition: a bot rotating UIDs from one
 *  IP must not be able to loop the billable audit collection. 5 writes / hour. */
const IP_AUDIT_CAP_PER_HOUR = 5;

export interface VerifySignupAgeRequest {
  /** Self-declared birth year collected during onboarding. */
  birthYear: number;
}

export interface VerifySignupAgeResponse {
  /** True when the caller is ≥15. When false, the caller's Auth account has
   *  been deleted server-side. */
  compliant: boolean;
  /** BUT-1454: true when the caller is a compliant minor. Lets the onboarding
   *  client hold the right profile without re-reading the private settings doc.
   *  Always false on the rejected (deleted) path. */
  isMinor: boolean;
}

export function isValidBirthYear(birthYear: unknown): birthYear is number {
  return (
    typeof birthYear === "number" &&
    Number.isInteger(birthYear) &&
    birthYear >= MIN_PLAUSIBLE_BIRTH_YEAR &&
    birthYear <= new Date().getFullYear()
  );
}

/**
 * Coarsen a birth year to its decade ("1994" -> "1990s") for the audit event.
 * Data-minimisation (Privacy condition): the audit only needs to prove the
 * check happened and its outcome, not replay the exact input.
 */
function birthDecade(birthYear: number): string {
  return `${Math.floor(birthYear / 10) * 10}s`;
}

/**
 * BUT-1436: sanitized error fields for structured logging — never the raw error
 * object, which on some Firebase error paths (e.g. an `auth.deleteUser` failure)
 * can embed the operating account's uid. Keeps logs consistent with the
 * hashUid-everywhere discipline: only a string code + message reach Cloud
 * Logging.
 */
function errorFields(err: unknown): { errCode?: string; errMessage: string } {
  const code = (err as { code?: unknown })?.code;
  return {
    errCode: typeof code === "string" ? code : undefined,
    errMessage: err instanceof Error ? err.message : String(err),
  };
}

export const verifySignupAge = onCall<VerifySignupAgeRequest>(
  {
    memory: "256MiB",
    timeoutSeconds: 60,
    cors: WEB_CALLABLE_ORIGINS,
    // BUT-760 pattern: user-facing account callable — App Check defense-in-depth.
    // Inert until App Check is flipped to Enforce in the console; that flip is a
    // release gate on this ticket (Security + FinOps conditions), not a follow-up.
    enforceAppCheck: true,
  },
  async (request): Promise<VerifySignupAgeResponse> => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Sign-in required.");
    }
    const uid = request.auth.uid;

    // Validate input before any work. A non-int / out-of-range year is a
    // client bug or an attack — reject loudly, write nothing.
    const birthYear = request.data?.birthYear;
    if (!isValidBirthYear(birthYear)) {
      throw new HttpsError(
        "invalid-argument",
        "A valid birth year is required.",
      );
    }

    // Per-user token bucket (operation 'verifySignupAge'). Deliberately NOT
    // `withRateLimit` — that helper also gates on the LLM global limiter
    // (system/llmLimits, the `aiEnabled` kill switch), which would wrongly
    // break signups whenever AI is disabled. Per-user + per-IP is the right
    // pair for an account callable.
    await enforceRateLimit(uid, "verifySignupAge");

    // Per-IP hourly cap — independent of uid, so a bot rotating fresh accounts
    // from one IP can't loop the audit write. Fail closed.
    const ip = request.rawRequest?.ip ?? "unknown";
    const db = getFirestore();
    await enforceIpAuditCap(db, ip);

    return runVerifySignupAgeWithDeps(
      { db, auth: getAuth() },
      uid,
      birthYear,
      { guest: isGuestCaller(request.auth) },
    );
  },
);

export interface VerifySignupAgeDeps {
  db: Firestore;
  auth: Auth;
}

/** Required rather than defaulted: a caller that forgot it would hand a guest
 *  the claim. */
export interface VerifySignupAgeMode {
  guest: boolean;
}

/**
 * DI core — exposed for unit tests (mirrors `runAccountDeletionWithDeps`).
 * Idempotent: a retried signup whose claim is already set returns success
 * without a duplicate write or audit row.
 */
export async function runVerifySignupAgeWithDeps(
  deps: VerifySignupAgeDeps,
  uid: string,
  birthYear: number,
  mode: VerifySignupAgeMode,
): Promise<VerifySignupAgeResponse> {
  const { db: database, auth } = deps;
  // A year already stored decides, never the one in this call: firestore.rules
  // reads users/{uid}.isMinor, so a second call must not be able to change it. Correcting a
  // wrong stored year is an admin action, not this callable.
  const storedYear = await readStoredBirthYear(database, uid);
  const effectiveYear = storedYear ?? birthYear;
  const { compliant } = ageVerdict(effectiveYear);

  if (!compliant) {
    // Non-identifying record ONLY (Legal): never link a real identity to the
    // fact that a person is under 15. No uid, no email, no birth year — just
    // that a signup was blocked, when, and on what basis.
    await writeRejectionAudit(database);

    // Synchronous deletion of the just-created Auth account. Firing
    // `auth.deleteUser` triggers the existing `onUserDeleted` v1 trigger,
    // which cascades any partial onboarding Firestore data (user doc,
    // settings) and cross-user rows. The client surfaces a butler-voice
    // rejection and returns to start.
    try {
      await auth.deleteUser(uid);
    } catch (err) {
      logger.error("[verifySignupAge] under-15 auth delete failed", {
        uid_prefix: hashUid(uid),
        ...errorFields(err),
      });
      // Surface so the client does NOT proceed as if admitted.
      throw new HttpsError(
        "internal",
        "Could not complete age verification. Please try again.",
      );
    }
    logger.info("[verifySignupAge] rejected under-15 + account deleted");
    return { compliant: false, isMinor: false };
  }

  if (mode.guest) {
    // BUT-920 panel condition: a guest gets the age test and the artefacts but
    // not the claim, which waits for finishGuestUpgrade. Every path gated on
    // the claim then stays closed to a guest with no list of exceptions. This
    // branch returns above the retry branch, so a guest's retry never reaches
    // a claim write either.
    const settled = await writeComplianceArtifacts(database, uid, effectiveYear, mode);
    logger.info("[verifySignupAge] admitted ≥15 guest, claim deferred", {
      uid_prefix: hashUid(uid),
    });
    return { compliant: true, isMinor: settled.isMinor };
  }

  // Idempotency: if the claim is already set, this is a retry.
  const user = await auth.getUser(uid);
  const existingClaims = user.customClaims ?? {};
  if (existingClaims.ageCompliant === true) {
    // BUT-1435: NOT a bare no-op. The write order is claim-first, so an earlier
    // attempt may have set the claim but then failed before/within the artifact
    // writes — leaving a compliant user with the gate claim but no stored
    // birthYear / consent-audit row. Re-assert the artifacts idempotently
    // (merge-sets + a deterministic-id audit → no duplicates) so a
    // partial-failure retry converges, then return success.
    const settled = await writeComplianceArtifacts(database, uid, effectiveYear, mode);
    logger.info("[verifySignupAge] idempotent retry — artifacts re-ensured", {
      uid_prefix: hashUid(uid),
    });
    return { compliant: true, isMinor: settled.isMinor };
  }

  // First successful pass. Claim first (the gate) so that if anything fails the
  // user is never left able-to-post without a recorded age; then the
  // idempotent compliance artifacts (a partial failure here is recovered by the
  // retry branch above).
  await auth.setCustomUserClaims(uid, { ...existingClaims, ageCompliant: true });
  const settled = await writeComplianceArtifacts(database, uid, effectiveYear, mode);

  logger.info("[verifySignupAge] admitted ≥15 + claim set", {
    uid_prefix: hashUid(uid),
  });
  return { compliant: true, isMinor: settled.isMinor };
}

export function ageVerdict(
  birthYear: number,
  currentYear: number = new Date().getFullYear(),
): { compliant: boolean; isMinor: boolean } {
  const age = currentYear - birthYear;
  const compliant = age >= MIN_AGE_YEARS;
  // BUT-2600 (Malin 2026-12-21): only the year is known, so a minor's
  // protection lasts out the year the person turns 18.
  return { compliant, isMinor: compliant && age <= AGE_OF_MAJORITY_YEARS };
}

function storedYearOf(data: Record<string, unknown> | undefined): number | null {
  const value = data?.birthYear;
  return isValidBirthYear(value) ? (value as number) : null;
}

async function readStoredBirthYear(
  database: Firestore,
  uid: string,
): Promise<number | null> {
  const snap = await database.doc(`users/${uid}`).get();
  return storedYearOf(snap.data());
}

/**
 * Idempotent compliance artifacts: the dual-located `birthYear` and the
 * consent-audit row. Safe to re-run on a retry (BUT-1435) — both birthYear writes are merge-sets, and the audit uses a
 * deterministic doc id (set+merge), so re-running never clobbers sibling fields
 * or duplicates the audit row.
 *
 * birthYear is dual-located in the client read paths: the profile doc
 * (users/{uid}, read by `UserProfile.fromMap`) and the settings/preferences
 * copy (read by the GDPR export). The client no longer writes either; this CF
 * is the sole writer of both.
 *
 * BUT-674: also writes `isMinor` (a compliant account not yet past the year it turns 18), server-authoritative,
 * to BOTH locations for two different consumers:
 *  - `users/{uid}` (root) — read by `firestore.rules` via `get()` to gate 1:1
 *    DMs to a minor. The root doc is owner/admin-read only, so it is NOT loaded
 *    into the client's `UserProfile`.
 *  - `users/{uid}/settings/preferences` — the CLIENT hydrates its `UserProfile`
 *    from this private doc (+ public_profiles), so mirroring `isMinor` here is
 *    how the app learns it's a minor account and applies analytics minimization
 *    (suppressing the behavioral lifecycle-stage signal). Without this mirror the
 *    client's `isMinor` would always be false and the minimization would be inert.
 * Both writes are idempotent-retry-safe (derived value, merge-set).
 *
 * BUT-2600: the call that first settles the age also takes a minor's or a
 * guest's profile out of people-search in the same transaction, so an
 * interrupted onboarding cannot leave a teen in search. An adult's value is
 * left alone: the app holds its own copy and would show the opposite. A retry
 * leaves `isSearchable` alone; by then it may be the person's own choice.
 */
async function writeComplianceArtifacts(
  database: Firestore,
  uid: string,
  birthYear: number,
  mode: VerifySignupAgeMode,
): Promise<{ birthYear: number; isMinor: boolean }> {
  // Write-once in a transaction: two first calls racing with different years
  // settle on whichever landed first.
  const userRef = database.doc(`users/${uid}`);
  const profileRef = database.doc(`public_profiles/${uid}`);
  const settledYear = await database.runTransaction(async (tx) => {
    const snap = await tx.get(userRef);
    const data = snap.data();
    const storedYear = storedYearOf(data);
    const year = storedYear ?? birthYear;
    const { isMinor } = ageVerdict(year);
    if (storedYear === null && (isMinor || mode.guest)) {
      const profile = await tx.get(profileRef);
      if (profile.exists && profile.data()?.isSearchable !== false) {
        tx.set(profileRef, { isSearchable: false }, { merge: true });
      }
    }
    if (storedYear === null || data?.isMinor !== isMinor) {
      tx.set(userRef, { birthYear: year, isMinor }, { merge: true });
    }
    return year;
  });
  const { isMinor } = ageVerdict(settledYear);

  await database
    .doc(`users/${uid}/settings/preferences`)
    .set({ birthYear: settledYear, isMinor }, { merge: true });

  await writeComplianceAudit(database, uid, settledYear);
  return { birthYear: settledYear, isMinor };
}

/** Production entry point — wraps the live Firestore + Auth. */
export async function runVerifySignupAge(
  uid: string,
  birthYear: number,
  mode: VerifySignupAgeMode,
): Promise<VerifySignupAgeResponse> {
  return runVerifySignupAgeWithDeps(
    { db: getFirestore(), auth: getAuth() },
    uid,
    birthYear,
    mode,
  );
}

/**
 * Consent-category audit row. Membership of `CONSENT_OPERATIONS`
 * (audit_logs/purge-expired.ts) makes `purgeExpiredAuditLogs` retain it for
 * 730 days (GDPR Art 7(1) — demonstrate the age-eligibility condition was
 * met). The enumeration is the filter, not the `consent_` spelling — that has
 * been true since BUT-1404 (2026-06-28), and a new consent operation that is
 * not added to the list falls to the 180-day bucket. Stores derived fact only: outcome +
 * coarse decade + hashed uid. No raw birth year, no email.
 *
 * BUT-1435: written at a DETERMINISTIC doc id (one consent row per user, the
 * correct semantics for a consent record) with set+merge, so a retry that
 * re-asserts artifacts overwrites in place rather than appending a duplicate.
 * The purge job matches by operation membership + timestamp, not by id, so
 * retention is unaffected.
 *
 * BUT-920: `event: "guest_upgrade"` records the check finishGuestUpgrade runs,
 * in a row of its own. The
 * operation stays `consent_age_verification`, which keeps the row in the
 * consent retention bucket.
 */
export async function writeComplianceAudit(
  database: Firestore,
  uid: string,
  birthYear: number,
  event?: "guest_upgrade",
): Promise<void> {
  const id = event
    ? `consent_guest_upgrade_${hashUid(uid)}`
    : `consent_age_verification_${hashUid(uid)}`;
  await database
    .collection("audit_logs")
    .doc(id)
    .set(
      {
        operation: "consent_age_verification",
        userIdHash: hashUid(uid),
        isAgeCompliant: true,
        birthDecade: birthDecade(birthYear),
        ...(event ? { event } : {}),
        timestamp: FieldValue.serverTimestamp(),
      },
      { merge: true },
    );
}

/**
 * Non-identifying rejection record (general 180-day retention — its operation
 * is not in `CONSENT_OPERATIONS`). Deliberately carries NO identifier and NO birth year: it must not
 * be possible to derive from this collection that a specific person is under
 * 15 (Legal condition).
 */
async function writeRejectionAudit(
  database: Firestore,
): Promise<void> {
  await database.collection("audit_logs").add({
    operation: "age_verification_rejected",
    reason: "under_minimum_age",
    basis: "dataskyddslag_2_4",
    timestamp: FieldValue.serverTimestamp(),
  });
}

/**
 * Per-IP hourly audit-write cap. Atomic counter keyed by hashed IP + hour
 * bucket; fails closed on the cap and on Firestore errors so it can't be used
 * to bill the audit collection unbounded.
 */
export async function enforceIpAuditCap(
  database: Firestore,
  ip: string,
): Promise<void> {
  const hour = Math.floor(Date.now() / (60 * 60 * 1000));
  const key = `${hashUid(ip)}_${hour}`;
  const ref = database.collection("system_ip_audit_caps").doc(key);
  try {
    await database.runTransaction(async (tx) => {
      const doc = await tx.get(ref);
      const count = doc.exists ? ((doc.data()?.count as number) ?? 0) : 0;
      if (count >= IP_AUDIT_CAP_PER_HOUR) {
        throw new HttpsError(
          "resource-exhausted",
          "Too many attempts. Please try again later.",
        );
      }
      tx.set(
        ref,
        {
          count: count + 1,
          // TTL field so a cleanup job / policy can reap stale buckets.
          expireAt: Timestamp.fromDate(
            new Date(Date.now() + 2 * 60 * 60 * 1000),
          ),
        },
        { merge: true },
      );
    });
  } catch (err) {
    if (err instanceof HttpsError) throw err;
    logger.error("[verifySignupAge] IP audit cap check failed — denying", {
      ...errorFields(err),
    });
    throw new HttpsError(
      "resource-exhausted",
      "Verification temporarily unavailable. Please try again shortly.",
    );
  }
}
