/**
 * The per-household retention steps `purgeDormantFamilyData` runs on every
 * household it visits, after its dormancy is judged: weeks older than two years
 * (`purgeOldHouseholdWeeks`) and the list's ticked rows older than 30 days
 * (`purgeBoughtHouseholdListRows`, Malin 2026-12-19), dish wishes older
 * than 28 days (`purgeOldHouseholdDishWishes`) and trips that ended before
 * yesterday in Stockholm (`purgeEndedHouseholdAway`, del 5b). A failed step
 * is counted and logged and never stops the other steps or the pass.
 *
 * The dish-wish and trip counts are optional here because
 * `purgeDormantFamilyData`'s result does not declare them; they are set on it
 * at run time, and its run-failure check does not read them.
 */

import { logger } from "firebase-functions/logger";
import { DocumentReference, Firestore } from "firebase-admin/firestore";
import { purgeOldHouseholdWeeks } from "./purge-old-household-weeks";
import { purgeBoughtHouseholdListRows } from "./purge-bought-household-list-rows";
import { purgeOldHouseholdDishWishes } from "./purge-old-household-dish-wishes";
import { purgeEndedHouseholdAway } from "./household-away";

export interface HouseholdRetentionCounts {
  weeksDeleted: number;
  weeksFailed: number;
  boughtRowsDeleted: number;
  boughtRowsFailed: number;
  dishWishesDeleted?: number;
  dishWishesFailed?: number;
  awayDeleted?: number;
  awayFailed?: number;
}

function logFailure(event: string, householdId: string, err: unknown): void {
  logger.error(event, {
    event,
    householdId,
    errName: err instanceof Error ? err.name : typeof err,
    errCode: (err as { code?: number | string })?.code,
  });
}

export async function runHouseholdRetention(
  db: Firestore,
  household: DocumentReference,
  now: Date,
  counts: HouseholdRetentionCounts,
): Promise<void> {
  try {
    counts.weeksDeleted += await purgeOldHouseholdWeeks(db, household, now);
  } catch (err) {
    counts.weeksFailed++;
    logFailure("family-retention.weeks_failed", household.id, err);
  }
  try {
    const bought = await purgeBoughtHouseholdListRows(db, household, now);
    counts.boughtRowsDeleted += bought.deleted;
  } catch (err) {
    counts.boughtRowsFailed++;
    logFailure("family-retention.bought_rows_failed", household.id, err);
  }
  try {
    const wishes = await purgeOldHouseholdDishWishes(db, household, now);
    counts.dishWishesDeleted = (counts.dishWishesDeleted ?? 0) + wishes;
  } catch (err) {
    counts.dishWishesFailed = (counts.dishWishesFailed ?? 0) + 1;
    logFailure("family-retention.dish_wishes_failed", household.id, err);
  }
  try {
    const trips = await purgeEndedHouseholdAway(db, household, now);
    counts.awayDeleted = (counts.awayDeleted ?? 0) + trips;
  } catch (err) {
    counts.awayFailed = (counts.awayFailed ?? 0) + 1;
    logFailure("family-retention.away_failed", household.id, err);
  }
}
