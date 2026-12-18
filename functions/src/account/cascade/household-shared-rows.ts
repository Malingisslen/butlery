/**
 * Hushållet del 4: account deletion for the household's list rows
 * (`households/{hid}/lists/main/household_list_items/{id}`), pantry
 * (`households/{hid}/household_pantry/{id}`) and meal boxes
 * (`households/{hid}/household_meal_boxes/{id}`).
 *
 * The rows belong to the household and stay. Erasure takes the person off
 * them: each uid field that names them, with the display name beside it.
 * Rows are found by a collection-group query per uid field, so a household
 * the user is still in and one they left are reached the same way. A sole
 * member's household has already been deleted with its rows by
 * `family_data`.
 *
 * The walk goes by cursor, never by "what is left", and each row is rewritten
 * in its own transaction from a fresh read, removing only the fields that
 * still name the uid. A re-run finds only the rows that still name them.
 * `updatedAt` is never written, so erasure does not make a dormant household
 * look in use.
 */

import {
  DocumentData,
  FieldValue,
  Firestore,
  Query,
  QueryDocumentSnapshot,
} from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import { Collections } from "../../shared/collections";
import { logLegFailure } from "./core";

export const HOUSEHOLD_ROW_PAGE_SIZE = 500;

/** A field holding a person's uid, and the field holding their name, if any. */
export interface PersonField {
  uid: string;
  name: string | null;
}

/** The uid fields `firestore.rules` allows on a list row. */
export const LIST_ITEM_PERSON_FIELDS: readonly PersonField[] = [
  { uid: "addedByUserId", name: "addedByDisplayName" },
  { uid: "purchasedByUserId", name: "purchasedByDisplayName" },
  { uid: "lastModifiedByUserId", name: "lastModifiedByDisplayName" },
];

/** The uid field `firestore.rules` allows on a pantry row. */
export const PANTRY_PERSON_FIELDS: readonly PersonField[] = [
  { uid: "updatedBy", name: null },
];

/** The uid field `firestore.rules` allows on a meal box. */
export const MEAL_BOX_PERSON_FIELDS: readonly PersonField[] = [
  { uid: "updatedBy", name: null },
];

/** True for a row directly under `households/{hid}/lists/{listId}/household_list_items`. */
export function isHouseholdListItemPath(path: string): boolean {
  const parts = path.split("/");
  return parts.length === 6 &&
    parts[0] === Collections.households &&
    parts[2] === Collections.householdLists &&
    parts[4] === Collections.householdListItems;
}

/** True for a row directly under `households/{hid}/household_pantry`. */
export function isHouseholdPantryPath(path: string): boolean {
  const parts = path.split("/");
  return parts.length === 4 &&
    parts[0] === Collections.households &&
    parts[2] === Collections.householdPantry;
}

/** True for a box directly under `households/{hid}/household_meal_boxes`. */
export function isHouseholdMealBoxPath(path: string): boolean {
  const parts = path.split("/");
  return parts.length === 4 &&
    parts[0] === Collections.households &&
    parts[2] === Collections.householdMealBoxes;
}

interface Leg {
  collection: string;
  field: string;
  fields: readonly PersonField[];
  isPath: (path: string) => boolean;
}

const LEGS: readonly Leg[] = [
  ...LIST_ITEM_PERSON_FIELDS.map((f) => ({
    collection: Collections.householdListItems,
    field: f.uid,
    fields: LIST_ITEM_PERSON_FIELDS,
    isPath: isHouseholdListItemPath,
  })),
  ...PANTRY_PERSON_FIELDS.map((f) => ({
    collection: Collections.householdPantry,
    field: f.uid,
    fields: PANTRY_PERSON_FIELDS,
    isPath: isHouseholdPantryPath,
  })),
  ...MEAL_BOX_PERSON_FIELDS.map((f) => ({
    collection: Collections.householdMealBoxes,
    field: f.uid,
    fields: MEAL_BOX_PERSON_FIELDS,
    isPath: isHouseholdMealBoxPath,
  })),
];

/**
 * The fields to delete from [row] so it no longer names [uid]: every uid
 * field equal to it and that field's name. Null when no field names them.
 * Pure.
 */
export function planHouseholdRowScrub(
  row: DocumentData | undefined,
  uid: string,
  fields: readonly PersonField[],
): string[] | null {
  if (row === undefined || uid.length === 0) return null;
  const keys: string[] = [];
  for (const f of fields) {
    if (row[f.uid] !== uid) continue;
    keys.push(f.uid);
    if (f.name !== null) keys.push(f.name);
  }
  return keys.length === 0 ? null : keys;
}

async function scrubRow(
  db: Firestore,
  doc: QueryDocumentSnapshot,
  uid: string,
  fields: readonly PersonField[],
): Promise<boolean> {
  return db.runTransaction(async (tx) => {
    const fresh = await tx.get(doc.ref);
    const keys = planHouseholdRowScrub(fresh.data(), uid, fields);
    if (!fresh.exists || keys === null) return false;
    tx.update(
      doc.ref,
      Object.fromEntries(keys.map((k) => [k, FieldValue.delete()])),
    );
    return true;
  });
}

/**
 * A row that fails is logged and the walk goes on to the rows after it; the
 * leg then throws, so the step still reports incomplete.
 */
async function eraseLeg(db: Firestore, uid: string, leg: Leg): Promise<number> {
  const query: Query = db.collectionGroup(leg.collection)
    .where(leg.field, "==", uid);
  const label = `household_rows ${leg.collection}.${leg.field}`;
  let changed = 0;
  let failed = 0;
  let last: QueryDocumentSnapshot | undefined;
  for (;;) {
    let page = query.limit(HOUSEHOLD_ROW_PAGE_SIZE);
    if (last !== undefined) page = page.startAfter(last);
    const snap = await page.get();
    for (const doc of snap.docs) {
      if (!leg.isPath(doc.ref.path)) continue;
      try {
        if (await scrubRow(db, doc, uid, leg.fields)) changed++;
      } catch (err) {
        failed++;
        logLegFailure(`${label} row`, uid, err);
      }
    }
    if (snap.size < HOUSEHOLD_ROW_PAGE_SIZE) break;
    last = snap.docs[snap.docs.length - 1];
  }
  if (failed > 0) {
    throw new Error(`${label}: ${failed} row(s) not scrubbed`);
  }
  return changed;
}

/**
 * Takes [uid] off every household list row, pantry row and meal box that
 * names them.
 * False when a leg failed or [uid] is empty; every leg is still attempted.
 */
export async function eraseUidFromHouseholdRows(
  db: Firestore,
  uid: string,
): Promise<boolean> {
  if (typeof uid !== "string" || uid.length === 0) {
    logger.error("[deletion-cascade] household rows: no uid, nothing erased");
    return false;
  }
  let complete = true;
  for (const leg of LEGS) {
    try {
      await eraseLeg(db, uid, leg);
    } catch (err) {
      complete = false;
      logLegFailure(`household_rows ${leg.collection}.${leg.field}`, uid, err);
    }
  }
  return complete;
}

/**
 * Residual probe: household list rows, pantry rows and meal boxes whose uid
 * fields still name [uid]. A failed count counts as one, as in the other
 * probes, so a missing index reads as residue rather than an all-clear.
 */
export async function probeHouseholdRows(
  db: Firestore,
  uid: string,
): Promise<number> {
  let residual = 0;
  for (const leg of LEGS) {
    const label = `${leg.collection}.${leg.field}`;
    try {
      const snap = await db.collectionGroup(leg.collection)
        .where(leg.field, "==", uid)
        .count()
        .get();
      const count = snap.data().count ?? 0;
      if (count > 0) {
        residual += count;
        logger.warn("[deletion-cascade] residual household rows", {
          uid_prefix: uid.slice(0, 6),
          leg: label,
          count,
        });
      }
    } catch (err) {
      residual += 1;
      logLegFailure(`probe household_rows ${label}`, uid, err);
    }
  }
  return residual;
}
