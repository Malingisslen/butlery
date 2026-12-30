/**
 * Keeps `users/{uid}/public_recipes/{recipeId}` in step with the owner's
 * choice "Visa på min profil" (kärnflöde steg 10E).
 *
 * Firestore triggers are delivered at least once and in no fixed order, so the
 * event's snapshots only decide whether there is work to do. The decision
 * itself is taken on the documents as they are now, read in one transaction:
 * a late "publish" event after an unpublish finds the recipe unpublished and
 * removes the copy instead of bringing it back, and a duplicate delivery finds
 * the copy already in the state it wants and moves the counter by nothing.
 */

import { DocumentData, DocumentReference, DocumentSnapshot, FieldValue, Firestore, Timestamp, getFirestore } from "firebase-admin/firestore";
import { getAuth } from "firebase-admin/auth";
import { getStorage } from "firebase-admin/storage";
import { onDocumentWritten } from "firebase-functions/v2/firestore";
import { logger } from "firebase-functions/logger";
import { Collections } from "../shared/collections";
import { ACCOUNT_MATURITY_MS } from "../shared/caller-eligibility";
import { logCascadeAbandoned } from "../shared/cascade-abandoned";
import { isCascadeEventExpired } from "../shared/with-timeout";
import { cleanupDeletedRecipe } from "../cleanup/cleanup-recipe-storage";
import { deleteRemovedPhotos, RemovedPhotosDeps } from "../cleanup/removed-photos";
import { erasureUnderway } from "../social/hold-shares-on-block";
import { markHouseholdIndexDirty, MarkResult } from "../family/household-recipe-index-store";
import {
  PublicImageStore,
  parseDownloadUrl,
  publicImagePath,
  storageImageStore,
} from "./public-recipe-images";
import { endsRecipeLink, removeEndedLink } from "./recipe-link-store";
import { memberCopyChanged } from "./member-recipe-copy";
import { syncMemberCopy } from "./sync-member-recipe";
import { invitedContentChanged } from "./invited-recipe-copy";
import {
  PublishedRecipe,
  publishedEntry,
  publishedEventId,
  publishedFeedOn,
  publishedRecipes,
  publishedRow,
  sharesPublished,
  withEntry,
} from "./published-activity";
import {
  SavedFrom,
  countSaves,
  recountSaves,
  savesRef,
  savesToRecount,
  writeSaves,
} from "./public-recipe-saves";
import {
  InvitedSyncAction,
  endSeatsOfDeletedRecipe,
  eventMillis,
  syncInvitedStep,
} from "./sync-invited-recipes";
import {
  MAX_PUBLIC_RECIPES_PER_USER,
  PUBLIC_RECIPES,
  buildPublicCopy,
  copyInputsChanged,
  isSharedWithOthers,
  wantsProfile,
} from "./public-recipe-copy";

type Data = DocumentData;

/** What the owner's account allows, read once per event outside the transaction. */
export interface OwnerStanding {
  ageCompliant: boolean;
  guest: boolean;
  emailVerified: boolean;
}

export type SyncAction = "written" | "deleted" | "unchanged";

/** Why a recipe that asks for the profile is not shown there. Logged, never stored. */
export type Refusal =
  | "not-requested"
  | "recipe-gone"
  | "shared"
  | "age"
  | "guest"
  | "minor"
  | "not-matured"
  | "erasure"
  | "account-gone"
  | "profile-gone"
  | "limit";

export interface SyncResult {
  action: SyncAction;
  refusal?: Refusal;
}

export async function readOwnerStanding(uid: string): Promise<OwnerStanding | null> {
  try {
    const user = await getAuth().getUser(uid);
    return {
      ageCompliant: user.customClaims?.ageCompliant === true,
      guest: user.providerData.length === 0 && !user.email,
      emailVerified: user.emailVerified === true,
    };
  } catch (err) {
    const code = (err as { code?: string })?.code;
    if (code === "auth/user-not-found" || code === "auth/invalid-uid") return null;
    throw err;
  }
}

function matured(userDoc: DocumentSnapshot, standing: OwnerStanding, nowMs: number) {
  if (standing.emailVerified) return true;
  const createdAt = userDoc.get("createdAt");
  return (
    createdAt instanceof Timestamp &&
    nowMs - createdAt.toMillis() >= ACCOUNT_MATURITY_MS
  );
}

/**
 * Thrown when the recipe changed between preparing the photos and the
 * transaction. The trigger runs with retry:true, so the redelivery prepares
 * from the recipe as it is then instead of writing a copy without its photos.
 */
export class StalePhotosError extends Error {
  constructor() {
    super("recipe photos changed while the public copies were made");
    this.name = "StalePhotosError";
  }
}

/**
 * Thrown when a public photo the copy no longer shows was too young to prune.
 * The redelivery prunes it once it is old enough, so unpublishing right after
 * publishing still stops its link working.
 */
export class PublicPhotosPendingError extends Error {
  constructor() {
    super("public photos left to prune");
    this.name = "PublicPhotosPendingError";
  }
}

function refusalFor(
  data: Data | null,
  standing: OwnerStanding | null,
  userDoc: DocumentSnapshot,
  profile: DocumentSnapshot,
  marker: DocumentSnapshot,
  nowMs: number,
): Refusal | undefined {
  if (!data) return "recipe-gone";
  if (!wantsProfile(data)) return "not-requested";
  if (erasureUnderway(marker, nowMs)) return "erasure";
  if (!userDoc.exists || standing === null) return "account-gone";
  // Without the profile the counter cannot move, so the cap would not hold.
  if (!profile.exists) return "profile-gone";
  if (standing.guest) return "guest";
  if (!standing.ageCompliant) return "age";
  if (userDoc.get("isMinor") === true) return "minor";
  if (!matured(userDoc, standing, nowMs)) return "not-matured";
  if (isSharedWithOthers(data)) return "shared";
  return undefined;
}

function entryChanged(before: PublishedRecipe, after: PublishedRecipe): boolean {
  return before.title !== after.title || before.imageUrl !== after.imageUrl;
}

/** The owner's photos the copy of [data] would show. */
function photoSources(uid: string, recipeId: string, data: Data): string[] {
  const draft = buildPublicCopy(uid, recipeId, data);
  return [
    ...new Set(
      [...(draft.imageUrls as string[]), draft.thumbnailUrl].filter(
        (u): u is string => typeof u === "string",
      ),
    ),
  ];
}

/**
 * A public photo younger than this is never pruned: it may belong to a
 * delivery whose transaction has not committed yet, and that delivery's own
 * prune decides it. The margin covers clock skew between Storage and here.
 */
const PRUNE_GRACE_MS = 10_000;

/**
 * The transaction behind the trigger. [standing] is null when the Auth account
 * no longer exists, which refuses like an erased account.
 */
export async function reconcilePublicRecipe(
  db: Firestore,
  uid: string,
  recipeId: string,
  standing: OwnerStanding | null,
  images: PublicImageStore = storageImageStore,
  nowMs: number = Date.now(),
): Promise<SyncResult> {
  const userRef = db.collection(Collections.users).doc(uid);
  const recipeRef = userRef.collection(Collections.recipes).doc(recipeId);
  const copyRef = userRef.collection(PUBLIC_RECIPES).doc(recipeId);
  const profileRef = db.collection(Collections.publicProfiles).doc(uid);
  const markerRef = db.collection(Collections.erasuresInProgress).doc(uid);
  const statsRef = savesRef(db, uid);
  const rowRef = (publishedAt: Timestamp) =>
    db.collection(Collections.activityEvents).doc(publishedEventId(uid, publishedAt));

  // Storage cannot join a Firestore transaction, so the public photos are
  // made first, from the recipe as read now, and only when nothing already
  // refuses it. The transaction re-reads the recipe and refuses to write if it
  // names a photo that was not prepared here (StalePhotosError).
  const prepared = new Map<string, string | null>();
  const [before, userBefore, profileBefore, markerBefore] = await Promise.all([
    recipeRef.get(),
    userRef.get(),
    profileRef.get(),
    markerRef.get(),
  ]);
  const beforeData = before.exists ? (before.data() as Data) : null;
  if (!refusalFor(beforeData, standing, userBefore, profileBefore, markerBefore, nowMs)) {
    for (const url of photoSources(uid, recipeId, beforeData as Data)) {
      prepared.set(url, await images.ensure(uid, recipeId, url));
    }
  }

  const result = await db.runTransaction(async (tx): Promise<SyncResult> => {
    const [recipe, copy, userDoc, profile, marker] = await Promise.all([
      tx.get(recipeRef),
      tx.get(copyRef),
      tx.get(userRef),
      tx.get(profileRef),
      tx.get(markerRef),
    ]);
    const data = recipe.exists ? (recipe.data() as Data) : null;

    let refusal = refusalFor(data, standing, userDoc, profile, marker, nowMs);
    if (
      !refusal &&
      !copy.exists &&
      (profile.get("publicRecipeCount") ?? 0) >= MAX_PUBLIC_RECIPES_PER_USER
    ) {
      refusal = "limit";
    }

    // Missing on a copy from before BUT-2525, which has no feed row.
    const storedAt = copy.get("publishedAt");
    const publishedAt = storedAt instanceof Timestamp ? storedAt : null;

    if (refusal) {
      const row = publishedAt ? await tx.get(rowRef(publishedAt)) : null;
      const stats = copy.exists ? await tx.get(statsRef) : null;
      // Co-owners never agreed to publish, and unsharing later must not put
      // the recipe back on the profile without the owner choosing it again.
      if (
        data !== null &&
        wantsProfile(data) &&
        isSharedWithOthers(data) &&
        refusal !== "erasure" &&
        refusal !== "account-gone"
      ) {
        tx.update(recipeRef, {
          "core.showOnProfile": false,
          "core.showOnProfileChangedAt": FieldValue.serverTimestamp(),
        });
      }
      if (!copy.exists) return { action: "unchanged", refusal };
      tx.delete(copyRef);
      if (stats) writeSaves(tx, stats, recipeId, 0);
      const listed = row ? publishedRecipes(row, uid) : null;
      if (row && listed) {
        const left = listed.filter((r) => r.id !== recipeId);
        if (left.length === 0) {
          tx.delete(row.ref);
        } else if (left.length < listed.length) {
          tx.set(row.ref, publishedRow(uid, row.get("actorDisplayName"), left));
        }
      }
      // update() never creates: an erasure that already removed the profile
      // must not get it back from a late event.
      if (profile.exists) {
        const current = profile.get("publicRecipeCount");
        if (typeof current === "number" && current > 0) {
          tx.update(profileRef, {
            publicRecipeCount: FieldValue.increment(-1),
          });
        }
      }
      return { action: "deleted", refusal };
    }

    if (photoSources(uid, recipeId, data as Data).some((u) => !prepared.has(u))) {
      throw new StalePhotosError();
    }
    const built = buildPublicCopy(uid, recipeId, data as Data);
    const imageUrls = (built.imageUrls as string[])
      .map((u) => prepared.get(u))
      .filter((u): u is string => typeof u === "string");
    const thumbnailUrl =
      typeof built.thumbnailUrl === "string" ? prepared.get(built.thumbnailUrl) ?? null : null;
    const shownAt = copy.exists ? publishedAt : Timestamp.fromMillis(nowMs);
    const shown = { ...built, imageUrls, thumbnailUrl };
    const entry = shownAt ? publishedEntry(shown, shownAt) : null;

    let row: { ref: DocumentReference; recipes: PublishedRecipe[] } | null = null;
    let saves: { stats: DocumentSnapshot; count: number } | null = null;
    if (!copy.exists) {
      const [stats, count, config] = await Promise.all([
        tx.get(statsRef),
        countSaves(tx, db, uid, recipeId),
        tx.get(db.doc("system/config")),
      ]);
      saves = { stats, count };
      if (entry && publishedFeedOn(config) && sharesPublished(profile)) {
        const today = await tx.get(rowRef(entry.publishedAt));
        row = { ref: today.ref, recipes: withEntry(publishedRecipes(today, uid) ?? [], entry) };
      }
    } else if (entry && entryChanged(publishedEntry(copy.data() as Data, entry.publishedAt), entry)) {
      const stored = await tx.get(rowRef(entry.publishedAt));
      const listed = publishedRecipes(stored, uid);
      // The owner may have removed the row, or shown the recipe with the
      // choice turned off: a changed title does not bring it into the feed.
      if (listed?.some((r) => r.id === recipeId)) {
        row = { ref: stored.ref, recipes: withEntry(listed, entry) };
      }
    }

    tx.set(copyRef, {
      ...shown,
      ...(shownAt ? { publishedAt: shownAt } : {}),
      syncedAt: FieldValue.serverTimestamp(),
    });
    if (row) tx.set(row.ref, publishedRow(uid, profile.get("displayName"), row.recipes));
    if (saves) writeSaves(tx, saves.stats, recipeId, saves.count);
    if (!copy.exists) {
      tx.update(profileRef, {
        publicRecipeCount: FieldValue.increment(1),
      });
    }
    return { action: "written" };
  });

  await prunePublicPhotos(db, uid, recipeId, images);
  return result;
}

/**
 * Deletes the public photos the copy does not show any more. The keep set is
 * read fresh rather than taken from this delivery's transaction, so an older
 * delivery that prunes last cannot delete the photos a newer one wrote.
 */
async function prunePublicPhotos(
  db: Firestore,
  uid: string,
  recipeId: string,
  images: PublicImageStore,
): Promise<void> {
  // Storage's clock, not the injected test clock, stamps the objects.
  const readAtMs = Date.now();
  const userRef = db.collection(Collections.users).doc(uid);
  const [recipe, copy] = await Promise.all([
    userRef.collection(Collections.recipes).doc(recipeId).get(),
    userRef.collection(PUBLIC_RECIPES).doc(recipeId).get(),
  ]);
  const keep = new Set<string>();
  if (copy.exists && recipe.exists && wantsProfile(recipe.data())) {
    for (const url of photoSources(uid, recipeId, recipe.data() as Data)) {
      const source = parseDownloadUrl(url);
      if (source) keep.add(publicImagePath(uid, recipeId, source.path));
    }
  }
  const pending = await images.prune(uid, recipeId, keep, readAtMs - PRUNE_GRACE_MS);
  if (pending > 0) throw new PublicPhotosPendingError();
}

/** The steps a recipe write runs; injectable for tests. */
export interface RecipeWriteSteps {
  /** Hushållet del 3b: marks the recipe for its owner's shared index. */
  markHouseholdIndex: (uid: string, recipeId: string, before: Data | null, after: Data | null) => Promise<MarkResult>;
  /** BUT-2640: deletes the photos the write names as removed. */
  deleteRemovedPhotos: (uid: string, recipeId: string, after: Data | null) => Promise<unknown>;
  syncPublicCopy: (uid: string, recipeId: string) => Promise<void>;
  /** BUT-2651: the copy the people the recipe is shared with read. */
  syncMemberCopy: (uid: string, recipeId: string) => Promise<void>;
  /** The copies the people invited to the recipe read; "gone" when it is deleted for good. */
  syncInvitedCopies: (uid: string, recipeId: string) => Promise<InvitedSyncAction>;
  /** Ends the invitations of a recipe that is gone, each person keeping a copy of [last]. */
  endInvitedSeats: (uid: string, recipeId: string, last: Data) => Promise<unknown>;
  /** BUT-681: removes the open link of a recipe that is gone or now shared. */
  endLink: (uid: string, recipeId: string) => Promise<unknown>;
  /** BUT-2525: counts who has saved a public recipe, when a saved copy comes or goes. */
  recountSaves: (from: SavedFrom) => Promise<void>;
}

/** Thrown last, so the trigger's retry counts the saves again. */
export class SaveCountFailedError extends Error {
  constructor() {
    super("public recipe save count failed");
    this.name = "SaveCountFailedError";
  }
}

/** Thrown last, so the trigger's retry brings the invited copies into step. */
export class InvitedCopiesFailedError extends Error {
  constructor() {
    super("invited recipe copies failed");
    this.name = "InvitedCopiesFailedError";
  }
}

/** Thrown last, so the trigger's retry removes the open link. */
export class RecipeLinkFailedError extends Error {
  constructor() {
    super("open recipe link not removed");
    this.name = "RecipeLinkFailedError";
  }
}

/** Thrown last, so the trigger's retry brings the members' copy into step. */
export class MemberCopyFailedError extends Error {
  constructor() {
    super("members' recipe copy failed");
    this.name = "MemberCopyFailedError";
  }
}

/** Thrown after the public step so the trigger's retry marks the recipe again. */
export class HouseholdIndexMarkFailedError extends Error {
  constructor() {
    super("household index mark failed");
    this.name = "HouseholdIndexMarkFailedError";
  }
}

/**
 * The trigger's body. The household index step comes before the returns
 * below, so a private recipe reaches its owner's shared index. A failed mark
 * does not stop the public-copy sync; it is thrown afterwards, and every
 * step is safe to run again on redelivery. The members' copy is the same: it
 * is brought into step before the public one, whose own error is a retry too. The removed photos come last and
 * are handled also when the sync throws; a failed photo delete is logged and
 * waits for the recipe's next write (`removed-photos`).
 */
export async function handleRecipeWritten(
  steps: RecipeWriteSteps,
  uid: string,
  recipeId: string,
  before: Data | null,
  after: Data | null,
): Promise<void> {
  let mark: MarkResult;
  try {
    mark = await steps.markHouseholdIndex(uid, recipeId, before, after);
  } catch {
    mark = "failed";
  }
  let linkFailed = false;
  if (endsRecipeLink(before, after)) {
    try {
      await steps.endLink(uid, recipeId);
    } catch (err) {
      linkFailed = true;
      logger.error("recipe_link.end_failed", {
        recipeId,
        errCode: (err as { code?: unknown } | null)?.code ?? null,
        errName: err instanceof Error ? err.name : typeof err,
      });
    }
  }
  let memberCopyFailed = false;
  if (memberCopyChanged(uid, before, after)) {
    try {
      await steps.syncMemberCopy(uid, recipeId);
    } catch {
      memberCopyFailed = true;
    }
  }
  let invited: InvitedSyncAction | "failed" = "none";
  if (invitedContentChanged(uid, before, after)) {
    try {
      invited = await steps.syncInvitedCopies(uid, recipeId);
    } catch (err) {
      logInvitedFailure(recipeId, err);
      invited = "failed";
    }
  }
  try {
    await syncPublicStep(steps, uid, recipeId, before, after);
  } finally {
    await removedPhotosStep(steps, uid, recipeId, after);
  }
  // After the public step: fifty people keeping a recipe with photos takes a
  // while, and taking the recipe off the profile must not wait for it.
  // Only the delete itself: a late run for an earlier edit would leave them
  // that edit's version.
  if (invited === "gone" && before && !after) {
    try {
      await steps.endInvitedSeats(uid, recipeId, before);
    } catch (err) {
      logInvitedFailure(recipeId, err);
      invited = "failed";
    }
  }
  const savesCounted = await recountSavesStep(steps, uid, recipeId, before, after);
  if (linkFailed) throw new RecipeLinkFailedError();
  if (invited === "failed") throw new InvitedCopiesFailedError();
  if (memberCopyFailed) throw new MemberCopyFailedError();
  if (mark === "failed") throw new HouseholdIndexMarkFailedError();
  if (!savesCounted) throw new SaveCountFailedError();
}

/** False when a count failed. An ordinary recipe save has nothing to count and reads nothing. */
async function recountSavesStep(
  steps: RecipeWriteSteps,
  uid: string,
  recipeId: string,
  before: Data | null,
  after: Data | null,
): Promise<boolean> {
  let counted = true;
  for (const from of savesToRecount(uid, before, after)) {
    try {
      await steps.recountSaves(from);
    } catch (err) {
      counted = false;
      logger.error("public_recipe_saves.failed", {
        recipeId,
        errCode: (err as { code?: unknown } | null)?.code ?? null,
        errName: err instanceof Error ? err.name : typeof err,
      });
    }
  }
  return counted;
}

function logInvitedFailure(recipeId: string, err: unknown): void {
  logger.error("invited_recipe.failed", {
    recipeId,
    errCode: (err as { code?: unknown } | null)?.code ?? null,
    errName: err instanceof Error ? err.name : typeof err,
  });
}

/** Never throws, so it cannot replace an error the public sync threw. */
async function removedPhotosStep(
  steps: RecipeWriteSteps,
  uid: string,
  recipeId: string,
  after: Data | null,
): Promise<void> {
  try {
    await steps.deleteRemovedPhotos(uid, recipeId, after);
  } catch (err) {
    logger.error("removed_photos.failed", {
      recipeId,
      errName: err instanceof Error ? err.name : typeof err,
    });
  }
}

async function syncPublicStep(
  steps: RecipeWriteSteps,
  uid: string,
  recipeId: string,
  before: Data | null,
  after: Data | null,
): Promise<void> {
  // Neither side asks for the profile: a copy cannot exist that this write
  // should change, so the ordinary recipe save costs no reads.
  if (!wantsProfile(before) && !wantsProfile(after)) return;
  if (before && after && !copyInputsChanged(before, after)) return;
  await steps.syncPublicCopy(uid, recipeId);
}

/** Keep the last copy until all invitations have been settled. Both the
 * writer and the photo cleanup can request this, including on a failed write.
 * Share the result only within this delivery. A retry gets a fresh attempt.
 */
export async function handleRecipeChange(
  steps: RecipeWriteSteps,
  uid: string,
  recipeId: string,
  before: Data | null,
  after: Data | null,
  cleanup: (last: Data, finishInvitations: () => Promise<unknown>) => Promise<void>,
): Promise<void> {
  if (before === null || after !== null) {
    return handleRecipeWritten(steps, uid, recipeId, before, after);
  }
  let pending: Promise<unknown> | undefined;
  const finish = () => pending ??= steps.endInvitedSeats(uid, recipeId, before);
  try {
    await handleRecipeWritten(
      { ...steps, endInvitedSeats: finish }, uid, recipeId, before, null,
    );
  } finally {
    // Cleanup must run even when the profile copy will need another attempt.
    await cleanup(before, finish);
  }
}

export const syncPublicRecipe = onDocumentWritten(
  // retry:true: v2 event triggers drop a thrown error otherwise. The handler
  // re-reads current state, so a re-run converges on the same result.
  // Allow for both invited copies and paginated reference cleanup.
  {
    document: `${Collections.users}/{uid}/${Collections.recipes}/{recipeId}`,
    retry: true,
    timeoutSeconds: 540,
  },
  async (event) => {
    if (isCascadeEventExpired(event.time)) {
      logCascadeAbandoned("syncPublicRecipe", event.time);
      return;
    }
    const before = event.data?.before?.exists ? (event.data.before.data() as Data) : null;
    const after = event.data?.after?.exists ? (event.data.after.data() as Data) : null;
    const { uid, recipeId } = event.params;
    const deletedAtMs = eventMillis(event.time);
    await handleRecipeChange({
      markHouseholdIndex: (owner, recipe, b, a) =>
        markHouseholdIndexDirty(getFirestore(), owner, recipe, b, a),
      deleteRemovedPhotos: (owner, recipe, a) =>
        deleteRemovedPhotos(
          {
            db: getFirestore() as unknown as RemovedPhotosDeps["db"],
            bucket: getStorage().bucket(),
          },
          owner,
          recipe,
          a,
        ),
      syncPublicCopy,
      syncMemberCopy: (owner, recipe) => syncMemberCopy(getFirestore(), owner, recipe),
      syncInvitedCopies: (owner, recipe) => syncInvitedStep(getFirestore(), owner, recipe),
      endInvitedSeats: (owner, recipe, last) =>
        endSeatsOfDeletedRecipe(getFirestore(), owner, recipe, {
          doc: last,
          deletedAtMs,
        }),
      endLink: (owner, recipe) =>
        removeEndedLink(getFirestore(), owner, recipe, eventMillis(event.time)),
      recountSaves: (from) => recountSaves(getFirestore(), from),
    }, uid, recipeId, before, after, (last, finish) =>
      cleanupDeletedRecipe(uid, recipeId, last, deletedAtMs, finish));
  },
);

async function syncPublicCopy(uid: string, recipeId: string): Promise<void> {
  try {
    const standing = await readOwnerStanding(uid);
    const result = await reconcilePublicRecipe(getFirestore(), uid, recipeId, standing);
    logger.info("public_recipe.sync", { event: "public_recipe.sync", recipeId, ...result });
  } catch (err) {
    // Code and name only: a Storage error's message names the object path,
    // which carries the uid.
    const e = err as { code?: unknown; name?: unknown };
    logger.error("public_recipe.sync_failed", {
      event: "public_recipe.sync_failed",
      recipeId,
      errCode: typeof e?.code === "string" || typeof e?.code === "number" ? e.code : null,
      errName: typeof e?.name === "string" ? e.name : null,
    });
    throw err;
  }
}
