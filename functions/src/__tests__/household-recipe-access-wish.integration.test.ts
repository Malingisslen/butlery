/**
 * Integration test, hushållet del 6: read access from the owner's own dish
 * wish (`onHouseholdDishWishCreated` -> `grantFromWish`) and how it meets
 * del 3a's week grants, against the Firestore emulator.
 *
 * - An own wish opens the recipe to the other members for 14 days from its
 *   creation, with no week holding it. The trigger's wrapper takes the
 *   creation from the snapshot's `createTime`, else from the event's time.
 * - Another member's wish, a forged owner, a missing recipe or an owner who
 *   is not a member open nothing. (A heart is an update and does not wake the
 *   trigger: on-household-dish-wish-created.test.ts checks the event type.)
 * - A redelivered event for a wish the cap deleted, and an event for a wish
 *   since deleted and created again, open nothing.
 *
 * The flows below the trigger cases call `grantFromWish` with a fixed clock
 * and a real wish document's `createTime`; the trigger cases run on the
 * wall clock, since the wish time is the document's real creation.
 * - A week write keeps the wish time; the Monday pass removes a passed one,
 *   and the grant when nothing else is left.
 * - A dish put in a week while the wish lasts keeps that week open after the
 *   wish time has passed, and a week beyond the window opens when the Monday
 *   pass finds it within the window; a copy on to another week after that
 *   inherits nothing; a dish put in a week after the wish time gets nothing.
 *   A dish already in a week before the wish gets the basis at that week's
 *   next save while the wish lasts.
 *
 * Run: FIRESTORE_EMULATOR_HOST=localhost:8080 \
 *   ts-node src/__tests__/household-recipe-access-wish.integration.test.ts
 */

import { DocumentData, Timestamp, getFirestore } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";

process.env.FIRESTORE_EMULATOR_HOST =
  process.env.FIRESTORE_EMULATOR_HOST ?? "localhost:8080";
if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-household-recipe-access-wish" });
}
const db = getFirestore();

/* eslint-disable @typescript-eslint/no-require-imports */
const { handleHouseholdWeekWritten } = require("../family/on-household-week-written");
const {
  handleHouseholdDishWishCreated,
  onHouseholdDishWishCreated,
  HOUSEHOLD_DISH_WISH_CAP,
} = require("../family/on-household-dish-wish-created");
const {
  activateDueGrants,
  grantFromWish,
  grantRef,
} = require("../family/household-recipe-access-store");
const { weekUntilMs } = require("../family/household-recipe-access");
/* eslint-enable @typescript-eslint/no-require-imports */

const RUN = Date.now().toString(36);
const DAY = 24 * 60 * 60 * 1000;
const uid = (n: string) => `hrw-${RUN}-${n}`;
const ERIK = uid("erik");
const ANNA = uid("anna");
const TEEN = uid("teen");

// Wednesday of 2026-W50 at noon UTC; the wish lasts to Wednesday 2026-W52.
const NOW = new Date(Date.UTC(2026, 11, 9, 12));
const WISH_UNTIL = NOW.getTime() + 14 * DAY;
const WEEK = "2026-W50";
const W52 = "2026-W52";
const AFTER = "2027-W01";
const FAR = "2027-W08"; // eleven weeks ahead: outside the window
const PERSON = (id: string) => ({ authType: "api_key", authId: id });

let failed = 0;
function assert(cond: boolean, msg: string): void {
  console.log(`  ${cond ? "PASS" : "FAIL"}  ${msg}`);
  if (!cond) failed++;
}

async function household(hid: string, members: string[]): Promise<void> {
  await db.doc(`households/${hid}`).set({ memberUserIds: members, createdBy: members[0] });
}

async function recipe(owner: string, recipeId: string): Promise<void> {
  await db.doc(`users/${owner}/recipes/${recipeId}`).set({ core: { title: recipeId } });
}

interface SeededWish {
  wishId: string;
  data: DocumentData;
  createTime: Timestamp;
}

/** Writes a wish document and returns it with the server's create time. */
async function seedWish(
  hid: string, owner: string, recipeId: string, writer: string, proposedBy = writer,
): Promise<SeededWish> {
  const wishId = `${owner}_${recipeId}`;
  const data = {
    recipeId, recipeOwnerId: owner, recipeTitle: recipeId, proposedBy,
    votedInBy: [writer], forProfileIds: [], contributorUserIds: [writer],
    createdAt: Timestamp.now(), updatedAt: Timestamp.now(),
  };
  const ref = db.doc(`households/${hid}/dish_wishes/${wishId}`);
  await ref.set(data);
  const createTime = (await ref.get()).createTime as Timestamp;
  return { wishId, data, createTime };
}

/** The trigger's core for [seeded], as the event for that creation would call it. */
function deliver(hid: string, seeded: SeededWish, writer: string): Promise<boolean> {
  return handleHouseholdDishWishCreated(db, { householdId: hid, wishId: seeded.wishId }, {
    wish: seeded.data, auth: PERSON(writer), createTime: new Date(seeded.createTime.toMillis()),
    now: new Date(),
  });
}

/** Seeds and delivers a wish written by [writer]. */
async function wishViaTrigger(
  hid: string, owner: string, recipeId: string, writer: string, proposedBy = writer,
): Promise<SeededWish> {
  const seeded = await seedWish(hid, owner, recipeId, writer, proposedBy);
  await deliver(hid, seeded, writer);
  return seeded;
}

/**
 * The owner's own wish, opened on the fixed clock: a real wish document, and
 * a wish time of [at] plus 14 days.
 */
async function wish(hid: string, owner: string, recipeId: string, at = NOW): Promise<boolean> {
  const seeded = await seedWish(hid, owner, recipeId, owner);
  return grantFromWish(db, {
    householdId: hid, ownerId: owner, recipeId, wishId: seeded.wishId,
    wishCreatedAt: new Date(seeded.createTime.toMillis()), wishUntil: new Date(at.getTime() + 14 * DAY), now: at,
  });
}

function dish(id: string, recipeId: string, owner: string) {
  return { id, day: "mon", slot: "middag", recipeId, recipeTitle: recipeId, recipeOwnerId: owner };
}

async function writeWeek(
  hid: string, key: string, entries: unknown[], writer: string, now = NOW,
): Promise<void> {
  const ref = db.doc(`households/${hid}/weeks/${key}`);
  const before = (await ref.get()).data();
  const after = { userId: hid, householdId: hid, entries, revId: RUN };
  await ref.set(after);
  await handleHouseholdWeekWritten(db, { householdId: hid, weekKey: key }, before, after,
    PERSON(writer), now);
}

async function grant(owner: string, recipeId: string): Promise<DocumentData | undefined> {
  const snap = await grantRef(db, owner, recipeId).get();
  return snap.exists ? snap.data() : undefined;
}

function until(g: DocumentData | undefined, reader: string): number | null {
  const t = g?.readerUntil?.[reader];
  return t instanceof Timestamp ? t.toMillis() : null;
}

function wishUntilOf(g: DocumentData | undefined, hid: string): number | null {
  const t = g?.byHousehold?.[hid]?.wishUntil;
  return t instanceof Timestamp ? t.toMillis() : null;
}

async function ownWishOpensWithoutWeek(): Promise<void> {
  const hid = uid("h-own");
  await household(hid, [ERIK, ANNA, TEEN]);
  await recipe(ERIK, "r-own");
  const written = await wish(hid, ERIK, "r-own");
  const g = await grant(ERIK, "r-own");
  assert(written === true, "the grant is written");
  assert(until(g, ANNA) === WISH_UNTIL && until(g, TEEN) === WISH_UNTIL,
    "an own wish in no week opens the recipe to the members, teens included, for 14 days");
  assert(until(g, ERIK) === null, "the owner is not a reader of their own recipe");
  assert(wishUntilOf(g, hid) === WISH_UNTIL &&
    JSON.stringify(g?.byHousehold?.[hid]?.weeks) === "{}",
  "the grant stores the wish time and no week");
  assert(g?.extendAfter?.toMillis() === Date.UTC(2026, 11, 14),
    "the Monday pass comes back next Monday");
}

async function othersOpenNothing(): Promise<void> {
  const hid = uid("h-forge");
  await household(hid, [ERIK, ANNA]);
  await recipe(ERIK, "r-other");
  await recipe(ERIK, "r-forged");
  await wishViaTrigger(hid, ERIK, "r-other", ANNA);
  assert(await grant(ERIK, "r-other") === undefined, "another member's wish for the owner's recipe opens nothing");
  await wishViaTrigger(hid, ERIK, "r-forged", ANNA, ERIK);
  assert(await grant(ERIK, "r-forged") === undefined,
    "a wish naming the owner as proposer, written by someone else, opens nothing");
  await wishViaTrigger(hid, ERIK, "r-gone", ERIK);
  assert(await grant(ERIK, "r-gone") === undefined, "an own wish for a recipe that does not exist opens nothing");
  const outside = uid("h-outside");
  await household(outside, [ANNA]);
  await recipe(ERIK, "r-outside");
  await wishViaTrigger(outside, ERIK, "r-outside", ERIK);
  assert(await grant(ERIK, "r-outside") === undefined, "an owner who is not a member opens nothing");
}

async function weekWriteKeepsWish(): Promise<void> {
  const hid = uid("h-keep");
  await household(hid, [ERIK, ANNA]);
  await recipe(ERIK, "r-keep");
  await wish(hid, ERIK, "r-keep");
  await writeWeek(hid, WEEK, [dish("e1", "r-keep", ERIK)], ERIK);
  const g = await grant(ERIK, "r-keep");
  assert(wishUntilOf(g, hid) === WISH_UNTIL && g?.byHousehold?.[hid]?.weeks?.[WEEK] === "owner",
    "a week write keeps the wish time beside the week's basis");
  assert(until(g, ANNA) === WISH_UNTIL, "readers keep the later of the week's end and the wish time");
}

async function mondayPassEndsWish(): Promise<void> {
  const hid = uid("h-pass");
  await household(hid, [ERIK, ANNA]);
  await recipe(ERIK, "r-pass");
  await wish(hid, ERIK, "r-pass");
  await activateDueGrants(db, new Date(Date.UTC(2026, 11, 14, 3)));
  let g = await grant(ERIK, "r-pass");
  assert(until(g, ANNA) === WISH_UNTIL, "the Monday pass before the wish time keeps it");
  await activateDueGrants(db, new Date(Date.UTC(2026, 11, 28, 3)));
  g = await grant(ERIK, "r-pass");
  assert(g === undefined, "the Monday pass after the wish time removes it and the grant left empty");
}

async function wishedWeekOutlastsWish(): Promise<void> {
  const hid = uid("h-week");
  await household(hid, [ERIK, ANNA]);
  await recipe(ERIK, "r-week");
  await wish(hid, ERIK, "r-week");
  // Anna saves a suggestion that puts the wished dish in W52.
  await writeWeek(hid, W52, [dish("e1", "r-week", ERIK)], ANNA);
  let g = await grant(ERIK, "r-week");
  assert(g?.byHousehold?.[hid]?.weeks?.[W52] === "wish", "the week takes the wish basis");
  const afterWish = new Date(WISH_UNTIL + DAY);
  await activateDueGrants(db, afterWish);
  g = await grant(ERIK, "r-week");
  assert(wishUntilOf(g, hid) === null && until(g, ANNA) === weekUntilMs(W52),
    "after the wish time the reader keeps the whole week the dish is cooked");
  await writeWeek(hid, AFTER, [dish("e1", "r-week", ERIK)], ANNA, afterWish);
  g = await grant(ERIK, "r-week");
  assert(g?.byHousehold?.[hid]?.weeks?.[AFTER] === undefined && until(g, ANNA) === weekUntilMs(W52),
    "a copy on to another week after the wish time inherits nothing from the wished week");
}

async function farWeekOpensInWindow(): Promise<void> {
  const hid = uid("h-far");
  await household(hid, [ERIK, ANNA]);
  await recipe(ERIK, "r-far");
  await wish(hid, ERIK, "r-far");
  await writeWeek(hid, FAR, [dish("e1", "r-far", ERIK)], ANNA);
  let g = await grant(ERIK, "r-far");
  assert(g?.byHousehold?.[hid]?.weeks?.[FAR] === "wish" && until(g, ANNA) === WISH_UNTIL,
    "a week beyond the window takes the wish basis and gives no reader of its own yet");
  await activateDueGrants(db, new Date(WISH_UNTIL + DAY));
  g = await grant(ERIK, "r-far");
  assert(g !== undefined && wishUntilOf(g, hid) === null && until(g, ANNA) === null,
    "after the wish time the far week stays stored, still giving no reader");
  const activates = g?.extendAfter?.toMillis();
  assert(activates === Date.UTC(2026, 11, 28), "it carries the moment the week enters the window");
  await activateDueGrants(db, new Date(activates + 3 * 60 * 60 * 1000));
  g = await grant(ERIK, "r-far");
  assert(until(g, ANNA) === weekUntilMs(FAR), "the Monday pass opens the far week once it is within the window");
}

async function lateWeekGetsNothing(): Promise<void> {
  const hid = uid("h-late");
  await household(hid, [ERIK, ANNA]);
  await recipe(ERIK, "r-late");
  await wish(hid, ERIK, "r-late");
  const late = new Date(WISH_UNTIL + DAY);
  await writeWeek(hid, AFTER, [dish("e1", "r-late", ERIK)], ANNA, late);
  const g = await grant(ERIK, "r-late");
  assert(g === undefined, "a dish put in a week after the wish time gets nothing, and the spent grant goes");
}

async function dishBeforeWishAtNextSave(): Promise<void> {
  const hid = uid("h-before");
  await household(hid, [ERIK, ANNA]);
  await recipe(ERIK, "r-before");
  await writeWeek(hid, W52, [dish("e1", "r-before", ERIK)], ANNA);
  assert(await grant(ERIK, "r-before") === undefined, "Anna's dish of Erik's recipe opens nothing by itself");
  await wish(hid, ERIK, "r-before");
  let g = await grant(ERIK, "r-before");
  assert(g?.byHousehold?.[hid]?.weeks?.[W52] === undefined, "the wish alone gives the week no basis");
  await writeWeek(hid, W52, [{ ...dish("e1", "r-before", ERIK), day: "tue" }], ANNA);
  g = await grant(ERIK, "r-before");
  assert(g?.byHousehold?.[hid]?.weeks?.[W52] === "wish", "the week's next save while the wish lasts gives it the basis");
}

async function triggerOpensFromCreateTime(): Promise<void> {
  const hid = uid("h-trigger");
  await household(hid, [ERIK, ANNA]);
  await recipe(ERIK, "r-trigger");
  const seeded = await seedWish(hid, ERIK, "r-trigger", ERIK);
  const kept = await deliver(hid, seeded, ERIK);
  const g = await grant(ERIK, "r-trigger");
  const expected = seeded.createTime.toMillis() + 14 * DAY;
  assert(kept === true && until(g, ANNA) === expected && wishUntilOf(g, hid) === expected,
    "the trigger opens an own wish until its document's create time plus 14 days");
}

/** An event time carrying the create time's nanoseconds, as an RFC 3339 string can. */
function eventTime(t: Timestamp): string {
  const whole = new Date(t.seconds * 1000).toISOString().replace(".000Z", "");
  return `${whole}.${String(t.nanoseconds).padStart(9, "0")}Z`;
}

async function wrapperReadsCreateTime(): Promise<void> {
  for (const [name, withSnapTime] of [["snapshot", true], ["event time", false]] as const) {
    const hid = uid(`h-run-${withSnapTime}`);
    await household(hid, [ERIK, ANNA]);
    await recipe(ERIK, `r-run-${withSnapTime}`);
    // A create time in the second half of its millisecond, where rounding
    // and flooring differ; a wish is created again until one lands there.
    let seeded = await seedWish(hid, ERIK, `r-run-${withSnapTime}`, ERIK);
    for (let i = 0; i < 40 && seeded.createTime.nanoseconds % 1e6 < 5e5; i++) {
      await db.doc(`households/${hid}/dish_wishes/${seeded.wishId}`).delete();
      seeded = await seedWish(hid, ERIK, `r-run-${withSnapTime}`, ERIK);
    }
    assert(seeded.createTime.nanoseconds % 1e6 >= 5e5,
      `premise (${name}): the create time rounds up to the next millisecond`);
    await onHouseholdDishWishCreated.run({
      params: { householdId: hid, wishId: seeded.wishId },
      data: withSnapTime
        ? { data: () => seeded.data, createTime: seeded.createTime }
        : { data: () => seeded.data },
      authType: "api_key",
      authId: ERIK,
      time: eventTime(seeded.createTime),
    });
    const g = await grant(ERIK, `r-run-${withSnapTime}`);
    assert(wishUntilOf(g, hid) === seeded.createTime.toMillis() + 14 * DAY,
      `the wrapper takes the creation from the ${name}`);
  }
}

async function capDeletedRedeliveryOpensNothing(): Promise<void> {
  const hid = uid("h-capped");
  await household(hid, [ERIK, ANNA]);
  await recipe(ERIK, "r-capped");
  for (let i = 0; i < HOUSEHOLD_DISH_WISH_CAP; i++) {
    await seedWish(hid, ANNA, `a${String(i).padStart(2, "0")}`, ANNA);
  }
  const seeded = await seedWish(hid, ERIK, "r-capped", ERIK);
  const first = await deliver(hid, seeded, ERIK);
  const deleted = !(await db.doc(`households/${hid}/dish_wishes/${seeded.wishId}`).get()).exists;
  assert(first === false && deleted, "the 31st wish is deleted by the cap");
  const again = await deliver(hid, seeded, ERIK);
  assert(again === true && await grant(ERIK, "r-capped") === undefined,
    "a redelivered event for a wish the cap deleted passes the cap again and opens nothing");
}

async function recreatedWishIgnoresOldEvent(): Promise<void> {
  const hid = uid("h-recreated");
  await household(hid, [ERIK, ANNA]);
  await recipe(ERIK, "r-recreated");
  const old = await seedWish(hid, ERIK, "r-recreated", ERIK);
  await db.doc(`households/${hid}/dish_wishes/${old.wishId}`).delete();
  await new Promise((r) => setTimeout(r, 5));
  const fresh = await seedWish(hid, ERIK, "r-recreated", ERIK);
  assert(fresh.createTime.toMillis() !== old.createTime.toMillis(), "premise: the new wish has another create time");
  await deliver(hid, old, ERIK);
  assert(await grant(ERIK, "r-recreated") === undefined,
    "the old event for a wish deleted and created again opens nothing");
  await deliver(hid, fresh, ERIK);
  assert(wishUntilOf(await grant(ERIK, "r-recreated"), hid) === fresh.createTime.toMillis() + 14 * DAY,
    "the new wish's own event opens it");
}

async function main(): Promise<void> {
  await triggerOpensFromCreateTime();
  await wrapperReadsCreateTime();
  await capDeletedRedeliveryOpensNothing();
  await recreatedWishIgnoresOldEvent();
  await ownWishOpensWithoutWeek();
  await othersOpenNothing();
  await weekWriteKeepsWish();
  await mondayPassEndsWish();
  await wishedWeekOutlastsWish();
  await farWeekOpensInWindow();
  await lateWeekGetsNothing();
  await dishBeforeWishAtNextSave();
  console.log(failed === 0 ? "\nAll passed" : `\n${failed} FAILED`);
  if (failed > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
