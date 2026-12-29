/**
 * Hushållet del 4 (matlådorna): `mergeOwnMealBoxesIntoHousehold` moves the
 * caller's own fridge and freezer boxes (`users/{uid}/meal_boxes`) into their
 * active household's (`households/{hid}/household_meal_boxes`). It cannot be
 * undone.
 *
 * - The household is the one `Household.pickActive` picks in the app
 *   (`activeHouseholdFor`); the client names none.
 * - Off unless `system/config.householdListEnabled` is true, the pantry
 *   merge's switch; off answers `disabled` and changes nothing.
 * - A box keeps its id, so a week's lunch that names it finds it after the
 *   move. One transaction per box: it re-reads the own box and the household
 *   box with the same id, writes the household box (joined with the one
 *   there, `planHouseholdBox`) and deletes the own box. A run that stops
 *   between boxes has moved each box once or not at all, so running it
 *   again adds nothing twice.
 * - A box outside the household rule's bounds stays, counted in `skipped`.
 * - Boxes a call does not reach are answered as `remaining`; calling again
 *   moves them. `mealBoxesMergedBy.{uid}` on the household is stamped when
 *   none is left to move and the caller is still a member.
 * - The household's and the caller's boxes together above
 *   `DEFAULT_HOUSEHOLD_BOX_CAP` are refused with
 *   `household-meal-boxes-too-large` before any box moves.
 * - Logs carry counts only: no uid, household id, dish name or recipe id.
 *
 * The callable mirrors the household rule's writer gates
 * (firestore.rules, `householdShareWriter()`), because the Admin SDK bypasses
 * them: signed in, App Check, not a guest, `ageCompliant`, member.
 *
 * Region: inherits europe-west1 via `setGlobalOptions` in index.ts.
 */

import { onCall, HttpsError } from "firebase-functions/v2/https";
import { WEB_CALLABLE_ORIGINS } from "../shared/web-origins";
import { logger } from "firebase-functions/logger";
import {
  DocumentReference,
  FieldPath,
  FieldValue,
  Firestore,
  Query,
  getFirestore,
} from "firebase-admin/firestore";
import { Collections } from "../shared/collections";
import { assertAgeCompliant, assertNotGuest } from "../shared/caller-eligibility";
import { enforceRateLimit } from "../middleware/rate_limiter";
import { isValidDocId } from "../shared/valid-doc-id";
import { activeHouseholdFor } from "./active-household";
import { memberIdsOf } from "./group-household";
import { mealBoxViewOf, planHouseholdBox } from "./meal-box-merge-plan";
import {
  MERGE_GATE_COLLECTION,
  MERGE_GATE_DOC,
  MERGE_GATE_FIELD,
} from "./merge-own-pantry";

/** The own boxes, `users/{uid}/meal_boxes` (`FirestoreCollections.mealBoxes`). */
export const OWN_MEAL_BOXES = "meal_boxes";

export const DEFAULT_MAX_BOXES = 200;
export const DEFAULT_DEADLINE_MS = 50_000;
/** The app reads a household's boxes with this limit. */
export const DEFAULT_HOUSEHOLD_BOX_CAP = 300;
const OWN_PAGE = 100;
const LOG_TAG = "[mergeOwnMealBoxesIntoHousehold]";

export interface MergeOwnMealBoxesResponse {
  status: "merged" | "disabled";
  /** Own boxes that became new household boxes. */
  moved: number;
  /** Own boxes joined to a household box with the same id. */
  merged: number;
  /** Own boxes this call did not reach; call again while above 0. */
  remaining: number;
  /** Own boxes that cannot be moved and stay. */
  skipped: number;
}

export interface MergeOwnMealBoxesOptions {
  maxBoxes?: number;
  deadlineMs?: number;
  householdCap?: number;
  /** Test seam: runs inside each box's transaction, after its reads. */
  afterBoxRead?: (boxId: string) => Promise<void>;
}

export const mergeOwnMealBoxesIntoHousehold = onCall(
  { cors: WEB_CALLABLE_ORIGINS, enforceAppCheck: true, timeoutSeconds: 120 },
  async (request): Promise<MergeOwnMealBoxesResponse> => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Sign-in required.");
    }
    assertNotGuest(request.auth);
    assertAgeCompliant(request.auth);
    await enforceRateLimit(request.auth.uid, "mergeOwnMealBoxesIntoHousehold");
    return mergeOwnMealBoxesWithDeps(getFirestore(), request.auth.uid);
  },
);

type BoxOutcome = "moved" | "merged" | "skipped" | "gone";

async function moveBox(
  db: Firestore,
  uid: string,
  ownRef: DocumentReference,
  householdRef: DocumentReference,
  options: MergeOwnMealBoxesOptions,
): Promise<{ outcome: BoxOutcome; droppedTakes: number }> {
  const target = householdRef.collection(Collections.householdMealBoxes).doc(ownRef.id);
  return db.runTransaction(async (tx) => {
    const [ownSnap, targetSnap] = await tx.getAll(ownRef, target);
    if (!ownSnap.exists) return { outcome: "gone" as const, droppedTakes: 0 };
    const own = mealBoxViewOf(ownSnap.data());
    const there = targetSnap.exists ? mealBoxViewOf(targetSnap.data()) : null;
    if (options.afterBoxRead) await options.afterBoxRead(ownRef.id);
    // A household box with this id that the rule would not accept is not
    // joined; the own box stays rather than be written over it.
    if (own === null || (targetSnap.exists && there === null)) {
      return { outcome: "skipped" as const, droppedTakes: 0 };
    }
    const plan = planHouseholdBox(own, there);
    tx.set(target, { ...plan.fields, updatedBy: uid });
    tx.delete(ownRef);
    return {
      outcome: there === null ? "moved" as const : "merged" as const,
      droppedTakes: plan.droppedTakes,
    };
  });
}

/** Dependency-injected core, exposed for tests. */
export async function mergeOwnMealBoxesWithDeps(
  db: Firestore,
  uid: string,
  options: MergeOwnMealBoxesOptions = {},
): Promise<MergeOwnMealBoxesResponse> {
  const response: MergeOwnMealBoxesResponse = {
    status: "disabled", moved: 0, merged: 0, remaining: 0, skipped: 0,
  };
  if (!isValidDocId(uid)) {
    throw new HttpsError("invalid-argument", "Bad caller.");
  }
  const gate = await db.collection(MERGE_GATE_COLLECTION).doc(MERGE_GATE_DOC).get();
  if (gate.data()?.[MERGE_GATE_FIELD] !== true) return response;
  response.status = "merged";

  const household = await activeHouseholdFor(db, uid);
  if (household === null) {
    throw new HttpsError("permission-denied", "no-household");
  }
  const deadline = Date.now() + (options.deadlineMs ?? DEFAULT_DEADLINE_MS);
  const ownBoxes = db.collection(Collections.users).doc(uid).collection(OWN_MEAL_BOXES);
  const householdBoxes = household.ref.collection(Collections.householdMealBoxes);

  const cap = options.householdCap ?? DEFAULT_HOUSEHOLD_BOX_CAP;
  const [ownCount, householdCount] = await Promise.all([
    ownBoxes.count().get(),
    householdBoxes.count().get(),
  ]);
  if (ownCount.data().count + householdCount.data().count > cap) {
    throw new HttpsError("failed-precondition", "household-meal-boxes-too-large");
  }

  const maxBoxes = options.maxBoxes ?? DEFAULT_MAX_BOXES;
  let processed = 0;
  let droppedTakes = 0;
  let stoppedEarly = false;
  let query: Query = ownBoxes.orderBy(FieldPath.documentId()).limit(OWN_PAGE);
  walk: for (;;) {
    const page = await query.get();
    for (const doc of page.docs) {
      if (processed >= maxBoxes || Date.now() >= deadline) {
        stoppedEarly = true;
        break walk;
      }
      let result: { outcome: BoxOutcome; droppedTakes: number };
      try {
        result = await moveBox(db, uid, doc.ref, household.ref, options);
      } catch (err) {
        // The error's message can carry a document path, and with it a uid.
        logger.warn(`${LOG_TAG} a box failed`, {
          errCode: (err as { code?: unknown } | null)?.code ?? "unknown",
        });
        throw new HttpsError("aborted", "retry");
      }
      droppedTakes += result.droppedTakes;
      if (result.outcome === "moved") response.moved++;
      else if (result.outcome === "merged") response.merged++;
      else if (result.outcome === "skipped") response.skipped++;
      if (result.outcome !== "skipped") processed++;
    }
    if (page.size < OWN_PAGE) break;
    query = ownBoxes.orderBy(FieldPath.documentId())
      .startAfter(page.docs[page.docs.length - 1].id).limit(OWN_PAGE);
  }

  if (stoppedEarly) {
    const left = (await ownBoxes.count().get()).data().count;
    // At least one box was seen and not reached; the skipped boxes stay too.
    response.remaining = Math.max(1, left - response.skipped);
  } else {
    await db.runTransaction(async (tx) => {
      const snap = await tx.get(household.ref);
      // Someone who left during the run is not stamped as merged.
      if (!snap.exists || !memberIdsOf(snap.data()).includes(uid)) return;
      tx.update(household.ref, new FieldPath("mealBoxesMergedBy", uid),
        FieldValue.serverTimestamp());
    });
  }

  logger.info(`${LOG_TAG} done`, {
    moved: response.moved,
    merged: response.merged,
    remaining: response.remaining,
    skipped: response.skipped,
    droppedTakes,
  });
  return response;
}
