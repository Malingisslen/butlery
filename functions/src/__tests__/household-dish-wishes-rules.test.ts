/**
 * Firestore rules tests for hushållet del 6 (önskningar):
 *  - `households/{hid}/dish_wishes/{wishId}`: every member reads; a member
 *    who is signed in, not a guest and age-compliant creates a wish with
 *    their own heart (a teen included), an adult also one for a child; each
 *    update changes exactly one heart; `contributorUserIds` grows by the
 *    writer and never shrinks; the last heart goes by deleting; an adult
 *    deletes anyone's wish.
 *
 * Every refusal has a control that differs in one variable.
 *
 * Prerequisite: Firestore emulator on 127.0.0.1:8080.
 * Run with: npm run test:rules:household-dish-wishes  (from functions/)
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

const PROJECT_ID = "butlery-rules-household-dish-wishes";
const RULES_PATH = path.resolve(__dirname, "../../../firestore.rules");

const RUN = Date.now().toString(36);
const HID = `dw-household-${RUN}`;
const OWNER = "dw-owner";
const ADULT = "dw-adult";
const TEEN = "dw-teen";
const UNDERAGE = "dw-underage";
const GUEST = "dw-guest";
const OUTSIDER = "dw-outsider";
const MEMBERS = [OWNER, ADULT, TEEN, UNDERAGE, GUEST];

const AGE_OK = { ageCompliant: true };
const NO_CLAIMS = {};
const GUEST_CLAIMS = {
  ageCompliant: true,
  firebase: { sign_in_provider: "anonymous", identities: {} },
};

const YEAR = new Date().getUTCFullYear();
const KID = "diner-elsa";
const KID2 = "diner-olle";
// A stored wish: OWNER's recipe r1, OWNER's heart.
const STORED = `${OWNER}_r1`;
const STAMP = new Date("2026-12-14T10:00:00Z");

let env: RulesTestEnvironment;

type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
function test(name: string, fn: TestFn): void {
  tests.push({ name, fn });
}

const serverTime = () => firebase.firestore.FieldValue.serverTimestamp();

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

/** A new wish with the writer's own heart. */
function wishBody(
  writer: string,
  owner = writer,
  recipeId = "r2",
  extra: Record<string, unknown> = {},
): Record<string, unknown> {
  return {
    recipeId,
    recipeOwnerId: owner,
    recipeTitle: "Linssoppa",
    proposedBy: writer,
    votedInBy: [writer],
    forProfileIds: [],
    contributorUserIds: [writer],
    createdAt: serverTime(),
    updatedAt: serverTime(),
    ...extra,
  };
}

async function seed(stored: Record<string, unknown> = {}): Promise<void> {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await db.doc(`households/${HID}`).set(householdBody(MEMBERS));
    await db.doc(`users/${TEEN}`).set({ birthYear: YEAR - 15, isMinor: true });
    await db.doc(`users/${ADULT}`).set({ birthYear: YEAR - 30, isMinor: false });
    await db.doc(`users/${OWNER}`).set({ birthYear: YEAR - 40, isMinor: false });
    await db.doc(`users/${GUEST}`).set({ birthYear: YEAR - 30, isMinor: false });
    await db.doc(`users/${UNDERAGE}`).set({ birthYear: YEAR - 30, isMinor: false });
    // An adult, so a deny on a limb with an adult arm comes from membership.
    await db.doc(`users/${OUTSIDER}`).set({ birthYear: YEAR - 30, isMinor: false });
    await db.doc(`households/${HID}/dish_wishes/${STORED}`).set({
      recipeId: "r1",
      recipeOwnerId: OWNER,
      recipeTitle: "Köttbullar",
      proposedBy: OWNER,
      votedInBy: [OWNER],
      forProfileIds: [],
      contributorUserIds: [OWNER],
      createdAt: STAMP,
      updatedAt: STAMP,
      ...stored,
    });
  });
}

function dbAs(uid: string, claims: Record<string, unknown> = AGE_OK) {
  return env.authenticatedContext(uid, claims).firestore();
}
function wishAs(uid: string, wishId: string, claims: Record<string, unknown> = AGE_OK) {
  return dbAs(uid, claims).doc(`households/${HID}/dish_wishes/${wishId}`);
}
/** One heart on/off, as the app writes it. */
function heart(
  uid: string,
  votedInBy: string[],
  contributors: string[],
  extra: Record<string, unknown> = {},
): Record<string, unknown> {
  return { votedInBy, contributorUserIds: contributors, updatedAt: serverTime(), ...extra };
}

// --- read --------------------------------------------------------------------

test("read: an adult and a teen read a wish and the list; an outsider is denied", async () => {
  await seed();
  await assertSucceeds(wishAs(TEEN, STORED).get());
  await assertSucceeds(dbAs(ADULT).collection(`households/${HID}/dish_wishes`).get());
  await assertFails(wishAs(OUTSIDER, STORED).get());
  await assertFails(dbAs(OUTSIDER).collection(`households/${HID}/dish_wishes`).get());
});

// --- create ------------------------------------------------------------------

test("create: an adult and a teen create a wish with their own heart", async () => {
  await seed();
  await assertSucceeds(wishAs(ADULT, `${ADULT}_r2`).set(wishBody(ADULT)));
  await assertSucceeds(wishAs(TEEN, `${OWNER}_r3`).set(wishBody(TEEN, OWNER, "r3")));
});

test("create: an adult creates a wish for a child; a teen is denied (control: adult)", async () => {
  await seed();
  const forKid = (w: string) => wishBody(w, OWNER, "r4", { votedInBy: [], forProfileIds: [KID] });
  await assertFails(wishAs(TEEN, `${OWNER}_r4`).set(forKid(TEEN)));
  await assertSucceeds(wishAs(ADULT, `${OWNER}_r4`).set(forKid(ADULT)));
});

test("create: a wrong id is denied (control: the id bound to owner and recipe)", async () => {
  await seed();
  await assertFails(wishAs(ADULT, `${OWNER}_r9`).set(wishBody(ADULT, OWNER, "r2")));
  await assertFails(wishAs(ADULT, "r2").set(wishBody(ADULT, OWNER, "r2")));
  await assertSucceeds(wishAs(ADULT, `${OWNER}_r2`).set(wishBody(ADULT, OWNER, "r2")));
});

test("create: another uid as proposer or heart is denied (control: own uid)", async () => {
  await seed();
  const id = `${OWNER}_r2`;
  await assertFails(wishAs(ADULT, id).set(wishBody(ADULT, OWNER, "r2", { proposedBy: OWNER })));
  await assertFails(wishAs(ADULT, id).set(wishBody(ADULT, OWNER, "r2", { votedInBy: [OWNER] })));
  await assertFails(wishAs(ADULT, id).set(wishBody(ADULT, OWNER, "r2", { votedInBy: [ADULT, OWNER] })));
  await assertFails(wishAs(ADULT, id).set(wishBody(ADULT, OWNER, "r2", { contributorUserIds: [ADULT, OWNER] })));
  await assertSucceeds(wishAs(ADULT, id).set(wishBody(ADULT, OWNER, "r2")));
});

test("create: an own heart plus a child, or no heart, is denied (control: own heart)", async () => {
  await seed();
  const id = `${OWNER}_r2`;
  await assertFails(wishAs(ADULT, id).set(wishBody(ADULT, OWNER, "r2", { forProfileIds: [KID] })));
  await assertFails(wishAs(ADULT, id).set(wishBody(ADULT, OWNER, "r2", { votedInBy: [] })));
  await assertFails(wishAs(ADULT, id).set(wishBody(ADULT, OWNER, "r2", { votedInBy: [], forProfileIds: [KID, KID2] })));
  await assertSucceeds(wishAs(ADULT, id).set(wishBody(ADULT, OWNER, "r2")));
});

test("create: an image url, a client time or a long title is denied (control: the app's map)", async () => {
  await seed();
  const id = `${OWNER}_r2`;
  await assertFails(wishAs(ADULT, id).set(wishBody(ADULT, OWNER, "r2", { recipeImageUrl: "https://x" })));
  await assertFails(wishAs(ADULT, id).set(wishBody(ADULT, OWNER, "r2", { createdAt: STAMP })));
  await assertFails(wishAs(ADULT, id).set(wishBody(ADULT, OWNER, "r2", { recipeTitle: "x".repeat(201) })));
  await assertFails(wishAs(ADULT, id).set(wishBody(ADULT, OWNER, "r2", { recipeTitle: "" })));
  await assertSucceeds(wishAs(ADULT, id).set(wishBody(ADULT, OWNER, "r2", { recipeTitle: "x".repeat(200) })));
});

test("create: a client updatedAt, an empty recipe id or a bad child id is denied (control: the app's map)", async () => {
  await seed();
  await assertFails(wishAs(ADULT, `${OWNER}_r2`).set(wishBody(ADULT, OWNER, "r2", { updatedAt: STAMP })));
  await assertFails(wishAs(ADULT, `${OWNER}_`).set(wishBody(ADULT, OWNER, "")));
  const forKid = (kid: unknown) => wishBody(ADULT, OWNER, "r4", { votedInBy: [], forProfileIds: [kid] });
  await assertFails(wishAs(ADULT, `${OWNER}_r4`).set(forKid(7)));
  // A one-key map has size() 1, so only `is string` refuses it.
  await assertFails(wishAs(ADULT, `${OWNER}_r4`).set(forKid({ k: "v" })));
  await assertFails(wishAs(ADULT, `${OWNER}_r4`).set(forKid("")));
  await assertFails(wishAs(ADULT, `${OWNER}_r4`).set(forKid("k".repeat(129))));
  await assertSucceeds(wishAs(ADULT, `${OWNER}_r4`).set(forKid("k".repeat(128))));
});

test("create: a guest, an under-age token and an outsider are denied (control: same uid allowed)", async () => {
  await seed();
  await assertFails(wishAs(GUEST, `${GUEST}_r2`, GUEST_CLAIMS).set(wishBody(GUEST)));
  await assertFails(wishAs(UNDERAGE, `${UNDERAGE}_r2`, NO_CLAIMS).set(wishBody(UNDERAGE)));
  await assertFails(wishAs(OUTSIDER, `${OUTSIDER}_r2`).set(wishBody(OUTSIDER)));
  await assertSucceeds(wishAs(GUEST, `${GUEST}_r2`).set(wishBody(GUEST)));
  await assertSucceeds(wishAs(UNDERAGE, `${UNDERAGE}_r2`).set(wishBody(UNDERAGE)));
});

// --- update: hearts ----------------------------------------------------------

test("update: a teen and an adult add their own heart", async () => {
  await seed();
  await assertSucceeds(wishAs(TEEN, STORED).update(heart(TEEN, [OWNER, TEEN], [OWNER, TEEN])));
  await assertSucceeds(wishAs(ADULT, STORED).update(heart(ADULT, [OWNER, TEEN, ADULT], [OWNER, TEEN, ADULT])));
});

test("update: removing an own heart that leaves others goes through", async () => {
  await seed({ votedInBy: [OWNER, TEEN], contributorUserIds: [OWNER, TEEN] });
  await assertSucceeds(wishAs(TEEN, STORED).update(heart(TEEN, [OWNER], [OWNER, TEEN])));
});

test("update: adding another person's heart is denied (control: own heart)", async () => {
  await seed();
  await assertFails(wishAs(ADULT, STORED).update(heart(ADULT, [OWNER, TEEN], [OWNER, ADULT])));
  await assertFails(wishAs(ADULT, STORED).update(heart(ADULT, [OWNER, ADULT, TEEN], [OWNER, ADULT])));
  await assertSucceeds(wishAs(ADULT, STORED).update(heart(ADULT, [OWNER, ADULT], [OWNER, ADULT])));
});

test("update: removing another person's heart is denied (control: own heart removed)", async () => {
  await seed({ votedInBy: [OWNER, ADULT], contributorUserIds: [OWNER, ADULT] });
  await assertFails(wishAs(ADULT, STORED).update(heart(ADULT, [ADULT], [OWNER, ADULT])));
  await assertSucceeds(wishAs(ADULT, STORED).update(heart(ADULT, [OWNER], [OWNER, ADULT])));
});

test("update: a duplicate heart is denied (control: once)", async () => {
  await seed();
  await assertFails(wishAs(ADULT, STORED).update(heart(ADULT, [OWNER, ADULT, ADULT], [OWNER, ADULT])));
  await assertSucceeds(wishAs(ADULT, STORED).update(heart(ADULT, [OWNER, ADULT], [OWNER, ADULT])));
});

test("update: leaving no heart is denied (control: delete the last heart)", async () => {
  await seed();
  await assertFails(wishAs(OWNER, STORED).update(heart(OWNER, [], [OWNER])));
  await assertSucceeds(wishAs(OWNER, STORED).delete());
});

test("update: an adult adds and removes a child's heart; a teen is denied (control: adult)", async () => {
  await seed();
  const addKid = { forProfileIds: [KID], contributorUserIds: [OWNER, ADULT], updatedAt: serverTime() };
  await assertFails(wishAs(TEEN, STORED).update({ ...addKid, contributorUserIds: [OWNER, TEEN] }));
  await assertSucceeds(wishAs(ADULT, STORED).update(addKid));
  await assertSucceeds(wishAs(ADULT, STORED).update({
    forProfileIds: [], contributorUserIds: [OWNER, ADULT], updatedAt: serverTime(),
  }));
});

test("update: two children in one write is denied (control: one child)", async () => {
  await seed();
  await assertFails(wishAs(ADULT, STORED).update({
    forProfileIds: [KID, KID2], contributorUserIds: [OWNER, ADULT], updatedAt: serverTime(),
  }));
  await assertSucceeds(wishAs(ADULT, STORED).update({
    forProfileIds: [KID], contributorUserIds: [OWNER, ADULT], updatedAt: serverTime(),
  }));
});

test("update: a child put before the stored ones, or a non-string, is denied (control: appended)", async () => {
  await seed({ forProfileIds: [KID] });
  const base = { contributorUserIds: [OWNER, ADULT], updatedAt: serverTime() };
  await assertFails(wishAs(ADULT, STORED).update({ ...base, forProfileIds: [KID2, KID] }));
  await assertFails(wishAs(ADULT, STORED).update({ ...base, forProfileIds: [KID, 7] }));
  await assertFails(wishAs(ADULT, STORED).update({ ...base, forProfileIds: [KID, { k: "v" }] }));
  await assertFails(wishAs(ADULT, STORED).update({ ...base, forProfileIds: [KID, ""] }));
  await assertSucceeds(wishAs(ADULT, STORED).update({ ...base, forProfileIds: [KID, KID2] }));
});

test("update: a duplicate child, an 11th child or a long id is denied (control: a new child)", async () => {
  const ten = Array.from({ length: 10 }, (_, i) => `diner-${i}`);
  await seed({ forProfileIds: ten.slice(0, 9) });
  const base = { contributorUserIds: [OWNER, ADULT], updatedAt: serverTime() };
  await assertFails(wishAs(ADULT, STORED).update({ ...base, forProfileIds: [...ten.slice(0, 9), "diner-0"] }));
  await assertFails(wishAs(ADULT, STORED).update({ ...base, forProfileIds: [...ten.slice(0, 9), "k".repeat(129)] }));
  await assertSucceeds(wishAs(ADULT, STORED).update({ ...base, forProfileIds: ten }));
  await assertFails(wishAs(ADULT, STORED).update({ ...base, forProfileIds: [...ten, "diner-10"] }));
});

test("update: a 31st heart or a 51st contributor is denied (control: the 30th and the 50th)", async () => {
  const voters = Array.from({ length: 29 }, (_, i) => `voter-${i}`);
  await seed({ votedInBy: voters, contributorUserIds: voters });
  await assertSucceeds(wishAs(ADULT, STORED).update(heart(ADULT, [...voters, ADULT], [...voters, ADULT])));
  await assertFails(wishAs(TEEN, STORED).update(heart(TEEN, [...voters, ADULT, TEEN], [...voters, ADULT, TEEN])));
  const many = Array.from({ length: 49 }, (_, i) => `c-${i}`);
  await seed({ contributorUserIds: many });
  await assertSucceeds(wishAs(ADULT, STORED).update(heart(ADULT, [OWNER, ADULT], [...many, ADULT])));
  await seed({ contributorUserIds: [...many, OUTSIDER] });
  await assertFails(wishAs(ADULT, STORED).update(heart(ADULT, [OWNER, ADULT], [...many, OUTSIDER, ADULT])));
});

test("update: a duplicate contributor is denied (control: each once)", async () => {
  await seed();
  await assertFails(wishAs(ADULT, STORED).update(heart(ADULT, [OWNER, ADULT], [OWNER, ADULT, ADULT])));
  await assertSucceeds(wishAs(ADULT, STORED).update(heart(ADULT, [OWNER, ADULT], [OWNER, ADULT])));
});

test("update: changing both lists in one write is denied (control: one list)", async () => {
  await seed();
  await assertFails(wishAs(ADULT, STORED).update({
    votedInBy: [OWNER, ADULT], forProfileIds: [KID],
    contributorUserIds: [OWNER, ADULT], updatedAt: serverTime(),
  }));
  await assertSucceeds(wishAs(ADULT, STORED).update(heart(ADULT, [OWNER, ADULT], [OWNER, ADULT])));
});

// --- update: contributors and frozen fields ----------------------------------

test("update: contributors without the writer, or with one removed, are denied (control: union)", async () => {
  await seed({ contributorUserIds: [OWNER, TEEN] });
  await assertFails(wishAs(ADULT, STORED).update(heart(ADULT, [OWNER, ADULT], [OWNER, TEEN])));
  await assertFails(wishAs(ADULT, STORED).update(heart(ADULT, [OWNER, ADULT], [OWNER, ADULT])));
  await assertFails(wishAs(ADULT, STORED).update(heart(ADULT, [OWNER, ADULT], [OWNER, TEEN, ADULT, OUTSIDER])));
  await assertSucceeds(wishAs(ADULT, STORED).update(heart(ADULT, [OWNER, ADULT], [OWNER, TEEN, ADULT])));
});

test("update: a writer already a contributor keeps the list (control: unchanged list)", async () => {
  await seed({ votedInBy: [OWNER, ADULT], contributorUserIds: [OWNER, ADULT] });
  await assertSucceeds(wishAs(ADULT, STORED).update(heart(ADULT, [OWNER], [OWNER, ADULT])));
});

test("update: a changed title, proposer or created time is denied (control: heart only)", async () => {
  await seed();
  const ok = heart(ADULT, [OWNER, ADULT], [OWNER, ADULT]);
  await assertFails(wishAs(ADULT, STORED).update({ ...ok, recipeTitle: "Annat" }));
  await assertFails(wishAs(ADULT, STORED).update({ ...ok, proposedBy: ADULT }));
  await assertFails(wishAs(ADULT, STORED).update({ ...ok, createdAt: serverTime() }));
  await assertFails(wishAs(ADULT, STORED).update({ ...ok, updatedAt: STAMP }));
  await assertSucceeds(wishAs(ADULT, STORED).update(ok));
});

test("update: a guest and an outsider are denied (control: same uid, ordinary token)", async () => {
  await seed();
  await assertFails(wishAs(GUEST, STORED, GUEST_CLAIMS).update(heart(GUEST, [OWNER, GUEST], [OWNER, GUEST])));
  await assertFails(wishAs(OUTSIDER, STORED).update(heart(OUTSIDER, [OWNER, OUTSIDER], [OWNER, OUTSIDER])));
  await assertSucceeds(wishAs(GUEST, STORED).update(heart(GUEST, [OWNER, GUEST], [OWNER, GUEST])));
});

// --- delete ------------------------------------------------------------------

test("delete: an adult deletes another person's wish", async () => {
  await seed({ votedInBy: [OWNER, TEEN], contributorUserIds: [OWNER, TEEN] });
  await assertSucceeds(wishAs(ADULT, STORED).delete());
});

test("delete: a teen deletes a wish holding only their heart; another's is denied", async () => {
  await seed({ votedInBy: [TEEN], proposedBy: TEEN, contributorUserIds: [TEEN] });
  await assertSucceeds(wishAs(TEEN, STORED).delete());
  await seed();
  await assertFails(wishAs(TEEN, STORED).delete());
  await seed({ votedInBy: [TEEN], forProfileIds: [KID], contributorUserIds: [TEEN, OWNER] });
  await assertFails(wishAs(TEEN, STORED).delete());
});

test("delete: an outsider and a guest are denied (control: adult member)", async () => {
  await seed();
  await assertFails(wishAs(OUTSIDER, STORED).delete());
  await assertFails(wishAs(GUEST, STORED, GUEST_CLAIMS).delete());
  await assertSucceeds(wishAs(GUEST, STORED).delete());
  await seed();
  await assertSucceeds(wishAs(ADULT, STORED).delete());
});

async function run(): Promise<void> {
  console.log("household dish wishes rules tests\n");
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
