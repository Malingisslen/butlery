/**
 * BUT-2537: a dish marked cooked in a household's week counts as cooked on its
 * owner's recipe too. The phone that marks it only reaches its own recipes, so
 * the owner's dish would stay "never cooked" when someone else closes the week.
 *
 * The signal is a `cooked` mark this write added: "Lagat idag" sets one, and
 * so does answering "Hur gick veckan" for a dish another member owns.
 */

import { DocumentData, Firestore, FieldValue, Timestamp } from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import { Collections } from "../shared/collections";
import { isValidDocId } from "../shared/valid-doc-id";
import { memberIdsOf } from "./group-household";
import { weekMondayMs } from "./household-recipe-access";

const DAY_MS = 24 * 60 * 60 * 1000;
/** `DayOfWeek` in the app, in order. */
const DAYS = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"];
/** The rules let a week hold this many marks. */
const MAX_MARKS = 21;
/** The hour a dinner counts as cooked on its day, `kWeekReviewDinnerHour` in the app. */
const DINNER_HOUR = 18;

const STOCKHOLM = new Intl.DateTimeFormat("en-CA", {
  timeZone: "Europe/Stockholm",
  year: "numeric", month: "2-digit", day: "2-digit",
});
const STOCKHOLM_HOUR = new Intl.DateTimeFormat("en-GB", {
  timeZone: "Europe/Stockholm", hour: "2-digit", hourCycle: "h23",
});

/** The calendar day in Sweden, as YYYY-MM-DD, so days compare as text. */
export function swedishDay(ms: number): string {
  return STOCKHOLM.format(new Date(ms));
}

/** Dinner time in Sweden on the UTC-midnight date [dayMs]. */
export function dinnerMs(dayMs: number): number {
  const guess = dayMs + DINNER_HOUR * 60 * 60 * 1000;
  const shown = Number(STOCKHOLM_HOUR.format(new Date(guess)));
  return guess - (shown - DINNER_HOUR) * 60 * 60 * 1000;
}

export interface CookedDish {
  ownerId: string;
  recipeId: string;
  cookedAtMs: number;
}

function isRecord(v: unknown): v is Record<string, unknown> {
  return v !== null && typeof v === "object" && !Array.isArray(v);
}

/**
 * The dishes another member owns that this write marked cooked, with the time
 * they count as cooked. One per recipe, the latest day. A day that has not
 * begun gives nothing, and a dish of [writer]'s own is left out: their phone
 * counts those.
 */
export function newlyCooked(
  before: DocumentData | undefined,
  after: DocumentData | undefined,
  weekKey: string,
  writer: string | null,
  nowMs: number,
): CookedDish[] {
  const monday = weekMondayMs(weekKey);
  const marks = after?.cooked;
  if (monday === null || !isRecord(marks) || !Array.isArray(after?.entries)) return [];
  const earlier = isRecord(before?.cooked) ? before?.cooked as Record<string, unknown> : {};
  const added = new Set(
    Object.keys(marks).filter((id) => !(id in earlier)).slice(0, MAX_MARKS),
  );
  if (added.size === 0) return [];
  const out = new Map<string, CookedDish>();
  for (const e of after?.entries as unknown[]) {
    if (!isRecord(e) || typeof e.id !== "string" || !added.has(e.id)) continue;
    const { recipeOwnerId: ownerId, recipeId } = e;
    if (!isValidDocId(ownerId) || !isValidDocId(recipeId) || ownerId === writer) continue;
    const day = DAYS.indexOf(String(e.day));
    if (day < 0) continue;
    const dayMs = monday + day * DAY_MS;
    if (swedishDay(dayMs) > swedishDay(nowMs)) continue;
    const cookedAtMs = Math.min(dinnerMs(dayMs), nowMs);
    const key = `${ownerId}/${recipeId}`;
    const known = out.get(key);
    if (known === undefined || known.cookedAtMs < cookedAtMs) {
      out.set(key, { ownerId, recipeId, cookedAtMs });
    }
  }
  return [...out.values()];
}

/**
 * Counts each of [dishes] on its owner's recipe when the owner is a member of
 * the household now. `recipeOwnerId` is written by phones and is not trusted
 * alone. A recipe whose last cooking is the same Swedish day or later is left
 * as it is, so a re-run, or the owner's own "Lagat idag", never counts twice.
 */
export async function countCookedForOwners(
  db: Firestore,
  householdId: string,
  dishes: readonly CookedDish[],
): Promise<number> {
  if (dishes.length === 0) return 0;
  const household = await db.collection(Collections.households).doc(householdId).get();
  const members = new Set(memberIdsOf(household.data()));
  let counted = 0;
  for (const dish of dishes) {
    if (!members.has(dish.ownerId)) continue;
    const ref = db.collection("users").doc(dish.ownerId)
      .collection(Collections.recipes).doc(dish.recipeId);
    const wrote = await db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      const core = snap.data()?.core;
      if (!isRecord(core)) return false;
      const last = core.lastCookedAt;
      if (last instanceof Timestamp &&
        swedishDay(last.toMillis()) >= swedishDay(dish.cookedAtMs)) {
        return false;
      }
      tx.update(ref, {
        "core.lastCookedAt": Timestamp.fromMillis(dish.cookedAtMs),
        "core.cookCount": FieldValue.increment(1),
        "core.updatedAt": FieldValue.serverTimestamp(),
      });
      return true;
    });
    if (wrote) counted++;
  }
  logger.info("[household-week-cooked] counted for the recipes' owners", {
    householdId, dishes: dishes.length, counted,
  });
  return counted;
}
