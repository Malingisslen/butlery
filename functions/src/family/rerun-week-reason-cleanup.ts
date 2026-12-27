/**
 * Run by hand when a cleanup gave up (`cascade.abandoned`, BUT-2753): takes
 * the allergies and diets nobody has any more out of the weeks as reasons
 * (`variants[].reasonKey`), as the household and diner triggers do.
 *
 * The keys the lost event named are gone, and are not stored for this, since
 * that would be new health data. So every reason is judged by who has the need
 * now, and in an own week it also takes those that no person ever stood behind
 * or that the triggers leave: one the week's owner has withdrawn (BUT-2569),
 * one from the week's wish ("utan nötter"), one from the common allergens
 * counted when somebody's could not be read, and one a coming party's guests
 * need, except on a portion. `found` counts these too, so it does not by itself
 * show that a cleanup failed.
 *
 * In an own week the food stays, except a swap on one portion. In a household's
 * week a choice nobody needs goes whole, as in the triggers (H-84), and the dish
 * is then cooked as the recipe is written.
 *
 * Weeks left under a household that no longer exists are deleted, as
 * `onHouseholdWritten` does. Who lived there is not known any more, so nobody
 * gets the dishes as a copy first. The household's list, pantry and boxes are
 * not touched, and people are not taken out of who eats: only an event says
 * which id is gone (BUT-2729).
 *
 * Counts only unless `apply`. A write waits first, reads the needs again for
 * each week, and takes only what was missing both times, since a renewed
 * consent is a delete followed by a create.
 *
 * Only weeks that hold a choice or a swap are read. The weeks are not paged:
 * the order is by `variants`, whose index entry can be cut short.
 */

import { logger } from "firebase-functions/logger";
import { DocumentData, DocumentReference, Firestore, Transaction } from "firebase-admin/firestore";
import { Collections } from "../shared/collections";
import { isValidDocId } from "../shared/valid-doc-id";
import { stockholmDay } from "./household-away";
import { deleteHouseholdSubcollections } from "./household-subcollections";
import { WEEKLY_MENU_PLANS } from "./household-week-handover";
import { heldAround } from "./own-weeks-people-scrub";
import {
  RENEWAL_WAIT_MS,
  Wait,
  heldInHousehold,
  householdRowsWithoutReasons,
  ownRowsWithoutReasons,
  realWait,
  rowsPatch,
} from "./week-reason-scrub";

export interface RerunCount {
  /** Weeks with a reason on some dish. */
  withReasons: number;
  /** Those with a reason that is to go. */
  found: number;
  cleaned: number;
  /** Not judged: the owner is unknown or in more households than are read. */
  skipped: number;
  failed: number;
}

export interface RerunReport {
  ownWeeks: RerunCount;
  householdWeeks: RerunCount;
  /** Weeks under a household that is gone, whatever they hold. */
  orphanedWeeks: { found: number; deleted: number; failed: number };
}

interface Week {
  ref: DocumentReference;
  count: RerunCount;
  /** The household whose week it is, or else [owner]'s own. */
  household?: string;
  owner?: unknown;
  reasons: string[];
}

function reasonsOn(variants: unknown): string[] {
  return (Array.isArray(variants) ? variants : [])
    .map((row) => (row as { reasonKey?: unknown } | null)?.reasonKey)
    .filter((key): key is string => typeof key === "string");
}

/** The weeks of a household that is gone. */
interface Orphans { household: DocumentReference; weeks: number }

async function findWeeks(
  db: Firestore, report: RerunReport,
): Promise<{ weeks: Week[]; orphans: Orphans[] }> {
  const weeks: Week[] = [];
  const orphans: Orphans[] = [];
  const add = (week: Week) => {
    if (week.reasons.length === 0) return;
    week.count.withReasons++;
    weeks.push(week);
  };
  // Ordering by a field leaves out the documents without it.
  const own = await db.collection(WEEKLY_MENU_PLANS)
    .orderBy("variants").select("userId", "variants").get();
  for (const doc of own.docs) {
    add({
      ref: doc.ref, count: report.ownWeeks, owner: doc.get("userId"),
      reasons: reasonsOn(doc.get("variants")),
    });
  }
  // A query per household, since one across them all would need an index.
  // `listDocuments` also gives a deleted household that has something left
  // below it. Listed first, so one created meanwhile is not taken for deleted.
  const households = db.collection(Collections.households);
  const listed = await households.listDocuments();
  const existing = new Set((await households.select().get()).docs.map((d) => d.id));
  for (const ref of listed) {
    const { id } = ref;
    const theirWeeks = ref.collection(Collections.householdWeeks);
    if (!existing.has(id)) {
      const left = (await theirWeeks.count().get()).data().count;
      if (left > 0) orphans.push({ household: ref, weeks: left });
      report.orphanedWeeks.found += left;
      continue;
    }
    const theirs = await theirWeeks.orderBy("variants").select("variants").get();
    for (const doc of theirs.docs) {
      add({
        ref: doc.ref, count: report.householdWeeks, household: id,
        reasons: reasonsOn(doc.get("variants")),
      });
    }
  }
  return { weeks, orphans };
}

/** [read], asked once for each id however many times it is called. */
function once<T>(read: (id: string) => Promise<T>): (id: string) => Promise<T> {
  const known = new Map<string, Promise<T>>();
  return (id) => {
    const answer = known.get(id) ?? read(id);
    known.set(id, answer);
    return answer;
  };
}

/** One reading of who has which need. */
function readNeeds(db: Firestore) {
  const household = once((id) => heldInHousehold(db, id));
  const around = once((uid) =>
    heldAround(db, uid, (id) => household(id).then(({ held }) => held)));
  return { household, around };
}
type Needs = ReturnType<typeof readNeeds>;

interface Judgement {
  gone: (key: string) => boolean;
  rows: (tx: Transaction, week: DocumentData) => Promise<unknown[] | null>;
}

/** A need is gone when all of [readings] lack it. Null when nobody can say. */
async function judge(
  db: Firestore, week: Week, readings: readonly Needs[], now: Date,
): Promise<Judgement | null> {
  const { household, owner } = week;
  if (household !== undefined) {
    const read = await Promise.all(readings.map((needs) => needs.household(household)));
    const gone = (key: string) =>
      read.every(({ held }) => !held.allergens.has(key) && !held.diets.has(key));
    const { held, members } = read[read.length - 1];
    return {
      gone,
      rows: (tx, data) => householdRowsWithoutReasons(
        db, tx, data, week.ref.id, { gone: { has: gone }, held, members }, stockholmDay(now)),
    };
  }
  if (!isValidDocId(owner)) return null;
  const read = await Promise.all(readings.map((needs) => needs.around(owner)));
  if (read.some((held) => held === null)) return null;
  const gone = (key: string) => read.every((held) => held?.has(key) === false);
  return {
    gone,
    rows: async (_tx, data) => ownRowsWithoutReasons(data, week.ref.id, { has: gone }, now),
  };
}

/** Whether [week] holds a reason that is to go. With [write] it is taken out. */
async function rewrite(
  db: Firestore, week: Week, judgement: Judgement, write: boolean,
): Promise<boolean> {
  if (!week.reasons.some(judgement.gone)) return false;
  return db.runTransaction(async (tx) => {
    const data = (await tx.get(week.ref)).data();
    if (data === undefined) return false;
    const rows = await judgement.rows(tx, data);
    if (rows === null) return false;
    if (write) tx.update(week.ref, rowsPatch(data, rows));
    return true;
  }, write ? undefined : { readOnly: true });
}

export async function rerunWeekReasonCleanup(
  db: Firestore,
  { apply, wait = realWait, now = new Date() }: { apply: boolean; wait?: Wait; now?: Date },
): Promise<RerunReport> {
  const none = (): RerunCount =>
    ({ withReasons: 0, found: 0, cleaned: 0, skipped: 0, failed: 0 });
  const report: RerunReport = {
    ownWeeks: none(), householdWeeks: none(),
    orphanedWeeks: { found: 0, deleted: 0, failed: 0 },
  };
  const logFailure = (err: unknown) => logger.error("week_reason_rerun.week_failed", {
    code: (err as { code?: unknown } | null)?.code ?? null,
  });

  const pass = async (
    weeks: readonly Week[], readings: () => readonly Needs[], write: boolean,
  ): Promise<Week[]> => {
    const hit: Week[] = [];
    for (const week of weeks) {
      try {
        const judgement = await judge(db, week, readings(), now);
        if (judgement === null) week.count.skipped++;
        else if (await rewrite(db, week, judgement, write)) hit.push(week);
      } catch (err) {
        week.count.failed++;
        logFailure(err);
      }
    }
    return hit;
  };

  const first = readNeeds(db);
  const { weeks, orphans } = await findWeeks(db, report);
  const found = await pass(weeks, () => [first], false);
  for (const { count } of found) count.found++;
  if (!apply || found.length + orphans.length === 0) return report;
  await wait(RENEWAL_WAIT_MS);
  // A reading of its own for each week, so a need that comes back during a long
  // run is seen.
  for (const { count } of await pass(found, () => [first, readNeeds(db)], true)) count.cleaned++;
  for (const { household, weeks: left } of orphans) {
    try {
      // The group may have re-created the household under the same id.
      if ((await household.get()).exists) continue;
      await deleteHouseholdSubcollections(db, household, [Collections.householdWeeks]);
      report.orphanedWeeks.deleted += left;
    } catch (err) {
      report.orphanedWeeks.failed += left;
      logFailure(err);
    }
  }
  return report;
}
