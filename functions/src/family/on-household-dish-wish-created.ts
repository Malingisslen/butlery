/**
 * Hushållet del 6: what follows a new dish wish
 * (`households/{hid}/dish_wishes/{recipeOwnerId}_{recipeId}`).
 *
 * The cap: a household holds at most [HOUSEHOLD_DISH_WISH_CAP] wishes. Rules
 * cannot count documents, so the app does not create more and this trigger
 * deletes a new wish that takes the household over the cap. It runs on
 * creation only, so a heart added to a wish does not wake it.
 *
 * Read access (policy 1.55): a kept wish that its writer made for their own
 * recipe (`proposedBy` and `recipeOwnerId` both the writer, by the same auth
 * test as `onHouseholdWeekWritten`) opens the recipe to the household's other
 * members for [WISH_ACCESS_DAYS] days from the wish's creation. Both fields
 * are client-written, so without the writer check anyone could open someone
 * else's recipe by naming them. A new heart never extends the time, since
 * only creation wakes the trigger.
 *
 * Region: inherits europe-west1 via `setGlobalOptions` in index.ts.
 */

import { onDocumentCreatedWithAuthContext } from "firebase-functions/v2/firestore";
import { logger } from "firebase-functions/logger";
import { DocumentData, Firestore, getFirestore } from "firebase-admin/firestore";
import { Collections } from "../shared/collections";
import { isValidDocId } from "../shared/valid-doc-id";
import { grantFromWish } from "./household-recipe-access-store";
import { writerUid } from "./on-household-week-written";
import { logCascadeAbandoned } from "../shared/cascade-abandoned";
import { isCascadeEventExpired } from "../shared/with-timeout";

export const HOUSEHOLD_DISH_WISH_CAP = 30;
/** How long the owner's own wish holds the recipe open (policy 1.55). */
export const WISH_ACCESS_DAYS = 14;
const DAY_MS = 24 * 60 * 60 * 1000;

/** Whether a household holding [count] wishes, the new one included, is over the cap. Pure. */
export function exceedsDishWishCap(count: number): boolean {
  return count > HOUSEHOLD_DISH_WISH_CAP;
}

/**
 * Counts [householdId]'s wishes in one aggregate read and deletes [wishId]
 * when they are over the cap. True when the wish was kept.
 */
export async function enforceDishWishCap(
  db: Firestore,
  householdId: string,
  wishId: string,
): Promise<boolean> {
  const wishes = db.collection(Collections.households).doc(householdId)
    .collection(Collections.householdDishWishes);
  const count = (await wishes.count().get()).data().count;
  if (!exceedsDishWishCap(count)) return true;
  await wishes.doc(wishId).delete();
  logger.info("[onHouseholdDishWishCreated] wish over the cap deleted", {
    householdId,
    count,
    cap: HOUSEHOLD_DISH_WISH_CAP,
  });
  return false;
}

export interface WishCreated {
  wish: DocumentData | undefined;
  auth: { authType: string | undefined; authId: string | undefined };
  /** The document's server create time. */
  createTime: Date;
  now: Date;
}

/**
 * The (owner, recipe) a new wish opens, or null: only a wish its writer made
 * for their own recipe, under the id the rules give it. Pure.
 */
export function ownWishedRecipe(
  wishId: string,
  created: Pick<WishCreated, "wish" | "auth">,
): { ownerId: string; recipeId: string } | null {
  const writer = writerUid(created.auth);
  const { recipeOwnerId, proposedBy, recipeId } = created.wish ?? {};
  if (writer === null || recipeOwnerId !== writer || proposedBy !== writer) return null;
  if (typeof recipeId !== "string" || !isValidDocId(recipeId) || !isValidDocId(writer)) return null;
  if (wishId !== `${writer}_${recipeId}`) return null;
  return { ownerId: writer, recipeId };
}

/**
 * Dependency-injected core, exposed for tests. True when the wish was kept;
 * the read access is given only to a kept wish.
 */
export async function handleHouseholdDishWishCreated(
  db: Firestore,
  params: { householdId: string; wishId: string },
  created: WishCreated,
): Promise<boolean> {
  const kept = await enforceDishWishCap(db, params.householdId, params.wishId);
  if (!kept) return false;
  const own = ownWishedRecipe(params.wishId, created);
  if (own === null) return true;
  const wishUntil = new Date(created.createTime.getTime() + WISH_ACCESS_DAYS * DAY_MS);
  const written = await grantFromWish(db, {
    householdId: params.householdId,
    ...own,
    wishId: params.wishId,
    wishCreatedAt: created.createTime,
    wishUntil,
    now: created.now,
  });
  logger.info("[onHouseholdDishWishCreated] own wish opens the recipe", {
    householdId: params.householdId,
    written,
  });
  return true;
}

export const onHouseholdDishWishCreated = onDocumentCreatedWithAuthContext(
  {
    document: `${Collections.households}/{householdId}/${Collections.householdDishWishes}/{wishId}`,
    // A dropped event would leave a household over the cap, or an own wish
    // that does not open its recipe.
    retry: true,
  },
  async (event) => {
    if (isCascadeEventExpired(event.time)) {
      logCascadeAbandoned("onHouseholdDishWishCreated", event.time);
      return;
    }
    const snap = event.data;
    await handleHouseholdDishWishCreated(getFirestore(), {
      householdId: event.params.householdId,
      wishId: event.params.wishId,
    }, {
      wish: snap?.data(),
      auth: { authType: event.authType, authId: event.authId },
      // toMillis, not toDate: toDate rounds to the millisecond, while
      // grantFromWish compares the stored wish's toMillis, which floors.
      createTime: snap?.createTime !== undefined
        ? new Date(snap.createTime.toMillis())
        : new Date(event.time),
      now: new Date(),
    });
  },
);
