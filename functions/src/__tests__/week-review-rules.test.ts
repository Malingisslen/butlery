/**
 * Hushållet del 8 "Hur gick veckan": the `review` lock on both week
 * collections (`weekReviewLocked`), the household week's member branch that
 * may write only `review`, `cooked`, `revId`, `baseRevId` and `updatedAt`
 * (K2), the `cooked` bounds (K3), and the whole settling and Ångra batches
 * the app sends, at the largest week the rules allow (K4).
 *
 * Run against the Firestore emulator on 127.0.0.1:8080:
 *   npm run test:rules:week-review
 */
import * as fs from "fs";
import * as path from "path";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
  RulesTestEnvironment,
} from "@firebase/rules-unit-testing";
import firebase from "firebase/compat/app";
import "firebase/compat/firestore";

const PROJECT_ID = "butlery-rules-week-review";
const RULES_PATH = path.resolve(__dirname, "../../../firestore.rules");

const HID = "wr-household";
const ADULT = "wr-adult";
// A member who never saved the week: not in `contributorUserIds`.
const ADULT_B = "wr-adult-b";
const TEEN = "wr-teen";
const OUTSIDER = "wr-outsider";
const GUEST = "wr-guest";
const OWN = "wr-own";
const WEEK = "2026-W51";
const STORED_REV = "rev-stored";

const AGE_OK = { ageCompliant: true };
const GUEST_CLAIMS = {
  ageCompliant: true,
  firebase: { sign_in_provider: "anonymous", identities: {} },
};
const YEAR = new Date().getUTCFullYear();
const DAYS = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"];
const now = () => firebase.firestore.FieldValue.serverTimestamp();

let env: RulesTestEnvironment;
type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
function test(name: string, fn: TestFn): void {
  tests.push({ name, fn });
}

const entryId = (i: number) =>
  `0b6f2c1e-1a2b-4c3d-8e9f-${String(i).padStart(12, "0")}`;
// The app's id: `weekReviewEventId`, letters and digits only.
const eventId = (i: number) =>
  `wr${WEEK}${entryId(i)}`.replace(/[^A-Za-z0-9]/g, "");

/** The largest household week the rules accept. */
function bigWeek(extra: Record<string, unknown> = {}): Record<string, unknown> {
  return {
    userId: HID,
    householdId: HID,
    weekStartDate: new Date("2026-12-14T00:00:00Z"),
    entries: Array.from({ length: 21 }, (_, i) => ({
      id: entryId(i), day: DAYS[i % 7], slot: "middag", recipeId: `rec${i % 7}`,
      recipeTitle: "Rätt", proposedBy: ADULT, votedInBy: [ADULT],
    })),
    createdAt: new Date("2026-12-01T10:00:00Z"),
    updatedAt: new Date("2026-12-01T10:00:00Z"),
    schemaVersion: 1,
    revId: STORED_REV,
    contributorUserIds: [ADULT, ...Array.from({ length: 199 }, (_, i) => `c${i}`)],
    presenceBySlot: { mon: { middag: [ADULT, TEEN] } },
    awayBySlot: { tue: { lunch: [TEEN] } },
    variants: Array.from({ length: 10 }, (_, i) => ({
      entryId: entryId(i), ingredientIndex: i, lineHash: "a".repeat(16), chosen: "x".repeat(60),
      kind: "portionSwap", reasonKey: "aip-vänlig", auto: true, personId: null,
    })),
    lunchboxes: Object.fromEntries(DAYS.flatMap((d) => [
      [d, { source: "leftover" }], [`${d}_middag`, { source: "leftover" }],
      [`${d}_ovrigt`, { source: "leftover" }],
    ])),
    cooked: Object.fromEntries(
      Array.from({ length: 20 }, (_, i) => [`k${i}`, new Date("2026-12-15T18:00:00Z")]),
    ),
    ...extra,
  };
}

async function seed(opts: { week?: Record<string, unknown> | null } = {}): Promise<void> {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    const members = [ADULT, ADULT_B, TEEN, GUEST];
    await db.doc(`households/${HID}`).set({
      name: "Hemma",
      members: members.map((userId) => ({ userId, permission: "view", addedAt: new Date() })),
      memberUserIds: members,
      memberPermissions: Object.fromEntries(members.map((u) => [u, "view"])),
      createdBy: ADULT, createdAt: new Date(), updatedAt: new Date(), schemaVersion: 1,
      sourceGroupOwnerId: ADULT, sourceGroupId: "wr-group",
    });
    for (const u of [ADULT, ADULT_B, OUTSIDER, GUEST, OWN]) {
      await db.doc(`users/${u}`).set({ birthYear: YEAR - 35 });
    }
    await db.doc(`users/${TEEN}`).set({ birthYear: YEAR - 15 });
    if (opts.week !== null) {
      await db.doc(`households/${HID}/weeks/${WEEK}`).set(opts.week ?? bigWeek());
    }
    for (let i = 0; i < 84; i++) {
      await db.doc(`households/${HID}/household_pantry/p${i}`).set({
        ingredientName: `vara ${i}`, quantity: 10, unit: "dl", location: "pantry",
        updatedBy: ADULT, updatedAt: new Date(),
      });
    }
    for (const u of [ADULT, ADULT_B, TEEN]) {
      for (let i = 0; i < 7; i++) {
        await db.doc(`users/${u}/recipes/rec${i}`).set({ core: { title: `R${i}`, cookCount: 3 } });
      }
    }
    await db.doc(`weekly_menu_plans/${OWN}_${WEEK}`).set({
      userId: OWN, weekStartDate: new Date("2026-12-14T00:00:00Z"), entries: [],
      createdAt: new Date("2026-12-01T10:00:00Z"), updatedAt: new Date("2026-12-01T10:00:00Z"),
      schemaVersion: 1, revId: STORED_REV,
    });
  });
}

const db = (uid: string, claims: Record<string, unknown> = AGE_OK) =>
  env.authenticatedContext(uid, claims).firestore();
const weekRef = (uid: string, claims: Record<string, unknown> = AGE_OK) =>
  db(uid, claims).doc(`households/${HID}/weeks/${WEEK}`);
const ownRef = (uid: string) => db(uid).doc(`weekly_menu_plans/${OWN}_${WEEK}`);

const rev = (base: string, next: string) => ({ revId: next, baseRevId: base, updatedAt: now() });
const settleFields = (auto = false) => ({ review: { at: now(), auto }, ...rev(STORED_REV, "rev-2") });

async function storedReview(): Promise<Record<string, unknown>> {
  let review: Record<string, unknown> = {};
  await env.withSecurityRulesDisabled(async (ctx) => {
    review = (await ctx.firestore().doc(`households/${HID}/weeks/${WEEK}`).get()).data()!.review;
  });
  return review;
}

/** The app's settling: week, 84 pantry rows, 7 cook events, 7 recipe bumps. */
function settleBatch(uid: string, week: Record<string, unknown> = {}) {
  const d = db(uid);
  const b = d.batch();
  b.update(d.doc(`households/${HID}/weeks/${WEEK}`), { ...settleFields(), ...week });
  for (let i = 0; i < 84; i++) {
    b.update(d.doc(`households/${HID}/household_pantry/p${i}`), {
      quantity: firebase.firestore.FieldValue.increment(-1), updatedAt: now(), updatedBy: uid,
    });
  }
  for (let i = 0; i < 7; i++) {
    b.set(d.doc(`recipe_cook_events/${uid}/events/${eventId(i)}`), {
      recipeId: `rec${i}`, cookedAt: new Date("2026-12-15T17:00:00Z"),
    });
    b.update(d.doc(`users/${uid}/recipes/rec${i}`), {
      "core.cookCount": firebase.firestore.FieldValue.increment(1),
      "core.lastCookedAt": new Date("2026-12-15T17:00:00Z"),
      "core.updatedAt": now(),
    });
  }
  return b;
}

/** The app's Ångra of [settleBatch]. */
function undoBatch(uid: string, base: string, week: Record<string, unknown> = {}) {
  const d = db(uid);
  const b = d.batch();
  b.update(d.doc(`households/${HID}/weeks/${WEEK}`), { "review.undone": true, ...rev(base, "rev-undo"), ...week });
  for (let i = 0; i < 84; i++) {
    b.set(d.doc(`households/${HID}/household_pantry/p${i}`), {
      ingredientName: `vara ${i}`, unit: "dl", location: "pantry",
      quantity: firebase.firestore.FieldValue.increment(1), updatedAt: now(), updatedBy: uid,
    }, { merge: true });
  }
  for (let i = 0; i < 7; i++) {
    b.delete(d.doc(`recipe_cook_events/${uid}/events/${eventId(i)}`));
    b.update(d.doc(`users/${uid}/recipes/rec${i}`), {
      "core.cookCount": firebase.firestore.FieldValue.increment(-1),
      "core.lastCookedAt": firebase.firestore.FieldValue.delete(),
      "core.updatedAt": now(),
      "core.undoneCookEventId": eventId(i),
    });
  }
  return b;
}

// --- K4: the app's whole batches at the largest week -----------------------

for (const [who, uid] of [["an adult contributor", ADULT], ["an adult outside contributorUserIds", ADULT_B], ["a teen", TEEN]] as const) {
  test(`K4: ${who} settles and undoes the largest week in one batch each`, async () => {
    await seed();
    await assertSucceeds(settleBatch(uid).commit());
    await assertSucceeds(undoBatch(uid, "rev-2").commit());
  });
}

// BUT-2537: the settling marks another member's dish cooked in the same write,
// so the server can count it on the owner's recipe.
test("K4: a teen settles the largest week with a cooked mark, and Ångra takes the mark back", async () => {
  await seed();
  await assertSucceeds(settleBatch(TEEN, { "cooked.k20": now() }).commit());
  await assertSucceeds(undoBatch(TEEN, "rev-2", { "cooked.k20": firebase.firestore.FieldValue.delete() }).commit());
});

test("a settling that would pass the 21 marks is refused whole (control: one mark passes)", async () => {
  await seed();
  await assertFails(settleBatch(TEEN, { "cooked.k20": now(), "cooked.k21": now() }).commit());
  await assertSucceeds(settleBatch(TEEN, { "cooked.k20": now() }).commit());
});

test("concurrent answers: the second whole batch is refused, so the pantry is taken once", async () => {
  await seed();
  await assertSucceeds(settleBatch(ADULT).commit());
  // Built on the same stored week as the first.
  await assertFails(settleBatch(ADULT_B).commit());
  await env.withSecurityRulesDisabled(async (ctx) => {
    const row = await ctx.firestore().doc(`households/${HID}/household_pantry/p0`).get();
    if (row.data()!.quantity !== 9) throw new Error(`pantry taken twice: ${row.data()!.quantity}`);
  });
});

// --- K3: review is set once, undone once, never removed --------------------

test("review: a member sets it as {server time, auto}", async () => {
  await seed();
  await assertSucceeds(weekRef(TEEN).update(settleFields(true)));
});

test("review: `at` other than the server's time is refused (control: server time passes)", async () => {
  await seed();
  await assertFails(weekRef(TEEN).update({ review: { at: new Date(), auto: false }, ...rev(STORED_REV, "r2") }));
  await assertSucceeds(weekRef(TEEN).update(settleFields()));
});

test("review: another key, or a missing `auto`, is refused", async () => {
  await seed();
  await assertFails(weekRef(TEEN).update({ review: { at: now(), auto: false, by: TEEN }, ...rev(STORED_REV, "r2") }));
  await assertFails(weekRef(TEEN).update({ review: { at: now() }, ...rev(STORED_REV, "r2") }));
  await assertFails(weekRef(TEEN).update({ review: { at: now(), auto: "no" }, ...rev(STORED_REV, "r2") }));
});

test("review: a second settling is refused; `undone` is set once and never taken back", async () => {
  await seed();
  await assertSucceeds(weekRef(TEEN).update(settleFields()));
  await assertFails(weekRef(ADULT).update({ review: { at: now(), auto: true }, ...rev("rev-2", "rev-3") }));
  await assertSucceeds(weekRef(ADULT).update({ "review.undone": true, ...rev("rev-2", "rev-3") }));
  await assertFails(weekRef(ADULT).update({ "review.undone": false, ...rev("rev-3", "rev-4") }));
  await assertFails(weekRef(ADULT).update({ review: firebase.firestore.FieldValue.delete(), ...rev("rev-3", "rev-4") }));
  // Writing `undone: true` again leaves the stored map equal, so `review` is not an
  // affected key and the rules see no change to it; the second Ångra is stopped on the
  // phone (the undo record is cleared) and by the revision check, not here.
  await assertSucceeds(weekRef(ADULT).update({ "review.undone": true, ...rev("rev-3", "rev-4") }));
  await env.withSecurityRulesDisabled(async (ctx) => {
    const r = (await ctx.firestore().doc(`households/${HID}/weeks/${WEEK}`).get()).data()!.review;
    if (r.undone !== true || r.auto !== false) throw new Error(`review changed: ${JSON.stringify(r)}`);
  });
});

for (const [name, fields] of [
  ["`undone: false`", { "review.undone": false }],
  ["`undone` as a string", { "review.undone": "yes" }],
  ["a person named while undoing", { "review.undone": true, "review.by": TEEN }],
  ["`at` re-timed while undoing", { "review.undone": true, "review.at": now() }],
] as const) {
  test(`review: from a freshly settled week, ${name} is refused (control: a plain Ångra passes)`, async () => {
    await seed();
    await assertSucceeds(weekRef(TEEN).update(settleFields()));
    await assertFails(weekRef(TEEN).update({ ...fields, ...rev("rev-2", "r3") }));
    await assertSucceeds(weekRef(TEEN).update({ "review.undone": true, ...rev("rev-2", "r3") }));
  });
}

test("review: removing it is refused, as is changing `at` while undoing", async () => {
  await seed();
  await assertSucceeds(weekRef(ADULT).update(settleFields()));
  await assertFails(weekRef(ADULT).update({ review: firebase.firestore.FieldValue.delete(), ...rev("rev-2", "rev-3") }));
  await assertFails(weekRef(ADULT).update({ "review.undone": true, "review.auto": true, ...rev("rev-2", "rev-3") }));
});

test("review: an adult's whole-week save carries it (allowed) and dropping it is refused", async () => {
  await seed();
  await assertSucceeds(weekRef(ADULT).update(settleFields()));
  const review = await storedReview();
  await assertSucceeds(weekRef(ADULT).set(bigWeek({ review, ...rev("rev-2", "rev-3") })));
  await assertFails(weekRef(ADULT).set(bigWeek({ ...rev("rev-3", "rev-4") })));
});

function newWeek(extra: Record<string, unknown> = {}): Record<string, unknown> {
  const w = bigWeek(extra);
  if (!("cooked" in extra)) delete w.cooked;
  return w;
}

test("review: a household week created with it is refused (control: without it)", async () => {
  await seed({ week: null });
  await assertFails(weekRef(ADULT).set(newWeek({ review: { at: now(), auto: false } })));
  await assertSucceeds(weekRef(ADULT).set(newWeek()));
});

test("cooked: a household week created with marks is refused, even empty or malformed (control: without)", async () => {
  await seed({ week: null });
  await assertFails(weekRef(ADULT).set(newWeek({ cooked: {} })));
  await assertFails(weekRef(ADULT).set(newWeek({ cooked: "x" })));
  await assertFails(weekRef(ADULT).set(newWeek({
    cooked: Object.fromEntries(Array.from({ length: 30 }, (_, i) => [`k${i}`, now()])),
  })));
  await assertSucceeds(weekRef(ADULT).set(newWeek()));
});

test("review on a person's own week: the owner sets it, cannot drop it, cannot create with it", async () => {
  await seed();
  await assertSucceeds(ownRef(OWN).update({ review: { at: now(), auto: false }, ...rev(STORED_REV, "o2") }));
  await assertFails(ownRef(OWN).update({ review: firebase.firestore.FieldValue.delete(), ...rev("o2", "o3") }));
  await assertSucceeds(ownRef(OWN).update({ "review.undone": true, ...rev("o2", "o3") }));
  const fresh = db(OWN).doc(`weekly_menu_plans/${OWN}_2026-W52`);
  await assertFails(fresh.set({
    userId: OWN, weekStartDate: new Date("2026-12-21T00:00:00Z"), entries: [],
    createdAt: now(), updatedAt: now(), schemaVersion: 1, review: { at: now(), auto: false },
  }));
});

// --- K2: the member branch touches nothing else ----------------------------

const personalFields: Record<string, unknown> = {
  entries: [],
  presenceBySlot: {},
  awayBySlot: {},
  lunchboxes: {},
  variants: [],
  contributorUserIds: [ADULT, TEEN],
  lastChangedBy: TEEN,
  lastChangedAt: new Date(),
  eaterCounts: {},
};

for (const [field, value] of Object.entries(personalFields)) {
  test(`K2: a teen settling and touching \`${field}\` is refused (control: settling alone passes)`, async () => {
    await seed();
    await assertFails(weekRef(TEEN).update({ ...settleFields(), [field]: value }));
    await assertSucceeds(weekRef(TEEN).update(settleFields()));
  });
}

test("K2: a guest, a non-member and an account that is not age-compliant are refused", async () => {
  await seed();
  await assertFails(weekRef(GUEST, GUEST_CLAIMS).update(settleFields()));
  await assertFails(weekRef(OUTSIDER).update(settleFields()));
  await assertFails(weekRef(TEEN, {}).update(settleFields()));
  await assertSucceeds(weekRef(TEEN).update(settleFields()));
});

test("K2: the member branch still needs a new revId built on the stored one", async () => {
  await seed();
  await assertFails(weekRef(TEEN).update({ review: { at: now(), auto: false }, revId: "x", baseRevId: "old", updatedAt: now() }));
  await assertFails(weekRef(TEEN).update({ review: { at: now(), auto: false }, updatedAt: now() }));
});

test("K2: the member branch stamps updatedAt with the server's time (control: server time passes)", async () => {
  await seed();
  await assertFails(weekRef(TEEN).update({
    review: { at: now(), auto: false }, revId: "rev-2", baseRevId: STORED_REV,
    updatedAt: new Date("2099-01-01T00:00:00Z"),
  }));
  await assertSucceeds(weekRef(TEEN).update({
    review: { at: now(), auto: false }, revId: "rev-2", baseRevId: STORED_REV, updatedAt: now(),
  }));
});

test("K2: the member branch refuses a revId equal to the stored one (control: a new one passes)", async () => {
  await seed();
  await assertFails(weekRef(TEEN).update({
    review: { at: now(), auto: false }, revId: STORED_REV, baseRevId: STORED_REV, updatedAt: now(),
  }));
  await assertSucceeds(weekRef(TEEN).update({
    review: { at: now(), auto: false }, revId: "rev-2", baseRevId: STORED_REV, updatedAt: now(),
  }));
});

// --- cooked (card P4) ------------------------------------------------------

test("cooked: a teen adds a mark and takes it off again", async () => {
  await seed();
  await assertSucceeds(weekRef(TEEN).update({ [`cooked.${entryId(0)}`]: now(), ...rev(STORED_REV, "c2") }));
  await assertSucceeds(weekRef(TEEN).update({ [`cooked.${entryId(0)}`]: firebase.firestore.FieldValue.delete(), ...rev("c2", "c3") }));
});

test("cooked: a 22nd mark is refused (control: the 21st passes)", async () => {
  await seed();
  await assertSucceeds(weekRef(TEEN).update({ "cooked.k20": now(), ...rev(STORED_REV, "c2") }));
  await assertFails(weekRef(TEEN).update({ "cooked.k21": now(), ...rev("c2", "c3") }));
});

test("cooked: changing a stored mark is refused", async () => {
  await seed();
  await assertFails(weekRef(TEEN).update({ "cooked.k0": now(), ...rev(STORED_REV, "c2") }));
  await assertFails(weekRef(ADULT).set(bigWeek({ ...rev(STORED_REV, "c2"), cooked: { k0: new Date() } })));
});

async function run(): Promise<void> {
  console.log("week review (hushållet del 8) rules tests\n");
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules: fs.readFileSync(RULES_PATH, "utf8"), host: "127.0.0.1", port: 8080 },
  });
  let failed = 0;
  for (const t of tests) {
    try {
      await t.fn();
      console.log(`  PASS  ${t.name}`);
    } catch (err) {
      failed++;
      console.log(`  FAIL  ${t.name}`);
      console.log(err);
    }
  }
  await env.cleanup();
  console.log(`\n${tests.length - failed}/${tests.length} passed` + (failed ? `, ${failed} failed` : ""));
  if (failed > 0) process.exit(1);
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
