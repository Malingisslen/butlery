import {
  Firestore,
  Query,
  QueryDocumentSnapshot,
} from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import { logLegFailure } from "./core";
import { eraseFromWeek } from "./household-weeks";

const WEEKLY_MENU_PLANS = "weekly_menu_plans";
const DAYS = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"] as const;
const SLOTS = ["lunch", "middag", "ovrigt"] as const;

/** Other people choose how many weeks name this user, so a leg declines above it. */
export const MAX_OTHERS_WEEKS_PER_FIELD = 2000;

const WAVE = 10;

/**
 * BUT-2527: every array on a person's own week that holds other people's ids:
 * who eats a meal, by hand or by the usual week, who is away from it, and who
 * takes a lunchbox. The keys are
 * fixed, so each array is an `array-contains` query on its own path, served by
 * the automatic single-field index, and no week is read that does not name the
 * user. `DayOfWeek` × `MealSlot` in the app; a lunchbox keyed by the bare
 * weekday is lunch.
 */
export const OTHERS_WEEK_UID_FIELDS: readonly string[] = DAYS.flatMap((day) => [
  ...SLOTS.flatMap((slot) => [
    `presenceBySlot.${day}.${slot}`,
    `awayBySlot.${day}.${slot}`,
    `lunchboxes.${slot === "lunch" ? day : `${day}_${slot}`}.takerIds`,
  ]),
  // BUT-2539: a usual week says who eats at lunch and middag only.
  `usualEaters.${day}.lunch`,
  `usualEaters.${day}.middag`,
]);

function weeksNaming(db: Firestore, field: string, uid: string): Query {
  return db.collection(WEEKLY_MENU_PLANS).where(field, "array-contains", uid);
}

/** Runs [work] over [items], [WAVE] at a time. */
async function inWaves<T>(
  items: readonly T[],
  work: (item: T) => Promise<void>,
): Promise<void> {
  for (let i = 0; i < items.length; i += WAVE) {
    await Promise.all(items.slice(i, i + WAVE).map(work));
  }
}

/**
 * Takes [uid] out of other people's weekly menus. Each week is rewritten in its
 * own transaction with a new `revId`. Runs after tier 1, which deletes the
 * user's own weeks.
 */
export async function eraseUidFromOthersWeeklyMenus(
  db: Firestore,
  uid: string,
): Promise<boolean> {
  let ok = true;
  const weeks = new Map<string, QueryDocumentSnapshot>();
  await inWaves(OTHERS_WEEK_UID_FIELDS, async (field) => {
    try {
      const snap = await weeksNaming(db, field, uid)
        .limit(MAX_OTHERS_WEEKS_PER_FIELD + 1)
        .get();
      if (snap.size > MAX_OTHERS_WEEKS_PER_FIELD) {
        ok = false;
        logger.error(
          "[deletion-cascade] implausible weekly-menu count; not sweeping",
          { uid_prefix: uid.slice(0, 6), field, rows: snap.size },
        );
        return;
      }
      for (const doc of snap.docs) weeks.set(doc.ref.path, doc);
    } catch (err) {
      ok = false;
      logLegFailure("others_weekly_menu_plans query", uid, err);
    }
  });
  await inWaves([...weeks.values()], async (doc) => {
    try {
      await eraseFromWeek(db, doc.ref, uid);
    } catch (err) {
      ok = false;
      logLegFailure("others_weekly_menu_plans", uid, err);
    }
  });
  return ok;
}

/** Residual probe over the same list the step above queries. */
export async function probeOthersWeeklyMenus(
  db: Firestore,
  uid: string,
): Promise<number> {
  let residual = 0;
  await inWaves(OTHERS_WEEK_UID_FIELDS, async (field) => {
    try {
      const snap = await weeksNaming(db, field, uid).count().get();
      const count = snap.data().count ?? 0;
      if (count === 0) return;
      residual += count;
      logger.warn("[deletion-cascade] residual weekly menus of others", {
        uid_prefix: uid.slice(0, 6),
        field,
        count,
      });
    } catch (err) {
      residual += 1;
      logLegFailure("probe others_weekly_menu_plans", uid, err);
    }
  });
  return residual;
}
