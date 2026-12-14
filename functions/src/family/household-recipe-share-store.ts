/**
 * Hushållet del 3b: the reads and writes around who reads an owner's shared
 * recipe collection (`recipe_household_share/{ownerId}`).
 *
 * The households' `recipeSharerIds` say whom the owner shares with; the
 * share document is derived from them, the members and the members' adult
 * status, in one transaction ([applyShareInTx]). Only `setHouseholdRecipeShare`
 * creates a share document: every other path recomputes or deletes one, so a
 * late recompute can never switch sharing back on after it was turned off or
 * erased.
 */

import { randomUUID } from "crypto";
import { logger } from "firebase-functions/logger";
import {
  DocumentData,
  DocumentReference,
  FieldPath,
  FieldValue,
  Firestore,
  QueryDocumentSnapshot,
  Timestamp,
  Transaction,
} from "firebase-admin/firestore";
import { logLegFailure } from "../account/cascade/core";
import { Collections } from "../shared/collections";
import { memberIdsOf } from "./group-household";
import { sharerIdsOf } from "./household-recipe-access";
import {
  SHARE_SCHEMA_VERSION,
  sameReaders,
  shareReaders,
} from "./household-recipe-share";
import { BUILD_LEASE_MS, indexRef, rebuildIndex, shareRef } from "./household-recipe-index-store";

/** Share documents the Monday pass reads per page. */
export const SHARE_PAGE_SIZE = 100;
const GRPC_NOT_FOUND = 5;
/** Stops the Monday pass's share half inside its function's timeout. */
export const SHARE_RECONCILE_BUDGET_MS = 240_000;
/** A household with more members is planted; `joinGroupHousehold` stops at 20. */
const MAX_READER_LOOKUPS = 200;

function householdsSharedBy(db: Firestore, ownerId: string) {
  return db.collection(Collections.households).where("recipeSharerIds", "array-contains", ownerId);
}

export interface ShareChange {
  householdId: string;
  on: boolean;
  /** The household as read in the same transaction. */
  household: DocumentData | undefined;
}

export interface ShareOutcome {
  /** The households the owner shares with after the transaction. */
  householdIds: string[];
  /** The share document was created; its index must be built with [buildToken]. */
  created: boolean;
  /** No household is left: the share document and the index were deleted. */
  deleted: boolean;
  buildToken: string | null;
  /** The share stays and its index document is missing. */
  indexMissing: boolean;
}

/**
 * Brings the owner's share document, and the `recipeSharerIds` of the
 * households naming them, in step inside [tx]: a household counts only
 * while the owner is a member and a share document exists (or [change]
 * turns it on). Readers are the adults among the members other than the
 * owner. All reads come before any write.
 */
export async function applyShareInTx(
  tx: Transaction,
  db: Firestore,
  ownerId: string,
  now: Date,
  change?: ShareChange,
): Promise<ShareOutcome> {
  const sRef = shareRef(db, ownerId);
  const iRef = indexRef(db, ownerId);
  const [shareSnap, indexSnap] = await tx.getAll(sRef, iRef);
  const listedSnap = await tx.get(householdsSharedBy(db, ownerId));
  const listed = new Map<string, DocumentData | undefined>();
  for (const d of listedSnap.docs) listed.set(d.id, d.data());
  const all = new Map(listed);
  if (change !== undefined) all.set(change.householdId, change.household);

  const sharing = new Map<string, DocumentData | undefined>();
  const listingWrites: [string, boolean][] = [];
  for (const [hid, data] of all) {
    const isListed = listed.has(hid);
    const wanted = change !== undefined && hid === change.householdId
      ? change.on
      : isListed && shareSnap.exists;
    const keep = wanted && data !== undefined && memberIdsOf(data).includes(ownerId);
    if (keep) sharing.set(hid, data);
    if (keep !== isListed) listingWrites.push([hid, keep]);
  }

  const candidates = new Set<string>();
  for (const data of sharing.values()) {
    for (const m of memberIdsOf(data)) if (m !== ownerId) candidates.add(m);
  }
  const ids = [...candidates].sort().slice(0, MAX_READER_LOOKUPS);
  const users = new Map<string, DocumentData | undefined>();
  if (ids.length > 0) {
    const snaps = await tx.getAll(...ids.map((u) => db.collection(Collections.users).doc(u)));
    snaps.forEach((s, i) => users.set(ids[i], s.exists ? s.data() : undefined));
  }
  const readers = shareReaders(ownerId, sharing, users, now);

  for (const [hid, keep] of listingWrites) {
    // A household that is gone has nothing to clean.
    if (all.get(hid) === undefined) continue;
    tx.update(db.collection(Collections.households).doc(hid), {
      recipeSharerIds: keep ? FieldValue.arrayUnion(ownerId) : FieldValue.arrayRemove(ownerId),
    });
  }

  const outcome: ShareOutcome = {
    householdIds: readers.householdIds,
    created: false,
    deleted: false,
    buildToken: null,
    indexMissing: false,
  };
  if (readers.householdIds.length === 0) {
    if (shareSnap.exists) tx.delete(sRef);
    if (indexSnap.exists) tx.delete(iRef);
    outcome.deleted = shareSnap.exists || indexSnap.exists;
    return outcome;
  }
  if (!shareSnap.exists) {
    if (change === undefined || !change.on) {
      // Only the owner's own call creates a share.
      return { ...outcome, householdIds: [] };
    }
    const token = randomUUID();
    tx.set(sRef, {
      schemaVersion: SHARE_SCHEMA_VERSION,
      ownerId,
      ...readers,
      dirty: {},
      hasDirty: false,
      building: { token, at: Timestamp.fromDate(now) },
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    return { ...outcome, created: true, buildToken: token };
  }
  if (!sameReaders(shareSnap.data(), readers)) {
    tx.update(sRef, { ...readers, updatedAt: FieldValue.serverTimestamp() });
  }
  const building = shareSnap.data()?.building;
  const at = building?.at instanceof Timestamp ? building.at.toMillis() : null;
  outcome.indexMissing = !indexSnap.exists &&
    (at === null || at <= now.getTime() - BUILD_LEASE_MS);
  return outcome;
}

/**
 * Re-derives [ownerId]'s share outside any toggle: after a membership change,
 * on the Monday pass. Builds the index when the share stands without one.
 */
export async function recomputeShare(db: Firestore, ownerId: string, now: Date): Promise<ShareOutcome> {
  const outcome = await db.runTransaction((tx) => applyShareInTx(tx, db, ownerId, now));
  if (outcome.indexMissing) await rebuildIndex(db, ownerId, now);
  return outcome;
}

/**
 * A household's members changed or it was deleted: every owner who shares
 * with it, before or after, gets their readers and listings re-derived. A
 * household nobody shares with reads nothing.
 */
export async function syncHouseholdShares(
  db: Firestore,
  before: DocumentData | undefined,
  after: DocumentData | undefined,
  now: Date,
): Promise<{ owners: number }> {
  const owners = [...new Set([...sharerIdsOf(before), ...sharerIdsOf(after)])].sort();
  for (const owner of owners) await recomputeShare(db, owner, now);
  return { owners: owners.length };
}

/**
 * The Monday pass: every share document is re-derived against its
 * households, so a lost `onHouseholdWritten` or a member who came of age is
 * caught within a week.
 */
export async function reconcileShares(
  db: Firestore,
  now: Date,
  budgetMs = SHARE_RECONCILE_BUDGET_MS,
): Promise<{ scanned: number; failed: number; outOfTime: boolean }> {
  const startedAt = Date.now();
  let scanned = 0;
  let failed = 0;
  let last: QueryDocumentSnapshot | undefined;
  for (;;) {
    if (Date.now() - startedAt > budgetMs) {
      logger.warn("reconcileShares: out of time, the rest waits for the next pass", { scanned });
      return { scanned, failed, outOfTime: true };
    }
    let page = db.collection(Collections.recipeHouseholdShare)
      .orderBy(FieldPath.documentId()).limit(SHARE_PAGE_SIZE);
    if (last !== undefined) page = page.startAfter(last);
    const snap = await page.get();
    for (const doc of snap.docs) {
      scanned++;
      try {
        await recomputeShare(db, doc.id, now);
      } catch (err) {
        failed++;
        logger.error("reconcileShares: one owner failed", {
          errName: err instanceof Error ? err.name : typeof err,
        });
      }
    }
    if (snap.size < SHARE_PAGE_SIZE) return { scanned, failed, outOfTime: false };
    last = snap.docs[snap.docs.length - 1];
  }
}

async function removeReader(db: Firestore, ref: DocumentReference, uid: string): Promise<boolean> {
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const data = snap.data();
    if (!snap.exists || data === undefined) return false;
    const readerIds = Array.isArray(data.readerIds) ? data.readerIds : [];
    if (!readerIds.includes(uid)) return false;
    const readers: Record<string, unknown> =
      data.readers !== null && typeof data.readers === "object" ? { ...data.readers } : {};
    for (const [hid, list] of Object.entries(readers)) {
      if (Array.isArray(list)) readers[hid] = list.filter((r) => r !== uid);
    }
    tx.update(ref, {
      readerIds: readerIds.filter((r: unknown) => r !== uid),
      readers,
      updatedAt: FieldValue.serverTimestamp(),
    });
    return true;
  });
}

/**
 * Account deletion: the user stops sharing everywhere, their share and index
 * go, and they stop being a reader of anyone else's share.
 */
export async function eraseUidFromRecipeShares(
  db: Firestore,
  uid: string,
): Promise<{ households: number; readerDocs: number }> {
  const listed = await householdsSharedBy(db, uid).get();
  for (const d of listed.docs) {
    try {
      await d.ref.update({ recipeSharerIds: FieldValue.arrayRemove(uid) });
    } catch (err) {
      // A household deleted since the query no longer lists anyone.
      if ((err as { code?: unknown })?.code !== GRPC_NOT_FOUND) throw err;
    }
  }
  const batch = db.batch();
  batch.delete(shareRef(db, uid));
  batch.delete(indexRef(db, uid));
  await batch.commit();
  let readerDocs = 0;
  let last: QueryDocumentSnapshot | undefined;
  for (;;) {
    let page = db.collection(Collections.recipeHouseholdShare)
      .where("readerIds", "array-contains", uid)
      .orderBy(FieldPath.documentId()).limit(SHARE_PAGE_SIZE);
    if (last !== undefined) page = page.startAfter(last);
    const snap = await page.get();
    for (const doc of snap.docs) {
      if (await removeReader(db, doc.ref, uid)) readerDocs++;
    }
    if (snap.size < SHARE_PAGE_SIZE) break;
    last = snap.docs[snap.docs.length - 1];
  }
  return { households: listed.size, readerDocs };
}

/**
 * Residue an erasure must leave at zero: the user's own share and index, a
 * household still naming them as a sharer, and a share naming them as a
 * reader. A failed read counts as residue.
 */
export async function probeRecipeShares(db: Firestore, uid: string): Promise<number> {
  try {
    const [share, index, sharer, reader] = await Promise.all([
      shareRef(db, uid).get(),
      indexRef(db, uid).get(),
      householdsSharedBy(db, uid).limit(1).get(),
      db.collection(Collections.recipeHouseholdShare)
        .where("readerIds", "array-contains", uid).limit(1).get(),
    ]);
    return (share.exists ? 1 : 0) + (index.exists ? 1 : 0) + sharer.size + reader.size;
  } catch (err) {
    logLegFailure("probe recipe_household_share", uid, err);
    return 1;
  }
}
