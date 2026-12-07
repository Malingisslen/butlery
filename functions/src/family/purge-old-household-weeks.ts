/**
 * Storage limitation for a household's shared weeks (BUT-2561, Malin
 * 2026-12-07: "Två år"). `purgeDormantFamilyData` calls this for every
 * household it visits, once a week.
 *
 * The cut is taken on the document id, the ISO week key `firestore.rules`
 * locks, never on a field a client writes: keys sort in date order, so a
 * range on the id finds every old week and nothing a member wrote can move it.
 */

import { logger } from "firebase-functions/logger";
import { DocumentReference, FieldPath, Firestore } from "firebase-admin/firestore";
import { commitInChunks } from "../shared/batch-update";
import { Collections } from "../shared/collections";
import { isoWeekLabel } from "../scheduled/north-star-weekly";

const DAY_MS = 24 * 60 * 60 * 1000;

/** Two years, the same 730 days as the family data's dormancy line. */
export const WEEK_RETENTION_DAYS = 730;

/** The week key `firestore.rules` accepts for `households/{hid}/weeks`. */
const WEEK_KEY = /^20[2-9][0-9]-W(0[1-9]|[1-4][0-9]|5[0-3])$/;

const PAGE_SIZE = 400;

/**
 * The oldest week key that is kept: the ISO week holding `now` minus the
 * retention. Every key below it names a week that ended before that week began.
 */
export function oldestKeptWeekKey(now: Date): string {
  return isoWeekLabel(new Date(now.getTime() - WEEK_RETENTION_DAYS * DAY_MS));
}

/**
 * Deletes the household's weeks older than [oldestKeptWeekKey] and returns how
 * many it deleted. Throws on a failed batch, so the caller can count it.
 */
export async function purgeOldHouseholdWeeks(
  db: Firestore,
  household: DocumentReference,
  now: Date,
  pageSize: number = PAGE_SIZE,
): Promise<number> {
  const cutoffKey = oldestKeptWeekKey(now);
  const weeks = household.collection(Collections.householdWeeks);
  let deleted = 0;
  let skipped = 0;
  let after: string | null = null;
  for (;;) {
    let query = weeks
      .where(FieldPath.documentId(), "<", cutoffKey)
      .orderBy(FieldPath.documentId())
      .limit(pageSize);
    if (after !== null) query = query.startAfter(after);
    const page = await query.get();
    const old = page.docs.filter((d) => WEEK_KEY.test(d.id));
    skipped += page.size - old.length;
    deleted += await commitInChunks(db, old, (batch, d) => batch.delete(d.ref), {
      label: "purgeOldHouseholdWeeks",
      strict: true,
    });
    if (page.size < pageSize) break;
    after = page.docs[page.size - 1].id;
  }
  if (skipped > 0) {
    // The id itself is not logged: it is not a week key, so it is not ours.
    logger.warn("family-retention.week_id_unexpected", {
      householdId: household.id,
      skipped,
    });
  }
  return deleted;
}
