/**
 * Hushållet del 6: account deletion for households' dish wishes
 * (`households/{hid}/dish_wishes/{recipeOwnerId}_{recipeId}`).
 *
 * Two collection-group legs, so a household the user is still in and one
 * they left are reached the same way:
 *  - wishes whose `contributorUserIds` names the user, which the rules make
 *    every writer of a wish join: the user comes off `votedInBy` and
 *    `contributorUserIds`, `proposedBy` becomes null when it names them, and
 *    a wish left without hearts is deleted (`household-dish-wish-scrub.ts`);
 *  - wishes of the user's own recipes (`recipeOwnerId`), whoever wished
 *    them, which are deleted.
 *
 * Each leg walks by cursor until a short page, with no cap, and rewrites
 * every wish in its own transaction from a fresh read. A wish that fails is
 * logged and the walk goes on; the step then reports incomplete. `updatedAt`
 * is never written.
 */

import { Firestore, Query, QueryDocumentSnapshot } from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import { Collections } from "../../shared/collections";
import {
  DISH_WISH_PAGE_SIZE,
  isHouseholdDishWishPath,
  scrubDishWish,
} from "../../family/household-dish-wish-scrub";
import { logLegFailure } from "./core";

interface Leg {
  label: string;
  query: (db: Firestore, uid: string) => Query;
}

const LEGS: readonly Leg[] = [
  {
    label: "contributorUserIds",
    query: (db, uid) => db.collectionGroup(Collections.householdDishWishes)
      .where("contributorUserIds", "array-contains", uid),
  },
  {
    label: "recipeOwnerId",
    query: (db, uid) => db.collectionGroup(Collections.householdDishWishes)
      .where("recipeOwnerId", "==", uid),
  },
];

async function eraseLeg(db: Firestore, uid: string, leg: Leg): Promise<void> {
  const gone = new Set([uid]);
  let failed = 0;
  let last: QueryDocumentSnapshot | undefined;
  for (;;) {
    let page = leg.query(db, uid).limit(DISH_WISH_PAGE_SIZE);
    if (last !== undefined) page = page.startAfter(last);
    const snap = await page.get();
    for (const doc of snap.docs) {
      if (!isHouseholdDishWishPath(doc.ref.path)) continue;
      try {
        await scrubDishWish(db, doc.ref, gone);
      } catch (err) {
        failed++;
        logLegFailure(`household_dish_wishes ${leg.label} wish`, uid, err);
      }
    }
    if (snap.size < DISH_WISH_PAGE_SIZE) break;
    last = snap.docs[snap.docs.length - 1];
  }
  if (failed > 0) {
    throw new Error(`household_dish_wishes ${leg.label}: ${failed} wish(es) not erased`);
  }
}

/**
 * Takes [uid] off every household dish wish and deletes the wishes of their
 * recipes. False when a leg failed or [uid] is empty; both legs are still
 * attempted.
 */
export async function eraseUidFromHouseholdDishWishes(
  db: Firestore,
  uid: string,
): Promise<boolean> {
  if (typeof uid !== "string" || uid.length === 0) {
    logger.error("[deletion-cascade] household dish wishes: no uid, nothing erased");
    return false;
  }
  let complete = true;
  for (const leg of LEGS) {
    try {
      await eraseLeg(db, uid, leg);
    } catch (err) {
      complete = false;
      logLegFailure(`household_dish_wishes ${leg.label}`, uid, err);
    }
  }
  return complete;
}

/**
 * Residual probe: dish wishes either leg still finds for [uid]. A failed
 * count counts as one, as in the other probes, so a missing index reads as
 * residue rather than an all-clear.
 */
export async function probeHouseholdDishWishes(
  db: Firestore,
  uid: string,
): Promise<number> {
  let residual = 0;
  for (const leg of LEGS) {
    try {
      const snap = await leg.query(db, uid).count().get();
      const count = snap.data().count ?? 0;
      if (count > 0) {
        residual += count;
        logger.warn("[deletion-cascade] residual household dish wishes", {
          uid_prefix: uid.slice(0, 6),
          leg: leg.label,
          count,
        });
      }
    } catch (err) {
      residual += 1;
      logLegFailure(`probe household_dish_wishes ${leg.label}`, uid, err);
    }
  }
  return residual;
}
