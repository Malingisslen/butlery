/**
 * Hushållet del 5b: account deletion for a member's own trips
 * (`households/{hid}/household_away/{uid}`).
 *
 * One collection-group leg on `uid`, which `firestore.rules` binds to the
 * document id, so a household the user is still in and one they left (a
 * trip the leave trigger did not delete) are reached the same way. Every
 * trip found is deleted, the same set the probe counts, so nothing the probe
 * reports is out of the step's reach. The walk goes by cursor until
 * a short page, with no cap. A trip that fails is logged and the walk goes
 * on; the step then reports incomplete.
 */

import { Firestore, Query, QueryDocumentSnapshot } from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import { Collections } from "../../shared/collections";
import { logLegFailure } from "./core";

export const AWAY_PAGE_SIZE = 200;

function tripsOf(db: Firestore, uid: string): Query {
  return db.collectionGroup(Collections.householdAway).where("uid", "==", uid);
}

/**
 * Deletes every trip of [uid]'s in any household. False when a trip could
 * not be deleted, the query failed or [uid] is empty.
 */
export async function deleteHouseholdAway(
  db: Firestore,
  uid: string,
): Promise<boolean> {
  if (typeof uid !== "string" || uid.length === 0) {
    logger.error("[deletion-cascade] household away: no uid, nothing erased");
    return false;
  }
  let failed = 0;
  try {
    let last: QueryDocumentSnapshot | undefined;
    for (;;) {
      let page = tripsOf(db, uid).limit(AWAY_PAGE_SIZE);
      if (last !== undefined) page = page.startAfter(last);
      const snap = await page.get();
      for (const doc of snap.docs) {
        try {
          await doc.ref.delete();
        } catch (err) {
          failed++;
          logLegFailure("household_away trip", uid, err);
        }
      }
      if (snap.size < AWAY_PAGE_SIZE) break;
      last = snap.docs[snap.docs.length - 1];
    }
  } catch (err) {
    logLegFailure("household_away", uid, err);
    return false;
  }
  return failed === 0;
}

/**
 * Residual probe: trips the leg still finds for [uid]. A failed count counts
 * as one, as in the other probes, so a missing index reads as residue rather
 * than an all-clear.
 */
export async function probeHouseholdAway(
  db: Firestore,
  uid: string,
): Promise<number> {
  try {
    const snap = await tripsOf(db, uid).count().get();
    const count = snap.data().count ?? 0;
    if (count > 0) {
      logger.warn("[deletion-cascade] residual household away", {
        uid_prefix: uid.slice(0, 6),
        count,
      });
    }
    return count;
  } catch (err) {
    logLegFailure("probe household_away", uid, err);
    return 1;
  }
}
