/**
 * Storage limitation for a household's dish wishes (Malin 2026-12-20: "Ja,
 * efter fyra veckor"). `purgeDormantFamilyData` calls this for every
 * household it visits, once a week, through `runHouseholdRetention`.
 *
 * The cut is taken on `createdAt`, which `firestore.rules` binds to the
 * server's time at creation and lets no later write change.
 */

import { DocumentReference, Firestore, Timestamp } from "firebase-admin/firestore";
import { commitInChunks } from "../shared/batch-update";
import { Collections } from "../shared/collections";

const DAY_MS = 24 * 60 * 60 * 1000;

export const DISH_WISH_RETENTION_DAYS = 28;

const PAGE_SIZE = 400;

/**
 * Deletes the household's dish wishes created more than
 * [DISH_WISH_RETENTION_DAYS] before [now] and returns how many it deleted.
 * Throws on a failed batch, so the caller can count it.
 */
export async function purgeOldHouseholdDishWishes(
  db: Firestore,
  household: DocumentReference,
  now: Date,
  pageSize: number = PAGE_SIZE,
): Promise<number> {
  const cutoff = Timestamp.fromMillis(
    now.getTime() - DISH_WISH_RETENTION_DAYS * DAY_MS,
  );
  const wishes = household.collection(Collections.householdDishWishes);
  let deleted = 0;
  let after: FirebaseFirestore.QueryDocumentSnapshot | null = null;
  for (;;) {
    let query = wishes
      .where("createdAt", "<", cutoff)
      .orderBy("createdAt")
      .limit(pageSize);
    if (after !== null) query = query.startAfter(after);
    const page = await query.get();
    deleted += await commitInChunks(db, page.docs, (batch, d) => batch.delete(d.ref), {
      label: "purgeOldHouseholdDishWishes",
      strict: true,
    });
    if (page.size < pageSize) break;
    after = page.docs[page.size - 1];
  }
  return deleted;
}
