/**
 * The per-household retention steps `purgeDormantFamilyData` runs on every
 * household it visits, after its dormancy is judged: weeks older than two years
 * (`purgeOldHouseholdWeeks`) and the list's ticked rows older than 30 days
 * (`purgeBoughtHouseholdListRows`, Malin 2026-12-19). A failed step is counted
 * and logged and never stops the other step or the pass.
 */

import { logger } from "firebase-functions/logger";
import { DocumentReference, Firestore } from "firebase-admin/firestore";
import { purgeOldHouseholdWeeks } from "./purge-old-household-weeks";
import { purgeBoughtHouseholdListRows } from "./purge-bought-household-list-rows";

export interface HouseholdRetentionCounts {
  weeksDeleted: number;
  weeksFailed: number;
  boughtRowsDeleted: number;
  boughtRowsFailed: number;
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
}
