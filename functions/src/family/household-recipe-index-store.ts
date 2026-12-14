/**
 * Hushållet del 3b: keeps `recipe_household_index/{ownerId}` in step with the
 * owner's recipes.
 *
 * A recipe write marks the recipe on the owner's share document
 * (`dirty.{recipeId}`, [markHouseholdIndexDirty]) without reading anything:
 * an owner who does not share has no share document, the update fails with
 * NOT_FOUND and nothing is written. Every minute [refreshDirtyIndexes], run
 * by `drainAggregations`, reads
 * the marked recipes live in a transaction and writes their rows, so bursts
 * of edits collapse into one index write and the last change always lands.
 *
 * A full build ([rebuildIndex]) reads every recipe, then in one transaction
 * re-reads the recipes marked while it read and clears only those marks.
 * While a build holds its lease (`building`), the minute pass leaves the
 * owner alone so it cannot write rows the build would overwrite.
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
import { Collections } from "../shared/collections";
import {
  INDEX_BYTE_BUDGET,
  INDEX_RECIPE_CAP,
  INDEX_SCHEMA_VERSION,
  IndexCandidate,
  compareVersions,
  indexBytes,
  indexRowOf,
  newerVersion,
  sameRow,
  selectIndex,
  tagVersionOf,
  updatedAtMs,
} from "./household-recipe-share";

/** A build that has not finished by then is taken to have died. */
export const BUILD_LEASE_MS = 10 * 60 * 1000;
export const RECIPE_PAGE_SIZE = 300;
/** Recipes a build reads at most; past it the index is marked truncated. */
export const RECIPE_SCAN_CAP = 5000;
/** Marked recipes one transaction reads. */
export const DIRTY_BATCH = 200;
/** Share documents one minute pass handles. */
export const DIRTY_SHARE_PAGE = 50;
/** The minute pass starts no owner after this; it shares `drainAggregations`' timeout. */
export const REFRESH_BUDGET_MS = 90_000;
/**
 * Budget a full build needs left to start in the minute pass. With less it
 * waits for a later pass, and a build whose read outlasts the pass gives up
 * its lease and waits too; the marks stay until a build lands.
 */
export const REBUILD_RESERVE_MS = 45_000;
const NOT_FOUND = 5;

type Data = Record<string, unknown>;

export function shareRef(db: Firestore, ownerId: string) {
  return db.collection(Collections.recipeHouseholdShare).doc(ownerId);
}

export function indexRef(db: Firestore, ownerId: string) {
  return db.collection(Collections.recipeHouseholdIndex).doc(ownerId);
}

function recipesOf(db: Firestore, ownerId: string) {
  return db.collection(Collections.users).doc(ownerId).collection(Collections.recipes);
}

function isData(v: unknown): v is Data {
  return v !== null && typeof v === "object" && !Array.isArray(v);
}

function dirtyIdsOf(share: DocumentData | undefined): string[] {
  return isData(share?.dirty) ? Object.keys(share.dirty).sort() : [];
}

function leaseHeld(share: DocumentData | undefined, nowMs: number): boolean {
  const at = share?.building?.at;
  return at instanceof Timestamp && at.toMillis() > nowMs - BUILD_LEASE_MS;
}

function errFields(err: unknown): Record<string, unknown> {
  const e = err as { code?: unknown; name?: unknown };
  return {
    errCode: typeof e?.code === "string" || typeof e?.code === "number" ? e.code : null,
    errName: typeof e?.name === "string" ? e.name : null,
  };
}

/** "failed" is the one outcome a retrying caller must redeliver for. */
export type MarkResult = "marked" | "not-sharing" | "unchanged" | "failed";

/**
 * Marks [recipeId] for the minute pass. Never throws: it runs in front of
 * the public-copy sync and must not stop it, so a failure is returned.
 */
export async function markRecipeDirty(
  db: Firestore,
  ownerId: string,
  recipeId: string,
): Promise<Exclude<MarkResult, "unchanged">> {
  try {
    await shareRef(db, ownerId).update(
      new FieldPath("dirty", recipeId), FieldValue.serverTimestamp(),
      "hasDirty", true,
    );
    return "marked";
  } catch (err) {
    if ((err as { code?: unknown })?.code === NOT_FOUND) return "not-sharing";
    logger.warn("household_index.mark_failed", { event: "household_index.mark_failed", recipeId, ...errFields(err) });
    return "failed";
  }
}

/**
 * The recipe write's step: marks the recipe unless the write left its index
 * row as it was (a cook count, a comment count). Never throws.
 */
export async function markHouseholdIndexDirty(
  db: Firestore,
  ownerId: string,
  recipeId: string,
  before: DocumentData | null,
  after: DocumentData | null,
): Promise<MarkResult> {
  try {
    if (before !== null && after !== null && sameRow(indexRowOf(before), indexRowOf(after))) {
      return "unchanged";
    }
  } catch (err) {
    logger.warn("household_index.compare_failed", { event: "household_index.compare_failed", recipeId, ...errFields(err) });
  }
  return markRecipeDirty(db, ownerId, recipeId);
}

/** Takes the build lease, or null when the owner has no share or a build holds it. */
async function claimBuild(db: Firestore, ownerId: string, now: Date): Promise<string | null> {
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(shareRef(db, ownerId));
    if (!snap.exists || leaseHeld(snap.data(), now.getTime())) return null;
    const token = randomUUID();
    tx.update(snap.ref, { building: { token, at: Timestamp.fromDate(now) } });
    return token;
  });
}

function candidateOf(id: string, data: DocumentData): IndexCandidate | null {
  const row = indexRowOf(data);
  if (row === null) return null;
  return { id, row, updatedAtMs: updatedAtMs(data), tagVersion: tagVersionOf(data) };
}

/** `tx.update` with alternating field paths and values. */
function updatePairs(tx: Transaction, ref: DocumentReference, pairs: unknown[]): void {
  const [field, value, ...more] = pairs;
  tx.update(ref, field as string | FieldPath, value, ...more);
}

/** The share update that clears the marks in [processed] and nothing else. */
function clearMarks(processed: string[], remaining: number): unknown[] {
  const pairs: unknown[] = [];
  for (const id of processed) pairs.push(new FieldPath("dirty", id), FieldValue.delete());
  pairs.push("hasDirty", remaining > 0);
  return pairs;
}

export type RebuildStatus = "built" | "busy" | "no-share" | "superseded" | "deferred";

/** Gives up [lease] so the next pass can build; a newer lease is left alone. */
async function releaseLease(db: Firestore, ownerId: string, lease: string): Promise<void> {
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(shareRef(db, ownerId));
    if (snap.exists && snap.data()?.building?.token === lease) {
      tx.update(snap.ref, { building: FieldValue.delete() });
    }
  });
}

/**
 * Builds the owner's whole index. [token] is the lease the caller already
 * holds (the share's creation); without it the lease is claimed here.
 */
export async function rebuildIndex(
  db: Firestore,
  ownerId: string,
  now: Date,
  token?: string,
  /** Test seam: runs between the read of every recipe and the final transaction. */
  afterScan?: () => Promise<void>,
  /** When the read is still going at this time (epoch ms), the build is deferred. */
  deadlineMs?: number,
): Promise<{ status: RebuildStatus; count: number; truncated: boolean }> {
  const lease = token ?? await claimBuild(db, ownerId, now);
  if (lease === null) return { status: "busy", count: 0, truncated: false };

  const candidates = new Map<string, IndexCandidate>();
  let scanned = 0;
  let last: QueryDocumentSnapshot | undefined;
  while (scanned < RECIPE_SCAN_CAP) {
    if (deadlineMs !== undefined && Date.now() > deadlineMs) {
      await releaseLease(db, ownerId, lease);
      logger.warn("household_index.rebuild_deferred", { event: "household_index.rebuild_deferred", scanned });
      return { status: "deferred", count: 0, truncated: false };
    }
    let page = recipesOf(db, ownerId).orderBy(FieldPath.documentId()).limit(RECIPE_PAGE_SIZE);
    if (last !== undefined) page = page.startAfter(last);
    const snap = await page.get();
    scanned += snap.size;
    for (const d of snap.docs) {
      const c = candidateOf(d.id, d.data());
      if (c !== null) candidates.set(d.id, c);
    }
    if (snap.size < RECIPE_PAGE_SIZE) break;
    last = snap.docs[snap.docs.length - 1];
  }
  const scanCapped = scanned >= RECIPE_SCAN_CAP;
  if (scanCapped) logger.warn("household_index.scan_capped", { cap: RECIPE_SCAN_CAP });
  if (afterScan !== undefined) await afterScan();

  return db.runTransaction(async (tx) => {
    const share = await tx.get(shareRef(db, ownerId));
    if (!share.exists) {
      // Sharing was turned off while the build read.
      tx.delete(indexRef(db, ownerId));
      return { status: "no-share" as const, count: 0, truncated: false };
    }
    if (share.data()?.building?.token !== lease) {
      return { status: "superseded" as const, count: 0, truncated: false };
    }
    // The second pass: recipes changed while the build read are read again.
    const all = dirtyIdsOf(share.data());
    const marked = all.slice(0, DIRTY_BATCH);
    const live = marked.length > 0
      ? await tx.getAll(...marked.map((id) => recipesOf(db, ownerId).doc(id)))
      : [];
    const pool = new Map(candidates);
    live.forEach((s, i) => {
      const c = s.exists ? candidateOf(marked[i], s.data() as DocumentData) : null;
      if (c === null) pool.delete(marked[i]);
      else pool.set(marked[i], c);
    });
    const selected = selectIndex([...pool.values()]);
    tx.set(indexRef(db, ownerId), {
      schemaVersion: INDEX_SCHEMA_VERSION,
      tagVersion: selected.tagVersion,
      recipes: selected.recipes,
      count: selected.count,
      truncated: selected.truncated || scanCapped,
      updatedAt: FieldValue.serverTimestamp(),
    });
    updatePairs(tx, share.ref, [
      ...clearMarks(marked, all.length - marked.length), "building", FieldValue.delete(),
    ]);
    return { status: "built" as const, count: selected.count, truncated: selected.truncated || scanCapped };
  });
}

export type RefreshStatus = "updated" | "unchanged" | "clean" | "busy" | "gone" | "rebuild" | "deferred";

/**
 * Brings the marked rows of one owner's index in step. Returns "rebuild"
 * without writing when only a full build is right: no index, an older row
 * shape, a newer tagger version than the index has seen, a new recipe or a
 * removal while the index is truncated, or a cap crossed. With [deadlineMs]
 * that build runs only with [REBUILD_RESERVE_MS] left, else "deferred".
 */
export async function refreshOwnerIndex(
  db: Firestore,
  ownerId: string,
  now: Date,
  deadlineMs?: number,
): Promise<RefreshStatus> {
  const status = await db.runTransaction(async (tx): Promise<RefreshStatus> => {
    const [share, index] = await tx.getAll(shareRef(db, ownerId), indexRef(db, ownerId));
    if (!share.exists) return "gone";
    if (leaseHeld(share.data(), now.getTime())) return "busy";
    const idx = index.data();
    if (!index.exists || idx?.schemaVersion !== INDEX_SCHEMA_VERSION) return "rebuild";
    const all = dirtyIdsOf(share.data());
    if (all.length === 0) {
      tx.update(share.ref, { hasDirty: false });
      return "clean";
    }
    const marked = all.slice(0, DIRTY_BATCH);
    const live = await tx.getAll(...marked.map((id) => recipesOf(db, ownerId).doc(id)));
    const stored: Record<string, Data> = isData(idx?.recipes) ? { ...idx.recipes as Record<string, Data> } : {};
    const truncated = idx?.truncated === true;
    let tagVersion: string | null = typeof idx?.tagVersion === "string" ? idx.tagVersion : null;
    const writes: unknown[] = [];
    for (let i = 0; i < marked.length; i++) {
      const id = marked[i];
      const had = id in stored;
      const row = live[i].exists ? indexRowOf(live[i].data()) : null;
      if (row === null) {
        if (!had) continue;
        if (truncated) return "rebuild";
        delete stored[id];
        writes.push(new FieldPath("recipes", id), FieldValue.delete());
        continue;
      }
      const seen = tagVersionOf(live[i].data());
      if (seen !== null && tagVersion !== null && compareVersions(seen, tagVersion) > 0) return "rebuild";
      tagVersion = newerVersion(tagVersion, seen);
      if (!had && truncated) return "rebuild";
      if (had && sameRow(stored[id], row)) continue;
      stored[id] = row;
      writes.push(new FieldPath("recipes", id), row);
    }
    const count = Object.keys(stored).length;
    if (count > INDEX_RECIPE_CAP || indexBytes(stored) > INDEX_BYTE_BUDGET) return "rebuild";
    updatePairs(tx, share.ref, clearMarks(marked, all.length - marked.length));
    if (writes.length === 0) return "unchanged";
    // An unchanged index is not written: every member's listener would
    // read the whole document again.
    updatePairs(tx, index.ref, [
      ...writes, "count", count, "tagVersion", tagVersion,
      "updatedAt", FieldValue.serverTimestamp(),
    ]);
    return "updated";
  });
  if (status !== "rebuild") return status;
  if (deadlineMs !== undefined && deadlineMs - Date.now() < REBUILD_RESERVE_MS) return "deferred";
  const built = await rebuildIndex(db, ownerId, now, undefined, undefined, deadlineMs);
  return built.status === "deferred" ? "deferred" : "rebuild";
}

/**
 * The minute pass: every owner with marked recipes gets them written into
 * their index. One owner's failure does not stop the others.
 */
export async function refreshDirtyIndexes(
  db: Firestore,
  now: Date,
  budgetMs = REFRESH_BUDGET_MS,
): Promise<{ owners: number; failed: number; deferred: number; outOfTime: boolean }> {
  const deadlineMs = Date.now() + budgetMs;
  const snap = await db.collection(Collections.recipeHouseholdShare)
    .where("hasDirty", "==", true).limit(DIRTY_SHARE_PAGE).get();
  let owners = 0;
  let failed = 0;
  let deferred = 0;
  for (const doc of snap.docs) {
    if (Date.now() > deadlineMs) {
      return { owners, failed, deferred, outOfTime: true };
    }
    owners++;
    try {
      if (await refreshOwnerIndex(db, doc.id, now, deadlineMs) === "deferred") deferred++;
    } catch (err) {
      failed++;
      logger.error("household_index.refresh_failed", { event: "household_index.refresh_failed", ...errFields(err) });
    }
  }
  return { owners, failed, deferred, outOfTime: false };
}
