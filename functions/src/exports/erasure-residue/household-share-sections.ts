/**
 * Hushållet del 3b: the requester's own shared recipe collection, which
 * households they share it with and which of their recipes its index holds.
 * The readers (`readers`, `readerIds`) are other members' uids and are left
 * out (Art. 15(4), BUT-2561), as are the index rows themselves, which copy
 * the requester's own recipes. A share naming the requester as a reader is
 * someone else's document and is not shown (BUT-2414's shape).
 */

import { Firestore } from "firebase-admin/firestore";
import { Collections } from "../../shared/collections";
import { Row, isPlainObject, project } from "./project";
import { SectionDef } from "./account-sections";

async function householdRecipeShareRows(database: Firestore, uid: string): Promise<Row[]> {
  const [share, index] = await Promise.all([
    database.collection(Collections.recipeHouseholdShare).doc(uid).get(),
    database.collection(Collections.recipeHouseholdIndex).doc(uid).get(),
  ]);
  if (!share.exists && !index.exists) return [];
  const s = share.data() ?? {};
  const i = index.data() ?? {};
  const householdIds = Array.isArray(s.householdIds)
    ? s.householdIds.filter((h: unknown): h is string => typeof h === "string").sort()
    : [];
  const recipeIds = isPlainObject(i.recipes) ? Object.keys(i.recipes).sort() : [];
  return [{
    ownerId: uid,
    householdIds,
    indexedRecipeIds: recipeIds,
    ...project(s, { createdAt: "scalar", updatedAt: "scalar" }),
    ...(index.exists ? { indexTruncated: i.truncated === true } : {}),
  }];
}

export const HOUSEHOLD_SHARE_SECTIONS: readonly SectionDef[] = [
  // eraseUidFromRecipeShares (own share and index; the reader half is in others' documents)
  { name: "household_recipe_share", read: householdRecipeShareRows },
];
