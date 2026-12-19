/**
 * Storage limitation for the household list's ticked rows (BUT-2561): the app
 * stops loading a ticked row after 14 days, so no member can clear it any
 * more, yet it keeps who added and bought it. `purgeDormantFamilyData` calls
 * this for every household it visits, once a week.
 *
 * The query runs on `purchasedAt`, which the ticking phone writes, but a row
 * is deleted only when the server's own `updatedAt` is also past the cut, so a
 * phone clock that runs fast cannot get a fresh tick deleted.
 */

import { logger } from "firebase-functions/logger";
import { DocumentReference, Firestore, Timestamp } from "firebase-admin/firestore";
import { commitInChunks } from "../shared/batch-update";
import { Collections } from "../shared/collections";

const DAY_MS = 24 * 60 * 60 * 1000;

export const BOUGHT_ROW_RETENTION_DAYS = 30;

const PAGE_SIZE = 400;

/**
 * Pages read per household per run. Members can write any number of rows and
 * any `purchasedAt`, and the sweep checks its deadline only between
 * households, so one household's share of a run is capped here; what is left
 * waits for next week's run.
 */
export const MAX_PAGES = 10;

export interface BoughtRowsPurge {
  deleted: number;
  /** Rows the query found that were not deleted (not ticked, or a recent server write). */
  skipped: number;
  /** True when [MAX_PAGES] stopped the walk before the last page. */
  truncated: boolean;
}

/**
 * Deletes the household list's rows ticked more than
 * [BOUGHT_ROW_RETENTION_DAYS] ago. Throws on a failed batch, so the caller can
 * count it.
 */
export async function purgeBoughtHouseholdListRows(
  db: Firestore,
  household: DocumentReference,
  now: Date,
  pageSize: number = PAGE_SIZE,
  maxPages: number = MAX_PAGES,
): Promise<BoughtRowsPurge> {
  const cutoff = Timestamp.fromMillis(
    now.getTime() - BOUGHT_ROW_RETENTION_DAYS * DAY_MS,
  );
  const rows = household
    .collection(Collections.householdLists)
    .doc("main")
    .collection(Collections.householdListItems);
  let deleted = 0;
  let skipped = 0;
  let truncated = false;
  let after: FirebaseFirestore.QueryDocumentSnapshot | null = null;
  for (let pages = 0; ; pages++) {
    if (pages >= maxPages) {
      truncated = true;
      break;
    }
    let query = rows
      .where("purchasedAt", "<", cutoff)
      .orderBy("purchasedAt")
      .limit(pageSize);
    if (after !== null) query = query.startAfter(after);
    const page = await query.get();
    const old = page.docs.filter((d) => {
      const updatedAt = d.get("updatedAt");
      return (
        d.get("bought") === true &&
        updatedAt instanceof Timestamp &&
        updatedAt.toMillis() < cutoff.toMillis()
      );
    });
    skipped += page.size - old.length;
    deleted += await commitInChunks(db, old, (batch, d) => batch.delete(d.ref), {
      label: "purgeBoughtHouseholdListRows",
      strict: true,
    });
    if (page.size < pageSize) break;
    after = page.docs[page.size - 1];
  }
  if (skipped > 0 || truncated) {
    logger.warn("family-retention.bought_rows_partial", {
      householdId: household.id,
      skipped,
      truncated,
    });
  }
  return { deleted, skipped, truncated };
}
