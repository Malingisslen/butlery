/**
 * Keeps every invited person's reading copy in step with the owner's recipe,
 * and ends the invitations when the recipe is gone for good.
 *
 * The event only decides whether there is work. What each copy becomes is
 * decided on the recipe as it is now, read in the transaction that writes the
 * copies, so a late delivery cannot put an older version back. `update` and
 * never `set`: a copy that was taken away must not return.
 */

import { FieldValue, Firestore, Timestamp } from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import { Collections } from "../shared/collections";
import { erasureUnderway } from "../social/hold-shares-on-block";
import { EndSeatDeps, LastVersion, defaultEndSeatDeps, endSeat } from "./end-invited-seat";
import { Data, buildInvitedCore, isData } from "./invited-recipe-copy";
import {
  RECIPE_INVITATION,
  blockedTrace,
  copyRef,
  invitationRefs,
  seatedIds,
} from "./recipe-invitation-store";

/** A recipe is at most 1 MiB and one request at most 10 MiB. */
const COPIES_PER_TRANSACTION = 8;

export type InvitedSyncAction = "none" | "written" | "trashed" | "gone" | "erased";

export async function syncInvitedCopies(
  db: Firestore,
  ownerId: string,
  recipeId: string,
): Promise<InvitedSyncAction> {
  const refs = invitationRefs(db, ownerId, recipeId);
  const members = await refs.members.get();
  if (!members.exists) return "none";
  const seated = seatedIds(members);
  let action: InvitedSyncAction = "none";
  // One round also with nobody seated: a recipe that is gone still has a
  // member document to clear.
  for (let i = 0; i === 0 || i < seated.length; i += COPIES_PER_TRANSACTION) {
    action = await syncChunk(db, ownerId, recipeId, seated.slice(i, i + COPIES_PER_TRANSACTION));
    if (action === "gone" || action === "erased") return action;
  }
  return action;
}

async function syncChunk(
  db: Firestore,
  ownerId: string,
  recipeId: string,
  userIds: string[],
): Promise<InvitedSyncAction> {
  const refs = invitationRefs(db, ownerId, recipeId);
  return db.runTransaction(async (tx) => {
    const [recipe, trash, marker, ...copies] = await tx.getAll(
      refs.recipe,
      refs.trash,
      db.collection(Collections.erasuresInProgress).doc(ownerId),
      ...userIds.map((uid) => copyRef(db, uid, ownerId, recipeId)),
    );
    // The erasure takes the copies itself, with its own notice.
    if (erasureUnderway(marker)) return "erased";
    if (!recipe.exists && !trash.exists) return "gone";
    // The trash copy's content too: this run may be the one for the last edit
    // before the delete, and that edit may be an allergen correction.
    const doc: unknown = recipe.exists ? recipe.data() : trash.get("payload");
    const update: Data = {
      state: recipe.exists ? "active" : "trashed",
      ...(isData(doc) ? { core: buildInvitedCore(ownerId, doc) } : {}),
    };
    for (const copy of copies) {
      if (!copy.exists) continue;
      tx.update(copy.ref, { ...update, syncedAt: FieldValue.serverTimestamp() });
    }
    return recipe.exists ? "written" : "trashed";
  });
}

/** Thrown after every seat was tried, so the caller's trigger runs again. */
export class SeatsLeftError extends Error {
  constructor(readonly left: number) {
    super(`${left} invited people still hold a recipe that is gone`);
    this.name = "SeatsLeftError";
  }
}

/** An event's time; now when it cannot be read. */
export function eventMillis(time: string): number {
  const ms = Date.parse(time);
  return Number.isFinite(ms) ? ms : Date.now();
}

export function logSeatFailure(recipeId: string, err: unknown): void {
  logger.error("[recipe-invitations] seat not ended", {
    recipeId,
    errCode: (err as { code?: unknown } | null)?.code ?? null,
    errName: err instanceof Error ? err.name : typeof err,
  });
}

/**
 * Ends every seat on a recipe that is neither in the recipe list nor in the
 * trash. Safe to call from every trigger that sees a deletion, in any order
 * and more than once: `endSeat` checks that the recipe is gone each time.
 * [last] is what the deletion event carried.
 */
export async function endSeatsOfDeletedRecipe(
  db: Firestore,
  ownerId: string,
  recipeId: string,
  last: LastVersion | null,
  deps: EndSeatDeps = defaultEndSeatDeps,
): Promise<number> {
  const refs = invitationRefs(db, ownerId, recipeId);
  const [members, recipe, trash] = await db.getAll(refs.members, refs.recipe, refs.trash);
  if (recipe.exists || trash.exists) return 0;

  let ended = 0;
  let failed = 0;
  for (const userId of seatedIds(members)) {
    try {
      const result = await endSeat(db, { ownerId, recipeId, userId }, "recipe_deleted", deps, last);
      if (result.ended) ended++;
    } catch (err) {
      failed++;
      logSeatFailure(recipeId, err);
    }
  }
  if (failed > 0) throw new SeatsLeftError(failed);

  // Also with no member document: an invitation by name makes none.
  await deletePendingInvitations(db, { ownerId, recipeId });
  if (!members.exists) return 0;
  await db.runTransaction(async (tx) => {
    const [now, live, trashed] = await tx.getAll(refs.members, refs.recipe, refs.trash);
    if (now.exists && !live.exists && !trashed.exists && seatedIds(now).length === 0) {
      tx.delete(refs.members);
    }
  });
  return ended;
}

export interface PendingFilter {
  ownerId: string;
  recipeId?: string;
  userId?: string;
  groupId?: string;
  /** Only invitations to a person picked by name. */
  namedOnly?: boolean;
  /** One has blocked the other: a group's row leaves a [blockedTrace]. */
  blocked?: boolean;
}

/**
 * Deletes unanswered invitations. A declined one stays: it is the 30-day
 * memory of the no. Each row is read again before it goes, since the person
 * may be answering it.
 */
export async function deletePendingInvitations(
  db: Firestore,
  filter: PendingFilter,
): Promise<number> {
  let query = db
    .collection(Collections.socialRequests)
    .where("recipeOwnerId", "==", filter.ownerId)
    .where("status", "==", "pending");
  if (filter.recipeId !== undefined) query = query.where("recipeId", "==", filter.recipeId);
  if (filter.userId !== undefined) query = query.where("toUserId", "==", filter.userId);
  if (filter.groupId !== undefined) query = query.where("viaGroupId", "==", filter.groupId);
  const rows = (await query.get()).docs.filter(
    (d) =>
      d.get("type") === RECIPE_INVITATION &&
      !(filter.namedOnly === true && typeof d.get("viaGroupId") === "string"),
  );
  let deleted = 0;
  for (const row of rows) {
    const gone = await db.runTransaction(async (tx) => {
      const now = await tx.get(row.ref);
      if (now.get("status") !== "pending") return false;
      // A new round of the same invitation shares the id.
      const sentAt = now.get("sentAt");
      const seen = row.get("sentAt");
      if (sentAt instanceof Timestamp && seen instanceof Timestamp && !sentAt.isEqual(seen)) {
        return false;
      }
      if (filter.blocked === true && typeof now.get("viaGroupId") === "string") {
        tx.set(row.ref, blockedTrace(now.data() as Data));
      } else {
        tx.delete(row.ref);
      }
      return true;
    });
    if (gone) deleted++;
  }
  return deleted;
}

/** The recipe trigger's step: brings the copies into step, or says the recipe is gone. */
export async function syncInvitedStep(
  db: Firestore,
  ownerId: string,
  recipeId: string,
): Promise<InvitedSyncAction> {
  const action = await syncInvitedCopies(db, ownerId, recipeId);
  if (action !== "none") {
    logger.info("invited_recipe.sync", { event: "invited_recipe.sync", recipeId, action });
  }
  return action;
}
