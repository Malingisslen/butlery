import { Firestore, Query, QueryDocumentSnapshot } from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import {
  EndCause,
  EndSeatDeps,
  defaultEndSeatDeps,
  endSeat,
} from "../../recipes/end-invited-seat";
import { Collections } from "../../shared/collections";
import { hashUid } from "../../shared/hash-uid";
import { batchDeleteAll, runLegs } from "./core";

/**
 * Recipe invitations in an erasure. Both steps run BEFORE the user's recipes
 * and friend documents go: those deletions fire the triggers that turn a seat
 * into the invited person's own recipe, and with the seats gone they find
 * nothing to turn.
 */

const PAGE = 300;

/** Every row of [query], page by page, for a [handle] that takes them out of it. */
async function eachPage(
  query: Query,
  handle: (rows: QueryDocumentSnapshot[]) => Promise<void>,
): Promise<void> {
  let last: string | null = null;
  for (;;) {
    const snap = await query.limit(PAGE).get();
    if (snap.empty) return;
    const first = snap.docs[0].ref.path;
    // Everything handled leaves the query, so the same first row means a
    // delete that did not take.
    if (first === last) throw new Error("recipe invitation sweep made no progress");
    last = first;
    await handle(snap.docs);
  }
}

async function endSeats(
  db: Firestore,
  row: QueryDocumentSnapshot,
  userIds: string[],
  cause: EndCause,
  deps: EndSeatDeps,
): Promise<void> {
  const ownerId: unknown = row.get("ownerId");
  const recipeId: unknown = row.get("recipeId");
  if (typeof ownerId !== "string" || typeof recipeId !== "string") return;
  for (const userId of userIds) {
    await endSeat(db, { ownerId, recipeId, userId }, cause, deps);
  }
}

function idsOf(row: QueryDocumentSnapshot): string[] {
  const ids: unknown = row.get("memberIds");
  return Array.isArray(ids) ? ids.filter((v): v is string => typeof v === "string") : [];
}

/**
 * The erased user as an INVITED person: their seat on other people's recipes.
 * Their own `invited_recipes` folder also goes with `USER_SUBCOLLECTIONS`.
 */
export async function eraseRecipeInviteSeats(
  db: Firestore,
  uid: string,
  deps: EndSeatDeps = defaultEndSeatDeps,
): Promise<boolean> {
  return runLegs("recipe_invite_seats", uid, [
    () =>
      eachPage(
        db.collection(Collections.recipeInviteMembers).where("memberIds", "array-contains", uid),
        async (rows) => {
          for (const row of rows) await endSeats(db, row, [uid], "invited_erased", deps);
        },
      ),
  ]);
}

/**
 * The erased user as an OWNER: everyone they invited loses the copy and is
 * told that the recipe is gone, with no name on the notice. The copies are
 * also looked for on their own, in case one has no member document.
 */
export async function eraseOwnedRecipeInvitations(
  db: Firestore,
  uid: string,
  deps: EndSeatDeps = defaultEndSeatDeps,
): Promise<boolean> {
  const memberDocs = db
    .collection(Collections.recipeInviteMembers)
    .where("ownerId", "==", uid);
  return runLegs("recipe_invitations_owned", uid, [
    () =>
      eachPage(
        db.collection(Collections.socialRequests).where("recipeOwnerId", "==", uid),
        (rows) => batchDeleteAll(db, rows),
      ),
    () =>
      eachPage(memberDocs, async (rows) => {
        for (const row of rows) await endSeats(db, row, idsOf(row), "owner_erased", deps);
        await batchDeleteAll(db, rows);
      }),
    () =>
      eachPage(
        db.collectionGroup(Collections.invitedRecipes).where("ownerId", "==", uid),
        (rows) => batchDeleteAll(db, rows),
      ),
  ]);
}

/** What is left of either role; ANDed into `probeResidualData`'s count. */
export async function probeRecipeInvitations(db: Firestore, uid: string): Promise<number> {
  const members = db.collection(Collections.recipeInviteMembers);
  const legs: Array<[string, Query]> = [
    ["recipe_invite_members.memberIds", members.where("memberIds", "array-contains", uid)],
    ["recipe_invite_members.ownerId", members.where("ownerId", "==", uid)],
    [
      "invited_recipes.ownerId",
      db.collectionGroup(Collections.invitedRecipes).where("ownerId", "==", uid),
    ],
    [
      "social_requests.recipeOwnerId",
      db.collection(Collections.socialRequests).where("recipeOwnerId", "==", uid),
    ],
  ];
  let residual = 0;
  for (const [label, query] of legs) {
    try {
      const count = (await query.count().get()).data().count ?? 0;
      if (count > 0) {
        residual += count;
        logger.warn(`[deletion-cascade] residual ${label}`, { uidHash: hashUid(uid), count });
      }
    } catch (err) {
      residual += 1;
      logger.error(`[deletion-cascade] residual probe failed: ${label}`, {
        uidHash: hashUid(uid),
        errCode: (err as { code?: number | string }).code ?? null,
        errName: err instanceof Error ? err.name : typeof err,
      });
    }
  }
  return residual;
}
