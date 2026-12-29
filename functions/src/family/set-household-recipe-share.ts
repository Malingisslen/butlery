/**
 * Hushållet del 3b: "Dela mina recept med hushållet". An adult member turns
 * sharing of their recipe collection with one household on or off.
 *
 * On: the caller joins the household's `recipeSharerIds`, the share document
 * names the household's adults as readers, and the first household the
 * caller shares with builds the index of their recipes. Off: the caller
 * leaves `recipeSharerIds`; with no household left the share and the index
 * are deleted. Weeks further ahead than the window that only the share let
 * in lose their basis; dishes already in an open week stay open until it
 * ends (ADR-0047).
 *
 * Each call records the choice in `audit_logs` (consent bucket) under one
 * row per user and household, pseudonymous like `writeComplianceAudit`.
 *
 * Region: inherits europe-west1 via `setGlobalOptions` in index.ts.
 */

import { onCall, HttpsError } from "firebase-functions/v2/https";
import { WEB_CALLABLE_ORIGINS } from "../shared/web-origins";
import { logger } from "firebase-functions/logger";
import { FieldValue, Firestore, getFirestore } from "firebase-admin/firestore";
import { Collections } from "../shared/collections";
import { assertAgeCompliant, assertNotGuest } from "../shared/caller-eligibility";
import { enforceRateLimit } from "../middleware/rate_limiter";
import { isValidDocId } from "../shared/valid-doc-id";
import { hashUid } from "../shared/hash-uid";
import { memberIdsOf } from "./group-household";
import { isAccountAdult } from "./start-household-week";
import { applyShareInTx } from "./household-recipe-share-store";
import { rebuildIndex } from "./household-recipe-index-store";
import { dropPendingShareGrants } from "./household-recipe-access-store";

export interface SetHouseholdRecipeShareRequest {
  householdId: string;
  on: boolean;
}

export interface SetHouseholdRecipeShareResponse {
  on: boolean;
  /** Every household the caller shares with after the call. */
  householdIds: string[];
  /** False when turning on could not build the index; the next edit or the Monday pass builds it. */
  indexReady: boolean;
}

/** Consent operations already in `CONSENT_OPERATIONS` (24-month retention). */
export const SHARE_CONSENT_ON = "consent_granted";
export const SHARE_CONSENT_OFF = "consent_revoked";
export const SHARE_CONSENT_RESOURCE = "household_recipe_share";

export function shareConsentDocId(uid: string, householdId: string): string {
  return `consent_household_recipe_share_${hashUid(uid)}_${householdId}`;
}

export const setHouseholdRecipeShare = onCall<SetHouseholdRecipeShareRequest>(
  // Turning on reads the caller's whole collection once.
  { cors: WEB_CALLABLE_ORIGINS, enforceAppCheck: true, timeoutSeconds: 300 },
  async (request): Promise<SetHouseholdRecipeShareResponse> => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Sign-in required.");
    }
    assertNotGuest(request.auth);
    const householdId = request.data?.householdId;
    const on = request.data?.on;
    if (!isValidDocId(householdId) || typeof on !== "boolean") {
      throw new HttpsError("invalid-argument", "householdId and on are required.");
    }
    assertAgeCompliant(request.auth);
    await enforceRateLimit(request.auth.uid, "setHouseholdRecipeShare");
    return setHouseholdRecipeShareWithDeps(
      getFirestore(), request.auth.uid, { householdId, on }, new Date());
  },
);

/** Dependency-injected core, exposed for tests. */
export async function setHouseholdRecipeShareWithDeps(
  db: Firestore,
  callerUid: string,
  request: SetHouseholdRecipeShareRequest,
  now: Date,
): Promise<SetHouseholdRecipeShareResponse> {
  const { householdId, on } = request;
  const householdRef = db.collection(Collections.households).doc(householdId);
  const userRef = db.collection(Collections.users).doc(callerUid);
  const consentRef = db.collection("audit_logs").doc(shareConsentDocId(callerUid, householdId));

  const outcome = await db.runTransaction(async (tx) => {
    const [householdSnap, userSnap] = await tx.getAll(householdRef, userRef);
    // One answer for "no such household" and "not in it", so a non-member
    // cannot probe whether a household exists.
    if (!householdSnap.exists || !memberIdsOf(householdSnap.data()).includes(callerUid)) {
      throw new HttpsError("permission-denied", "Not allowed.");
    }
    // A teen or someone whose age is unknown never shares (Malin 6 dec);
    // turning off is always allowed.
    if (on && !isAccountAdult(userSnap.data(), now)) {
      throw new HttpsError("permission-denied", "adult-only");
    }
    const result = await applyShareInTx(tx, db, callerUid, now, {
      householdId, on, household: householdSnap.data(),
    });
    tx.set(consentRef, {
      operation: on ? SHARE_CONSENT_ON : SHARE_CONSENT_OFF,
      resourceType: SHARE_CONSENT_RESOURCE,
      resourceId: householdId,
      userIdHash: hashUid(callerUid),
      granted: on,
      timestamp: FieldValue.serverTimestamp(),
    }, { merge: true });
    return result;
  });

  let indexReady = !on;
  if (on) {
    try {
      if (outcome.created && outcome.buildToken !== null) {
        indexReady = (await rebuildIndex(db, callerUid, now, outcome.buildToken)).status === "built";
      } else if (outcome.indexMissing) {
        indexReady = (await rebuildIndex(db, callerUid, now)).status === "built";
      } else {
        indexReady = true;
      }
    } catch (err) {
      logger.error("[setHouseholdRecipeShare] index build failed", {
        errName: err instanceof Error ? err.name : typeof err,
      });
    }
  } else {
    try {
      await dropPendingShareGrants(db, callerUid, householdId, now);
    } catch (err) {
      logger.error("[setHouseholdRecipeShare] pending share weeks not dropped", {
        errName: err instanceof Error ? err.name : typeof err,
      });
    }
  }

  logger.info("[setHouseholdRecipeShare] done", {
    caller_prefix: callerUid.slice(0, 6),
    on,
    households: outcome.householdIds.length,
    indexReady,
  });
  return { on, householdIds: outcome.householdIds, indexReady };
}
