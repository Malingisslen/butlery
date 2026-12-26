/**
 * Firestore rules tests for hushållet del 4 (matlådorna):
 *  - `households/{hid}/household_meal_boxes/{boxId}`: every member reads; a
 *    member who is signed in, not a guest and age-compliant writes and
 *    deletes, a teen included; the own box's bounds (`mealBoxWriteValid`)
 *    plus `updatedBy`, bound to the writer on every write; `updatedAt` the
 *    server time, or left as stored on an update.
 *  - `households/{hid}`: `mealBoxesMergedBy` is server-only.
 *  - A household week saved with a take from a household box in one batch:
 *    an adult's goes through, a teen's is refused whole; and how many takes
 *    one batch carries before the rules' document-access limit refuses it.
 *
 * The box body mirrors `MealBox`'s write map by hand, plus `updatedBy`.
 *
 * Prerequisite: Firestore emulator on 127.0.0.1:8080.
 * Run with: npm run test:rules:household-meal-boxes  (from functions/)
 */

import * as fs from "fs";
import * as path from "path";
import {
  initializeTestEnvironment,
  RulesTestEnvironment,
  assertFails,
  assertSucceeds,
} from "@firebase/rules-unit-testing";
import firebase from "firebase/compat/app";

const PROJECT_ID = "butlery-rules-household-meal-boxes";
const RULES_PATH = path.resolve(__dirname, "../../../firestore.rules");

const RUN = Date.now().toString(36);
const HID = `mb-household-${RUN}`;
const OWNER = "mb-owner";
const ADULT = "mb-adult";
const TEEN = "mb-teen";
// A member whose token has no `ageCompliant` claim.
const UNDERAGE = "mb-underage";
const GUEST = "mb-guest";
const FORMER = "mb-former";
const OUTSIDER = "mb-outsider";

const MEMBERS = [OWNER, ADULT, TEEN, UNDERAGE, GUEST, FORMER];

const AGE_OK = { ageCompliant: true };
const NO_CLAIMS = {};
const GUEST_CLAIMS = {
  ageCompliant: true,
  firebase: { sign_in_provider: "anonymous", identities: {} },
};

const YEAR = new Date().getUTCFullYear();
const STORED = "box-stored";
const STORED_STAMP = new Date("2026-11-01T10:00:00Z");

let env: RulesTestEnvironment;

type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
function test(name: string, fn: TestFn): void {
  tests.push({ name, fn });
}

const serverTime = () => firebase.firestore.FieldValue.serverTimestamp();
const del = () => firebase.firestore.FieldValue.delete();
const inc = (n: number) => firebase.firestore.FieldValue.increment(n);
const ts = (iso: string) => firebase.firestore.Timestamp.fromDate(new Date(iso));
const takePath = (key: string) => new firebase.firestore.FieldPath("takes", key);

function householdBody(members: string[]): Record<string, unknown> {
  return {
    name: "Vårt hushåll",
    members: members.map((userId) => ({
      userId,
      permission: userId === OWNER ? "admin" : "view",
      addedAt: new Date(),
    })),
    memberUserIds: members,
    memberPermissions: Object.fromEntries(
      members.map((u) => [u, u === OWNER ? "admin" : "view"]),
    ),
    createdBy: OWNER,
    createdAt: new Date(),
    updatedAt: new Date(),
    schemaVersion: 1,
  };
}

/** `MealBox`'s write map, plus `updatedBy`. */
function boxBody(
  writer: string,
  extra: Record<string, unknown> = {},
): Record<string, unknown> {
  return {
    recipeId: "r1",
    recipeTitle: "Linssoppa",
    location: "freezer",
    storedOn: ts("2026-12-14T00:00:00Z"),
    count: 3,
    takes: { "2026-12-21": 1 },
    updatedBy: writer,
    updatedAt: serverTime(),
    ...extra,
  };
}

/** A household week as `weeklyMenuPlanToFirestore` writes it (household-weeks-rules). */
function weekBody(writer: string): Record<string, unknown> {
  return {
    userId: HID,
    householdId: HID,
    weekStartDate: ts("2026-12-21T00:00:00Z"),
    entries: [{ id: "e1", day: "mon", slot: "lunch", recipeId: "r1",
      recipeTitle: "Linssoppa", proposedBy: writer, votedInBy: [writer] }],
    createdAt: ts("2026-12-14T10:00:00Z"),
    updatedAt: ts("2026-12-14T10:00:00Z"),
    schemaVersion: 1,
    revId: `rev-${writer}-${Math.random().toString(36).slice(2)}`,
    lunchboxes: {
      mon: { source: "stock", mealBoxId: STORED, recipeTitle: "Linssoppa", portions: 1, takerIds: [writer] },
    },
    contributorUserIds: [writer],
  };
}

async function seed(opts: { members?: string[]; boxes?: number } = {}): Promise<void> {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await db.doc(`households/${HID}`).set(householdBody(opts.members ?? MEMBERS));
    await db.doc(`users/${TEEN}`).set({ birthYear: YEAR - 15, isMinor: true });
    await db.doc(`users/${ADULT}`).set({ birthYear: YEAR - 30, isMinor: false });
    await db.doc(`users/${OWNER}`).set({ birthYear: YEAR - 40, isMinor: false });
    await db.doc(`households/${HID}/household_meal_boxes/${STORED}`).set(
      boxBody(OWNER, { updatedAt: STORED_STAMP }),
    );
    for (let i = 0; i < (opts.boxes ?? 0); i++) {
      await db.doc(`households/${HID}/household_meal_boxes/b${i}`).set(
        boxBody(OWNER, { updatedAt: STORED_STAMP }),
      );
    }
  });
}

function dbAs(uid: string, claims: Record<string, unknown> = AGE_OK) {
  return env.authenticatedContext(uid, claims).firestore();
}
function boxAs(uid: string, boxId: string, claims: Record<string, unknown> = AGE_OK) {
  return dbAs(uid, claims).doc(`households/${HID}/household_meal_boxes/${boxId}`);
}
async function stored(boxId = STORED): Promise<Record<string, unknown> | undefined> {
  let data: Record<string, unknown> | undefined;
  await env.withSecurityRulesDisabled(async (ctx) => {
    data = (await ctx.firestore().doc(`households/${HID}/household_meal_boxes/${boxId}`).get()).data();
  });
  return data;
}

// --- read --------------------------------------------------------------------

test("read: an adult and a teen member read a box and the list", async () => {
  await seed();
  await assertSucceeds(boxAs(ADULT, STORED).get());
  await assertSucceeds(boxAs(TEEN, STORED).get());
  await assertSucceeds(dbAs(TEEN).collection(`households/${HID}/household_meal_boxes`).get());
});

test("read: a non-member and a former member are denied (control: a member reads)", async () => {
  await seed({ members: MEMBERS.filter((u) => u !== FORMER) });
  await assertSucceeds(boxAs(ADULT, STORED).get());
  await assertFails(boxAs(OUTSIDER, STORED).get());
  await assertFails(boxAs(FORMER, STORED).get());
  await assertFails(dbAs(OUTSIDER).collection(`households/${HID}/household_meal_boxes`).get());
});

// --- who writes ----------------------------------------------------------------

test("write: an adult and a teen member create, change and delete boxes", async () => {
  await seed();
  await assertSucceeds(boxAs(ADULT, "b-a").set(boxBody(ADULT)));
  await assertSucceeds(boxAs(TEEN, "b-t").set(boxBody(TEEN)));
  await assertSucceeds(boxAs(TEEN, "b-a").update({
    count: inc(-1), updatedBy: TEEN, updatedAt: serverTime(),
  }));
  await assertSucceeds(boxAs(TEEN, "b-a").delete());
  await assertSucceeds(boxAs(ADULT, "b-t").delete());
});

test("write: a guest member is denied (control: same uid, non-guest token)", async () => {
  await seed();
  await assertFails(boxAs(GUEST, "b-g", GUEST_CLAIMS).set(boxBody(GUEST)));
  await assertFails(boxAs(GUEST, STORED, GUEST_CLAIMS).update({
    count: 2, updatedBy: GUEST, updatedAt: serverTime(),
  }));
  await assertFails(boxAs(GUEST, STORED, GUEST_CLAIMS).delete());
  await assertSucceeds(boxAs(GUEST, "b-g").set(boxBody(GUEST)));
});

test("write: a member without the age claim is denied (control: same uid with it)", async () => {
  await seed();
  await assertFails(boxAs(UNDERAGE, "b-u", NO_CLAIMS).set(boxBody(UNDERAGE)));
  await assertFails(boxAs(UNDERAGE, STORED, NO_CLAIMS).update({
    count: 2, updatedBy: UNDERAGE, updatedAt: serverTime(),
  }));
  await assertFails(boxAs(UNDERAGE, STORED, NO_CLAIMS).delete());
  await assertSucceeds(boxAs(UNDERAGE, "b-u").set(boxBody(UNDERAGE)));
});

test("write: a non-member is denied creating, changing and deleting", async () => {
  await seed();
  await assertFails(boxAs(OUTSIDER, "b-o").set(boxBody(OUTSIDER)));
  await assertFails(boxAs(OUTSIDER, STORED).update({
    count: 2, updatedBy: OUTSIDER, updatedAt: serverTime(),
  }));
  await assertFails(boxAs(OUTSIDER, STORED).delete());
});

test("write: a former member is denied once removed (control: allowed while a member)", async () => {
  await seed();
  await assertSucceeds(boxAs(FORMER, "b-f").set(boxBody(FORMER)));
  await seed({ members: MEMBERS.filter((u) => u !== FORMER) });
  await assertFails(boxAs(FORMER, "b-f2").set(boxBody(FORMER)));
  await assertFails(boxAs(FORMER, STORED).update({
    count: 2, updatedBy: FORMER, updatedAt: serverTime(),
  }));
  await assertFails(boxAs(FORMER, STORED).delete());
});

// --- updatedBy -------------------------------------------------------------------

test("updatedBy: a create without it or naming someone else is denied (control: own)", async () => {
  await seed();
  const without = boxBody(ADULT);
  delete without.updatedBy;
  await assertFails(boxAs(ADULT, "b-s").set(without));
  await assertFails(boxAs(ADULT, "b-s").set(boxBody(ADULT, { updatedBy: OWNER })));
  await assertFails(boxAs(ADULT, "b-s").set(boxBody(ADULT, { updatedBy: null })));
  await assertSucceeds(boxAs(ADULT, "b-s").set(boxBody(ADULT)));
});

test("updatedBy: an update that leaves out, forges or removes it is denied when the stored one is another's (control: own)", async () => {
  await seed();
  // The stored box names OWNER; leaving the field out keeps OWNER.
  await assertFails(boxAs(ADULT, STORED).update({ count: 2, updatedAt: serverTime() }));
  await assertFails(boxAs(ADULT, STORED).update({ count: 2, updatedBy: TEEN, updatedAt: serverTime() }));
  await assertFails(boxAs(ADULT, STORED).update({ count: 2, updatedBy: del(), updatedAt: serverTime() }));
  await assertSucceeds(boxAs(ADULT, STORED).update({ count: 2, updatedBy: ADULT, updatedAt: serverTime() }));
});

test("updatedBy: an update that leaves it out passes when the stored one is the writer's own", async () => {
  await seed();
  await assertSucceeds(boxAs(OWNER, STORED).update({ count: 2, updatedAt: serverTime() }));
});

test("updatedBy: a box erasure took the stamp off is edited by re-stamping (control: leaving it out)", async () => {
  await seed();
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(`households/${HID}/household_meal_boxes/${STORED}`)
      .update({ updatedBy: firebase.firestore.FieldValue.delete() });
  });
  await assertFails(boxAs(ADULT, STORED).update({ count: 2, updatedAt: serverTime() }));
  await assertSucceeds(boxAs(ADULT, STORED).update({ count: 2, updatedBy: ADULT, updatedAt: serverTime() }));
});

// --- updatedAt -------------------------------------------------------------------

test("updatedAt: a create needs the server time (client time or none denied)", async () => {
  await seed();
  await assertFails(boxAs(ADULT, "b-t1").set(boxBody(ADULT, { updatedAt: new Date() })));
  const without = boxBody(ADULT);
  delete without.updatedAt;
  await assertFails(boxAs(ADULT, "b-t1").set(without));
  await assertSucceeds(boxAs(ADULT, "b-t1").set(boxBody(ADULT)));
});

test("updatedAt: an update may leave it as stored or set the server time, never another time", async () => {
  await seed();
  await assertFails(boxAs(ADULT, STORED).update({
    count: 2, updatedBy: ADULT, updatedAt: new Date("2030-01-01T00:00:00Z"),
  }));
  await assertFails(boxAs(ADULT, STORED).update({
    count: 2, updatedBy: ADULT, updatedAt: del(),
  }));
  // A tidy folding past lunches leaves `updatedAt` as it was.
  await assertSucceeds(boxAs(ADULT, STORED).update({
    count: 2, [`takes.2026-12-21`]: del(), updatedBy: ADULT,
  }));
  const after = await stored();
  if ((after?.updatedAt as firebase.firestore.Timestamp).toMillis() !== STORED_STAMP.getTime()) {
    throw new Error(`updatedAt moved: ${JSON.stringify(after?.updatedAt)}`);
  }
  await assertSucceeds(boxAs(ADULT, STORED).update({
    count: 1, updatedBy: ADULT, updatedAt: serverTime(),
  }));
});

// --- bounds ----------------------------------------------------------------------

test("bounds: an extra key is denied (control: the box's keys)", async () => {
  await seed();
  await assertFails(boxAs(ADULT, "b-k").set(boxBody(ADULT, { userId: ADULT })));
  await assertFails(boxAs(ADULT, "b-k").set(boxBody(ADULT, { addedBy: ADULT })));
  await assertFails(boxAs(ADULT, STORED).update({
    householdId: HID, updatedBy: ADULT, updatedAt: serverTime(),
  }));
  await assertSucceeds(boxAs(ADULT, "b-k").set(boxBody(ADULT)));
});

test("bounds: a title of 0 or 201 characters, or not a string, is denied (control: 1 and 200)", async () => {
  await seed();
  await assertFails(boxAs(ADULT, "b-n").set(boxBody(ADULT, { recipeTitle: "" })));
  await assertFails(boxAs(ADULT, "b-n").set(boxBody(ADULT, { recipeTitle: "a".repeat(201) })));
  await assertFails(boxAs(ADULT, "b-n").set(boxBody(ADULT, { recipeTitle: 5 })));
  const without = boxBody(ADULT);
  delete without.recipeTitle;
  await assertFails(boxAs(ADULT, "b-n").set(without));
  await assertSucceeds(boxAs(ADULT, "b-n").set(boxBody(ADULT, { recipeTitle: "a" })));
  await assertSucceeds(boxAs(ADULT, "b-n2").set(boxBody(ADULT, { recipeTitle: "a".repeat(200) })));
});

test("bounds: a title that is a one-item list is denied (control: the same text)", async () => {
  await seed();
  await assertFails(boxAs(ADULT, "b-nl").set(boxBody(ADULT, { recipeTitle: ["Chili"] })));
  await assertSucceeds(boxAs(ADULT, "b-nl").set(boxBody(ADULT, { recipeTitle: "Chili" })));
});

test("bounds: a place outside fridge and freezer is denied (control: fridge)", async () => {
  await seed();
  await assertFails(boxAs(ADULT, "b-l").set(boxBody(ADULT, { location: "pantry" })));
  await assertSucceeds(boxAs(ADULT, "b-l").set(boxBody(ADULT, { location: "fridge" })));
});

test("bounds: a stored date that is not a timestamp is denied", async () => {
  await seed();
  await assertFails(boxAs(ADULT, "b-d").set(boxBody(ADULT, { storedOn: "2026-12-14" })));
  await assertSucceeds(boxAs(ADULT, "b-d").set(boxBody(ADULT)));
});

test("bounds: count -1, 100 and 1.5 are denied (control: 0, 99 and none)", async () => {
  await seed();
  await assertFails(boxAs(ADULT, "b-c").set(boxBody(ADULT, { count: -1 })));
  await assertFails(boxAs(ADULT, "b-c").set(boxBody(ADULT, { count: 100 })));
  await assertFails(boxAs(ADULT, "b-c").set(boxBody(ADULT, { count: 1.5 })));
  await assertSucceeds(boxAs(ADULT, "b-c").set(boxBody(ADULT, { count: 0 })));
  await assertSucceeds(boxAs(ADULT, "b-c2").set(boxBody(ADULT, { count: 99 })));
  const without = boxBody(ADULT);
  delete without.count;
  await assertSucceeds(boxAs(ADULT, "b-c3").set(without));
});

test("bounds: a stepper below 0 or above 99 is denied (control: within)", async () => {
  await seed();
  await assertFails(boxAs(ADULT, STORED).update({ count: inc(-4), updatedBy: ADULT, updatedAt: serverTime() }));
  await assertFails(boxAs(ADULT, STORED).update({ count: inc(97), updatedBy: ADULT, updatedAt: serverTime() }));
  await assertSucceeds(boxAs(ADULT, STORED).update({ count: inc(96), updatedBy: ADULT, updatedAt: serverTime() }));
  await assertSucceeds(boxAs(ADULT, STORED).update({ count: inc(-99), updatedBy: ADULT, updatedAt: serverTime() }));
});

test("bounds: 61 takes are denied, 60 allowed; values are not checked", async () => {
  await seed();
  const takes = (n: number) => Object.fromEntries(
    Array.from({ length: n }, (_, i) => [`2026-10-${String(i).padStart(2, "0")}`, 1]));
  await assertFails(boxAs(ADULT, "b-k1").set(boxBody(ADULT, { takes: takes(61) })));
  await assertFails(boxAs(ADULT, "b-k1").set(boxBody(ADULT, { takes: ["2026-12-21"] })));
  await assertSucceeds(boxAs(ADULT, "b-k1").set(boxBody(ADULT, { takes: takes(60) })));
  await assertSucceeds(boxAs(ADULT, "b-k2").set(boxBody(ADULT, { takes: { x: "anything" } })));
});

/** `BoxSwaps.toList`: what the dish was cooked with (BUT-2488). */
const swapRows = (n: number) => Array.from({ length: n }, (_, i) => ({
  ingredientIndex: i, lineHash: "9f2c4e1a7b3d5c60", chosen: "2 dl havregrädde",
}));

test("bounds: 13 swaps, a map, a string or null are denied on create and update (controls: 12, the marker, none)", async () => {
  await seed();
  const change = (swaps: unknown) => boxAs(ADULT, STORED).update({
    swaps, updatedBy: ADULT, updatedAt: serverTime(),
  });
  for (const swaps of [swapRows(13), {}, { 0: swapRows(1)[0] }, "abc", null]) {
    await assertFails(boxAs(ADULT, "b-s1").set(boxBody(ADULT, { swaps })));
    await assertFails(change(swaps));
  }
  for (const [i, swaps] of [swapRows(12), [{ unreadable: true }], []].entries()) {
    await assertSucceeds(boxAs(ADULT, `b-ok${i}`).set(boxBody(ADULT, { swaps })));
    await assertSucceeds(change(swaps));
  }
  await assertSucceeds(boxAs(ADULT, "b-none").set(boxBody(ADULT)));
});

test("swaps: a teen member writes them, a guest and a non-member do not", async () => {
  await seed();
  const swaps = swapRows(1);
  await assertSucceeds(boxAs(TEEN, "b-st").set(boxBody(TEEN, { swaps })));
  for (const [uid, claims] of [[GUEST, GUEST_CLAIMS], [OUTSIDER, AGE_OK]] as [string, Record<string, unknown>][]) {
    await assertFails(boxAs(uid, "b-sx", claims).set(boxBody(uid, { swaps })));
    await assertFails(boxAs(uid, STORED, claims).update({
      swaps, updatedBy: uid, updatedAt: serverTime(),
    }));
  }
});

test("bounds: a recipe id over 128 characters or null is denied (control: 128, none)", async () => {
  await seed();
  await assertFails(boxAs(ADULT, "b-r").set(boxBody(ADULT, { recipeId: "r".repeat(129) })));
  await assertFails(boxAs(ADULT, "b-r").set(boxBody(ADULT, { recipeId: null })));
  await assertSucceeds(boxAs(ADULT, "b-r").set(boxBody(ADULT, { recipeId: "r".repeat(128) })));
  const without = boxBody(ADULT);
  delete without.recipeId;
  await assertSucceeds(boxAs(ADULT, "b-r2").set(without));
});

test("bounds: a recipe id that is a one-item list is denied (control: the same id)", async () => {
  await seed();
  await assertFails(boxAs(ADULT, "b-rl").set(boxBody(ADULT, { recipeId: ["r"] })));
  await assertSucceeds(boxAs(ADULT, "b-rl").set(boxBody(ADULT, { recipeId: "r" })));
});

// --- delete ------------------------------------------------------------------------

test("delete: any eligible member deletes another's box; a non-member does not", async () => {
  await seed();
  await assertFails(boxAs(OUTSIDER, STORED).delete());
  await assertSucceeds(boxAs(TEEN, STORED).delete());
});

// --- the household document ----------------------------------------------------------

test("households: a client create carrying `mealBoxesMergedBy` is denied (control: without)", async () => {
  await env.clearFirestore();
  const db = env.authenticatedContext(OWNER, AGE_OK).firestore();
  const solo = householdBody([OWNER]);
  await assertFails(db.doc(`households/mb-new-${RUN}`).set({ ...solo, mealBoxesMergedBy: { [OWNER]: true } }));
  await assertSucceeds(db.doc(`households/mb-new-${RUN}`).set(solo));
});

test("households: an admin cannot set, change or remove `mealBoxesMergedBy` (control: rename)", async () => {
  await seed();
  const doc = env.authenticatedContext(OWNER, AGE_OK).firestore().doc(`households/${HID}`);
  await assertFails(doc.update({ [`mealBoxesMergedBy.${OWNER}`]: true }));
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(`households/${HID}`).update({ mealBoxesMergedBy: { [ADULT]: true } });
  });
  await assertFails(doc.update({ [`mealBoxesMergedBy.${OWNER}`]: true }));
  await assertFails(doc.update({ [`mealBoxesMergedBy.${ADULT}`]: del() }));
  await assertFails(doc.update({ mealBoxesMergedBy: del() }));
  await assertSucceeds(doc.update({ name: "Nytt namn" }));
});

// --- a week and its takes in one batch -----------------------------------------------

function weekWithTakes(uid: string, boxIds: string[], weekKey = "2026-W52") {
  const db = dbAs(uid);
  const batch = db.batch();
  // A new week each time: a second save of one week would need `baseRevId`.
  batch.set(db.doc(`households/${HID}/weeks/${weekKey}`), weekBody(uid));
  for (const id of boxIds) {
    batch.update(db.doc(`households/${HID}/household_meal_boxes/${id}`), takePath("2026-12-21"), 1,
      "updatedBy", uid, "updatedAt", serverTime());
  }
  return batch.commit();
}

test("batch: an adult saves a week with a take from a household box", async () => {
  await seed();
  await assertSucceeds(weekWithTakes(ADULT, [STORED]));
  const box = await stored();
  if (box?.updatedBy !== ADULT) throw new Error(`take not written: ${JSON.stringify(box)}`);
});

test("batch: a teen's week with a take is refused whole and the box is untouched (control: the teen's take alone)", async () => {
  await seed();
  await assertFails(weekWithTakes(TEEN, [STORED]));
  const box = await stored();
  if (box?.updatedBy !== OWNER || JSON.stringify(box?.takes) !== JSON.stringify({ "2026-12-21": 1 })) {
    throw new Error(`a refused batch wrote the box: ${JSON.stringify(box)}`);
  }
  await assertSucceeds(boxAs(TEEN, STORED).update(takePath("2026-12-22"), 1,
    "updatedBy", TEEN, "updatedAt", serverTime()));
});

test("batch: an adult's week with 25 takes from 25 boxes goes through", async () => {
  await seed({ boxes: 25 });
  await assertSucceeds(weekWithTakes(ADULT, Array.from({ length: 25 }, (_, i) => `b${i}`)));
});

/**
 * How many takes one week batch carries in the emulator before it refuses,
 * printed for the record; fails only below 25. Each take's rule reads the
 * household (`isHouseholdMember`) and the week reads it and the writer's
 * `users` document.
 */
test("batch: measure the most takes one week batch carries (printed)", async () => {
  const sizes = [25, 50, 100, 200, 400, 499];
  await seed({ boxes: sizes[sizes.length - 1] });
  let largest = 0;
  for (const [i, n] of sizes.entries()) {
    try {
      await weekWithTakes(ADULT, Array.from({ length: n }, (_, j) => `b${j}`), `2027-W${String(i + 10)}`);
      largest = n;
    } catch (err) {
      console.log(`        ${n} takes: refused (${String((err as Error).message).slice(0, 160)})`);
      break;
    }
  }
  console.log(`        largest week batch that went through: ${largest} takes (tried ${sizes.join(", ")})`);
  if (largest < 25) throw new Error("a week batch with 25 takes was refused");
});

async function run(): Promise<void> {
  console.log("household meal boxes rules tests\n");
  const rules = fs.readFileSync(RULES_PATH, "utf8");
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules, host: "127.0.0.1", port: 8080 },
  });
  await env.clearFirestore();
  let failed = 0;
  for (const t of tests) {
    try {
      await t.fn();
      console.log(`  PASS  ${t.name}`);
    } catch (err) {
      failed++;
      console.log(`  FAIL  ${t.name}\n        ${String(err)}`);
    }
  }
  await env.cleanup();
  console.log(`\n${tests.length - failed}/${tests.length} passed`);
  if (failed > 0) process.exit(1);
  process.exit(0);
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
