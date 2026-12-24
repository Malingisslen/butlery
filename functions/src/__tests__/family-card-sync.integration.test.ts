/**
 * BUT-2537: a rating anyone in the household gives reaches the recipe's owner,
 * and an erased rating leaves it, against the Firestore emulator.
 *
 * Run: FIRESTORE_EMULATOR_HOST=localhost:8080 \
 *   ts-node src/__tests__/family-card-sync.integration.test.ts
 */

import { DocumentData, getFirestore } from "firebase-admin/firestore";

process.env.FIRESTORE_EMULATOR_HOST =
  process.env.FIRESTORE_EMULATOR_HOST ?? "localhost:8080";
process.env.GCLOUD_PROJECT = "butlery-test-family-card-sync";

/* eslint-disable @typescript-eslint/no-require-imports */
// Starts the app itself, so it comes before the first getFirestore().
const index = require("../index");
const { changesFamilyCard, refreshFamilyCard, syncFamilyCard } = require("../family/family-card-sync");
/* eslint-enable @typescript-eslint/no-require-imports */
const db = getFirestore();

const RUN = Date.now().toString(36);
const ERIK = `fcs-${RUN}-erik`;
const KIM = `fcs-${RUN}-kim`;
const ANNA = `fcs-${RUN}-anna`;
const OUT = `fcs-${RUN}-out`;

let failed = 0;
function assert(cond: boolean, msg: string): void {
  console.log(`  ${cond ? "PASS" : "FAIL"}  ${msg}`);
  if (!cond) failed++;
}

const recipeRef = (uid: string, rid: string) => db.doc(`users/${uid}/recipes/${rid}`);
const coreOf = async (uid: string, rid: string): Promise<DocumentData> =>
  (await recipeRef(uid, rid).get()).data()?.core ?? {};

const household = (uids: string[]) =>
  ({ memberUserIds: uids, members: uids.map((userId) => ({ userId })) });

async function rate(hid: string, rid: string, by: string, stars: unknown): Promise<DocumentData> {
  const row = { householdId: hid, recipeId: rid, memberId: by, memberType: "user", stars };
  await db.doc(`family_ratings/${hid}_${rid}_${by}`).set(row);
  return row;
}

async function partnersRatingReachesTheOwner(): Promise<void> {
  const hid = `h1-${RUN}`;
  const rid = `r1-${RUN}`;
  await db.doc(`households/${hid}`).set(household([ERIK, ANNA]));
  await recipeRef(ERIK, rid).set({ core: { title: "Gryta", ownLatestStars: 5 }, rev: 3 });
  await recipeRef(OUT, rid).set({ core: { title: "Annans" } });
  await rate(hid, rid, ERIK, 5);
  const row = await rate(hid, rid, ANNA, 2);
  assert(await syncFamilyCard(db, row) === 1, "one recipe is written");
  const core = await coreOf(ERIK, rid);
  assert(core.familyLowest === 2 && core.familyAverage === 3.5 && core.familyRatingCount === 2,
    "Anna's two stars are on Erik's recipe");
  assert(core.title === "Gryta" && core.ownLatestStars === 5, "nothing else on the recipe changed");
  assert((await coreOf(OUT, rid)).familyLowest === undefined, "a non-member's recipe is left alone");
  assert(!(await recipeRef(ANNA, rid).get()).exists, "no recipe is created for Anna");
  assert(await syncFamilyCard(db, row) === 0, "a re-run writes nothing");

  await rate(hid, rid, ANNA, 4);
  await syncFamilyCard(db, row);
  assert((await coreOf(ERIK, rid)).familyLowest === 4, "raised to four, the lowest is four");

  await db.doc(`family_ratings/${hid}_${rid}_${ANNA}`).delete();
  await db.doc(`family_ratings/${hid}_${rid}_${ERIK}`).delete();
  await syncFamilyCard(db, row);
  const empty = await coreOf(ERIK, rid);
  assert(empty.familyLowest === null && empty.familyAverage === null &&
    empty.familyRatingCount === null, "with every rating erased the recipe says none");
}

async function badRowsAreSkipped(): Promise<void> {
  const hid = `h2-${RUN}`;
  const rid = `r2-${RUN}`;
  await db.doc(`households/${hid}`).set(household([KIM]));
  await recipeRef(KIM, rid).set({ core: { title: "Soppa" } });
  await rate(hid, rid, KIM, "1");
  await rate(hid, rid, ANNA, 0);
  const row = await rate(hid, rid, OUT, 3);
  await syncFamilyCard(db, row);
  const core = await coreOf(KIM, rid);
  assert(core.familyLowest === 3 && core.familyRatingCount === 1, "only 1 to 5 stars count");
  for (const bad of [undefined, {}, { householdId: hid }, { householdId: "a/b", recipeId: rid },
    { householdId: `gone-${RUN}`, recipeId: rid }]) {
    assert(await syncFamilyCard(db, bad) === 0, `nothing for ${JSON.stringify(bad)}`);
  }
  await refreshFamilyCard({ householdId: 7 });
  let passedOn = false;
  await refreshFamilyCard(row, failing("unavailable")).catch(() => { passedOn = true; });
  assert(passedOn, "a failed write is passed on, so the trigger runs again");
  await refreshFamilyCard(row, failing(3));
  assert(true, "a write Firestore never accepts is not tried again");
  assert(changesFamilyCard({ stars: 3 }, { stars: 2 }) && !changesFamilyCard({ stars: 3 }, { stars: 3 }),
    "only a changed star value asks for a new card");
}

function failing(code: unknown) {
  return { runTransaction: () => Promise.reject(Object.assign(new Error("no"), { code })) };
}

async function otherHouseholdLeavesTheRecipeAlone(): Promise<void> {
  const [home, other, rid] = [`h3-${RUN}`, `h4-${RUN}`, `r3-${RUN}`];
  const uid = `fcs-${RUN}-two`;
  for (const hid of [home, other]) await db.doc(`households/${hid}`).set(household([uid, ANNA]));
  await db.doc(`users/${uid}/settings/preferences`).set({ homeHouseholdId: home });
  await recipeRef(uid, rid).set({ core: { title: "Paj" } });
  await syncFamilyCard(db, await rate(home, rid, ANNA, 2));
  await syncFamilyCard(db, await rate(other, rid, ANNA, 5));
  assert((await coreOf(uid, rid)).familyLowest === 2,
    "the verdict of the household that is not the person's home does not replace it");
}

async function triggersWriteTheCard(): Promise<void> {
  const [hid, rid, uid] = [`h5-${RUN}`, `r5-${RUN}`, `fcs-${RUN}-trig`];
  await db.doc(`households/${hid}`).set(household([uid, ANNA]));
  await recipeRef(uid, rid).set({ core: { title: "Gratäng" } });
  const ref = db.doc(`family_ratings/${hid}_${rid}_${ANNA}`);
  const lowest = async () => (await coreOf(uid, rid)).familyLowest;

  await rate(hid, rid, ANNA, 4);
  const first = await ref.get();
  await index.onFamilyRatingCreated.run({ data: first });
  assert(await lowest() === 4, "an adult's new rating reaches the recipe through the trigger");
  await rate(hid, rid, ANNA, 1);
  const second = await ref.get();
  await index.onFamilyRatingUpdated.run({ data: { before: first, after: second } });
  assert(await lowest() === 1, "and a changed one");
  await ref.delete();
  await index.onFamilyRatingDeleted.run({ data: second });
  assert(await lowest() === null, "and an erased one leaves it");
}

async function badIdsAreNotRetried(): Promise<void> {
  const triggers = [index.onFamilyRatingCreated, index.onFamilyRatingUpdated, index.onFamilyRatingDeleted];
  assert(triggers.every((t) => t.__endpoint.eventTrigger.retry === true), "all three triggers retry");
  for (const recipeId of ["a/b", "__x__", "r".repeat(1600), "", 7]) {
    const data = { memberType: "profile", householdId: `h1-${RUN}`, recipeId, stars: 3 };
    let threw = false;
    await index.onFamilyRatingCreated.run({ data: { data: () => data } }).catch(() => { threw = true; });
    assert(!threw, `a rating of ${JSON.stringify(recipeId).slice(0, 12)} is dropped, not tried again`);
  }
}

async function main(): Promise<void> {
  await partnersRatingReachesTheOwner();
  await badRowsAreSkipped();
  await otherHouseholdLeavesTheRecipeAlone();
  await triggersWriteTheCard();
  await badIdsAreNotRetried();
  console.log(failed === 0 ? "\nAll passed" : `\n${failed} FAILED`);
  if (failed > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
