/**
 * BUT-2537: keeps the household's verdict on a recipe document in step with
 * the household's ratings, whichever member's phone wrote them.
 *
 * The app only writes `core.familyAverage` on the recipe of the person who
 * rates, so a partner's two stars never reached the owner's recipe. Called by
 * the `family_ratings` triggers; the ratings, the members and the recipes are
 * read in one transaction, so a re-run or two ratings at once end the same.
 */

import { DocumentData, Firestore, getFirestore } from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import { Collections } from "../shared/collections";
import { isValidDocId } from "../shared/valid-doc-id";
import { activeHouseholdFor } from "./active-household";
import { FamilyCard, familyCardOf } from "./family-card-averages";
import { memberIdsOf } from "./group-household";

/** gRPC status of a write Firestore will never accept as it stands. */
const INVALID_ARGUMENT = 3;

/** Whether a write to a rating can change what the recipe should say. */
export function changesFamilyCard(
  before: DocumentData | undefined,
  after: DocumentData | undefined,
): boolean {
  return before?.stars !== after?.stars;
}

function sameCard(core: Record<string, unknown>, card: FamilyCard): boolean {
  return (core.familyAverage ?? null) === card.familyAverage &&
    (core.familyRatingCount ?? null) === card.familyRatingCount &&
    (core.familyLowest ?? null) === card.familyLowest;
}

/**
 * Writes the average, count and lowest rating of [rating]'s recipe on every
 * household member's own recipe with that id. A recipe holds one verdict, so a
 * member of two households gets it from the one the app uses for them. Returns
 * how many it changed.
 */
export async function syncFamilyCard(
  db: Firestore,
  rating: DocumentData | undefined,
): Promise<number> {
  const householdId = rating?.householdId;
  const recipeId = rating?.recipeId;
  if (!isValidDocId(householdId) || !isValidDocId(recipeId)) return 0;
  return db.runTransaction(async (tx) => {
    const household = await tx.get(db.collection(Collections.households).doc(householdId));
    const members = memberIdsOf(household.data()).filter(isValidDocId);
    if (members.length === 0) return 0;
    const [ratings, recipes] = await Promise.all([
      tx.get(db.collection("family_ratings")
        .where("householdId", "==", householdId)
        .where("recipeId", "==", recipeId)),
      tx.getAll(...members.map((uid) =>
        db.collection("users").doc(uid).collection("recipes").doc(recipeId))),
    ]);
    const card = familyCardOf(ratings.docs.map((d) => d.data().stars));
    const outdated = recipes.filter((recipe) => {
      const core = recipe.data()?.core as Record<string, unknown> | undefined;
      return core !== undefined && !sameCard(core, card);
    });
    const homes = await Promise.all(outdated.map((recipe) =>
      activeHouseholdFor(db, recipe.ref.parent.parent!.id)));
    let changed = 0;
    for (const [i, recipe] of outdated.entries()) {
      if (homes[i]?.id !== householdId) continue;
      tx.update(recipe.ref, {
        "core.familyAverage": card.familyAverage,
        "core.familyRatingCount": card.familyRatingCount,
        "core.familyLowest": card.familyLowest,
      });
      changed++;
    }
    return changed;
  });
}

/**
 * [syncFamilyCard] for the triggers, which retry: an erased rating leaves the
 * recipe only this way. Firestore refusing the write itself (INVALID_ARGUMENT,
 * a recipe at the size limit) is not tried again.
 */
export async function refreshFamilyCard(
  rating: DocumentData | undefined,
  db: Firestore = getFirestore(),
): Promise<void> {
  try {
    await syncFamilyCard(db, rating);
  } catch (e) {
    const code = (e as { code?: unknown }).code ?? null;
    logger.error("[refreshFamilyCard] household verdict not written", {
      recipeId: rating?.recipeId ?? null,
      code,
    });
    if (code !== INVALID_ARGUMENT) throw e;
  }
}
