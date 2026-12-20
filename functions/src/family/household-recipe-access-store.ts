/**
 * Hushållet del 3a: the reads and writes around `household-recipe-access.ts`.
 * Every change re-reads the grant documents it touches in a transaction and
 * writes only when the derived document differs from the stored one.
 */

import { logger } from "firebase-functions/logger";
import {
  DocumentData,
  DocumentReference,
  FieldValue,
  Firestore,
  QueryDocumentSnapshot,
  Timestamp,
  Transaction,
} from "firebase-admin/firestore";
import { logLegFailure } from "../account/cascade/core";
import { Collections } from "../shared/collections";
import { memberIdsOf } from "./group-household";
import { currentWeekKey } from "./start-household-week";
import {
  ByHousehold,
  GrantBasis,
  applyMembers,
  applyWeekChange,
  applyWish,
  dishPairsOf,
  grantChanged,
  grantDocument,
  mondayOf,
  pairKey,
  pruneEnded,
  readByHousehold,
  sharerIdsOf,
  withoutPendingShareWeeks,
  withoutReader,
} from "./household-recipe-access";

export const GRANT_PAGE_SIZE = 100;
/** The most dishes still in a week that one write brings in step. */
export const WEEK_LIVE_PAIR_CAP = 200;
/** A household with more grant documents than this is not a real household. */
export const GRANT_SCAN_CAP = 5000;
/** Stops the Monday pass well inside its 300 s timeout. */
export const ACTIVATE_BUDGET_MS = 240_000;

export function grantsOf(db: Firestore, ownerId: string) {
  return db.collection(Collections.recipeHouseholdAccess).doc(ownerId)
    .collection(Collections.householdRecipeGrants);
}

export function grantRef(db: Firestore, ownerId: string, recipeId: string): DocumentReference {
  return grantsOf(db, ownerId).doc(recipeId);
}

function grantGroup(db: Firestore) {
  return db.collectionGroup(Collections.householdRecipeGrants);
}

/**
 * Writes [next] over [stored] in [tx] when they differ. Returns whether it
 * wrote.
 */
function writeGrant(
  tx: Transaction,
  ref: DocumentReference,
  stored: DocumentData | undefined,
  next: Record<string, unknown> | null,
): boolean {
  if (!grantChanged(stored, next)) return false;
  if (next === null) {
    tx.delete(ref);
  } else {
    tx.set(ref, { ...next, updatedAt: FieldValue.serverTimestamp() });
  }
  return true;
}

export interface WeekWriteInput {
  householdId: string;
  weekKey: string;
  before: DocumentData | undefined;
  after: DocumentData | undefined;
  /**
   * The uid of the person whose own write this is, or null for a server or
   * unknown writer. Only that person's own dishes can gain an `owner` basis.
   */
  personUid: string | null;
  now: Date;
}

/**
 * Brings the grants of every (owner, recipe) the week held before or after
 * the write, or holds now, in step with the stored week. Reads the week, the
 * household and one grant per pair; writes only what changed.
 */
export async function syncWeekGrants(
  db: Firestore,
  input: WeekWriteInput,
): Promise<{ pairs: number; written: number }> {
  const beforePairs = dishPairsOf(input.before?.entries);
  const afterPairs = dishPairsOf(input.after?.entries);
  const householdRef = db.collection(Collections.households).doc(input.householdId);
  const weekRef = householdRef.collection(Collections.householdWeeks).doc(input.weekKey);
  const nowMs = input.now.getTime();
  const currentMonday = mondayOf(currentWeekKey(input.now));

  return db.runTransaction(async (tx) => {
    const [weekSnap, householdSnap] = await tx.getAll(weekRef, householdRef);
    const livePairs = weekSnap.exists ? dishPairsOf(weekSnap.data()?.entries) : new Map();
    const members = householdSnap.exists ? memberIdsOf(householdSnap.data()) : [];
    const sharers = new Set(householdSnap.exists ? sharerIdsOf(householdSnap.data()) : []);
    const all = new Map([...beforePairs, ...afterPairs, ...livePairs]);
    if (all.size === 0) return { pairs: 0, written: 0 };
    // Above the cap only dishes that stay in the week are skipped, so a dish
    // that leaves the week always loses its readers.
    const leaving = [...all].filter(([k]) => !livePairs.has(k)).map(([, p]) => p);
    const staying = [...livePairs.values()];
    if (staying.length > WEEK_LIVE_PAIR_CAP) {
      logger.warn("syncWeekGrants: week over the dish cap", {
        householdId: input.householdId, weekKey: input.weekKey, dishes: staying.length,
      });
    }
    const pairs = [...leaving, ...staying.slice(0, WEEK_LIVE_PAIR_CAP)];
    const refs = pairs.map((p) => grantRef(db, p.ownerId, p.recipeId));
    const snaps = await tx.getAll(...refs);
    let written = 0;
    pairs.forEach((p, i) => {
      const key = pairKey(p.ownerId, p.recipeId);
      const stored = snaps[i].exists ? snaps[i].data() : undefined;
      const addedByOwner = input.personUid === p.ownerId &&
        afterPairs.has(key) && !beforePairs.has(key);
      const next = applyWeekChange(readByHousehold(stored?.byHousehold), {
        householdId: input.householdId,
        weekKey: input.weekKey,
        ownerId: p.ownerId,
        members,
        inLiveWeek: livePairs.has(key),
        addedByOwner,
        ownerShares: sharers.has(p.ownerId),
      }, nowMs);
      const doc = grantDocument(p.ownerId, p.recipeId, next, currentMonday);
      if (writeGrant(tx, refs[i], stored, doc)) written++;
    });
    return { pairs: pairs.length, written };
  });
}

/**
 * Records [basis] for the owner's dishes a trusted server path wrote into a
 * household's weeks (`startHouseholdWeek`'s `copy`). Each week is read again
 * so a dish removed meanwhile gets nothing.
 */
export async function grantServerDishes(
  db: Firestore,
  householdId: string,
  ownerId: string,
  dishes: { weekKey: string; recipeId: string }[],
  basis: GrantBasis,
  now: Date,
): Promise<number> {
  if (dishes.length === 0) return 0;
  const householdRef = db.collection(Collections.households).doc(householdId);
  const nowMs = now.getTime();
  const currentMonday = mondayOf(currentWeekKey(now));
  const weekKeys = [...new Set(dishes.map((d) => d.weekKey))];
  const recipeIds = [...new Set(dishes.map((d) => d.recipeId))];
  return db.runTransaction(async (tx) => {
    const weekRefs = weekKeys.map((k) => householdRef.collection(Collections.householdWeeks).doc(k));
    const [householdSnap, ...weekSnaps] = await tx.getAll(householdRef, ...weekRefs);
    const members = householdSnap.exists ? memberIdsOf(householdSnap.data()) : [];
    const live = new Map<string, Set<string>>();
    weekSnaps.forEach((s, i) => {
      live.set(weekKeys[i], new Set(
        [...dishPairsOf(s.data()?.entries).values()]
          .filter((p) => p.ownerId === ownerId).map((p) => p.recipeId)));
    });
    const refs = recipeIds.map((r) => grantRef(db, ownerId, r));
    const snaps = await tx.getAll(...refs);
    let written = 0;
    recipeIds.forEach((recipeId, i) => {
      const stored = snaps[i].exists ? snaps[i].data() : undefined;
      let next = readByHousehold(stored?.byHousehold);
      for (const d of dishes.filter((x) => x.recipeId === recipeId)) {
        next = applyWeekChange(next, {
          householdId,
          weekKey: d.weekKey,
          ownerId,
          members,
          inLiveWeek: live.get(d.weekKey)?.has(recipeId) === true,
          addedByOwner: false,
          serverBasis: basis,
        }, nowMs);
      }
      const doc = grantDocument(ownerId, recipeId, next, currentMonday);
      if (writeGrant(tx, refs[i], stored, doc)) written++;
    });
    return written;
  });
}

export interface WishGrantInput {
  householdId: string;
  ownerId: string;
  recipeId: string;
  wishId: string;
  /** The wish document's server create time, as the event saw it. */
  wishCreatedAt: Date;
  wishUntil: Date;
  now: Date;
}

/**
 * Del 6: the owner's own wish opens [recipeId] to [householdId]'s other
 * members until [WishGrantInput.wishUntil]. The household, the recipe and the
 * wish are read in the same transaction: an owner who is not a member, a
 * recipe that is gone, or a wish that is gone or was created again (a
 * redelivered event after the cap deleted it) opens nothing. Returns whether
 * it wrote.
 */
export async function grantFromWish(db: Firestore, input: WishGrantInput): Promise<boolean> {
  const { householdId, ownerId, recipeId } = input;
  const householdRef = db.collection(Collections.households).doc(householdId);
  const recipeRef = db.collection(Collections.users).doc(ownerId)
    .collection(Collections.recipes).doc(recipeId);
  const wishRef = householdRef.collection(Collections.householdDishWishes).doc(input.wishId);
  const ref = grantRef(db, ownerId, recipeId);
  const nowMs = input.now.getTime();
  const currentMonday = mondayOf(currentWeekKey(input.now));
  return db.runTransaction(async (tx) => {
    const [householdSnap, recipeSnap, wishSnap, grantSnap] =
      await tx.getAll(householdRef, recipeRef, wishRef, ref);
    if (!householdSnap.exists || !recipeSnap.exists || !wishSnap.exists) return false;
    if (wishSnap.createTime?.toMillis() !== input.wishCreatedAt.getTime()) return false;
    const stored = grantSnap.exists ? grantSnap.data() : undefined;
    const next = applyWish(readByHousehold(stored?.byHousehold), ownerId, householdId,
      memberIdsOf(householdSnap.data()), input.wishUntil.getTime(), nowMs);
    return writeGrant(tx, ref, stored, grantDocument(ownerId, recipeId, next, currentMonday));
  });
}

type Recompute = (stored: ByHousehold, ownerId: string) => ByHousehold;

function wouldChange(
  doc: QueryDocumentSnapshot,
  recompute: Recompute,
  currentMonday: number,
): boolean {
  const data = doc.data();
  const ownerId = typeof data.ownerId === "string" ? data.ownerId : doc.ref.parent.parent?.id;
  const recipeId = typeof data.recipeId === "string" ? data.recipeId : doc.id;
  if (ownerId === undefined) return false;
  const next = recompute(readByHousehold(data.byHousehold), ownerId);
  return grantChanged(data, grantDocument(ownerId, recipeId, next, currentMonday));
}

/**
 * Re-derives each grant document [query] pages through with [recompute].
 * Returns how many documents were written.
 */
async function recomputeEach(
  db: Firestore,
  query: FirebaseFirestore.Query,
  recompute: Recompute,
  now: Date,
  label: string,
): Promise<{ scanned: number; written: number }> {
  const currentMonday = mondayOf(currentWeekKey(now));
  let scanned = 0;
  let written = 0;
  let last: QueryDocumentSnapshot | undefined;
  while (scanned < GRANT_SCAN_CAP) {
    let page = query.limit(GRANT_PAGE_SIZE);
    if (last !== undefined) page = page.startAfter(last);
    const snap = await page.get();
    scanned += snap.size;
    for (const doc of snap.docs) {
      // Most grants are already in step: decide on the page first and open a
      // transaction only for those that would change.
      if (!wouldChange(doc, recompute, currentMonday)) continue;
      const wrote = await db.runTransaction(async (tx) => {
        const fresh = await tx.get(doc.ref);
        if (!fresh.exists) return false;
        const data = fresh.data() as DocumentData;
        const ownerId = typeof data.ownerId === "string" ? data.ownerId : doc.ref.parent.parent?.id;
        const recipeId = typeof data.recipeId === "string" ? data.recipeId : doc.id;
        if (ownerId === undefined) return false;
        const next = recompute(readByHousehold(data.byHousehold), ownerId);
        return writeGrant(tx, doc.ref, data, grantDocument(ownerId, recipeId, next, currentMonday));
      });
      if (wrote) written++;
    }
    if (snap.size < GRANT_PAGE_SIZE) break;
    last = snap.docs[snap.docs.length - 1];
  }
  if (scanned >= GRANT_SCAN_CAP) {
    logger.warn(`[${label}] grant scan reached its cap`, { cap: GRANT_SCAN_CAP });
  }
  return { scanned, written };
}

/**
 * A household's membership changed or it was deleted: every grant naming it
 * gets its readers from [members] (empty when the household is gone), and an
 * owner who left takes their recipes out of it.
 */
export function syncHouseholdMembers(
  db: Firestore,
  householdId: string,
  members: readonly string[],
  now: Date,
): Promise<{ scanned: number; written: number }> {
  const nowMs = now.getTime();
  return recomputeEach(
    db,
    grantGroup(db).where("householdIds", "array-contains", householdId),
    (stored, ownerId) => applyMembers(stored, ownerId, householdId, members, nowMs),
    now,
    "syncHouseholdMembers",
  );
}

/**
 * Del 3b: [ownerId] stopped sharing with [householdId]. Their recipes' weeks
 * there that only the share let in and that give no readers yet are dropped;
 * weeks already giving readers keep them until they end. Other owners' weeks
 * are not changed.
 */
export function dropPendingShareGrants(
  db: Firestore,
  ownerId: string,
  householdId: string,
  now: Date,
): Promise<{ scanned: number; written: number }> {
  const currentMonday = mondayOf(currentWeekKey(now));
  return recomputeEach(
    db,
    grantGroup(db).where("householdIds", "array-contains", householdId),
    (stored, owner) => owner === ownerId
      ? withoutPendingShareWeeks(stored, householdId, currentMonday)
      : stored,
    now,
    "dropPendingShareGrants",
  );
}

/**
 * The weekly pass (`activateHouseholdRecipeAccess`): every grant whose
 * `extendAfter` has come is re-derived, which opens weeks that came within
 * the window, prunes ended ones and checks readers against each household.
 */
export async function activateDueGrants(
  db: Firestore,
  now: Date,
  budgetMs = ACTIVATE_BUDGET_MS,
): Promise<{ scanned: number; written: number; outOfTime: boolean }> {
  const nowMs = now.getTime();
  const startedAt = Date.now();
  let outOfTime = false;
  const members = new Map<string, string[]>();
  const membersOf = async (hid: string): Promise<string[]> => {
    const cached = members.get(hid);
    if (cached !== undefined) return cached;
    const snap = await db.collection(Collections.households).doc(hid).get();
    const ids = snap.exists ? memberIdsOf(snap.data()) : [];
    members.set(hid, ids);
    return ids;
  };
  const query = grantGroup(db)
    .where("extendAfter", "<=", Timestamp.fromDate(now))
    .orderBy("extendAfter");
  // Household reads happen outside the transactions; a membership change
  // after them is handled by `onHouseholdWritten`, which runs on its own.
  const currentMonday = mondayOf(currentWeekKey(now));
  let scanned = 0;
  let written = 0;
  let last: QueryDocumentSnapshot | undefined;
  while (scanned < GRANT_SCAN_CAP) {
    if (Date.now() - startedAt > budgetMs) {
      outOfTime = true;
      logger.warn("activateDueGrants: out of time, the rest waits for the next pass", { scanned, written });
      break;
    }
    let page = query.limit(GRANT_PAGE_SIZE);
    if (last !== undefined) page = page.startAfter(last);
    const snap = await page.get();
    scanned += snap.size;
    for (const doc of snap.docs) {
      const hids = Object.keys(readByHousehold(doc.data().byHousehold));
      const byHid = new Map<string, string[]>();
      for (const hid of hids) byHid.set(hid, await membersOf(hid));
      const wrote = await db.runTransaction(async (tx) => {
        const fresh = await tx.get(doc.ref);
        if (!fresh.exists) return false;
        const data = fresh.data() as DocumentData;
        const ownerId = typeof data.ownerId === "string" ? data.ownerId : doc.ref.parent.parent?.id;
        const recipeId = typeof data.recipeId === "string" ? data.recipeId : doc.id;
        if (ownerId === undefined) return false;
        let next = pruneEnded(readByHousehold(data.byHousehold), nowMs);
        for (const hid of Object.keys(next)) {
          next = applyMembers(next, ownerId, hid, byHid.get(hid) ?? await membersOf(hid), nowMs);
        }
        return writeGrant(tx, doc.ref, data, grantDocument(ownerId, recipeId, next, currentMonday));
      });
      if (wrote) written++;
    }
    if (snap.size < GRANT_PAGE_SIZE) break;
    last = snap.docs[snap.docs.length - 1];
  }
  if (scanned >= GRANT_SCAN_CAP) {
    logger.warn("[activateHouseholdRecipeAccess] grant scan reached its cap", {
      cap: GRANT_SCAN_CAP,
    });
  }
  return { scanned, written, outOfTime };
}

/**
 * Account deletion: the erased user's own grants go, and they are taken out
 * as a reader of everyone else's.
 */
export async function eraseUidFromRecipeGrants(
  db: Firestore,
  uid: string,
  now: Date,
): Promise<{ readerDocsWritten: number }> {
  await db.recursiveDelete(
    db.collection(Collections.recipeHouseholdAccess).doc(uid));
  const nowMs = now.getTime();
  const { written } = await recomputeEach(
    db,
    grantGroup(db).where("readerIds", "array-contains", uid),
    (stored) => pruneEnded(withoutReader(stored, uid), nowMs),
    now,
    "eraseUidFromRecipeGrants",
  );
  return { readerDocsWritten: written };
}

/** Residue an erasure must leave at zero: own grants, and grants naming the uid. */
export async function probeRecipeGrants(db: Firestore, uid: string): Promise<number> {
  try {
    const [own, asReader] = await Promise.all([
      grantsOf(db, uid).limit(1).get(),
      grantGroup(db).where("readerIds", "array-contains", uid).limit(1).get(),
    ]);
    return own.size + asReader.size;
  } catch (err) {
    // A probe that cannot read must report residue, never a clean erasure.
    logLegFailure("probe household_recipe_grants", uid, err);
    return 1;
  }
}

/** A deleted recipe's grant goes with it. */
export async function deleteRecipeGrant(
  db: Firestore,
  ownerId: string,
  recipeId: string,
): Promise<void> {
  await grantRef(db, ownerId, recipeId).delete();
}
