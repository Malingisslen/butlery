/**
 * BUT-2452: the guest list. While the gate is on, Identity Platform creates
 * an account only for an address on `signup_allowlist/{email}`; a public web
 * key is enough to reach the Auth REST API, so the check has to run here and
 * not in the app.
 *
 * Password sign-ups (ADR-0034, Malin 2026-10-24): a password does not prove
 * the address, so the invite survives creation and is consumed only once the
 * address is verified. `beforeSignInAllowlist` refuses an unverified sign-in
 * once the sign-up session's window has passed, with two exceptions
 * (BUT-2590): a password re-check that brings a pass from a live session, and
 * an account waiting for deletion, whose owner may sign in to undo it.
 *
 * The sign-up session is recognised on the account's own timestamps, never on
 * `additionalUserInfo.isNewUser`: firebase-functions sets that only for a
 * `beforeCreate` event, so in `beforeSignIn` it is always false (BUT-2502).
 *
 * Fails closed: a read error refuses creation with its own retryable message,
 * so an invited person is never told they are not invited. Only an exact
 * boolean `false` at `system/config.signupAllowlistEnabled` opens the gate.
 *
 * No email reaches a log line or an error message.
 */

import {
  beforeUserCreated,
  beforeUserSignedIn,
  HttpsError,
} from "firebase-functions/v2/identity";
import type { AuthBlockingEvent } from "firebase-functions/v2/identity";
import { logger } from "firebase-functions/logger";
import { Firestore, Timestamp, getFirestore } from "firebase-admin/firestore";
import { hashUid } from "../shared/hash-uid";
import { DELETION_CLAIM } from "./account-deletion-schedule";
import { consumeSignInPass } from "./sign-in-pass";

export const INVITE_COLLECTION = "signup_allowlist";

// The app matches these markers in the error text (`auth_error_mapper.dart`).
export const SIGNUP_NOT_INVITED = "SIGNUP_NOT_INVITED";
export const SIGNUP_GATE_UNAVAILABLE = "SIGNUP_GATE_UNAVAILABLE";
export const SIGNUP_EMAIL_UNVERIFIED = "SIGNUP_EMAIL_UNVERIFIED";

export type InviteState = "valid" | "missing" | "expired";

export interface AllowlistDeps {
  gateEnabled(): Promise<boolean>;
  /** Reads the invite and, when `consume` and valid, deletes it atomically. */
  checkInvite(email: string, consume: boolean): Promise<InviteState>;
  /** Spends the account's sign-in pass; true when it was still valid. */
  consumePass(uid: string): Promise<boolean>;
}

export interface GateUser {
  uid: string;
  email?: string;
  emailVerified: boolean;
  /** The sign-in presented a password (sign-in only). */
  passwordSignIn?: boolean;
  /** The account is in its deletion grace period. */
  deletionPending?: boolean;
}

export function normalizeEmail(email: string | undefined | null): string {
  return (email ?? "").trim().toLowerCase();
}

export function readGateSwitch(data: unknown): boolean {
  if (data === null || typeof data !== "object") return true;
  return (data as Record<string, unknown>).signupAllowlistEnabled !== false;
}

/** The TTL sweep can lag by a day or more, so `expireAt` is checked here. */
export function inviteState(data: unknown, nowMs: number): InviteState {
  if (data === null || data === undefined) return "missing";
  const expireAt = (data as Record<string, unknown>).expireAt;
  if (!(expireAt instanceof Timestamp)) return "expired";
  return expireAt.toMillis() > nowMs ? "valid" : "expired";
}

/**
 * Whether the address can be a `signup_allowlist` document id at all. The
 * rules only accept ids without a slash, so such an address can never be
 * invited, and passing it to `.doc()` would throw an error that repeats it.
 */
export function isInvitableAddress(email: string): boolean {
  return email !== "" && !email.includes("/") && email !== "." &&
    email !== ".." && !/^__.*__$/.test(email);
}

/** Error details for a log line; never the message, which can repeat a path. */
function errFields(err: unknown): { errCode: unknown; errName: string } {
  const code = err !== null && typeof err === "object" ?
    (err as { code?: unknown }).code ?? null : null;
  return { errCode: code, errName: err instanceof Error ? err.name : typeof err };
}

function refuse(marker: string, text: string): never {
  throw new HttpsError("permission-denied", `${marker}: ${text}`);
}

function logOutcome(fn: string, outcome: string, uid: string): void {
  logger.info("signup_gate", { fn, outcome, uidHash: hashUid(uid) });
}

export async function runSignupAllowlistWithDeps(
  deps: AllowlistDeps,
  user: GateUser,
): Promise<void> {
  const fn = "beforeCreateAllowlist";
  let enabled: boolean;
  try {
    enabled = await deps.gateEnabled();
  } catch (err) {
    logger.warn("signup_gate_read_error", {
      fn, stage: "config", uidHash: hashUid(user.uid), ...errFields(err),
    });
    refuse(SIGNUP_GATE_UNAVAILABLE, "Det gick inte att skapa kontot just nu. Försök igen om en stund.");
  }
  if (!enabled) {
    logOutcome(fn, "gate_off", user.uid);
    return;
  }

  const email = normalizeEmail(user.email);
  if (email === "") {
    logOutcome(fn, "refused_no_email", user.uid);
    refuse(SIGNUP_NOT_INVITED, "Butlery är bara öppet för inbjudna just nu.");
  }
  if (!isInvitableAddress(email)) {
    logOutcome(fn, "refused_not_invitable", user.uid);
    refuse(SIGNUP_NOT_INVITED, "Butlery är bara öppet för inbjudna just nu.");
  }

  let state: InviteState;
  try {
    state = await deps.checkInvite(email, user.emailVerified);
  } catch (err) {
    logger.warn("signup_gate_read_error", {
      fn, stage: "invite", uidHash: hashUid(user.uid), ...errFields(err),
    });
    refuse(SIGNUP_GATE_UNAVAILABLE, "Det gick inte att skapa kontot just nu. Försök igen om en stund.");
  }
  if (state !== "valid") {
    logOutcome(fn, `refused_${state}`, user.uid);
    refuse(SIGNUP_NOT_INVITED, "Butlery är bara öppet för inbjudna just nu.");
  }
  logOutcome(
    fn,
    user.emailVerified ? "allowed_consumed" : "allowed_pending_verification",
    user.uid,
  );
}

/**
 * How long after creation an unverified sign-in still counts as the sign-up
 * session. The sign-up's own sign-in arrives within seconds.
 */
export const SIGN_UP_SESSION_WINDOW_MS = 2 * 60 * 1000;

/**
 * Whether an unverified sign-in still falls in the sign-up session: the
 * account was created within the window. A missing or malformed creation
 * time reads as not new.
 */
export function signUpSessionOf(
  event: Pick<AuthBlockingEvent, "data">,
  nowMs: number,
): boolean {
  const created = Date.parse(event.data?.metadata?.creationTime ?? "");
  if (Number.isNaN(created)) return false;
  return nowMs - created <= SIGN_UP_SESSION_WINDOW_MS;
}

export async function runSignInAllowlistWithDeps(
  deps: AllowlistDeps,
  user: GateUser,
  signUpSession: boolean,
): Promise<void> {
  const fn = "beforeSignInAllowlist";
  const email = normalizeEmail(user.email);
  if (email === "") return;

  if (!user.emailVerified) {
    // The sign-up session itself must get through, or the app could never
    // send the verification mail.
    if (signUpSession) return;
    let enabled = true;
    try {
      enabled = await deps.gateEnabled();
    } catch (err) {
      logger.warn("signup_gate_read_error", {
        fn, stage: "config", uidHash: hashUid(user.uid), ...errFields(err),
      });
    }
    if (!enabled) return;
    if (user.passwordSignIn) {
      if (user.deletionPending) {
        logOutcome(fn, "allowed_deletion_pending", user.uid);
        return;
      }
      let pass = false;
      try {
        pass = await deps.consumePass(user.uid);
      } catch (err) {
        logger.warn("signup_gate_read_error", {
          fn, stage: "pass", uidHash: hashUid(user.uid), ...errFields(err),
        });
      }
      if (pass) {
        logOutcome(fn, "allowed_pass", user.uid);
        return;
      }
    }
    logOutcome(fn, "refused_unverified", user.uid);
    refuse(SIGNUP_EMAIL_UNVERIFIED, "Bekräfta din e-post via länken vi skickade.");
  }

  // A verified user is never refused here; consuming a leftover invite is
  // best effort and the TTL is the backstop.
  try {
    if (!isInvitableAddress(email) || !(await deps.gateEnabled())) return;
    const state = await deps.checkInvite(email, true);
    if (state === "valid") logOutcome(fn, "invite_consumed", user.uid);
  } catch (err) {
    logger.warn("signup_gate_consume_error", {
      fn, uidHash: hashUid(user.uid), ...errFields(err),
    });
  }
}

export function firestoreAllowlistDeps(db: Firestore): AllowlistDeps {
  return {
    async gateEnabled() {
      const snap = await db.collection("system").doc("config").get();
      return readGateSwitch(snap.exists ? snap.data() : null);
    },
    async checkInvite(email, consume) {
      const ref = db.collection(INVITE_COLLECTION).doc(email);
      return db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        const state = inviteState(snap.exists ? snap.data() : null, Date.now());
        if (state === "valid" && consume) tx.delete(ref);
        return state;
      });
    },
    consumePass: (uid) => consumeSignInPass(db, uid, Date.now()),
  };
}

export function gateUser(event: AuthBlockingEvent): GateUser {
  return {
    uid: event.data?.uid ?? "",
    email: event.data?.email,
    emailVerified: event.data?.emailVerified === true,
    passwordSignIn: event.additionalUserInfo?.providerId === "password",
    deletionPending: event.data?.customClaims?.[DELETION_CLAIM] !== undefined,
  };
}

export const beforeCreateAllowlist = beforeUserCreated(
  { region: "europe-west1" },
  async (event) => {
    await runSignupAllowlistWithDeps(firestoreAllowlistDeps(getFirestore()), gateUser(event));
  },
);

export const beforeSignInAllowlist = beforeUserSignedIn(
  { region: "europe-west1" },
  async (event) => {
    await runSignInAllowlistWithDeps(
      firestoreAllowlistDeps(getFirestore()),
      gateUser(event),
      signUpSessionOf(event, Date.now()),
    );
  },
);
