/**
 * Integration test, hushållet del 3a: who gets read access to a recipe in a
 * household's week, and when it ends. Runs the trigger's core, the members
 * sync, the Monday pass, `startHouseholdWeek`'s copy and the erasure against
 * the Firestore emulator (transactions, `getAll` and collection-group queries
 * as in production).
 *
 * Run: FIRESTORE_EMULATOR_HOST=localhost:8080 \
 *   ts-node src/__tests__/household-recipe-access.integration.test.ts
 */

import { DocumentData, Timestamp, getFirestore } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";

process.env.FIRESTORE_EMULATOR_HOST =
  process.env.FIRESTORE_EMULATOR_HOST ?? "localhost:8080";
if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-household-recipe-access" });
}
const db = getFirestore();

/* eslint-disable @typescript-eslint/no-require-imports */
const { handleHouseholdWeekWritten, onlyReviewKeysChanged, writerUid } = require("../family/on-household-week-written");
const {
  activateDueGrants,
  eraseUidFromRecipeGrants,
  probeRecipeGrants,
  syncHouseholdMembers,
  grantRef,
} = require("../family/household-recipe-access-store");
const { handleHouseholdWritten } = require("../family/on-household-written");
const { startHouseholdWeekWithDeps } = require("../family/start-household-week");
const { weekUntilMs } = require("../family/household-recipe-access");
/* eslint-enable @typescript-eslint/no-require-imports */

const RUN = Date.now().toString(36);
const DAY = 24 * 60 * 60 * 1000;
const uid = (n: string) => `hra-${RUN}-${n}`;
const ERIK = uid("erik");
const ANNA = uid("anna");
const TEEN = uid("teen");
const OUT = uid("outsider");

// Wednesday of 2026-W50 at noon UTC.
const NOW = new Date(Date.UTC(2026, 11, 9, 12));
const WEEK = "2026-W50";
const NEXT = "2026-W51";
const FAR = "2027-W08"; // eleven weeks ahead: outside the window
// "api_key" is what staging run 48871972539 measured for a signed-in write.
const PERSON = { authType: "api_key", authId: ERIK };
const ANNA_AUTH = { authType: "api_key", authId: ANNA };
const SERVER = { authType: "service_account", authId: undefined };

let failed = 0;
function assert(cond: boolean, msg: string): void {
  console.log(`  ${cond ? "PASS" : "FAIL"}  ${msg}`);
  if (!cond) failed++;
}

function dish(id: string, recipeId: string, owner?: string, extra: DocumentData = {}) {
  return {
    id, day: "mon", slot: "middag", recipeId, recipeTitle: recipeId,
    ...(owner ? { recipeOwnerId: owner } : {}), ...extra,
  };
}

async function household(hid: string, members: string[]): Promise<void> {
  await db.doc(`households/${hid}`).set({ memberUserIds: members, createdBy: members[0] });
}

async function week(hid: string, key: string, entries: unknown[]): Promise<DocumentData> {
  const data = { userId: hid, householdId: hid, entries, revId: RUN };
  await db.doc(`households/${hid}/weeks/${key}`).set(data);
  return data;
}

async function write(
  hid: string, key: string, before: DocumentData | undefined, entries: unknown[],
  auth: { authType: string; authId: string | undefined }, now = NOW,
): Promise<DocumentData> {
  const after = await week(hid, key, entries);
  await handleHouseholdWeekWritten(db, { householdId: hid, weekKey: key }, before, after, auth, now);
  return after;
}

async function grant(owner: string, recipe: string): Promise<DocumentData | undefined> {
  const snap = await grantRef(db, owner, recipe).get();
  return snap.exists ? snap.data() : undefined;
}

function until(g: DocumentData | undefined, reader: string): number | null {
  const t = g?.readerUntil?.[reader];
  return t instanceof Timestamp ? t.toMillis() : null;
}

async function ownerAddsOwnDish(): Promise<void> {
  const hid = uid("h-own");
  await household(hid, [ERIK, ANNA, TEEN]);
  await write(hid, WEEK, undefined, [dish("e1", "r-own", ERIK)], PERSON);
  const g = await grant(ERIK, "r-own");
  assert(until(g, ANNA) === weekUntilMs(WEEK), "the owner's own dish opens to an adult until the day after the week");
  assert(until(g, TEEN) === weekUntilMs(WEEK), "a teen member is a reader too (Malin 9 dec)");
  assert(until(g, ERIK) === null, "the owner is not a reader of their own recipe");
  assert(JSON.stringify(g?.readerIds) === JSON.stringify([ANNA, TEEN].sort()), "readerIds lists the readers");
}

async function otherAdultCannotGrant(): Promise<void> {
  const hid = uid("h-forge");
  await household(hid, [ERIK, ANNA]);
  await write(hid, WEEK, undefined, [dish("e1", "r-private", ERIK)], ANNA_AUTH);
  assert(await grant(ERIK, "r-private") === undefined,
    "another adult writing the owner's recipe into the week grants nothing");
}

async function oldAuthorshipDoesNotVouch(): Promise<void> {
  const hid = uid("h-old");
  await household(hid, [ERIK, ANNA]);
  const before = await write(hid, WEEK, undefined, [dish("e1", "r-a", ERIK)], PERSON);
  // Anna forges a second dish of Erik's; then Erik saves something unrelated.
  const forged = await write(hid, WEEK, before,
    [dish("e1", "r-a", ERIK), dish("e2", "r-secret", ERIK)], ANNA_AUTH);
  await write(hid, WEEK, forged,
    [dish("e1", "r-a", ERIK, { day: "tue" }), dish("e2", "r-secret", ERIK)], PERSON);
  assert(await grant(ERIK, "r-secret") === undefined,
    "the owner's later save does not vouch for a dish someone else added");
}

async function serverWriteGrantsNothing(): Promise<void> {
  const hid = uid("h-server");
  await household(hid, [ERIK, ANNA]);
  await write(hid, WEEK, undefined, [dish("e1", "r-srv", ERIK)], { ...SERVER, authId: ERIK });
  assert(await grant(ERIK, "r-srv") === undefined, "a service-account write grants nothing");
}

async function serverTypesAndEmptyIdGrantNothing(): Promise<void> {
  const hid = uid("h-types");
  await household(hid, [ERIK, ANNA]);
  for (const [i, auth] of ([
    { authType: "unknown", authId: ERIK },
    { authType: "system", authId: ERIK },
    { authType: "unauthenticated", authId: ERIK },
    { authType: "api_key", authId: "" },
    { authType: "api_key", authId: undefined },
  ] as const).entries()) {
    await write(hid, WEEK, undefined, [dish("e1", `r-type-${i}`, ERIK)], auth);
    assert(await grant(ERIK, `r-type-${i}`) === undefined,
      `${auth.authType} with authId ${JSON.stringify(auth.authId ?? null)} grants nothing`);
  }
}

function writerUidReadsTheType(): void {
  assert(writerUid({ authType: "api_key", authId: ERIK }) === ERIK, "api_key with an id is a person's write");
  assert(writerUid({ authType: "app_user", authId: ERIK }) === ERIK,
    "a type outside the server list still counts, so an unmeasured client type does not close silently");
  assert(writerUid({ authType: undefined, authId: ERIK }) === null, "no type is no person");
  assert(writerUid({ authType: "api_key", authId: "" }) === null, "an empty id is no person");
}

async function copiedOnAndRemoved(): Promise<void> {
  const hid = uid("h-copy");
  await household(hid, [ERIK, ANNA]);
  await write(hid, WEEK, undefined, [dish("e1", "r-c", ERIK)], PERSON);
  // Anna copies the dish on to next week.
  await write(hid, NEXT, undefined, [dish("e9", "r-c", ERIK)], ANNA_AUTH);
  let g = await grant(ERIK, "r-c");
  assert(until(g, ANNA) === weekUntilMs(NEXT), "a granted dish copied on to next week extends access");
  // Removed from both weeks: readers go at once.
  const w1 = (await db.doc(`households/${hid}/weeks/${WEEK}`).get()).data();
  await write(hid, WEEK, w1, [], ANNA_AUTH);
  const w2 = (await db.doc(`households/${hid}/weeks/${NEXT}`).get()).data();
  await write(hid, NEXT, w2, [], ANNA_AUTH);
  g = await grant(ERIK, "r-c");
  assert(g === undefined, "a dish taken out of every week takes its grant with it");
}

async function reviewOnlyWriteIsSkipped(): Promise<void> {
  const at = Timestamp.fromMillis(NOW.getTime());
  const before = { entries: [dish("e1", "r-v", ERIK, { changedAt: at })], revId: "a" };
  const same = { entries: [dish("e1", "r-v", ERIK, { changedAt: Timestamp.fromMillis(NOW.getTime()) })] };
  assert(onlyReviewKeysChanged(before, {
    ...same, revId: "b", baseRevId: "a", updatedAt: at,
    review: { at, auto: false }, cooked: { e1: at },
  }) === true, "Hur gick veckan's own keys alone skip the grant pass (an equal Timestamp is equal)");
  assert(onlyReviewKeysChanged(before, { ...same, revId: "b", presenceBySlot: {} }) === false,
    "any other key changed still runs the grant pass");
  assert(onlyReviewKeysChanged(before, {
    entries: [dish("e1", "r-other", ERIK)], revId: "b", review: { at, auto: true },
  }) === false, "a changed dish beside the review still runs the grant pass");
  assert(onlyReviewKeysChanged(undefined, before) === false, "a create runs the grant pass");
  assert(onlyReviewKeysChanged(before, undefined) === false, "a delete runs the grant pass");
}

async function reviewOnlyWriteRunsNoPass(): Promise<void> {
  const hid = uid("h-review");
  await household(hid, [ERIK, ANNA]);
  const before = await write(hid, WEEK, undefined, [dish("e1", "r-rev", ERIK)], PERSON);
  const first = await grantRef(db, ERIK, "r-rev").get();
  // The teen joins without onHouseholdWritten: only a grant pass would make them a reader.
  await household(hid, [ERIK, ANNA, TEEN]);
  const at = Timestamp.fromMillis(NOW.getTime());
  const reviewed = {
    ...before, revId: "b", baseRevId: before.revId, updatedAt: at, review: { at, auto: false },
  };
  await db.doc(`households/${hid}/weeks/${WEEK}`).set(reviewed);
  await handleHouseholdWeekWritten(db, { householdId: hid, weekKey: WEEK }, before, reviewed,
    { authType: "api_key", authId: TEEN }, NOW);
  const second = await grantRef(db, ERIK, "r-rev").get();
  assert(first.updateTime?.isEqual(second.updateTime!) === true && until(second.data(), TEEN) === null,
    "a review-only write runs no grant pass");
  const other = { ...reviewed, presenceBySlot: {} };
  await db.doc(`households/${hid}/weeks/${WEEK}`).set(other);
  await handleHouseholdWeekWritten(db, { householdId: hid, weekKey: WEEK }, reviewed, other,
    { authType: "api_key", authId: TEEN }, NOW);
  assert(until(await grant(ERIK, "r-rev"), TEEN) !== null,
    "control: another key runs the pass, which picks up the joiner");
}

async function rerunWritesNothing(): Promise<void> {
  const hid = uid("h-rerun");
  await household(hid, [ERIK, ANNA]);
  const after = await write(hid, WEEK, undefined, [dish("e1", "r-r", ERIK)], PERSON);
  const first = await grantRef(db, ERIK, "r-r").get();
  // A retry of the same event, and a save on another day of the same week.
  await handleHouseholdWeekWritten(db, { householdId: hid, weekKey: WEEK }, undefined, after,
    PERSON, new Date(NOW.getTime() + DAY));
  const second = await grantRef(db, ERIK, "r-r").get();
  assert(first.updateTime?.isEqual(second.updateTime!) === true,
    "a retried event a day later rewrites nothing");
}

async function farWeekWaitsForWindow(): Promise<void> {
  const hid = uid("h-far");
  await household(hid, [ERIK, ANNA]);
  await write(hid, FAR, undefined, [dish("e1", "r-far", ERIK)], PERSON);
  let g = await grant(ERIK, "r-far");
  assert(g !== undefined && until(g, ANNA) === null,
    "a week beyond eight weeks is stored but gives no reader yet");
  const activates = g?.extendAfter?.toMillis();
  assert(typeof activates === "number", "it carries extendAfter for the Monday pass");
  await activateDueGrants(db, new Date(activates - DAY));
  g = await grant(ERIK, "r-far");
  assert(until(g, ANNA) === null, "the Monday pass before the moment opens nothing");
  await activateDueGrants(db, new Date(activates + 3 * 60 * 60 * 1000));
  g = await grant(ERIK, "r-far");
  assert(until(g, ANNA) === weekUntilMs(FAR), "the Monday pass opens it once it is within eight weeks");
}

async function leaverAndJoiner(): Promise<void> {
  const hid = uid("h-members");
  await household(hid, [ERIK, ANNA]);
  await write(hid, WEEK, undefined, [dish("e1", "r-m", ERIK)], PERSON);
  // Anna leaves, the teen joins.
  const before = { memberUserIds: [ERIK, ANNA] };
  const after = { memberUserIds: [ERIK, TEEN] };
  await db.doc(`households/${hid}`).set(after);
  await syncHouseholdMembers(db, hid, [ERIK, TEEN], NOW);
  let g = await grant(ERIK, "r-m");
  assert(until(g, ANNA) === null, "a member who leaves stops being a reader");
  assert(until(g, TEEN) !== null, "a new member becomes a reader");
  void before;
  // Erik leaves: his recipes leave the household.
  await syncHouseholdMembers(db, hid, [TEEN], NOW);
  g = await grant(ERIK, "r-m");
  assert(g === undefined, "an owner who leaves takes their recipes out of the household");
}

function isoWeekKey(d: Date): string {
  const t = new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()));
  const day = t.getUTCDay() || 7;
  t.setUTCDate(t.getUTCDate() + 4 - day);
  const yearStart = Date.UTC(t.getUTCFullYear(), 0, 1);
  const week = Math.ceil(((t.getTime() - yearStart) / DAY + 1) / 7);
  return `${t.getUTCFullYear()}-W${String(week).padStart(2, "0")}`;
}

async function householdWrittenSyncsJoiners(): Promise<void> {
  const hid = uid("h-hw");
  // The trigger reads the wall clock, so the week must be the current one.
  const today = new Date();
  await household(hid, [ERIK, ANNA]);
  await write(hid, isoWeekKey(today), undefined, [dish("e1", "r-hw", ERIK)], PERSON, today);
  await db.doc(`households/${hid}`).set({ memberUserIds: [ERIK, ANNA, TEEN] });
  await handleHouseholdWritten(db, hid, { memberUserIds: [ERIK, ANNA] },
    { memberUserIds: [ERIK, ANNA, TEEN] });
  const g = await grant(ERIK, "r-hw");
  assert(g?.readerIds?.includes(TEEN) === true,
    "onHouseholdWritten makes a joiner a reader (no one departed)");
}

async function twoHouseholds(): Promise<void> {
  const h1 = uid("h-two-1");
  const h2 = uid("h-two-2");
  await household(h1, [ERIK, ANNA]);
  await household(h2, [ERIK, OUT]);
  await write(h1, WEEK, undefined, [dish("e1", "r-two", ERIK)], PERSON);
  await write(h2, NEXT, undefined, [dish("e1", "r-two", ERIK)], PERSON);
  await syncHouseholdMembers(db, h2, [ERIK], NOW);
  const g = await grant(ERIK, "r-two");
  assert(until(g, ANNA) === weekUntilMs(WEEK) && until(g, OUT) === null,
    "a change in one household leaves the other's readers alone");
}

async function startCopiesOnlyCallersOwn(): Promise<void> {
  const hid = uid("h-start");
  const conv = uid("conv");
  await db.doc(`households/${hid}`).set({ memberUserIds: [ERIK, ANNA], conversationId: conv });
  await db.doc(`users/${ERIK}`).set({ birthYear: 1980 });
  await db.doc(`users/${ERIK}/recipes/r-mine`).set({ core: { title: "mine" } });
  await db.doc(`users/${ANNA}/recipes/r-annas`).set({ core: { title: "annas" } });
  await db.doc(`group_weekly_menu_plans/${conv}_${WEEK}`).set({
    weekStartDate: Timestamp.fromMillis(NOW.getTime()),
    entries: [
      dish("g1", "r-mine", undefined, { proposedBy: ERIK }),
      { ...dish("g2", "r-annas", undefined, { proposedBy: ERIK }), day: "tue" },
      { ...dish("g3", "r-annas", undefined, { proposedBy: ANNA }), day: "wed" },
      // A planted path in the caller's name must not stop the start.
      { ...dish("g4", "a/b", undefined, { proposedBy: ERIK }), day: "thu" },
    ],
  });
  await startHouseholdWeekWithDeps(db, ERIK, hid, NOW, () => "rev");
  const w = (await db.doc(`households/${hid}/weeks/${WEEK}`).get()).data();
  const owners = (w?.entries ?? []).map((e: DocumentData) => e.recipeOwnerId ?? null);
  assert(JSON.stringify(owners) === JSON.stringify([ERIK, null, null, null]),
    "only the caller's own proposed dish whose recipe the caller owns gets recipeOwnerId");
  const g = await grant(ERIK, "r-mine");
  assert(until(g, ANNA) === weekUntilMs(WEEK) && g?.byHousehold?.[hid]?.weeks?.[WEEK] === "copy",
    "the moved own dish opens to the household with basis copy");
  assert(await grant(ANNA, "r-annas") === undefined, "nobody else's recipe is opened on the caller's word");
}

async function erasure(): Promise<void> {
  const hid = uid("h-erase");
  await household(hid, [ERIK, ANNA]);
  await write(hid, WEEK, undefined, [dish("e1", "r-e1", ERIK), dish("e2", "r-e2", ANNA)], PERSON);
  const w = (await db.doc(`households/${hid}/weeks/${WEEK}`).get()).data();
  await write(hid, WEEK, w, [dish("e1", "r-e1", ERIK), dish("e2", "r-e2", ANNA), dish("e3", "r-e3", ANNA)], ANNA_AUTH);
  assert(await probeRecipeGrants(db, ERIK) > 0, "the probe sees an owner's grants before erasure");
  await eraseUidFromRecipeGrants(db, ERIK, NOW);
  assert(await probeRecipeGrants(db, ERIK) === 0, "after erasure the probe finds nothing as owner or reader");
  const g = await grant(ANNA, "r-e3");
  assert(g !== undefined && until(g, ERIK) === null, "the erased uid is gone from others' grants");
}

async function reservedIdIsSkipped(): Promise<void> {
  const hid = uid("h-reserved");
  await household(hid, [ERIK, ANNA]);
  let threw = false;
  try {
    await write(hid, WEEK, undefined, [
      dish("e1", "__x__", ERIK), dish("e2", "r-ok", ERIK), dish("e3", "r-x", "__x__"),
    ], PERSON);
  } catch {
    threw = true;
  }
  assert(!threw, "a reserved id in the week does not make the trigger throw");
  assert(until(await grant(ERIK, "r-ok"), ANNA) === weekUntilMs(WEEK),
    "the valid dish beside a reserved id still opens");
}

async function mondayPassStopsWhenOutOfTime(): Promise<void> {
  const hid = uid("h-budget");
  await household(hid, [ERIK, ANNA]);
  await write(hid, FAR, undefined, [dish("e1", "r-budget", ERIK)], PERSON);
  const activates = (await grant(ERIK, "r-budget"))?.extendAfter?.toMillis();
  const result = await activateDueGrants(db, new Date(activates + DAY), -1);
  assert(result.outOfTime === true && result.scanned === 0, "a pass past its budget stops before reading");
  assert(until(await grant(ERIK, "r-budget"), ANNA) === null, "and leaves the grant for the next pass");
}

async function weekOverDishCap(): Promise<void> {
  const hid = uid("h-cap");
  await household(hid, [ERIK, ANNA]);
  const leave = dish("e-leave", "r-cap-leave", ERIK);
  const first = await write(hid, WEEK, undefined, [leave], PERSON);
  const many = Array.from({ length: 200 }, (_, i) => dish(`e${i}`, `r-cap-${i}`, ERIK));
  const full = await write(hid, WEEK, first, [...many, leave, dish("e200", "r-cap-200", ERIK)], PERSON);
  assert(until(await grant(ERIK, "r-cap-199"), ANNA) !== null, "dishes up to the cap open");
  assert(await grant(ERIK, "r-cap-200") === undefined, "a dish past the cap opens nothing");
  // The leaving dish is the 201st in the event's own order.
  await write(hid, WEEK, full, [...many, dish("e200", "r-cap-200", ERIK)], PERSON);
  assert(await grant(ERIK, "r-cap-leave") === undefined,
    "a dish leaving a week over the cap still loses its readers");
}

function mondayPassBudgetFitsTimeout(): void {
  // eslint-disable-next-line @typescript-eslint/no-require-imports
  const { activateHouseholdRecipeAccessTask } = require("../scheduled/scheduled-task-subscribers");
  // eslint-disable-next-line @typescript-eslint/no-require-imports
  const { ACTIVATE_BUDGET_MS } = require("../family/household-recipe-access-store");
  const timeout = activateHouseholdRecipeAccessTask.__endpoint?.timeoutSeconds;
  assert(typeof timeout === "number" && timeout * 1000 - ACTIVATE_BUDGET_MS >= 30_000,
    "the Monday pass's budget leaves at least a page's worth of its timeout");
}

async function main(): Promise<void> {
  await ownerAddsOwnDish();
  await otherAdultCannotGrant();
  await oldAuthorshipDoesNotVouch();
  await serverWriteGrantsNothing();
  await serverTypesAndEmptyIdGrantNothing();
  writerUidReadsTheType();
  await copiedOnAndRemoved();
  await rerunWritesNothing();
  await reviewOnlyWriteIsSkipped();
  await reviewOnlyWriteRunsNoPass();
  await farWeekWaitsForWindow();
  await leaverAndJoiner();
  await householdWrittenSyncsJoiners();
  await twoHouseholds();
  await startCopiesOnlyCallersOwn();
  await erasure();
  await reservedIdIsSkipped();
  await mondayPassStopsWhenOutOfTime();
  await weekOverDishCap();
  mondayPassBudgetFitsTimeout();
  console.log(failed === 0 ? "\nAll passed" : `\n${failed} FAILED`);
  if (failed > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
