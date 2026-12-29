/**
 * Keeps the `admin` custom claim in sync with the `admins/{uid}` collection.
 *
 * The app and Firestore rules treat the existence of an `admins/{uid}` doc as
 * the single source of truth for admin access (firestore.rules `isAdmin()`).
 * Cloud Functions callables (`requireAdmin`) and Storage rules instead read the
 * `admin` custom claim. This trigger bridges the two: creating an `admins/{uid}`
 * doc grants the claim, deleting it revokes the claim — so adding one document
 * is all it takes to make every layer agree on who is an admin.
 *
 * Recompute, never delta: every delivery re-reads `admins/{uid}` live from
 * Firestore before touching custom claims, so an out-of-order retry of an
 * earlier grant can never re-grant admin after a subsequent revocation (and
 * vice versa).
 */

import {
  onDocumentCreated,
  onDocumentDeleted,
} from "firebase-functions/v2/firestore";
import { logger } from "firebase-functions/logger";
import { Auth, getAuth } from "firebase-admin/auth";
import { Firestore, getFirestore } from "firebase-admin/firestore";
import { hashUid } from "../shared/hash-uid";
import { logCascadeAbandoned } from "../shared/cascade-abandoned";
import { isCascadeEventExpired } from "../shared/with-timeout";

export type AdminClaimAuth = Pick<Auth, "getUser" | "setCustomUserClaims">;

export interface AdminClaimDb {
  collection(name: string): {
    doc(id: string): {
      get(): Promise<{ exists: boolean }>;
    };
  };
}

/**
 * Re-read `admins/{uid}` from Firestore and idempotently converge the `admin`
 * custom claim to match live state (`liveSnap.exists`).
 *
 * A missing Auth account (`auth/user-not-found`) is a permanent condition (e.g.
 * a stray `admins/{uid}` doc) so it is logged and ignored rather than retried.
 * Any other error is re-thrown so `retry: true` retries transient Auth/Firestore
 * failures.
 */
export async function syncAdminClaimWithDeps(
  deps: { db: AdminClaimDb; auth: AdminClaimAuth },
  uid: string,
): Promise<boolean> {
  const liveSnap = await deps.db.collection("admins").doc(uid).get();
  const isAdmin = liveSnap.exists;

  try {
    const user = await deps.auth.getUser(uid);
    const existingClaims = user.customClaims ?? {};
    const alreadyMatches = isAdmin
      ? existingClaims.admin === true
      : !("admin" in existingClaims);
    if (alreadyMatches) {
      return false;
    }

    const claims = { ...existingClaims };
    if (isAdmin) {
      claims.admin = true;
    } else {
      delete claims.admin;
    }
    await deps.auth.setCustomUserClaims(uid, claims);
    logger.info(
      `Admin claim ${isAdmin ? "granted" : "revoked"} for ${hashUid(uid)}`
    );
    return true;
  } catch (err) {
    const code = (err as { code?: string } | null)?.code;
    if (code === "auth/user-not-found") {
      // A stray admins doc for a nonexistent Auth user is permanent — retrying
      // would loop until expiry without ever succeeding.
      logger.warn(
        `Skipping admin claim sync for missing auth user ${hashUid(uid)}`
      );
      return false;
    }
    logger.error(
      `Failed to sync admin claim for ${hashUid(uid)}`,
      { errCode: code ?? null, errName: err instanceof Error ? err.name : typeof err }
    );
    throw err;
  }
}

export const onAdminGranted = onDocumentCreated(
  { document: "admins/{uid}", retry: true },
  async (event) => {
    if (isCascadeEventExpired(event.time)) {
      logCascadeAbandoned("onAdminGranted", event.time);
      return;
    }
    await syncAdminClaimWithDeps(
      { db: getFirestore() as unknown as Firestore, auth: getAuth() },
      event.params.uid,
    );
  }
);

export const onAdminRevoked = onDocumentDeleted(
  { document: "admins/{uid}", retry: true },
  async (event) => {
    if (isCascadeEventExpired(event.time)) {
      logCascadeAbandoned("onAdminRevoked", event.time);
      return;
    }
    await syncAdminClaimWithDeps(
      { db: getFirestore() as unknown as Firestore, auth: getAuth() },
      event.params.uid,
    );
  }
);
