/**
 * Marks stored recipe taggings as outdated when an ingredient they may rest on
 * changes. The app reads "free from" as unknown on a marked result and tags the
 * recipe again; "contains" stands meanwhile.
 *
 * A mark keeps the tagger version it was set on (`stale-properties@2.4.24`),
 * so an app older than that version knows the recipe is not its own to tag
 * again (BUT-2709), and the time of the change (`staleAt`), so a tagging made
 * from ingredients older than the change cannot clear it (BUT-2710). The Dart
 * side is `TaggerStamp` and `TagResult.marked`.
 */

import { FieldPath, Firestore, QueryDocumentSnapshot, Timestamp } from "firebase-admin/firestore";
import { BATCH_LIMIT } from "./batch-update";
import { Collections } from "./collections";
import { ingredientMatchVariants } from "./swedish-normalize";

export const STALE_TAG_MARKERS = [
  "stale-ingredient",
  "stale-properties",
  "outdated",
] as const;

export type StaleTagMarker = (typeof STALE_TAG_MARKERS)[number];

/** Firestore's bound on the values of one `array-contains-any`. */
const MAX_NAMES_PER_QUERY = 30;

const TAG_RESULT = "core.tagResult";

/** The marker of a stored `generatorVersion`, with or without a version. */
export function staleMarkerOf(value: unknown): StaleTagMarker | null {
  if (typeof value !== "string") return null;
  const marker = value.split("@")[0];
  return STALE_TAG_MARKERS.find((m) => m === marker) ?? null;
}

/** `2.4.24` and `all_unknown@2.4.24` both name 2.4.24; `failed` names none. */
export function taggerVersionIn(value: unknown): string | null {
  if (typeof value !== "string") return null;
  return /^(?:[^@]*@)?(\d+(?:\.\d+)*)(?:-.+)?$/.exec(value)?.[1] ?? null;
}

export function markedVersion(marker: StaleTagMarker, value: unknown): string {
  const version = taggerVersionIn(value);
  return version === null ? marker : `${marker}@${version}`;
}

function millis(value: unknown): number | null {
  return value instanceof Timestamp ? value.toMillis() : null;
}

/**
 * What to write on a recipe with `tagResult`, or null when the mark would say
 * nothing new: no result, one that is no finished answer anyway, one already
 * marked for this change, or one made from the changed ingredient.
 */
export function staleTagUpdate(
  tagResult: unknown,
  marker: StaleTagMarker,
  staleAt: Timestamp | null
): Record<string, unknown> | null {
  if (typeof tagResult !== "object" || tagResult === null) return null;
  const stored = tagResult as Record<string, unknown>;
  const current = stored.generatorVersion;
  const marked = staleMarkerOf(current);
  if (marked === null && taggerVersionIn(current) === null) return null;

  if (staleAt === null) {
    return marked !== null
      ? null
      : { [`${TAG_RESULT}.generatorVersion`]: markedVersion(marker, current) };
  }
  const known = marked === null ? stored.ingredientsAt : stored.staleAt;
  const knownAt = millis(known);
  if (knownAt !== null && knownAt >= staleAt.toMillis()) return null;
  return {
    ...(marked === null && {
      [`${TAG_RESULT}.generatorVersion`]: markedVersion(marker, current),
    }),
    [`${TAG_RESULT}.staleAt`]: staleAt,
  };
}

/** Every name a recipe's normalized rows may hold for `ingredient`. */
export function ingredientNames(ingredient: Record<string, unknown>): string[] {
  const names = [
    ingredient.swedish,
    ...["aliasesSv", "learnedAliasesSv"].flatMap((field) =>
      Array.isArray(ingredient[field]) ? (ingredient[field] as unknown[]) : []
    ),
  ];
  return names.filter((n): n is string => typeof n === "string" && n.trim() !== "");
}

/**
 * Marks every recipe whose rows name one of `names`, and returns how many were
 * marked. One query per 30 name forms, read a page at a time and only the
 * fields the decision needs, since a common ingredient is in thousands of
 * recipes. Safe to run again: a recipe already marked is not written.
 *
 * Recipes live only at users/{uid}/recipes/{recipeId}; the COLLECTION_GROUP
 * index for core.ingredientsNormalized is in firestore.indexes.json.
 */
export async function markRecipesNaming(
  db: Firestore,
  names: string[],
  marker: StaleTagMarker,
  staleAt: Timestamp | null
): Promise<number> {
  const forms = [...new Set(names.flatMap((n) => ingredientMatchVariants(n)))];
  let total = 0;
  for (let i = 0; i < forms.length; i += MAX_NAMES_PER_QUERY) {
    const query = db
      .collectionGroup(Collections.recipes)
      .where(
        "core.ingredientsNormalized",
        "array-contains-any",
        forms.slice(i, i + MAX_NAMES_PER_QUERY)
      )
      .orderBy(FieldPath.documentId())
      .select(
        `${TAG_RESULT}.generatorVersion`,
        `${TAG_RESULT}.ingredientsAt`,
        `${TAG_RESULT}.staleAt`
      );

    let last: QueryDocumentSnapshot | undefined;
    for (;;) {
      const page = query.limit(BATCH_LIMIT);
      const snapshot = await (last ? page.startAfter(last) : page).get();
      if (snapshot.empty) break;
      const batch = db.batch();
      let marked = 0;
      for (const doc of snapshot.docs) {
        const update = staleTagUpdate(doc.get(TAG_RESULT), marker, staleAt);
        if (update === null) continue;
        batch.update(doc.ref, update);
        marked++;
      }
      if (marked > 0) await batch.commit();
      total += marked;
      last = snapshot.docs[snapshot.docs.length - 1];
      if (snapshot.size < BATCH_LIMIT) break;
    }
  }
  return total;
}

/**
 * The time of the change between two versions of an ingredient document, or
 * null when the edit did not set a new one: the old time would say that taggings
 * made before this change already knew of it.
 */
export function changedAt(
  before: Record<string, unknown>,
  after: Record<string, unknown>
): Timestamp | null {
  const was = millis(before.updatedAt);
  const now = after.updatedAt;
  if (!(now instanceof Timestamp)) return null;
  return was !== null && now.toMillis() <= was ? null : now;
}
