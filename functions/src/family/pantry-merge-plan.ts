/**
 * Hushållet del 4: the pure half of `mergeOwnPantryIntoHousehold`, which
 * household row an own pantry row joins and what is written. The joining is
 * the app's check-off (`ShoppingCheckoffPantryService._checkOff`): the same
 * product (`sameItem`) in the same unit (`canonicalUnit`) gets the amount
 * added; a same-product row without an amount ("har hemma") takes the amount
 * and its unit; anything else becomes a row of its own.
 */

import { DocumentData, FieldValue, Timestamp } from "firebase-admin/firestore";
import { canonicalUnit, sameItem } from "./pantry-identity";

/** The bounds `householdPantryItemValid()` in firestore.rules puts on a row. */
export const PANTRY_NAME_MAX = 200;
export const PANTRY_INGREDIENT_ID_MAX = 128;
export const PANTRY_UNIT_MAX = 40;
export const PANTRY_NOTE_MAX = 1000;
export const PANTRY_LOCATIONS: ReadonlySet<string> =
  new Set(["fridge", "freezer", "pantry", "spiceRack"]);

/**
 * [s] cut to at most [max] UTF-16 code units, never through a surrogate pair,
 * so it is also at most [max] code points.
 */
export function clipText(s: string, max: number): string {
  if (s.length <= max) return s;
  const cut = s.slice(0, max);
  const last = cut.charCodeAt(cut.length - 1);
  return last >= 0xd800 && last <= 0xdbff ? cut.slice(0, -1) : cut;
}

export interface PantryRowView {
  id: string;
  name: string;
  ingredientId: string | null;
  unit: string;
  quantity: number | null;
}

/**
 * A stored row as `PantryItem.fromMap` reads it, or null when it has no name:
 * the household rule needs one, so such a row cannot be moved.
 */
export function viewOf(id: string, data: DocumentData | undefined): PantryRowView | null {
  const name = data?.ingredientName;
  if (typeof name !== "string" || name.length === 0) return null;
  const q = data?.quantity;
  return {
    id,
    // An own row's name has no bound in the rules, and nameKey's patterns take
    // quadratic time on it.
    name: clipText(name, PANTRY_NAME_MAX),
    ingredientId: typeof data?.ingredientId === "string" ? data.ingredientId : null,
    unit: typeof data?.unit === "string" ? data.unit : "",
    quantity: typeof q === "number" && Number.isFinite(q) ? q : null,
  };
}

export type MergeTarget =
  | { kind: "add"; row: PantryRowView }
  | { kind: "fill"; row: PantryRowView }
  | { kind: "keep"; row: PantryRowView }
  | { kind: "create" };

/**
 * Where [own] goes among [rows] (the household's, in document-id order).
 * `add` sums known amounts; `fill` gives a row without an amount [own]'s
 * amount and unit; `keep` leaves the household row as it is because [own]
 * adds no amount; `create` makes a new row.
 */
export function pickMergeTarget(own: PantryRowView, rows: PantryRowView[]): MergeTarget {
  const sameName = rows.filter((r) =>
    sameItem(r.name, r.ingredientId, own.name, own.ingredientId));
  const unit = canonicalUnit(own.unit);
  const match = sameName.find((r) => canonicalUnit(r.unit) === unit);
  if (match !== undefined && match.quantity !== null) {
    // An own amount at or below zero has nothing to add, and adding it would
    // lower what the household has.
    return own.quantity === null || own.quantity <= 0
      ? { kind: "keep", row: match }
      : { kind: "add", row: match };
  }
  const unknown = match ?? sameName.find((r) => r.quantity === null);
  if (unknown !== undefined) {
    // As the check-off: no known amount above zero leaves "har hemma" as it is.
    return own.quantity === null || own.quantity <= 0
      ? { kind: "keep", row: unknown }
      : { kind: "fill", row: unknown };
  }
  return { kind: "create" };
}

/**
 * A household row made from an own row: only the keys the household rule
 * allows, each clipped or dropped to fit it, stamped by [uid]. `previous`
 * (the own row's earlier version) is left out.
 */
export function householdRowFrom(
  data: DocumentData,
  view: PantryRowView,
  uid: string,
): Record<string, unknown> {
  const row: Record<string, unknown> = {
    ingredientName: clipText(view.name, PANTRY_NAME_MAX),
    quantity: view.quantity,
    unit: clipText(view.unit, PANTRY_UNIT_MAX),
    location: typeof data.location === "string" && PANTRY_LOCATIONS.has(data.location)
      ? data.location
      : "pantry",
    updatedBy: uid,
    updatedAt: FieldValue.serverTimestamp(),
  };
  // Left out when missing: today's date would make food of unknown age look
  // newly bought.
  if (data.addedAt instanceof Timestamp) row.addedAt = data.addedAt;
  if (view.ingredientId !== null && view.ingredientId.length <= PANTRY_INGREDIENT_ID_MAX) {
    row.ingredientId = view.ingredientId;
  }
  if (data.expiryDate instanceof Timestamp) row.expiryDate = data.expiryDate;
  if (typeof data.note === "string") row.note = clipText(data.note, PANTRY_NOTE_MAX);
  if (data.isStaple === true) row.isStaple = true;
  return row;
}

/** The update an `add` or `fill` target gets. */
export function householdUpdateFor(
  target: { kind: "add" | "fill" },
  own: PantryRowView,
  uid: string,
): Record<string, unknown> {
  const quantity = own.quantity as number;
  const stamp = { updatedBy: uid, updatedAt: FieldValue.serverTimestamp() };
  return target.kind === "add"
    ? { quantity: FieldValue.increment(quantity), ...stamp }
    : { quantity, unit: clipText(own.unit, PANTRY_UNIT_MAX), ...stamp };
}
