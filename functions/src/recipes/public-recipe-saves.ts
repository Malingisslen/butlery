/**
 * How many people have saved a recipe from its owner's profile (BUT-2525).
 *
 * "Spara" on a profile copy stores whose recipe it was and which
 * (`copiedFromUserId`, `copiedFromRecipeId`) on the saver's own recipe. The
 * number is counted again from those recipes each time one appears or goes,
 * and kept in `users/{owner}/public_recipe_stats/saves` as {recipeId: number}.
 * Who saved is never stored with the owner, and the owner alone reads it.
 *
 * The number is approximate by design: a hand-rolled client can add one to it
 * per account, and one account's hundred copies can fill the cap.
 */

import {
  DocumentData,
  DocumentReference,
  DocumentSnapshot,
  FieldPath,
  FieldValue,
  Firestore,
  Transaction,
} from "firebase-admin/firestore";
import { Collections } from "../shared/collections";
import { isValidDocId } from "../shared/valid-doc-id";
import { erasureUnderway } from "../social/hold-shares-on-block";

type Data = DocumentData;

/** Copies read per count. The app shows a count at the cap as "99+". */
export const MAX_COUNTED_SAVES = 100;

export interface SavedFrom {
  ownerId: string;
  recipeId: string;
}

/** Whose public recipe [doc], held by [holder], was saved from; null for any other recipe. */
export function savedFrom(holder: string, doc: Data | null): SavedFrom | null {
  const ownerId = doc?.copiedFromUserId;
  const recipeId = doc?.copiedFromRecipeId;
  if (!isValidDocId(ownerId) || !isValidDocId(recipeId) || ownerId === holder) return null;
  return { ownerId, recipeId };
}

/** The public recipes whose count the write can change. Empty for an ordinary save. */
export function savesToRecount(
  holder: string,
  before: Data | null,
  after: Data | null,
): SavedFrom[] {
  const from = savedFrom(holder, before);
  const to = savedFrom(holder, after);
  if (from?.ownerId === to?.ownerId && from?.recipeId === to?.recipeId) return [];
  return [from, to].filter((s): s is SavedFrom => s !== null);
}

export function savesRef(db: Firestore, ownerId: string): DocumentReference {
  return db
    .collection(Collections.users)
    .doc(ownerId)
    .collection(Collections.publicRecipeStats)
    .doc("saves");
}

/** Reads the count inside [tx]; the owner's own copies are left out. */
export async function countSaves(
  tx: Transaction,
  db: Firestore,
  ownerId: string,
  recipeId: string,
): Promise<number> {
  const copies = await tx.get(
    db
      .collectionGroup(Collections.recipes)
      .where("copiedFromUserId", "==", ownerId)
      .where("copiedFromRecipeId", "==", recipeId)
      .limit(MAX_COUNTED_SAVES)
      .select(),
  );
  const savers = new Set<string>();
  for (const copy of copies.docs) {
    const holder = copy.ref.parent.parent;
    if (holder?.parent.id === Collections.users && holder.id !== ownerId) savers.add(holder.id);
  }
  return savers.size;
}

/**
 * Writes [count] for one recipe. Nought is a missing entry, and taking an
 * entry away is an update(), which never recreates the document after an
 * erasure removed it.
 */
export function writeSaves(
  tx: Transaction,
  stats: DocumentSnapshot,
  recipeId: string,
  count: number,
): void {
  const path = new FieldPath(recipeId);
  if (stats.get(path) === (count === 0 ? undefined : count)) return;
  if (count === 0) {
    tx.update(stats.ref, path, FieldValue.delete());
  } else {
    tx.set(stats.ref, { [recipeId]: count }, { merge: true });
  }
}

/**
 * Counts one public recipe again. Does nothing while its owner is being
 * erased, or when the recipe is not on the profile: it is counted when it is
 * shown again.
 */
export async function recountSaves(
  db: Firestore,
  { ownerId, recipeId }: SavedFrom,
  nowMs: number = Date.now(),
): Promise<void> {
  const copyRef = db
    .collection(Collections.users)
    .doc(ownerId)
    .collection(Collections.publicRecipes)
    .doc(recipeId);
  const markerRef = db.collection(Collections.erasuresInProgress).doc(ownerId);
  await db.runTransaction(async (tx) => {
    const [copy, marker] = await Promise.all([tx.get(copyRef), tx.get(markerRef)]);
    if (!copy.exists || erasureUnderway(marker, nowMs)) return;
    const [stats, count] = await Promise.all([
      tx.get(savesRef(db, ownerId)),
      countSaves(tx, db, ownerId, recipeId),
    ]);
    writeSaves(tx, stats, recipeId, count);
  });
}
