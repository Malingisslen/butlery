/**
 * Integration test, hushållet del 3b: shared recipe collections against the
 * Firestore emulator (transactions, `getAll`, queries and collection-group
 * queries as in production).
 *
 * - `setHouseholdRecipeShare`: on builds the share, the index and the consent
 *   row; a teen, someone of unknown age and a non-member are refused; off
 *   deletes share and index and drops only the share weeks not yet open.
 * - The index: the second pass of a build, the minute pass, an unchanged
 *   edit writing nothing, a deletion, the last change landing, a newer
 *   tagger version rebuilding, a non-sharer's mark writing nothing.
 * - The share basis: only members' dishes of an owner who shares.
 * - Leaving, joining, the Monday pass and erasure.
 *
 * Run: FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 \
 *   ts-node src/__tests__/household-recipe-share.integration.test.ts
 */

import { DocumentData, Timestamp, getFirestore } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";

process.env.FIRESTORE_EMULATOR_HOST =
  process.env.FIRESTORE_EMULATOR_HOST ?? "127.0.0.1:8080";
if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-household-recipe-share" });
}
const db = getFirestore();

/* eslint-disable @typescript-eslint/no-require-imports */
const { setHouseholdRecipeShareWithDeps, shareConsentDocId } = require("../family/set-household-recipe-share");
const {
  markHouseholdIndexDirty,
  markRecipeDirty,
  rebuildIndex,
  REBUILD_RESERVE_MS,
  refreshDirtyIndexes,
  refreshOwnerIndex,
} = require("../family/household-recipe-index-store");
const {
  eraseUidFromRecipeShares,
  probeRecipeShares,
  reconcileShares,
  recomputeShare,
  syncHouseholdShares,
} = require("../family/household-recipe-share-store");
const { grantRef, syncWeekGrants } = require("../family/household-recipe-access-store");
const { handleHouseholdWritten } = require("../family/on-household-written");
/* eslint-enable @typescript-eslint/no-require-imports */

const RUN = Date.now().toString(36);
const uid = (n: string) => `hrs-${RUN}-${n}`;
const ERIK = uid("erik");
const ANNA = uid("anna");
const TEEN = uid("teen");
const NOAGE = uid("noage");
const OUT = uid("outsider");
const NEW = uid("joiner");

// Wednesday of 2026-W50 at noon UTC.
const NOW = new Date(Date.UTC(2026, 11, 9, 12));
const WEEK = "2026-W50";
const FAR = "2027-W08"; // eleven weeks ahead: outside the window

let failed = 0;
function assert(cond: boolean, msg: string): void {
  console.log(`  ${cond ? "PASS" : "FAIL"}  ${msg}`);
  if (!cond) failed++;
}

async function refused(fn: () => Promise<unknown>, code: string, message?: string): Promise<boolean> {
  try {
    await fn();
    return false;
  } catch (err) {
    const e = err as { code?: string; message?: string };
    return e.code === code && (message === undefined || e.message === message);
  }
}

async function users(): Promise<void> {
  await db.doc(`users/${ERIK}`).set({ birthYear: 1985 });
  await db.doc(`users/${ANNA}`).set({ birthYear: 1988 });
  await db.doc(`users/${TEEN}`).set({ birthYear: 2012, isMinor: true });
  await db.doc(`users/${NOAGE}`).set({});
  await db.doc(`users/${NEW}`).set({ isMinor: false });
}

async function household(hid: string, members: string[]): Promise<DocumentData> {
  const data = { memberUserIds: members, createdBy: members[0] };
  await db.doc(`households/${hid}`).set(data);
  return data;
}

function recipeDoc(title: string, updatedAtMs: number, extra: DocumentData = {}): DocumentData {
  return {
    core: {
      title,
      ingredients: ["1 st lök"],
      description: "privat",
      mealType: "Middag",
      tagResult: { generatorVersion: "2.4.5", allergenStatus: {} },
      updatedAt: Timestamp.fromMillis(updatedAtMs),
      ...extra,
    },
  };
}

async function recipe(owner: string, id: string, title: string, at: number, extra: DocumentData = {}) {
  await db.doc(`users/${owner}/recipes/${id}`).set(recipeDoc(title, at, extra));
}

/** A recipe write as the trigger sees it: the write, then its mark. */
async function edit(owner: string, id: string, after: DocumentData | null): Promise<void> {
  const ref = db.doc(`users/${owner}/recipes/${id}`);
  const before = (await ref.get()).data() ?? null;
  if (after === null) await ref.delete();
  else await ref.set(after);
  await markHouseholdIndexDirty(db, owner, id, before, after);
}

async function data(path: string): Promise<DocumentData | undefined> {
  const snap = await db.doc(path).get();
  return snap.exists ? snap.data() : undefined;
}

const share = (owner: string) => data(`recipe_household_share/${owner}`);
const index = (owner: string) => data(`recipe_household_index/${owner}`);
const call = (caller: string, householdId: string, on: boolean, now = NOW) =>
  setHouseholdRecipeShareWithDeps(db, caller, { householdId, on }, now);

async function turningOnBuildsShareIndexAndConsent(): Promise<void> {
  const hid = uid("h-on");
  await household(hid, [ERIK, ANNA, TEEN, NOAGE]);
  await recipe(ERIK, "r1", "Gryta", 1000);
  await recipe(ERIK, "r2", "Soppa", 2000, { embeddedParts: [{ status: "missing", sourceIngredients: ["x"] }] });
  const res = await call(ERIK, hid, true);
  assert(res.on === true && res.indexReady === true && res.householdIds[0] === hid, "on: answered");
  const h = await data(`households/${hid}`);
  assert(JSON.stringify(h?.recipeSharerIds) === JSON.stringify([ERIK]), "on: the household lists the sharer");
  const s = await share(ERIK);
  assert(JSON.stringify(s?.readerIds) === JSON.stringify([ANNA]), "on: only the adult of known age reads");
  assert(s?.building === undefined && s?.hasDirty === false, "on: the build released its lease");
  const i = await index(ERIK);
  assert(i?.count === 2 && i?.truncated === false && i?.tagVersion === "2.4.5", "on: index built");
  assert(i?.recipes?.r1?.core?.title === "Gryta" && i?.recipes?.r1?.core?.description === undefined,
    "on: rows hold the locked keys only");
  assert(JSON.stringify(i?.recipes?.r2?.core?.embeddedParts) === '[{"status":"missing"}]', "on: part status only");
  const consent = await data(`audit_logs/${shareConsentDocId(ERIK, hid)}`);
  assert(consent?.operation === "consent_granted" && consent?.resourceId === hid &&
    consent?.userIdHash !== undefined && consent?.userId === undefined, "on: consent row, pseudonymous");
}

async function refusals(): Promise<void> {
  const hid = uid("h-refuse");
  await household(hid, [ERIK, TEEN, NOAGE]);
  assert(await refused(() => call(TEEN, hid, true), "permission-denied", "adult-only"), "a teen may not share");
  assert(await refused(() => call(NOAGE, hid, true), "permission-denied", "adult-only"),
    "someone of unknown age may not share");
  assert(await refused(() => call(OUT, hid, true), "permission-denied", "Not allowed."), "a non-member may not");
  assert(await refused(() => call(ERIK, uid("h-none"), true), "permission-denied", "Not allowed."),
    "a missing household answers as a non-member");
  const off = await call(TEEN, hid, false);
  assert(off.on === false && (await share(TEEN)) === undefined, "a teen may turn off, which creates nothing");
}

async function secondPassCatchesEditsDuringBuild(): Promise<void> {
  const owner = uid("o-build");
  await recipe(owner, "a", "A", 1);
  await recipe(owner, "b", "B", 2);
  await recipe(owner, "c", "C", 3);
  await db.doc(`recipe_household_share/${owner}`).set({
    householdIds: ["x"], readerIds: [], dirty: {}, hasDirty: false,
    building: { token: "t1", at: Timestamp.fromDate(NOW) },
  });
  const res = await rebuildIndex(db, owner, NOW, "t1", async () => {
    await edit(owner, "b", recipeDoc("B ändrad", 4));
    await edit(owner, "c", null);
    await edit(owner, "d", recipeDoc("D ny", 5));
  });
  const i = await index(owner);
  assert(res.status === "built", "build: built");
  assert(i?.recipes?.b?.core?.title === "B ändrad", "second pass: an edit during the build lands");
  assert(i?.recipes?.c === undefined, "second pass: a deletion during the build lands");
  assert(i?.recipes?.d?.core?.title === "D ny", "second pass: a recipe created during the build lands");
  const s = await share(owner);
  assert(Object.keys(s?.dirty ?? {}).length === 0 && s?.hasDirty === false && s?.building === undefined,
    "second pass: its marks and the lease cleared");
  const stale = await rebuildIndex(db, owner, NOW, "not-the-lease");
  assert(stale.status === "superseded", "a build without the lease writes nothing");
}

async function minutePass(): Promise<void> {
  const hid = uid("h-minute");
  await household(hid, [ERIK, ANNA]);
  const owner = uid("o-minute");
  await db.doc(`users/${owner}`).set({ birthYear: 1980 });
  await db.doc(`households/${hid}`).set({ memberUserIds: [owner, ANNA], createdBy: owner });
  await recipe(owner, "m1", "Ett", 1);
  await recipe(owner, "m2", "Två", 2);
  await call(owner, hid, true);
  await edit(owner, "m1", recipeDoc("Ett nytt", 3));
  assert((await share(owner))?.hasDirty === true, "an edit marks the share");
  await refreshDirtyIndexes(db, NOW);
  let i = await index(owner);
  assert(i?.recipes?.m1?.core?.title === "Ett nytt", "the minute pass writes the edit");
  assert((await share(owner))?.hasDirty === false, "and clears its mark");
  const before = (i?.updatedAt as Timestamp).toMillis();
  await edit(owner, "m2", recipeDoc("Två", 2, { description: "bara anteckningen" }));
  assert((await share(owner))?.hasDirty === false, "a change outside the row marks nothing");
  await markRecipeDirty(db, owner, "m2");
  const status = await refreshOwnerIndex(db, owner, NOW);
  i = await index(owner);
  assert(status === "unchanged" && (i?.updatedAt as Timestamp).toMillis() === before,
    "a mark whose row is the same leaves the index unwritten");
  await edit(owner, "m2", null);
  await refreshDirtyIndexes(db, NOW);
  i = await index(owner);
  assert(i?.recipes?.m2 === undefined && i?.count === 1, "a deleted recipe leaves the index");
}

async function shortOnTimeDefersTheBuild(): Promise<void> {
  const hid = uid("h-defer");
  const owner = uid("o-defer");
  await db.doc(`users/${owner}`).set({ birthYear: 1980 });
  await db.doc(`households/${hid}`).set({ memberUserIds: [owner, ANNA], createdBy: owner });
  await recipe(owner, "d1", "Ett", 1);
  await call(owner, hid, true);
  await db.doc(`recipe_household_index/${owner}`).delete();
  await markRecipeDirty(db, owner, "d1");
  const short = await refreshOwnerIndex(db, owner, NOW, Date.now() + REBUILD_RESERVE_MS - 5000);
  let s = await share(owner);
  assert(short === "deferred" && (await index(owner)) === undefined && s?.hasDirty === true && s?.building === undefined,
    "too little time left: the build waits, the mark stays, no lease taken");
  const late = await rebuildIndex(db, owner, NOW, undefined, undefined, Date.now() - 1);
  s = await share(owner);
  assert(late.status === "deferred" && (await index(owner)) === undefined && s?.building === undefined,
    "a read past the deadline gives up its lease and writes nothing");
  const enough = await refreshOwnerIndex(db, owner, NOW, Date.now() + REBUILD_RESERVE_MS + 30_000);
  assert(enough === "rebuild" && (await index(owner))?.recipes?.d1?.core?.title === "Ett",
    "with time left the deferred build lands");
}

async function lastChangeLands(): Promise<void> {
  const owner = uid("o-last");
  await recipe(owner, "x", "v0", 1);
  await db.doc(`recipe_household_share/${owner}`).set({ householdIds: ["h"], readerIds: [], dirty: {}, hasDirty: false });
  await rebuildIndex(db, owner, NOW);
  for (let v = 1; v <= 5; v++) {
    const pass = refreshOwnerIndex(db, owner, NOW);
    await edit(owner, "x", recipeDoc(`v${v}`, 1 + v));
    await pass;
  }
  await refreshOwnerIndex(db, owner, NOW);
  const i = await index(owner);
  const s = await share(owner);
  assert(i?.recipes?.x?.core?.title === "v5" && s?.hasDirty === false,
    "edits racing the pass: once it settles the index holds the last one");
}

async function marksPastOneBatchWait(): Promise<void> {
  const owner = uid("o-batch");
  await recipe(owner, "k", "K", 1);
  await db.doc(`recipe_household_share/${owner}`).set({ householdIds: ["h"], readerIds: [], dirty: {}, hasDirty: false });
  await rebuildIndex(db, owner, NOW);
  const dirty: Record<string, Timestamp> = {};
  for (let n = 0; n < 201; n++) dirty[`gone-${String(n).padStart(3, "0")}`] = Timestamp.fromDate(NOW);
  await db.doc(`recipe_household_share/${owner}`).update({ dirty, hasDirty: true });
  await refreshOwnerIndex(db, owner, NOW);
  const s = await share(owner);
  assert(JSON.stringify(Object.keys(s?.dirty ?? {})) === '["gone-200"]' && s?.hasDirty === true,
    "a pass clears only the marks it read; the rest wait for the next");
}

async function newerTaggerRebuilds(): Promise<void> {
  const owner = uid("o-tag");
  await recipe(owner, "p", "P", 1);
  await recipe(owner, "q", "Q", 2);
  await db.doc(`recipe_household_share/${owner}`).set({ householdIds: ["h"], readerIds: [], dirty: {}, hasDirty: false });
  await rebuildIndex(db, owner, NOW);
  // A row out of step that only a full build would put right.
  await db.doc(`recipe_household_index/${owner}`).update({ "recipes.q.core.title": "fel" });
  await edit(owner, "p", recipeDoc("P", 3, { tagResult: { generatorVersion: "2.4.6", allergenStatus: {} } }));
  const status = await refreshOwnerIndex(db, owner, NOW);
  const i = await index(owner);
  assert(status === "rebuild" && i?.tagVersion === "2.4.6", "a newer tagger version rebuilds the index");
  assert(i?.recipes?.q?.core?.title === "Q", "the rebuild rewrote every row");
}

async function nonSharerPaysNothing(): Promise<void> {
  const owner = uid("o-none");
  const marked = await markRecipeDirty(db, owner, "r");
  assert(marked === "not-sharing" && (await share(owner)) === undefined, "a non-sharer's mark writes nothing");
}

async function shareBasisAndTurningOff(): Promise<void> {
  const hid = uid("h-basis");
  const owner = uid("o-basis");
  await db.doc(`users/${owner}`).set({ birthYear: 1980 });
  await db.doc(`households/${hid}`).set({ memberUserIds: [owner, ANNA], createdBy: owner });
  await recipe(owner, "s1", "S1", 1);
  const dish = (id: string) => ({ id, day: "mon", slot: "middag", recipeId: "s1", recipeOwnerId: owner });
  const annaAdds = async (key: string, entries: unknown[]) => {
    const after = { entries, householdId: hid };
    await db.doc(`households/${hid}/weeks/${key}`).set(after);
    await syncWeekGrants(db, { householdId: hid, weekKey: key, before: undefined, after, personUid: ANNA, now: NOW });
  };
  await annaAdds(WEEK, [dish("e1")]);
  const notSharing = await grantRef(db, owner, "s1").get();
  assert(!notSharing.exists, "not sharing: another member's dish opens nothing");
  await call(owner, hid, true);
  await annaAdds(WEEK, [dish("e1")]);
  await annaAdds(FAR, [dish("e2")]);
  let g = (await grantRef(db, owner, "s1").get()).data();
  assert(g?.byHousehold?.[hid]?.weeks?.[WEEK] === "share" && g?.byHousehold?.[hid]?.weeks?.[FAR] === "share",
    "sharing: another member's dish gets the share basis");
  assert(JSON.stringify(g?.readerIds) === JSON.stringify([ANNA]), "sharing: the open week gives readers");
  await call(owner, hid, false);
  g = (await grantRef(db, owner, "s1").get()).data();
  assert(g?.byHousehold?.[hid]?.weeks?.[WEEK] === "share" && g?.byHousehold?.[hid]?.weeks?.[FAR] === undefined,
    "off: the open week stays, the week not yet open is dropped");
  assert((await share(owner)) === undefined && (await index(owner)) === undefined, "off: share and index deleted");
  const h = await data(`households/${hid}`);
  assert(Array.isArray(h?.recipeSharerIds) && h?.recipeSharerIds.length === 0, "off: the household no longer lists them");
  const consent = await data(`audit_logs/${shareConsentDocId(owner, hid)}`);
  assert(consent?.operation === "consent_revoked", "off: the consent row says revoked");
  await recipe(owner, "s2", "S2", 2);
  const other = { id: "e3", day: "tue", slot: "middag", recipeId: "s2", recipeOwnerId: owner };
  await annaAdds(WEEK, [dish("e1"), other]);
  await annaAdds("2026-W51", [dish("e4")]);
  g = (await grantRef(db, owner, "s1").get()).data();
  assert(g?.byHousehold?.[hid]?.weeks?.[WEEK] === "share" && JSON.stringify(g?.readerIds) === JSON.stringify([ANNA]),
    "off, open week saved again: its recorded share basis and readers stay");
  assert(g?.byHousehold?.[hid]?.weeks?.["2026-W51"] === undefined, "off: the dish in a new week gets no basis");
  assert(!(await grantRef(db, owner, "s2").get()).exists, "off: a dish added after turning off opens nothing");
  const after = await recomputeShare(db, owner, NOW);
  assert(after.created === false && (await share(owner)) === undefined, "a recompute never turns sharing back on");
}

async function twoHouseholds(): Promise<void> {
  const h1 = uid("h-two-1");
  const h2 = uid("h-two-2");
  const owner = uid("o-two");
  await db.doc(`users/${owner}`).set({ birthYear: 1980 });
  await db.doc(`households/${h1}`).set({ memberUserIds: [owner, ANNA], createdBy: owner });
  await db.doc(`households/${h2}`).set({ memberUserIds: [owner, NEW], createdBy: owner });
  await recipe(owner, "t", "T", 1);
  await call(owner, h1, true);
  await call(owner, h2, true);
  let s = await share(owner);
  assert(JSON.stringify(s?.readerIds) === JSON.stringify([ANNA, NEW].sort()), "two households: both read");
  await call(owner, h1, false);
  s = await share(owner);
  assert(JSON.stringify(s?.readerIds) === JSON.stringify([NEW]) && (await index(owner)) !== undefined,
    "off in one: the other keeps reading and the index stays");
}

async function leavingAndJoining(): Promise<void> {
  const hid = uid("h-leave");
  const owner = uid("o-leave");
  await db.doc(`users/${owner}`).set({ birthYear: 1980 });
  await household(hid, [owner, ANNA]);
  await recipe(owner, "l", "L", 1);
  await call(owner, hid, true);
  const withSharer = await data(`households/${hid}`);
  const joined = { ...withSharer, memberUserIds: [owner, ANNA, NEW, TEEN] };
  await db.doc(`households/${hid}`).set(joined);
  await handleHouseholdWritten(db, hid, withSharer, joined);
  let s = await share(owner);
  assert(JSON.stringify(s?.readerIds) === JSON.stringify([ANNA, NEW].sort()),
    "a joining adult reads, a joining teen does not");
  const annaLeft = { ...joined, memberUserIds: [owner, NEW, TEEN] };
  await db.doc(`households/${hid}`).set(annaLeft);
  // The emulator refuses the week scrub's descending key scan, so the
  // departure runs the share half `handleHouseholdWritten` calls.
  await syncHouseholdShares(db, joined, annaLeft, NOW);
  s = await share(owner);
  assert(JSON.stringify(s?.readerIds) === JSON.stringify([NEW]), "a leaver stops reading");
  const ownerLeft = { ...annaLeft, memberUserIds: [NEW, TEEN] };
  await db.doc(`households/${hid}`).set(ownerLeft);
  await syncHouseholdShares(db, annaLeft, ownerLeft, NOW);
  const h = await data(`households/${hid}`);
  assert(!(h?.recipeSharerIds ?? []).includes(owner), "a sharer who leaves stops sharing there");
  assert((await share(owner)) === undefined && (await index(owner)) === undefined,
    "with no household left, share and index go");
}

async function mondayPass(): Promise<void> {
  const hid = uid("h-monday");
  const owner = uid("o-monday");
  await db.doc(`users/${owner}`).set({ birthYear: 1980 });
  await household(hid, [owner, ANNA]);
  await recipe(owner, "w", "W", 1);
  await call(owner, hid, true);
  // A lost trigger: an outsider left on the readers, and the index gone.
  await db.doc(`recipe_household_share/${owner}`).update({ readerIds: [ANNA, OUT] });
  await db.doc(`recipe_household_index/${owner}`).delete();
  const res = await reconcileShares(db, NOW);
  const s = await share(owner);
  assert(res.failed === 0 && JSON.stringify(s?.readerIds) === JSON.stringify([ANNA]),
    "Monday: readers checked against the household");
  assert((await index(owner))?.count === 1, "Monday: a share without its index gets one");
}

async function erasure(): Promise<void> {
  const hid = uid("h-erase");
  const owner = uid("o-erase");
  const reader = uid("r-erase");
  await db.doc(`users/${owner}`).set({ birthYear: 1980 });
  await db.doc(`users/${reader}`).set({ birthYear: 1980 });
  await household(hid, [owner, reader]);
  await recipe(owner, "e", "E", 1);
  await recipe(reader, "f", "F", 1);
  await call(owner, hid, true);
  await call(reader, hid, true);
  assert(await probeRecipeShares(db, reader) > 0, "probe sees residue before erasure");
  await eraseUidFromRecipeShares(db, reader);
  assert(await probeRecipeShares(db, reader) === 0, "probe: nothing left after erasure");
  const s = await share(owner);
  assert(!(s?.readerIds ?? []).includes(reader) && !(s?.readers?.[hid] ?? []).includes(reader),
    "the erased user no longer reads others' shares");
  assert((await share(reader)) === undefined && (await index(reader)) === undefined,
    "the erased user's own share and index are gone");
  const h = await data(`households/${hid}`);
  assert(JSON.stringify(h?.recipeSharerIds) === JSON.stringify([owner]), "the household no longer lists them");
}

async function main(): Promise<void> {
  await users();
  await turningOnBuildsShareIndexAndConsent();
  await refusals();
  await secondPassCatchesEditsDuringBuild();
  await minutePass();
  await shortOnTimeDefersTheBuild();
  await lastChangeLands();
  await marksPastOneBatchWait();
  await newerTaggerRebuilds();
  await nonSharerPaysNothing();
  await shareBasisAndTurningOff();
  await twoHouseholds();
  await leavingAndJoining();
  await mondayPass();
  await erasure();
  console.log(failed === 0 ? "\nAll passed" : `\n${failed} FAILED`);
  if (failed > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
