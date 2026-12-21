/**
 * BUT-2590: a single-use pass that lets a signed-in person confirm their
 * password on an account whose address is unverified.
 *
 * A password re-check is an ordinary sign-in to Firebase, and
 * `beforeSignInAllowlist` cannot see that the caller already has a session.
 * The app asks for a pass right before the re-check and the gate spends it.
 * The pass admits nobody by itself: the gate runs only once the password has
 * been accepted.
 *
 * The pass lives in `system_rate_limits` as `{uid}_signInPass`: server-only,
 * erased with the account on the `{uid}_` prefix, and swept on `updatedAt`.
 */

import { onCall, HttpsError } from "firebase-functions/v2/https";
import { logger } from "firebase-functions/logger";
import { Firestore, Timestamp, getFirestore } from "firebase-admin/firestore";
import { UserRecord, getAuth } from "firebase-admin/auth";
import { WEB_CALLABLE_ORIGINS } from "../shared/web-origins";
import { hashUid } from "../shared/hash-uid";
import { enforceRateLimit } from "../middleware/rate_limiter";

export const SIGN_IN_PASS_TTL_MS = 60 * 1000;

/**
 * Must differ from the `signInPass` suffix below: the limiter keeps its
 * bucket at `{uid}_{key}` and would read the pass as a bucket.
 */
export const SIGN_IN_PASS_RATE_LIMIT_KEY = "issueSignInPass";

export function signInPassRef(db: Firestore, uid: string) {
  return db.collection("system_rate_limits").doc(`${uid}_signInPass`);
}

export async function writeSignInPass(
  db: Firestore,
  uid: string,
  nowMs: number,
): Promise<void> {
  await signInPassRef(db, uid).set({
    expiresAt: Timestamp.fromMillis(nowMs + SIGN_IN_PASS_TTL_MS),
    updatedAt: Timestamp.fromMillis(nowMs),
  });
}

/** Spends the pass, if there is one. True only for one that is still valid. */
export async function consumeSignInPass(
  db: Firestore,
  uid: string,
  nowMs: number,
): Promise<boolean> {
  const ref = signInPassRef(db, uid);
  // Two attempts: the blocking function that waits for this has seconds.
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) return false;
    tx.delete(ref);
    const expiresAt = snap.data()?.expiresAt;
    return expiresAt instanceof Timestamp && expiresAt.toMillis() > nowMs;
  }, { maxAttempts: 2 });
}

export interface PassAccount {
  emailVerified: boolean;
  disabled: boolean;
  /** Sessions signed in before this moment are revoked. */
  tokensValidAfterMs: number;
}

export function passAccountOf(
  user: Pick<UserRecord, "emailVerified" | "disabled" | "tokensValidAfterTime">,
): PassAccount {
  return {
    emailVerified: user.emailVerified,
    disabled: user.disabled,
    tokensValidAfterMs: Date.parse(user.tokensValidAfterTime ?? "") || 0,
  };
}

export interface SignInPassDeps {
  getAccount(uid: string): Promise<PassAccount>;
  enforceRateLimit(uid: string): Promise<void>;
  writePass(uid: string, nowMs: number): Promise<void>;
  now(): number;
}

export interface PassCaller {
  uid: string;
  token: {
    auth_time?: unknown;
    firebase?: { sign_in_provider?: unknown };
  };
}

export async function runIssueSignInPass(
  deps: SignInPassDeps,
  caller: PassCaller,
): Promise<{ issued: boolean }> {
  const { uid, token } = caller;
  const log = (outcome: string) =>
    logger.info("sign_in_pass", { outcome, uidHash: hashUid(uid) });

  if (token.firebase?.sign_in_provider !== "password") {
    log("denied_provider");
    throw new HttpsError("permission-denied", "Password sessions only.");
  }
  const account = await deps.getAccount(uid);
  // An ID token outlives a revoke by up to an hour, so a session its owner has
  // ended must be recognised here. Both times are whole seconds.
  if (
    account.disabled ||
    typeof token.auth_time !== "number" ||
    token.auth_time * 1000 < account.tokensValidAfterMs
  ) {
    log("denied_session");
    throw new HttpsError("unauthenticated", "The session has ended.");
  }
  if (account.emailVerified) return { issued: false };

  try {
    await deps.enforceRateLimit(uid);
  } catch (err) {
    log("denied_rate_limit");
    throw err;
  }
  await deps.writePass(uid, deps.now());
  log("issued");
  return { issued: true };
}

export const issueSignInPass = onCall(
  { cors: WEB_CALLABLE_ORIGINS, enforceAppCheck: true },
  async (request): Promise<{ issued: boolean }> => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Sign-in required.");
    }
    return runIssueSignInPass(
      {
        getAccount: async (uid) => passAccountOf(await getAuth().getUser(uid)),
        enforceRateLimit: (uid) =>
          enforceRateLimit(uid, SIGN_IN_PASS_RATE_LIMIT_KEY),
        writePass: (uid, nowMs) => writeSignInPass(getFirestore(), uid, nowMs),
        now: () => Date.now(),
      },
      { uid: request.auth.uid, token: request.auth.token },
    );
  },
);
