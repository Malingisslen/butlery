/**
 * Hushållet del 6: taking people off a household's dish wishes
 * (`households/{hid}/dish_wishes/{recipeOwnerId}_{recipeId}`).
 *
 * Used when a member leaves the household (`onHouseholdWritten`) and when an
 * account is erased (`account/cascade/household-dish-wishes.ts`). A person
 * comes out of `votedInBy` and `contributorUserIds`, and `proposedBy` becomes
 * null when it names them, so the wish stays for the others without a
 * proposer. A wish left with no heart at all, no account in `votedInBy` and no
 * child in `forProfileIds`, is deleted, since the rules let no client keep a
 * wish without hearts. A wish of a recipe the person owns is deleted whole:
 * their uid is in `recipeOwnerId` and in the document id, and the recipe is
 * closed to the household either way.
 *
 * Every write re-reads the wish in a transaction and plans from that read.
 * `updatedAt` is never written: these are server writes, not a member's
 * activity.
 */

import {
  DocumentData,
  DocumentReference,
  FieldPath,
  Firestore,
  QueryDocumentSnapshot,
} from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import { Collections } from "../shared/collections";

export const DISH_WISH_PAGE_SIZE = 50;

export type DishWishScrub =
  | { kind: "delete" }
  | {
      kind: "update";
      fields: {
        votedInBy?: unknown[];
        contributorUserIds?: unknown[];
        proposedBy?: null;
      };
    };

/** [raw] without the uids in [gone], or null when it is not a list or names none. */
function withoutUids(raw: unknown, gone: ReadonlySet<string>): unknown[] | null {
  if (!Array.isArray(raw)) return null;
  const kept = raw.filter((v) => !(typeof v === "string" && gone.has(v)));
  return kept.length === raw.length ? null : kept;
}

function sizeOf(raw: unknown): number {
  return Array.isArray(raw) ? raw.length : 0;
}

/**
 * What to write so [wish] names nobody in [gone], or null when it names none
 * of them. Pure.
 */
export function planDishWishScrub(
  wish: DocumentData | undefined,
  gone: ReadonlySet<string>,
): DishWishScrub | null {
  if (wish === undefined || gone.size === 0) return null;
  if (typeof wish.recipeOwnerId === "string" && gone.has(wish.recipeOwnerId)) {
    return { kind: "delete" };
  }
  const votedInBy = withoutUids(wish.votedInBy, gone);
  const contributorUserIds = withoutUids(wish.contributorUserIds, gone);
  const unpropose = typeof wish.proposedBy === "string" && gone.has(wish.proposedBy);
  if (votedInBy === null && contributorUserIds === null && !unpropose) return null;
  const hearts = sizeOf(votedInBy ?? wish.votedInBy) + sizeOf(wish.forProfileIds);
  if (hearts === 0) return { kind: "delete" };
  return {
    kind: "update",
    fields: {
      ...(votedInBy !== null ? { votedInBy } : {}),
      ...(contributorUserIds !== null ? { contributorUserIds } : {}),
      ...(unpropose ? { proposedBy: null } : {}),
    },
  };
}

/** True for a wish directly under `households/{hid}/dish_wishes`. */
export function isHouseholdDishWishPath(path: string): boolean {
  const parts = path.split("/");
  return parts.length === 4 &&
    parts[0] === Collections.households &&
    parts[2] === Collections.householdDishWishes;
}

/**
 * Re-reads [ref] and takes [gone] off it. Returns what it wrote, or null when
 * the wish is gone or no longer names them.
 */
export async function scrubDishWish(
  db: Firestore,
  ref: DocumentReference,
  gone: ReadonlySet<string>,
): Promise<DishWishScrub["kind"] | null> {
  return db.runTransaction(async (tx) => {
    const fresh = await tx.get(ref);
    if (!fresh.exists) return null;
    const plan = planDishWishScrub(fresh.data(), gone);
    if (plan === null) return null;
    if (plan.kind === "delete") {
      tx.delete(ref);
    } else {
      tx.update(ref, plan.fields);
    }
    return plan.kind;
  });
}

/**
 * Takes [departed] off every dish wish of [householdId], walking the
 * household's wishes by id. A wish is re-read in its transaction only when
 * the page shows it names one of them. Throws on the first failure, so the
 * trigger's retry runs the walk again.
 */
export async function scrubDepartedFromDishWishes(
  db: Firestore,
  householdId: string,
  departed: string[],
): Promise<{ scanned: number; updated: number; deleted: number }> {
  const gone = new Set(departed);
  const counts = { scanned: 0, updated: 0, deleted: 0 };
  if (gone.size === 0) return counts;
  const wishes = db.collection(Collections.households).doc(householdId)
    .collection(Collections.householdDishWishes);
  let last: QueryDocumentSnapshot | undefined;
  for (;;) {
    let query = wishes.orderBy(FieldPath.documentId());
    if (last !== undefined) query = query.startAfter(last);
    const page = await query.limit(DISH_WISH_PAGE_SIZE).get();
    counts.scanned += page.size;
    for (const doc of page.docs) {
      if (planDishWishScrub(doc.data(), gone) === null) continue;
      const wrote = await scrubDishWish(db, doc.ref, gone);
      if (wrote === "update") counts.updated++;
      if (wrote === "delete") counts.deleted++;
    }
    if (page.size < DISH_WISH_PAGE_SIZE) break;
    last = page.docs[page.docs.length - 1];
  }
  if (counts.updated > 0 || counts.deleted > 0) {
    logger.info("[onHouseholdWritten] departed members taken off dish wishes", {
      householdId,
      departed: gone.size,
      ...counts,
    });
  }
  return counts;
}
