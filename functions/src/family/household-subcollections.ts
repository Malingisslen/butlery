/**
 * Deleting what lies under `households/{hid}`.
 */

import { DocumentReference, Firestore } from "firebase-admin/firestore";
import { Collections, HOUSEHOLD_SUBCOLLECTIONS } from "../shared/collections";

/** The household's list (with its rows), its pantry and its meal boxes. */
export const HOUSEHOLD_SHARED_SUBCOLLECTIONS = [
  Collections.householdLists,
  Collections.householdPantry,
  Collections.householdMealBoxes,
] as const;

/**
 * Deletes each of [names] under [household], everything below them
 * included, and throws unless none is left. `listDocuments` also returns a
 * document that is gone but still has rows below it, which a query on the
 * collection would not.
 */
export async function deleteHouseholdSubcollections(
  db: Firestore,
  household: DocumentReference,
  names: readonly string[] = HOUSEHOLD_SUBCOLLECTIONS,
): Promise<void> {
  for (const name of names) {
    const col = household.collection(name);
    await db.recursiveDelete(col);
    const left = await col.listDocuments();
    if (left.length > 0) {
      throw new Error(`household ${household.id} still has ${name} after delete`);
    }
  }
}
