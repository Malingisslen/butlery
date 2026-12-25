/**
 * Hushållet del 4 (matlådorna): the pure half of
 * `mergeOwnMealBoxesIntoHousehold`, which moves a member's own boxes
 * (`users/{uid}/meal_boxes`) into the household's
 * (`households/{hid}/household_meal_boxes`) under the same id.
 *
 * A box is moved only when it passes the bounds `householdMealBoxValid()` in
 * firestore.rules puts on a household box; any other box stays where it is.
 */

import { DocumentData, Timestamp } from "firebase-admin/firestore";

/** `MealBox.maxCount`, and the rules' bound on `count`. */
export const MEAL_BOX_MAX_COUNT = 99;
/** `MealBox.maxTakes`, and the rules' bound on the `takes` map. */
export const MEAL_BOX_MAX_TAKES = 60;
export const MEAL_BOX_MAX_TITLE = 200;
export const MEAL_BOX_MAX_RECIPE_ID = 128;

/** `BoxSwaps.maxRows`, and the rules' bound on `swaps`. */
export const MEAL_BOX_MAX_SWAPS = 12;
/** `BoxSwaps.unreadable`: the app then calls the box free of nothing. */
export const UNREADABLE_SWAPS: DocumentData[] = [{ unreadable: true }];

export type MealBoxLocation = "fridge" | "freezer";

/** A box as the household rule would accept it, without the stamps. */
export interface MealBoxView {
  recipeId: string | null;
  recipeTitle: string;
  location: MealBoxLocation;
  storedOn: Timestamp;
  /** Absent on a box a lunch take recreated; read as 0, as the app reads it. */
  count: number | null;
  takes: Record<string, number>;
  /** What the dish was cooked with (BUT-2488), as stored. */
  swaps: DocumentData[];
  updatedAt: Timestamp | null;
}

/**
 * The takes the app counts (`MealBox.fromMap`): string keys with a positive
 * whole number. Anything else in the map is dropped.
 */
function takesOf(raw: unknown): Record<string, number> | null {
  if (raw === undefined) return {};
  if (raw === null || typeof raw !== "object" || Array.isArray(raw)) return null;
  const out: Record<string, number> = {};
  for (const [k, v] of Object.entries(raw as Record<string, unknown>)) {
    if (typeof v === "number" && Number.isInteger(v) && v > 0) out[k] = v;
  }
  return out;
}

/**
 * [data] as a box the household rule accepts, or null when one of the
 * rule's bounds fails: title, place, date, count, recipe id, too many takes
 * or swaps that are not a list of rows. Pure.
 */
export function mealBoxViewOf(data: DocumentData | undefined): MealBoxView | null {
  if (data === undefined) return null;
  const title = data.recipeTitle;
  if (typeof title !== "string" || title.length < 1 || title.length > MEAL_BOX_MAX_TITLE) {
    return null;
  }
  if (data.location !== "fridge" && data.location !== "freezer") return null;
  if (!(data.storedOn instanceof Timestamp)) return null;
  let count: number | null = null;
  if (data.count !== undefined) {
    const c = data.count;
    if (typeof c !== "number" || !Number.isInteger(c) || c < 0 || c > MEAL_BOX_MAX_COUNT) {
      return null;
    }
    count = c;
  }
  let recipeId: string | null = null;
  if (data.recipeId !== undefined) {
    if (typeof data.recipeId !== "string" || data.recipeId.length > MEAL_BOX_MAX_RECIPE_ID) {
      return null;
    }
    recipeId = data.recipeId;
  }
  const rawTakes = data.takes;
  if (rawTakes !== undefined && rawTakes !== null && typeof rawTakes === "object" &&
      Object.keys(rawTakes).length > MEAL_BOX_MAX_TAKES) {
    return null;
  }
  const takes = takesOf(rawTakes);
  if (takes === null) return null;
  const swaps: unknown = data.swaps ?? [];
  if (!Array.isArray(swaps) || swaps.length > MEAL_BOX_MAX_SWAPS ||
      swaps.some((s) => s === null || typeof s !== "object" || Array.isArray(s))) {
    return null;
  }
  return {
    recipeId,
    recipeTitle: title,
    location: data.location,
    storedOn: data.storedOn,
    count,
    takes,
    swaps,
    updatedAt: data.updatedAt instanceof Timestamp ? data.updatedAt : null,
  };
}

/**
 * At most [max] takes, the latest dates kept: a key is `yyyy-mm-dd`, which
 * sorts as a date, so the dropped ones are the oldest. Pure.
 */
export function boundTakes(
  takes: Record<string, number>,
  max = MEAL_BOX_MAX_TAKES,
): { takes: Record<string, number>; dropped: number } {
  const keys = Object.keys(takes).sort();
  if (keys.length <= max) return { takes: { ...takes }, dropped: 0 };
  const kept = keys.slice(keys.length - max);
  return {
    takes: Object.fromEntries(kept.map((k) => [k, takes[k]])),
    dropped: keys.length - kept.length,
  };
}

function laterOf(a: Timestamp | null, b: Timestamp | null): Timestamp | null {
  if (a === null) return b;
  if (b === null) return a;
  return a.toMillis() >= b.toMillis() ? a : b;
}

/** The rows in an order that does not depend on how they were stored. */
function swapsKey(swaps: DocumentData[]): string {
  return JSON.stringify(swaps
    .map((s) => JSON.stringify(Object.entries(s).sort(([a], [b]) => a < b ? -1 : 1)))
    .sort());
}

export interface PlannedBox {
  /** The household box's fields, without `updatedBy`. */
  fields: DocumentData;
  /** Takes left out to stay within the rules' bound. */
  droppedTakes: number;
}

/**
 * The household box to write for [own], given the household box with the
 * same id, if one is there (only possible when a queued take recreated it).
 * Two boxes with one id are joined: counts summed up to the rules' ceiling,
 * the larger take per date, the household's name, recipe, place and date
 * kept. Boxes cooked with different swaps become one whose food cannot be told.
 * `updatedAt` is carried over (the later of the two), never set to the
 * time of the move. Pure.
 */
export function planHouseholdBox(
  own: MealBoxView,
  household: MealBoxView | null,
): PlannedBox {
  const base = household ?? own;
  let count: number | null;
  let takes: Record<string, number>;
  if (household === null) {
    count = own.count;
    takes = { ...own.takes };
  } else {
    count = own.count === null && household.count === null
      ? null
      : Math.min(MEAL_BOX_MAX_COUNT, (own.count ?? 0) + (household.count ?? 0));
    takes = { ...household.takes };
    for (const [k, v] of Object.entries(own.takes)) {
      takes[k] = Math.max(takes[k] ?? 0, v);
    }
  }
  const bounded = boundTakes(takes);
  const updatedAt = household === null
    ? own.updatedAt
    : laterOf(own.updatedAt, household.updatedAt);
  const fields: DocumentData = {
    recipeTitle: base.recipeTitle,
    location: base.location,
    storedOn: base.storedOn,
    takes: bounded.takes,
    // A box with neither stamp keeps the date it was stored.
    updatedAt: updatedAt ?? base.storedOn,
  };
  if (base.recipeId !== null) fields.recipeId = base.recipeId;
  if (count !== null) fields.count = count;
  const swaps = household === null || swapsKey(own.swaps) === swapsKey(household.swaps)
    ? own.swaps
    : UNREADABLE_SWAPS;
  if (swaps.length > 0) fields.swaps = swaps;
  return { fields, droppedTakes: bounded.dropped };
}
