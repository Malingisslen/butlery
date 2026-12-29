/**
 * Keeps the `admin` custom claim in sync with the `admins/{uid}` collection.
 *
 * The app and Firestore rules treat the existence of an `admins/{uid}` doc as
 * the single source of truth for admin access (firestore.rules `isAdmin()`).
 * Cloud Functions callables (`requireAdmin`) and Storage rules instead read the
 * `admin` custom claim. This trigger bridges the two: creating an `admins/{uid}`
 * doc grants the claim, deleting it revokes the claim — so adding one document
 * is all it takes to make every layer agree on who is an admin.
 */

import {
  onDocumentCreated,
  onDocumentDeleted,
} from "firebase-functions/v2/firestore";
import { logger } from "firebase-functions/logger";
import { Auth, getAuth } from "firebase-admin/auth";
import { hashUid } from "../shared/hash-uid";
import { logCascadeAbandoned } from "../shared/cascade-abandoned";
import { isCascadeEventExpired } from "../shared/with-timeout";

export type AdminClaimAuth = Pick<Auth, "getUser" | "setCustomUserClaims">;

/**
 * Idempotently sync the `admin` custom claim for [uid].
 *
 * A missing Auth account (`auth/user-not-found`) is a permanent condition (e.g.
 * a stray `admins/{uid}` doc) so it is logged and ignored rather than retried.
 * Any other error is re-thrown so `retry: true` retries transient Auth failures.
 */
export async function syncAdminClaimWithAuth(
  auth: AdminClaimAuth,
  uid: string,
  isAdmin: boolean,
): Promise<boolean> {
  try {
    const user = await auth.getUser(uid);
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
    await auth.setCustomUserClaims(uid, claims);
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
    await syncAdminClaimWithAuth(getAuth(), event.params.uid, true);
  }
);

export const onAdminRevoked = onDocumentDeleted(
  { document: "admins/{uid}", retry: true },
  async (event) => {
    if (isCascadeEventExpired(event.time)) {
      logCascadeAbandoned("onAdminRevoked", event.time);
      return;
    }
    await syncAdminClaimWithAuth(getAuth(), event.params.uid, false);
  }
);
