/**
 * BUT-1600: the recipe-card family average refresh that the dormant-family
 * sweep runs after deleting orphaned ratings. Split out of
 * `purge-dormant-family-data.ts` to keep that file under the 500-line limit.
 * [familyCardOf] is shared with the rating triggers (`family-card-sync.ts`).
 */

import { DocumentData, DocumentReference, DocumentSnapshot, Firestore, QueryDocumentSnapshot } from "firebase-admin/firestore";
import { commitInChunks } from "../shared/batch-update";

/** What a recipe document says of its household's ratings; null when none. */
export interface FamilyCard {
  familyAverage: number | null;
  familyRatingCount: number | null;
  familyLowest: number | null;
}

/**
 * The card for one recipe's ratings: the simple unweighted mean, the count and
 * the lowest, as the app's `FamilyRatingSummary.fromRatings`. Values that are
 * not 1 to 5 stars are left out.
 */
export function familyCardOf(stars: readonly unknown[]): FamilyCard {
  const valid = stars.filter(
    (s): s is number => typeof s === "number" && s >= 1 && s <= 5,
  );
  if (valid.length === 0) {
    return { familyAverage: null, familyRatingCount: null, familyLowest: null };
  }
  return {
    familyAverage: valid.reduce((a, b) => a + b, 0) / valid.length,
    familyRatingCount: valid.length,
    familyLowest: Math.min(...valid),
  };
}

/** Firestore's getAll rejects an empty arg list; page it so an unbounded
 * candidate set (a heavy rater leaving) never builds one oversized read. */
async function getAllChunked(
  db: Firestore,
  refs: DocumentReference[]
): Promise<DocumentSnapshot[]> {
  const CHUNK = 300;
  const out: DocumentSnapshot[] = [];
  for (let i = 0; i < refs.length; i += CHUNK) {
    out.push(...(await db.getAll(...refs.slice(i, i + CHUNK))));
  }
  return out;
}

/** A recipe copy already carries a denormalised family pill worth refreshing. */
function hasDenormFamilyValue(data: DocumentData | undefined): boolean {
  const core = data?.core as Record<string, unknown> | undefined;
  return core != null &&
    (core.familyRatingCount != null || core.familyAverage != null);
}

/**
 * BUT-1600: recompute the denormalised recipe-card family average on every
 * household member's own recipe copy for each recipe an orphan rating touched.
 * Uses the SURVIVING ratings ([familyCardOf]); clears the pill (null) when no rating
 * remains. Only patches copies that already hold a family value — never adds the
 * fields to a copy that never had a family pill. Best-effort: a failure here
 * leaves the pill to self-heal on the next in-app rating.
 */
export async function recomputeDenormalisedAverages(
  db: Firestore,
  orphans: QueryDocumentSnapshot[],
  survivors: QueryDocumentSnapshot[],
  memberUserIds: string[]
): Promise<void> {
  const affectedRecipeIds = new Set<string>();
  for (const o of orphans) {
    const rid = o.data().recipeId;
    if (typeof rid === "string" && rid) affectedRecipeIds.add(rid);
  }
  if (affectedRecipeIds.size === 0 || memberUserIds.length === 0) return;

  const byRecipe = new Map<string, unknown[]>();
  for (const s of survivors) {
    const { recipeId, stars } = s.data();
    if (typeof recipeId !== "string" || !affectedRecipeIds.has(recipeId)) continue;
    byRecipe.set(recipeId, [...(byRecipe.get(recipeId) ?? []), stars]);
  }

  const refs: DocumentReference[] = [];
  for (const uid of memberUserIds) {
    for (const rid of affectedRecipeIds) {
      refs.push(
        db.collection("users").doc(uid).collection("recipes").doc(rid)
      );
    }
  }
  const snaps = await getAllChunked(db, refs);
  const patchable = snaps.filter(
    (s) => s.exists && hasDenormFamilyValue(s.data())
  );
  if (patchable.length === 0) return;

  await commitInChunks(
    db,
    patchable,
    (batch, snap) => {
      const card = familyCardOf(byRecipe.get(snap.ref.id) ?? []);
      batch.update(snap.ref, {
        "core.familyAverage": card.familyAverage,
        "core.familyRatingCount": card.familyRatingCount,
        "core.familyLowest": card.familyLowest,
      });
    },
    { label: "recomputeFamilyCardAverage", strict: false }
  );
}
