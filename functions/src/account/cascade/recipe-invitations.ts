import {
  FieldPath,
  FieldValue,
  Firestore,
  Query,
  QueryDocumentSnapshot,
  QuerySnapshot,
} from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import {
  EndCause,
  EndSeatDeps,
  defaultEndSeatDeps,
  endSeat,
} from "../../recipes/end-invited-seat";
import { Collections } from "../../shared/collections";
import { hashUid } from "../../shared/hash-uid";
import { batchDeleteAll, logLegFailure, runLegs, scrubRows, updateWith } from "./core";

/**
 * Recipe invitations in an erasure. The two seat steps run BEFORE the user's
 * recipes and friend documents go: those deletions fire the triggers that turn
 * a seat into the invited person's own recipe, and with the seats gone they
 * find nothing to turn.
 */

const PAGE = 300;

/**
 * Every row of [query], page by page, whether or not [handle] takes it out of
 * the query: a page that fails does not keep the later ones from being tried.
 * The last failure is thrown at the end.
 */
async function eachPage(
  query: Query,
  pageSize: number,
  handle: (rows: QueryDocumentSnapshot[]) => Promise<void>,
): Promise<void> {
  const page = query.orderBy(FieldPath.documentId()).limit(pageSize);
  let last: QueryDocumentSnapshot | null = null;
  let failure: unknown = null;
  for (;;) {
    const snap: QuerySnapshot = await (last ? page.startAfter(last) : page).get();
    if (snap.empty) break;
    try {
      await handle(snap.docs);
    } catch (err) {
      failure = err;
    }
    if (snap.size < pageSize) break;
    last = snap.docs[snap.docs.length - 1];
  }
  if (failure !== null) throw failure;
}

/** Tries every one of [userIds]; whether all of them were ended. */
async function endSeats(
  db: Firestore,
  row: QueryDocumentSnapshot,
  userIds: string[],
  cause: EndCause,
  deps: EndSeatDeps,
  erasedUid: string,
): Promise<boolean> {
  const ownerId: unknown = row.get("ownerId");
  const recipeId: unknown = row.get("recipeId");
  if (typeof ownerId !== "string" || typeof recipeId !== "string") return true;
  let ended = true;
  for (const userId of userIds) {
    try {
      await endSeat(db, { ownerId, recipeId, userId }, cause, deps);
    } catch (err) {
      ended = false;
      logLegFailure("recipe invitation seat", erasedUid, err);
    }
  }
  return ended;
}

function assertAllEnded(rows: QueryDocumentSnapshot[], ended: QueryDocumentSnapshot[]): void {
  const left = rows.length - ended.length;
  if (left > 0) throw new Error(`recipe invitations: ${left} recipe(s) with a seat left`);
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
  pageSize: number = PAGE,
): Promise<boolean> {
  const seats = db
    .collection(Collections.recipeInviteMembers)
    .where("memberIds", "array-contains", uid);
  return runLegs("recipe_invite_seats", uid, [
    () =>
      eachPage(seats, pageSize, async (rows) => {
        const ended: QueryDocumentSnapshot[] = [];
        for (const row of rows) {
          if (await endSeats(db, row, [uid], "invited_erased", deps, uid)) ended.push(row);
        }
        assertAllEnded(rows, ended);
      }),
  ]);
}

/**
 * The erased user as an OWNER: everyone they invited loses the copy and is
 * told that the recipe is gone, with no name on the notice. The copies are
 * also looked for on their own, in case one has no member document. Invitations
 * other people sent through a group the user owned stay, without their uid.
 *
 * A recipe with a seat that could not be ended keeps its member document, so
 * the next run (`onUserDeleted`) finds the seat again. Its copy goes at once:
 * the content is the erased user's.
 */
export async function eraseOwnedRecipeInvitations(
  db: Firestore,
  uid: string,
  deps: EndSeatDeps = defaultEndSeatDeps,
  pageSize: number = PAGE,
): Promise<boolean> {
  const memberDocs = db
    .collection(Collections.recipeInviteMembers)
    .where("ownerId", "==", uid);
  return runLegs("recipe_invitations_owned", uid, [
    () =>
      eachPage(
        db.collection(Collections.socialRequests).where("recipeOwnerId", "==", uid),
        pageSize,
        (rows) => batchDeleteAll(db, rows),
      ),
    () =>
      eachPage(memberDocs, pageSize, async (rows) => {
        const ended: QueryDocumentSnapshot[] = [];
        for (const row of rows) {
          if (await endSeats(db, row, idsOf(row), "owner_erased", deps, uid)) ended.push(row);
        }
        await batchDeleteAll(db, ended);
        assertAllEnded(rows, ended);
      }),
    () =>
      eachPage(
        db.collectionGroup(Collections.invitedRecipes).where("ownerId", "==", uid),
        pageSize,
        (rows) => batchDeleteAll(db, rows),
      ),
    () =>
      eachPage(throughOwnedGroup(db, uid), pageSize, (rows) =>
        scrubRows(db, rows, updateWith({ viaGroupOwnerId: null }), "social_requests.viaGroupOwnerId")),
  ]);
}

/**
 * The erased user as the one other people's recipes were copied from: their
 * uid, and the id of the recipe of theirs, come off the recipes and the
 * recipes in the trash. The recipes stay
 * (BUT-2618).
 */
export async function eraseCopiedFrom(
  db: Firestore,
  uid: string,
  pageSize: number = PAGE,
): Promise<boolean> {
  return runLegs("recipe_copied_from", uid, [
    () =>
      eachPage(copiedRecipes(db, uid), pageSize, (rows) =>
        scrubRows(db, rows, (batch, row) => {
          batch.update(row.ref, {
            copiedFromUserId: FieldValue.delete(),
            copiedFromRecipeId: FieldValue.delete(),
          });
        }, "recipes.copiedFromUserId")),
    () =>
      eachPage(copiedTrash(db, uid), pageSize, (rows) =>
        scrubRows(db, rows, (batch, row) => {
          batch.update(row.ref, {
            "payload.copiedFromUserId": FieldValue.delete(),
            "payload.copiedFromRecipeId": FieldValue.delete(),
          });
        }, "trash.copiedFromUserId")),
  ]);
}

function throughOwnedGroup(db: Firestore, uid: string): Query {
  return db.collection(Collections.socialRequests).where("viaGroupOwnerId", "==", uid);
}

function copiedRecipes(db: Firestore, uid: string): Query {
  return db.collectionGroup(Collections.recipes).where("copiedFromUserId", "==", uid);
}

function copiedTrash(db: Firestore, uid: string): Query {
  return db.collectionGroup("trash").where("payload.copiedFromUserId", "==", uid);
}

/** What the three steps above left; ANDed into `probeResidualData`'s count. */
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
    ["social_requests.viaGroupOwnerId", throughOwnedGroup(db, uid)],
    ["recipes.copiedFromUserId", copiedRecipes(db, uid)],
    ["trash.payload.copiedFromUserId", copiedTrash(db, uid)],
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
