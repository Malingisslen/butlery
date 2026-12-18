/**
 * Hushållet del 4: the household's list, pantry and meal boxes in the
 * dormant-household purge (`purge-dormant-family-data.ts`). They are purged
 * with the family data, and their newest row is a sign the household is in
 * use.
 */

import { DocumentReference, Timestamp } from "firebase-admin/firestore";
import { Collections, HOUSEHOLD_MAIN_LIST } from "../shared/collections";

export interface HouseholdShareActivity {
  /** The household has a list, pantry or meal box to purge. */
  exists: boolean;
  /** Millis of the newest list row's, pantry row's or meal box's `updatedAt`, or 0. */
  newestMs: number;
}

function millisOf(v: unknown): number {
  return v && typeof (v as Timestamp).toMillis === "function"
    ? (v as Timestamp).toMillis()
    : 0;
}

/**
 * Whether [household] has a list, pantry or meal box, and when a row of any
 * of them last changed: one read each for the newest list row, pantry row
 * and meal box, and up to two more only when no ordered read found a row.
 */
export async function householdShareActivity(
  household: DocumentReference,
): Promise<HouseholdShareActivity> {
  const lists = household.collection(Collections.householdLists);
  const items = lists.doc(HOUSEHOLD_MAIN_LIST)
    .collection(Collections.householdListItems);
  const pantry = household.collection(Collections.householdPantry);
  const boxes = household.collection(Collections.householdMealBoxes);
  const [newestItem, newestPantry, newestBox] = await Promise.all([
    items.orderBy("updatedAt", "desc").limit(1).get(),
    pantry.orderBy("updatedAt", "desc").limit(1).get(),
    boxes.orderBy("updatedAt", "desc").limit(1).get(),
  ]);
  const newestMs = Math.max(
    0,
    ...newestItem.docs.map((d) => millisOf(d.data().updatedAt)),
    ...newestPantry.docs.map((d) => millisOf(d.data().updatedAt)),
    ...newestBox.docs.map((d) => millisOf(d.data().updatedAt)),
  );
  if (!newestItem.empty || !newestPantry.empty || !newestBox.empty) {
    return { exists: true, newestMs };
  }
  // A list row's `updatedAt` is optional in `firestore.rules`, and an ordered
  // query leaves out a row without it; the list head is not a row.
  const [anyItem, anyList] = await Promise.all([
    items.limit(1).get(),
    lists.limit(1).get(),
  ]);
  return { exists: !anyItem.empty || !anyList.empty, newestMs };
}
