/**
 * BUT-2537: a dish marked cooked in a household's week counts on its owner's
 * recipe when someone else marks it, once, and never for a non-member. Runs
 * the week trigger's core against the Firestore emulator.
 *
 * Run: FIRESTORE_EMULATOR_HOST=localhost:8080 \
 *   ts-node src/__tests__/household-week-cooked.integration.test.ts
 */

import { DocumentData, Timestamp, getFirestore } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";

process.env.FIRESTORE_EMULATOR_HOST =
  process.env.FIRESTORE_EMULATOR_HOST ?? "localhost:8080";
if (!getApps().length) initializeApp({ projectId: "butlery-test-household-week-cooked" });
const db = getFirestore();

/* eslint-disable @typescript-eslint/no-require-imports */
const { handleHouseholdWeekWritten } = require("../family/on-household-week-written");
const { dinnerMs, newlyCooked, swedishDay } = require("../family/household-week-cooked");
/* eslint-enable @typescript-eslint/no-require-imports */

const RUN = Date.now().toString(36);
const ERIK = `hwc-${RUN}-erik`;
const ANNA = `hwc-${RUN}-anna`;
const OUT = `hwc-${RUN}-out`;
const HID = `hwc-${RUN}`;
// 2026-W50 starts Monday 7 December; now is its Thursday at noon UTC.
const WEEK = "2026-W50";
const NOW = new Date(Date.UTC(2026, 11, 10, 12));
const MONDAY_DINNER = Date.UTC(2026, 11, 7, 17);
const ANNA_AUTH = { authType: "api_key", authId: ANNA };

let failed = 0;
function assert(cond: boolean, msg: string): void {
  console.log(`  ${cond ? "PASS" : "FAIL"}  ${msg}`);
  if (!cond) failed++;
}

const recipeRef = (uid: string, rid: string) => db.doc(`users/${uid}/recipes/${rid}`);
const coreOf = async (uid: string, rid: string): Promise<DocumentData> =>
  (await recipeRef(uid, rid).get()).data()?.core ?? {};

function week(day: string, rid: string, owner: string | undefined, marked: boolean): DocumentData {
  return {
    entries: [{ id: "e1", day, slot: "middag", recipeId: rid, ...(owner ? { recipeOwnerId: owner } : {}) }],
    ...(marked ? { cooked: { e1: Timestamp.fromDate(NOW) } } : {}),
  };
}

const mark = (day: string, rid: string, owner: string | undefined, auth: object = ANNA_AUTH) =>
  handleHouseholdWeekWritten(db, { householdId: HID, weekKey: WEEK },
    week(day, rid, owner, false), week(day, rid, owner, true), auth, NOW);

async function countsOnce(): Promise<void> {
  const rid = `once-${RUN}`;
  await recipeRef(ERIK, rid).set({ core: { title: "Gryta" } });
  await mark("mon", rid, ERIK);
  const core = await coreOf(ERIK, rid);
  assert(core.cookCount === 1 && core.lastCookedAt?.toMillis() === MONDAY_DINNER,
    "Erik's never cooked dish is cooked Monday at six in Sweden");
  assert(core.title === "Gryta", "the rest of the recipe stands");
  await mark("mon", rid, ERIK);
  assert((await coreOf(ERIK, rid)).cookCount === 1, "a re-run counts nothing more");
  await mark("wed", rid, ERIK);
  assert((await coreOf(ERIK, rid)).cookCount === 2, "a later day counts again");
  await mark("tue", rid, ERIK);
  const last = await coreOf(ERIK, rid);
  assert(last.cookCount === 2 && last.lastCookedAt.toMillis() > MONDAY_DINNER + 24 * 3600 * 1000,
    "an earlier day never moves the date back");
}

async function leavesOthersAlone(): Promise<void> {
  const cases: [string, string, string | undefined, object, string][] = [
    ["mine", ANNA, ANNA, ANNA_AUTH, "the writer's own recipe is the phone's to count"],
    ["outsider", OUT, OUT, ANNA_AUTH, "a non-member's recipe is never touched"],
    ["noowner", ERIK, undefined, ANNA_AUTH, "a dish without an owner counts nothing"],
    ["server", ERIK, ERIK, { authType: "service_account" }, "a server's write counts nothing"],
  ];
  for (const [name, holder, owner, auth, msg] of cases) {
    const rid = `${name}-${RUN}`;
    await recipeRef(holder, rid).set({ core: { title: name } });
    await mark("mon", rid, owner, auth);
    assert((await coreOf(holder, rid)).cookCount === undefined, msg);
  }
  const future = `future-${RUN}`;
  await recipeRef(ERIK, future).set({ core: { title: "Fredag" } });
  await mark("fri", future, ERIK);
  assert((await coreOf(ERIK, future)).cookCount === undefined, "a day that has not begun counts nothing");
  await mark("mon", `gone-${RUN}`, ERIK);
  assert(!(await recipeRef(ERIK, `gone-${RUN}`).get()).exists, "a deleted recipe is not created again");

  const same = `same-${RUN}`;
  await recipeRef(ERIK, same).set({
    core: { cookCount: 1, lastCookedAt: Timestamp.fromMillis(MONDAY_DINNER - 5 * 3600 * 1000) },
  });
  await mark("mon", same, ERIK);
  assert((await coreOf(ERIK, same)).cookCount === 1, "the owner's own cooking that day is not counted twice");
}

function readsTheWrite(): void {
  const marked = week("mon", "r", ERIK, true);
  const at = (b: DocumentData | undefined, a: DocumentData | undefined) =>
    newlyCooked(b, a, WEEK, ANNA, NOW.getTime()).length;
  assert(at(marked, { ...marked, revId: "x" }) === 0, "a mark that already stood is not new");
  assert(at(marked, week("mon", "r", ERIK, false)) === 0, "a removed mark counts nothing");
  assert(at(undefined, undefined) === 0, "a deleted week counts nothing");
  assert(at(undefined, { cooked: { zz: 1 }, entries: marked.entries }) === 0,
    "a mark for no dish in the week counts nothing");
  const tonight = newlyCooked(undefined, week("thu", "r", ERIK, true), WEEK, ANNA, NOW.getTime());
  assert(tonight[0]?.cookedAtMs === NOW.getTime(), "cooked before six today is cooked now, not later");
  assert(dinnerMs(Date.UTC(2026, 6, 1)) === Date.UTC(2026, 6, 1, 16), "six in summer time");
  assert(swedishDay(Date.UTC(2026, 11, 7, 23, 30)) === "2026-12-08", "the day is Sweden's");
}

async function main(): Promise<void> {
  await db.doc(`households/${HID}`).set({ memberUserIds: [ERIK, ANNA], createdBy: ERIK });
  readsTheWrite();
  await countsOnce();
  await leavesOthersAlone();
  console.log(failed === 0 ? "\nAll passed" : `\n${failed} FAILED`);
  if (failed > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
