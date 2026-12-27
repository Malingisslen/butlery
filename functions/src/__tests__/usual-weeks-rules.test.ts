/**
 * Firestore rules tests for `usualWeeks` (BUT-2539): the usual weeks a person
 * keeps on `users/{uid}/settings/preferences` and the ones a household shares
 * on `households/{hid}`. In a household any adult member writes them, a view
 * member included; everyone else in it only reads.
 *
 * Prerequisite: Firestore emulator on 127.0.0.1:8080.
 * Run with: npm run test:rules:usual-weeks  (from functions/)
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

const PROJECT_ID = "butlery-rules-usual-weeks";
const RULES_PATH = process.env.RULES_PATH ??
  path.resolve(__dirname, "../../../firestore.rules");

const ADMIN = "uw-admin-uid";
const VIEWER = "uw-viewer-uid";
const TEEN = "uw-teen-uid";
const TEEN_ADMIN = "uw-teen-admin-uid";
const NO_YEAR = "uw-no-year-uid";
const STRANGER = "uw-stranger-uid";
const MEMBERS = [ADMIN, VIEWER, TEEN, TEEN_ADMIN, NO_YEAR];
const ADMINS = [ADMIN, TEEN_ADMIN];
const HOUSEHOLD = "households/uw-household";

let env: RulesTestEnvironment;

type Doc = Record<string, unknown>;
type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
function test(name: string, fn: TestFn): void {
  tests.push({ name, fn });
}

const serverTs = () => firebase.firestore.FieldValue.serverTimestamp();
const removed = () => firebase.firestore.FieldValue.delete();

/** Every weekday, as the field stores them. */
const DAYS = "1234567";

function week(id: string, extra: Doc = {}): Doc {
  return {
    id, name: "Barnvecka", dinners: DAYS, lunchboxes: "2", away: [], ...extra,
  };
}

/** Two weeks that take turns, as the app writes them. */
function usual(extra: Doc = {}): Doc {
  return {
    weeks: [week("barn"), week("egen", { away: ["child-1", "child-2"] })],
    people: ["child-1", "child-2"],
    pattern: { start: "2026-09-18", first: "barn", second: "egen" },
    picks: { "2026-W53": "flip" },
    leftovers: true,
    ...extra,
  };
}

/**
 * Everything the app can store at once, as the app writes it:
 * `usual_weeks_rules_fixture_test.dart` holds the file equal to that.
 */
const FULL = JSON.parse(fs.readFileSync(
  path.resolve(__dirname, "../../../test/fixtures/usual_weeks/full.json"),
  "utf8",
)) as Doc;
const fullUsual = (extra: Doc = {}): Doc => ({ ...FULL, ...extra });
/** What the server has counted in a document that [FULL] is saved to. */
const COUNTED = { usualWeeksEpoch: FULL.epoch };

function householdBody(extra: Doc = {}): Doc {
  const permission = (uid: string) => ADMINS.includes(uid) ? "admin" : "view";
  return {
    name: "Familjen Berg",
    members: MEMBERS.map((userId) => ({
      userId, permission: permission(userId), addedAt: new Date(),
    })),
    memberUserIds: MEMBERS,
    memberPermissions: Object.fromEntries(
      MEMBERS.map((uid) => [uid, permission(uid)])),
    createdBy: ADMIN,
    createdAt: new Date(),
    updatedAt: new Date(),
    schemaVersion: 1,
    ...extra,
  };
}

async function store(docPath: string, body: Doc | null): Promise<void> {
  await env.withSecurityRulesDisabled(async (admin) => {
    const ref = admin.firestore().doc(docPath);
    await (body === null ? ref.delete() : ref.set(body));
  });
}

async function seedPeople(): Promise<void> {
  const year = new Date().getUTCFullYear();
  for (const uid of [ADMIN, VIEWER, STRANGER]) {
    await store(`users/${uid}`, { birthYear: year - 40 });
  }
  for (const uid of [TEEN, TEEN_ADMIN]) {
    await store(`users/${uid}`, { birthYear: year - 16 });
  }
  await store(`users/${NO_YEAR}`, { displayName: "x" });
  await store("ingredients/lök", { swedish: "lök", status: "validated" });
}

const dbAs = (uid: string, token: Doc = {}) =>
  env.authenticatedContext(uid, { ageCompliant: true, ...token }).firestore();
const householdAs = (uid: string, token: Doc = {}) =>
  dbAs(uid, token).doc(HOUSEHOLD);
const settingsPath = (uid: string) => `users/${uid}/settings/preferences`;
const settingsAs = (uid: string) => dbAs(uid).doc(settingsPath(uid));

const save = (uid: string, usualWeeks: unknown, extra: Doc = {}) =>
  householdAs(uid).update({ usualWeeks, updatedAt: serverTs(), ...extra });
const saveOwn = (uid: string, usualWeeks: unknown) =>
  settingsAs(uid).set({ usualWeeks }, { mergeFields: ["usualWeeks"] });

/** A damaged form costs less than the fullest one, which fits the cap below. */
async function refused(write: Promise<unknown>, what: string): Promise<void> {
  await assertFails(write).catch(() => {
    throw new Error(`${what} was taken`);
  });
}

/** What a save must not be able to hold, by what is wrong with it. */
const BAD: Record<string, unknown> = {
  "not a map": "x",
  "null": null,
  "an unknown key": usual({ note: "x" }),
  "no weeks key": (() => {
    const { weeks: _weeks, ...rest } = usual();
    return rest;
  })(),
  "no people key": (() => {
    const { people: _people, ...rest } = usual();
    return rest;
  })(),
  "five weeks": usual({ weeks: ["a", "b", "c", "d", "e"].map((id) => week(id)) }),
  "no week at all": usual({ weeks: [] }),
  "a week with an unknown key": usual({ weeks: [week("a", { by: "x" }), week("b")] }),
  "a week with no name": usual({ weeks: [week("a", { name: "" }), week("b")] }),
  "a name of 25": usual({ weeks: [week("a"), week("b", { name: "x".repeat(25) })] }),
  "a name that is no text": usual({ weeks: [week("a", { name: 5 }), week("b")] }),
  "an id of 65": usual({ weeks: [week("a".repeat(65)), week("b")] }),
  "a day that is none": usual({ weeks: [week("a", { dinners: "8" }), week("b")] }),
  "a day twice": usual({ weeks: [week("a", { lunchboxes: "11" }), week("b")] }),
  "days in a list": usual({ weeks: [week("a", { dinners: ["1", "2"] }), week("b")] }),
  "a damaged last week": usual({
    weeks: [week("a"), week("b"), week("c"), week("d", { dinners: "x" })],
  }),
  "a damaged third week": usual({
    weeks: [week("a"), week("b"), week("c", { dinners: "x" })],
  }),
  "a name on two lines": usual({ weeks: [week("a", { name: "a\nb" }), week("b")] }),
  "an away that is no list": usual({ weeks: [week("a", { away: "child-1" }), week("b")] }),
  "someone away who is not in people": usual({
    weeks: [week("a"), week("b", { away: ["child-3"] })],
  }),
  "a count of none": usual({ weeks: [week("a", { count: 0 }), week("b")] }),
  "a count of 51": usual({ weeks: [week("a", { count: 51 }), week("b")] }),
  "a count that is no number": usual({ weeks: [week("a", { count: "x" }), week("b")] }),
  "51 people": usual({ people: Array.from({ length: 51 }, (_, i) => `child-${i}`) }),
  "people with long ids": usual({ people: ["child-1", "child-2", "x".repeat(6400)] }),
  "people who are no text": usual({ people: ["child-1", "child-2", { a: 1 }] }),
  "a start that is no date": usual({
    pattern: { start: "fredag", first: "barn", second: "egen" },
  }),
  "a pattern with an unknown key": usual({
    pattern: { start: "2026-09-18", first: "barn", second: "egen", by: "x" },
  }),
  "13 picks": usual({
    picks: Object.fromEntries(
      Array.from({ length: 13 }, (_, i) => [`2026-W${30 + i}`, "flip"])),
  }),
  "a pattern with one week": usual({
    pattern: { start: "2026-09-18", first: "barn" },
  }),
  "a pick for no week": usual({ picks: { nextWeek: "flip" } }),
  "a pick that is no text": usual({ picks: { "2026-W53": { a: 1 } } }),
  "a pick that is a long text": usual({ picks: { "2026-W53": "x".repeat(65) } }),
  "a current that is no id": usual({ current: "Egen vecka!" }),
  "leftovers that is no yes or no": usual({ leftovers: "ja" }),
};

// ---- The household ----

test("an adult saves, changes and takes away the household's weeks, a view member too", async () => {
  for (const uid of [ADMIN, VIEWER]) {
    await store(HOUSEHOLD, householdBody());
    await assertSucceeds(save(uid, usual()));
    await assertSucceeds(save(uid, usual({ leftovers: false })));
    await assertSucceeds(householdAs(uid).update(
      "usualWeeks.picks.2027-W01", "flip", "updatedAt", serverTs()));
    await assertSucceeds(householdAs(uid).update({
      "usualWeeks.picks.2027-W01": removed(), "updatedAt": serverTs(),
    }));
    await assertSucceeds(save(uid, removed()));
  }
});

test("every member reads them, a teen included", async () => {
  await store(HOUSEHOLD, householdBody({ usualWeeks: usual() }));
  await assertSucceeds(householdAs(TEEN).get());
  await assertFails(householdAs(STRANGER).get());
});

test("a teen, a teen who is admin and an account without a birth year cannot write", async () => {
  await store(HOUSEHOLD, householdBody({ usualWeeks: usual() }));
  for (const uid of [TEEN, TEEN_ADMIN, NO_YEAR]) {
    await assertFails(save(uid, usual({ leftovers: false })));
    await assertFails(save(uid, removed()));
  }
  await assertSucceeds(save(VIEWER, usual({ leftovers: false })));
});

test("a guest, an account without the age claim, a stranger and nobody cannot write", async () => {
  await store(HOUSEHOLD, householdBody());
  await assertFails(householdAs(VIEWER, {
    firebase: { sign_in_provider: "anonymous" },
  }).update({ usualWeeks: usual(), updatedAt: serverTs() }));
  await assertFails(env.authenticatedContext(VIEWER).firestore().doc(HOUSEHOLD)
    .update({ usualWeeks: usual(), updatedAt: serverTs() }));
  await assertFails(save(STRANGER, usual()));
  await assertFails(env.unauthenticatedContext().firestore().doc(HOUSEHOLD)
    .update({ usualWeeks: usual(), updatedAt: serverTs() }));
});

test("someone who has left cannot write", async () => {
  const body = householdBody();
  await store(HOUSEHOLD, body);
  await assertSucceeds(save(VIEWER, usual()));
  await store(HOUSEHOLD, {
    ...body, memberUserIds: MEMBERS.filter((uid) => uid !== VIEWER),
  });
  await assertFails(save(VIEWER, usual()));
});

test("nothing else goes with the save, and its time is the server's", async () => {
  await store(HOUSEHOLD, householdBody());
  await assertFails(save(VIEWER, usual(), { name: "Nytt namn" }));
  await assertFails(save(ADMIN, usual(), { name: "Nytt namn" }));
  await assertFails(save(VIEWER, usual(), { updatedAt: new Date(2020, 1, 1) }));
  await assertSucceeds(save(VIEWER, usual()));
});

test("a household is not made with them, and one week is not shared", async () => {
  const own = {
    ...householdBody(),
    memberUserIds: [ADMIN], memberPermissions: { [ADMIN]: "admin" },
  };
  await store("households/uw-new", null);
  const create = (body: Doc) => dbAs(ADMIN).doc("households/uw-new").set(body);
  await assertFails(create({ ...own, usualWeeks: usual() }));
  await assertFails(create({ ...own, usualWeeksEpoch: 1 }));
  await assertSucceeds(create(own));
  await store(HOUSEHOLD, householdBody());
  await assertFails(save(ADMIN, usual({ weeks: [week("barn")] })));
});

test("the household refuses every damaged form", async () => {
  await store(HOUSEHOLD, householdBody());
  for (const [what, value] of Object.entries(BAD)) {
    await refused(save(VIEWER, value), `the household: ${what}`);
  }
  await assertSucceeds(save(VIEWER, usual()));
});

test("a pick alone does not bring the field back once it is gone", async () => {
  await store(HOUSEHOLD, householdBody());
  await assertFails(householdAs(VIEWER).update({
    "usualWeeks.picks.2027-W01": "flip", "updatedAt": serverTs(),
  }));
  await store(settingsPath(ADMIN), { portionSize: "small" });
  await assertFails(settingsAs(ADMIN).update({ "usualWeeks.picks.2027-W01": "flip" }));
});

// ---- A copy from before the server took someone out ----

test("a save built on a copy from before someone was taken out is refused", async () => {
  const usualWeeks = usual({ epoch: 1, people: [], weeks: [week("barn"), week("egen")] });
  const stored = { usualWeeks, usualWeeksEpoch: 1 };
  await store(HOUSEHOLD, householdBody(stored));
  await store(settingsPath(ADMIN), stored);
  await assertFails(save(ADMIN, usual()));
  await assertFails(saveOwn(ADMIN, usual()));
  await assertFails(save(ADMIN, { ...usualWeeks, epoch: 2 }));
  await assertSucceeds(save(ADMIN, { ...usualWeeks, leftovers: false }));
  await assertSucceeds(saveOwn(ADMIN, { ...usualWeeks, leftovers: false }));
  await assertSucceeds(householdAs(ADMIN).update({
    "usualWeeks.picks.2027-W01": "flip", "updatedAt": serverTs(),
  }));
});

test("nor does it bring someone back after the weeks were taken away", async () => {
  await store(HOUSEHOLD, householdBody({ usualWeeksEpoch: 1 }));
  await store(settingsPath(ADMIN), { usualWeeksEpoch: 1 });
  await assertFails(save(ADMIN, usual()));
  await assertFails(saveOwn(ADMIN, usual()));
  await assertSucceeds(save(ADMIN, usual({ epoch: 1 })));
  await assertSucceeds(saveOwn(ADMIN, usual({ epoch: 1 })));
});

test("only the server moves the count", async () => {
  await store(HOUSEHOLD, householdBody());
  await store(settingsPath(ADMIN), null);
  await assertFails(save(ADMIN, usual({ epoch: 3 })));
  await assertFails(saveOwn(ADMIN, usual({ epoch: 3 })));
  await assertFails(save(ADMIN, usual({ epoch: 3 }), { usualWeeksEpoch: 3 }));
  await assertFails(householdAs(ADMIN).update({
    usualWeeksEpoch: 3, updatedAt: serverTs(),
  }));
  await assertFails(settingsAs(ADMIN).set({ usualWeeksEpoch: 3 }));
  await store(settingsPath(ADMIN), { usualWeeksEpoch: 1 });
  await assertFails(settingsAs(ADMIN).update({ usualWeeksEpoch: 3 }));
  await assertFails(settingsAs(ADMIN).update({ usualWeeksEpoch: removed() }));
  await assertSucceeds(settingsAs(ADMIN).update({ portionSize: "small" }));
});

// ---- The account ----

test("the weeks are kept on no other settings document", async () => {
  const other = `users/${ADMIN}/settings/other`;
  await store(other, null);
  await assertFails(dbAs(ADMIN).doc(other).set({ usualWeeks: usual() }));
  await assertSucceeds(dbAs(ADMIN).doc(other).set({ portionSize: "small" }));
  await assertFails(dbAs(ADMIN).doc(other).update({ usualWeeks: usual() }));
});

test("everyone saves their own, a teen included, and one week is enough", async () => {
  for (const uid of [ADMIN, TEEN]) {
    await store(settingsPath(uid), null);
    await assertSucceeds(saveOwn(uid, usual({ weeks: [week("barn")], people: [] })));
    await assertSucceeds(saveOwn(uid, usual()));
    await assertSucceeds(settingsAs(uid).update({
      "usualWeeks.picks.2027-W01": "flip",
    }));
    await assertSucceeds(settingsAs(uid).update({ usualWeeks: removed() }));
  }
});

test("nobody reads or writes another person's", async () => {
  await store(settingsPath(ADMIN), { usualWeeks: usual() });
  const ref = dbAs(VIEWER).doc(settingsPath(ADMIN));
  await assertFails(ref.get());
  await assertFails(ref.update({ usualWeeks: usual() }));
});

test("the account refuses every damaged form, new and changed", async () => {
  for (const stored of [null, { usualWeeks: usual() }]) {
    for (const [what, value] of Object.entries(BAD)) {
      await store(settingsPath(ADMIN), stored);
      await refused(saveOwn(ADMIN, value), `the account: ${what}`);
    }
  }
});

test("a save replaces the whole field and leaves the other settings", async () => {
  await store(settingsPath(ADMIN), { portionSize: "small", usualWeeks: usual() });
  const { pattern: _pattern, ...byHand } = usual({ picks: {}, current: "egen" });
  await assertSucceeds(saveOwn(ADMIN, byHand));
  const got = (await settingsAs(ADMIN).get()).data() ?? {};
  if (JSON.stringify(Object.keys(got).sort()) !== '["portionSize","usualWeeks"]') {
    throw new Error(`settings hold ${Object.keys(got)}`);
  }
  if ("pattern" in got.usualWeeks || Object.keys(got.usualWeeks.picks).length > 0) {
    throw new Error("the earlier pattern and picks are still there");
  }
});

// ---- The 1000-expression cap ----

test("the fullest form fits, new and over another", async () => {
  await store(HOUSEHOLD, householdBody(COUNTED));
  await assertSucceeds(save(VIEWER, fullUsual()));
  await assertSucceeds(save(VIEWER, fullUsual({ leftovers: true })));
  await assertSucceeds(save(ADMIN, fullUsual()));
  await store(settingsPath(ADMIN), COUNTED);
  await assertSucceeds(saveOwn(ADMIN, fullUsual()));
  await assertSucceeds(saveOwn(ADMIN, fullUsual({ leftovers: true })));
});

test("the other saves still go through on a document that holds the fullest form", async () => {
  await store(HOUSEHOLD, householdBody({
    ...COUNTED, usualWeeks: fullUsual(), ingredientMeanings: { mirepoix: "lök" },
  }));
  await assertSucceeds(householdAs(ADMIN).update({
    name: "Berg", updatedAt: serverTs(),
  }));
  await assertSucceeds(householdAs(VIEWER).update({
    "ingredientMeanings.sambal": "lök",
    "ingredientMeaningKey": "sambal",
    "updatedAt": serverTs(),
  }));
  await assertSucceeds(householdAs(VIEWER).update({
    mealFit: "personSwap", updatedAt: serverTs(),
  }));
  await store(settingsPath(ADMIN), { ...COUNTED, usualWeeks: fullUsual() });
  await assertSucceeds(settingsAs(ADMIN).set({
    savedMenuWishes: Array.from({ length: 12 }, (_, i) => ({
      id: `w${i}`, name: "x".repeat(40), text: "y".repeat(300),
    })),
  }, { merge: true }));
  await assertSucceeds(settingsAs(ADMIN).set({
    fixedDays: Object.fromEntries([1, 2, 3, 4, 5, 6, 7].flatMap((d) =>
      ["lunch", "middag", "ovrigt"].map((meal) =>
        [`${d}-${meal}`, { text: "x".repeat(80), paused: false }]))),
  }, { merge: true }));
});

async function run(): Promise<void> {
  console.log("usual weeks rules tests\n");
  const rules = fs.readFileSync(RULES_PATH, "utf8");
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules, host: "127.0.0.1", port: 8080 },
  });
  await env.clearFirestore();
  await seedPeople();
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
  console.log(
    `\n${tests.length - failed}/${tests.length} passed` +
      (failed ? `, ${failed} failed` : "")
  );
  if (failed > 0) process.exit(1);
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
