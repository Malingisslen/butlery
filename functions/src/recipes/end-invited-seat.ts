/**
 * The one place an accepted recipe invitation ends.
 *
 * Whatever the cause, the reading copy and the seat go in one transaction. For
 * some causes the person keeps the recipe: it becomes an ordinary private
 * recipe of their own in that same transaction, so there is never a moment
 * with neither or with both.
 *
 * Every run decides on what is true when its transaction reads, not on the
 * event that started it. A late or repeated delivery finds no seat, a newer
 * seat, or a cause that no longer holds, and changes nothing.
 */

import {
  DocumentSnapshot,
  FieldPath,
  FieldValue,
  Firestore,
  Timestamp,
} from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import { OPEN_REPORT_STATUSES, REPORTS } from "../moderation/report-status";
import { InboxRow, stageInboxRow } from "../notifications/recipient-inbox";
import { Collections } from "../shared/collections";
import { erasureUnderway } from "../social/hold-shares-on-block";
import { accountExists } from "../social/sync-block-mirror";
import {
  InvitationNoticeKind,
  NoticePush,
  buildInvitationNotice,
  noticeLocale,
  ownerDisplayName,
  pushInvitationNotice,
} from "./invitation-notices";
import {
  Data,
  buildConvertedRecipe,
  buildInvitedCore,
  isData,
  photoLinks,
  readMine,
} from "./invited-recipe-copy";
import { InvitedPhotoStore, storageInvitedPhotos } from "./invited-photos";
import {
  Seat,
  blockRef,
  convertedRecipeId,
  copyRef,
  friendRef,
  hasOpenGroupInvite,
  invitationId,
  invitationRefs,
  readSeat,
  seatedIds,
} from "./recipe-invitation-store";

export type EndCause =
  | "withdrawn"
  | "unfriended"
  | "recipe_deleted"
  | "blocked"
  | "left"
  | "owner_erased"
  | "invited_erased";

/** The causes after which the person keeps the recipe as their own. */
const KEEPS_A_COPY: ReadonlySet<EndCause> = new Set(["withdrawn", "unfriended", "recipe_deleted"]);

export interface EndSeatDeps {
  photos: InvitedPhotoStore;
  accountExists: (uid: string) => Promise<boolean>;
  push: NoticePush;
}

export const defaultEndSeatDeps: EndSeatDeps = {
  photos: storageInvitedPhotos,
  accountExists,
  push: pushInvitationNotice,
};

/** The recipe as the event that deleted it carried it, and when that was. */
export interface LastVersion {
  doc: Data;
  deletedAtMs: number;
}

export interface SeatRef {
  ownerId: string;
  recipeId: string;
  userId: string;
}

export interface EndSeatResult {
  ended: boolean;
  /** The recipe the person kept, when they kept one. */
  convertedTo: string | null;
}

const NOTHING: EndSeatResult = { ended: false, convertedTo: null };

/** Rounds of photo copying when the recipe changes while it is being kept. */
const MAX_PHOTO_ROUNDS = 3;
const COPY_ATTEMPTS = 2;

/** A photo file this run made. */
interface MadePhoto {
  url: string;
  path: string;
}

/** The recipe got a photo between the copying and the transaction. */
class PhotosChangedError extends Error {
  constructor() {
    super("the recipe's photos changed");
    this.name = "PhotosChangedError";
  }
}

/**
 * Whether a report stands against the recipe, or was closed by removing it.
 * The close takes `moderatorAction` off the report, so the answer is then in
 * `moderation_decisions`. Nobody gets a private copy of either: it would lie
 * outside the takedown.
 */
export async function recipeIsModerated(
  db: Firestore,
  ownerId: string,
  recipeId: string,
): Promise<boolean> {
  const reports = await db
    .collection(REPORTS)
    .where("contentType", "==", "recipe")
    .where("contentId", "==", recipeId)
    .where("contentOwnerId", "==", ownerId)
    .get();
  if (reports.empty) return false;
  const open: readonly unknown[] = OPEN_REPORT_STATUSES;
  if (
    reports.docs.some(
      (r) => open.includes(r.get("status")) || r.get("moderatorAction") === "content_removed",
    )
  ) {
    return true;
  }
  const decisions = await db.getAll(
    ...reports.docs.map((r) => db.collection("moderation_decisions").doc(r.id)),
  );
  return decisions.some((d) => d.get("decision") === "content_removed");
}

/**
 * The newest version there is: the recipe, else its trash copy, else what the
 * deletion carried, else the reading copy. The reading copy may lack the last
 * edit before the delete. One synced after the deletion is of a recipe that
 * was restored in between, and wins over it.
 */
function newestCore(
  ownerId: string,
  recipe: DocumentSnapshot,
  trash: DocumentSnapshot,
  copy: DocumentSnapshot,
  last: LastVersion | null,
): Data | null {
  if (recipe.exists) return buildInvitedCore(ownerId, recipe.data() as Data);
  const payload = trash.exists ? trash.get("payload") : null;
  if (isData(payload)) return buildInvitedCore(ownerId, payload);
  const syncedAt: unknown = copy.exists ? copy.get("syncedAt") : null;
  if (last && !(syncedAt instanceof Timestamp && syncedAt.toMillis() > last.deletedAtMs)) {
    return buildInvitedCore(ownerId, last.doc);
  }
  const core = copy.exists ? copy.get("core") : null;
  return isData(core) ? core : null;
}

interface Ending {
  db: Firestore;
  ref: SeatRef;
  cause: EndCause;
  since: Timestamp;
  newRecipeId: string;
  /** Neither moderated nor missing an account, and the cause keeps a copy. */
  mayKeep: boolean;
  moderated: boolean;
  ownerName: string;
  locale: "sv" | "en";
  photos: Map<string, string | null>;
  last: LastVersion | null;
  lastRound: boolean;
}

interface Outcome {
  result: EndSeatResult;
  notice: InboxRow | null;
}

export async function endSeat(
  db: Firestore,
  ref: SeatRef,
  cause: EndCause,
  deps: EndSeatDeps = defaultEndSeatDeps,
  last: LastVersion | null = null,
): Promise<EndSeatResult> {
  const { ownerId, recipeId, userId } = ref;
  const refs = invitationRefs(db, ownerId, recipeId);
  const seat = readSeat(await refs.members.get(), userId);
  if (!seat) return NOTHING;

  // Auth rather than the user document: an account removed directly in Auth
  // keeps its document, and a recipe made for it would never be erased.
  let mayKeep = false;
  let moderated = false;
  if (KEEPS_A_COPY.has(cause)) {
    moderated = await recipeIsModerated(db, ownerId, recipeId);
    const there = await Promise.all([deps.accountExists(ownerId), deps.accountExists(userId)]);
    mayKeep = !moderated && there.every(Boolean);
  }

  const newRecipeId = convertedRecipeId(ownerId, recipeId, userId, seat.since);
  const [ownerName, locale] = await Promise.all([ownerDisplayName(db, ownerId), noticeLocale(userId)]);
  const photos = new Map<string, string | null>();
  const made: MadePhoto[] = [];
  const ending: Omit<Ending, "lastRound"> = {
    db, ref, cause, since: seat.since, newRecipeId, mayKeep, moderated, ownerName, locale, photos, last,
  };

  let outcome: Outcome;
  try {
    outcome = await endWithPhotos(ending, deps.photos, made);
  } catch (err) {
    await dropUnusedPhotos(db, userId, newRecipeId, made, deps.photos);
    throw err;
  }
  await dropUnusedPhotos(db, userId, newRecipeId, made, deps.photos);
  if (outcome.result.ended) {
    logger.info("[recipe-invitations] seat ended", {
      recipeId,
      cause,
      kept: outcome.result.convertedTo !== null,
    });
  }
  if (outcome.notice) await deps.push(outcome.notice);
  return outcome.result;
}

/** Copies the photos first, and again when the recipe got a new one meanwhile. */
async function endWithPhotos(
  ending: Omit<Ending, "lastRound">,
  store: InvitedPhotoStore,
  made: MadePhoto[],
): Promise<Outcome> {
  const { db, ref } = ending;
  const refs = invitationRefs(db, ref.ownerId, ref.recipeId);
  for (let round = 1; ; round++) {
    if (ending.mayKeep) {
      const [recipe, trash, copy] = await db.getAll(
        refs.recipe, refs.trash, copyRef(db, ref.userId, ref.ownerId, ref.recipeId),
      );
      const core = newestCore(ref.ownerId, recipe, trash, copy, ending.last);
      await copyPhotos(core ? photoLinks(core) : [], ending, store, made);
    }
    try {
      return await finishSeat({ ...ending, lastRound: round >= MAX_PHOTO_ROUNDS });
    } catch (err) {
      if (!(err instanceof PhotosChangedError)) throw err;
    }
  }
}

async function finishSeat(ending: Ending): Promise<Outcome> {
  const { db, cause, newRecipeId, photos } = ending;
  const { ownerId, recipeId, userId } = ending.ref;
  const refs = invitationRefs(db, ownerId, recipeId);
  const copyDoc = copyRef(db, userId, ownerId, recipeId);
  const newRecipe = db
    .collection(Collections.users).doc(userId)
    .collection(Collections.recipes).doc(newRecipeId);

  return db.runTransaction(async (tx) => {
    const [
      members, copy, recipe, trash, blockedByUser, blockedByOwner,
      ownerMarker, userMarker, ownerSide, userSide, existing,
    ] = await tx.getAll(
      refs.members, copyDoc, refs.recipe, refs.trash,
      blockRef(db, userId, ownerId), blockRef(db, ownerId, userId),
      db.collection(Collections.erasuresInProgress).doc(ownerId),
      db.collection(Collections.erasuresInProgress).doc(userId),
      friendRef(db, ownerId, userId), friendRef(db, userId, ownerId),
      newRecipe,
    );
    const seat = readSeat(members, userId);
    const blocked = blockedByUser.exists || blockedByOwner.exists;
    if (
      !seat ||
      seat.since.toMillis() !== ending.since.toMillis() ||
      !causeHolds(cause, seat, {
        friends: ownerSide.exists && userSide.exists,
        blocked,
        recipeThere: recipe.exists || trash.exists,
      })
    ) {
      return { result: NOTHING, notice: null };
    }

    const ownerErased = cause === "owner_erased" || erasureUnderway(ownerMarker);
    const userErased = cause === "invited_erased" || erasureUnderway(userMarker);
    const core = newestCore(ownerId, recipe, trash, copy, ending.last);
    const kept =
      ending.mayKeep && !blocked && !ownerErased && !userErased ? core : null;
    if (kept && !ending.lastRound && photoLinks(kept).some((u) => !photos.has(u))) {
      throw new PhotosChangedError();
    }

    const suggestions = await tx.get(
      db.collection("recipe_suggestions")
        .where("suggesterId", "==", userId)
        .where("ownerId", "==", ownerId)
        .where("recipeId", "==", recipeId)
        .where("status", "==", "pending"),
    );

    const now = Timestamp.now();
    if (kept && !existing.exists) {
      tx.create(newRecipe, buildConvertedRecipe({
        newRecipeId,
        userId,
        ownerId,
        core: kept,
        mine: readMine(copy.get("mine")),
        photos,
        sourceRecipeId: recipeId,
        now,
      }));
    }

    tx.delete(copyDoc);
    const left = seatedIds(members).filter((id) => id !== userId);
    if (left.length === 0 && !hasOpenGroupInvite(members, now.toMillis())) {
      tx.delete(refs.members);
    } else {
      tx.update(
        refs.members,
        "memberIds", FieldValue.arrayRemove(userId),
        new FieldPath("seats", userId), FieldValue.delete(),
      );
    }
    tx.delete(
      db.collection(Collections.socialRequests).doc(invitationId(ownerId, recipeId, userId)),
    );
    // Someone also on the recipe's own member list may still suggest.
    if (!isMember(recipe, userId)) {
      for (const s of suggestions.docs) {
        tx.update(s.ref, { status: "dismissed", decidedAt: FieldValue.serverTimestamp() });
      }
    }

    const kind = noticeKind(cause, {
      kept: kept !== null, blocked, userErased, moderated: ending.moderated,
    });
    const notice = kind === null ? null : buildInvitationNotice({
      kind,
      userId,
      senderId: ownerErased ? null : ownerId,
      senderName: ending.ownerName,
      recipeTitle: typeof core?.title === "string" ? core.title : "",
      targetId: kept ? newRecipeId : "",
      locale: ending.locale,
      eventKey: newRecipeId,
    });
    if (notice) stageInboxRow(db, tx, notice, now.toDate());
    return { result: { ended: true, convertedTo: kept ? newRecipeId : null }, notice };
  });
}

function causeHolds(
  cause: EndCause,
  seat: Seat,
  state: { friends: boolean; blocked: boolean; recipeThere: boolean },
): boolean {
  switch (cause) {
    case "unfriended":
      return seat.viaGroupId === null && !state.friends;
    case "recipe_deleted":
      return !state.recipeThere;
    case "blocked":
      return state.blocked;
    default:
      return true;
  }
}

function noticeKind(
  cause: EndCause,
  s: { kept: boolean; blocked: boolean; userErased: boolean; moderated: boolean },
): InvitationNoticeKind | null {
  // A notice after a block would tell the person they were blocked.
  if (s.blocked || s.userErased || cause === "left") return null;
  if (s.kept) return cause === "withdrawn" ? "withdrawn" : "ended";
  // A moderator's removal is told to the owner, not to those who read it.
  if (cause === "recipe_deleted" && s.moderated) return null;
  return "gone";
}

function isMember(recipe: DocumentSnapshot, userId: string): boolean {
  const social = recipe.exists ? recipe.get("socialData") : null;
  const members = isData(social) ? social.memberPermissions : null;
  return isData(members) && Object.prototype.hasOwnProperty.call(members, userId);
}

async function copyPhotos(
  links: string[],
  ending: Omit<Ending, "lastRound">,
  store: InvitedPhotoStore,
  made: MadePhoto[],
): Promise<void> {
  const { ref, photos } = ending;
  await Promise.all(
    links.filter((link) => !photos.has(link)).map(async (link) => {
      for (let attempt = 1; ; attempt++) {
        try {
          const { url, path } = await store.copy(ref.ownerId, ref.userId, link);
          photos.set(link, url);
          if (url !== null && path !== null) made.push({ url, path });
          return;
        } catch (err) {
          if (attempt < COPY_ATTEMPTS) continue;
          // A photo that cannot be copied must not cost the person the recipe.
          // It is left out: the owner's link carries the owner's uid.
          logger.warn("[recipe-invitations] photo not copied; left out", {
            recipeId: ref.recipeId,
            errCode: (err as { code?: unknown } | null)?.code ?? null,
          });
          photos.set(link, null);
          return;
        }
      }
    }),
  );
}

/**
 * Deletes the files this run made that the kept recipe does not show. The
 * recipe is read back rather than trusted: another run may have made it, with
 * photos of its own. Never throws; an unused file is not worth failing for.
 */
async function dropUnusedPhotos(
  db: Firestore,
  userId: string,
  newRecipeId: string,
  made: MadePhoto[],
  store: InvitedPhotoStore,
): Promise<void> {
  if (made.length === 0) return;
  try {
    const recipe = await db
      .collection(Collections.users).doc(userId)
      .collection(Collections.recipes).doc(newRecipeId)
      .get();
    const core: unknown = recipe.exists ? recipe.get("core") : null;
    const shown = new Set(isData(core) ? photoLinks(core) : []);
    const unused = made.filter((m) => !shown.has(m.url)).map((m) => m.path);
    if (unused.length > 0) await store.remove(unused);
  } catch (err) {
    logger.error("[recipe-invitations] unused photo copies not checked", {
      errCode: (err as { code?: unknown } | null)?.code ?? null,
    });
  }
}
