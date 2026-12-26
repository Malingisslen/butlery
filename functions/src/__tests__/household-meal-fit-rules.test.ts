/**
 * Firestore rules tests for `households/{hid}.mealFit` (BUT-2488): whether
 * someone in the household may get a swap on their own portion. Any adult
 * member sets or removes it, a view member included; a teen, a guest and a
 * stranger may not, and neither a create nor the admin's own update carries it.
 *
 * Prerequisite: Firestore emulator on 127.0.0.1:8080.
 * Run with: npm run test:rules:household-meal-fit  (from functions/)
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

const PROJECT_ID = "butlery-rules-household-meal-fit";
const RULES_PATH = path.resolve(__dirname, "../../../firestore.rules");

const ADMIN_MEMBER = "hf-admin-uid";
const EDITOR = "hf-editor-uid";
const VIEWER = "hf-viewer-uid";
const TEEN = "hf-teen-uid";
const NO_YEAR_MINOR = "hf-minor-uid";
const NO_PROFILE = "hf-no-profile-uid";
const STRANGER = "hf-stranger-uid";
const MEMBERS = [ADMIN_MEMBER, EDITOR, VIEWER, TEEN, NO_YEAR_MINOR, NO_PROFILE];
const HOUSEHOLD_ID = "hf-household";

let env: RulesTestEnvironment;

type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
function test(name: string, fn: TestFn): void {
  tests.push({ name, fn });
}

const serverTs = () => firebase.firestore.FieldValue.serverTimestamp();
const removed = () => firebase.firestore.FieldValue.delete();

function householdBody(
  extra: Record<string, unknown> = {}
): Record<string, unknown> {
  const permission = (uid: string) =>
    uid === ADMIN_MEMBER ? "admin" : uid === VIEWER ? "view" : "edit";
  return {
    name: "Familjen Berg",
    members: MEMBERS.map((userId) => ({
      userId, permission: permission(userId), addedAt: new Date(),
    })),
    memberUserIds: MEMBERS,
    memberPermissions: Object.fromEntries(
      MEMBERS.map((uid) => [uid, permission(uid)])),
    createdBy: ADMIN_MEMBER,
    createdAt: new Date(),
    updatedAt: new Date(),
    schemaVersion: 1,
    ...extra,
  };
}

async function reseed(extra: Record<string, unknown> = {}): Promise<void> {
  await env.withSecurityRulesDisabled(async (admin) => {
    const db = admin.firestore();
    const year = new Date().getUTCFullYear();
    for (const uid of [ADMIN_MEMBER, EDITOR, VIEWER, STRANGER]) {
      await db.doc(`users/${uid}`).set({ birthYear: year - 40 });
    }
    await db.doc(`users/${TEEN}`).set({ birthYear: year - 16 });
    await db.doc(`users/${NO_YEAR_MINOR}`).set({ isMinor: true });
    await db.doc(`households/${HOUSEHOLD_ID}`).set(householdBody(extra));
  });
}

function householdAs(uid: string, token: Record<string, unknown> = {}) {
  return env.authenticatedContext(uid, { ageCompliant: true, ...token })
    .firestore().doc(`households/${HOUSEHOLD_ID}`);
}

const choose = (mealFit: unknown, extra: Record<string, unknown> = {}) =>
  ({ mealFit, updatedAt: serverTs(), ...extra });

test("every adult member turns it on and off, a view member included", async () => {
  for (const uid of [ADMIN_MEMBER, EDITOR, VIEWER]) {
    await reseed();
    await assertSucceeds(householdAs(uid).update(choose("personSwap")));
    await assertSucceeds(householdAs(uid).update(choose(removed())));
  }
});

test("a teen, a minor without a birth year and a member without a profile cannot", async () => {
  for (const uid of [TEEN, NO_YEAR_MINOR, NO_PROFILE]) {
    await reseed();
    await assertFails(householdAs(uid).update(choose("personSwap")));
    await reseed({ mealFit: "personSwap" });
    await assertFails(householdAs(uid).update(choose(removed())));
  }
});

test("a guest, an account without the age claim, a stranger and nobody cannot", async () => {
  await reseed();
  await assertFails(householdAs(EDITOR, {
    firebase: { sign_in_provider: "anonymous" },
  }).update(choose("personSwap")));
  await assertFails(householdAs(EDITOR, { ageCompliant: false }).update(choose("personSwap")));
  await assertFails(householdAs(STRANGER).update(choose("personSwap")));
  await assertFails(env.unauthenticatedContext().firestore()
    .doc(`households/${HOUSEHOLD_ID}`).update(choose("personSwap")));
});

test("only the one value is stored", async () => {
  for (const value of ["allFit", "yes", "", 1, true, null, ["personSwap"], { a: 1 }]) {
    await reseed();
    for (const uid of [ADMIN_MEMBER, EDITOR]) {
      await assertFails(householdAs(uid).update(choose(value)));
    }
  }
});

test("nothing else goes with it, and the time is the server's", async () => {
  await reseed();
  for (const uid of [ADMIN_MEMBER, EDITOR]) {
    await assertFails(householdAs(uid).update(choose("personSwap", { name: "Nytt namn" })));
    await assertFails(householdAs(uid).update({ mealFit: "personSwap" }));
    await assertFails(householdAs(uid).update(
      { mealFit: "personSwap", updatedAt: new Date("2020-01-01") }));
  }
});

test("a household is not created with it (control: created without)", async () => {
  const fresh = (extra: Record<string, unknown> = {}) => ({
    ...householdBody(extra),
    members: [{ userId: EDITOR, permission: "admin", addedAt: new Date() }],
    memberUserIds: [EDITOR],
    memberPermissions: { [EDITOR]: "admin" },
    createdBy: EDITOR,
  });
  const at = (id: string) => env.authenticatedContext(EDITOR, { ageCompliant: true })
    .firestore().doc(`households/${id}`);
  await reseed();
  await assertFails(at("hf-new-1").set(fresh({ mealFit: "personSwap" })));
  await assertSucceeds(at("hf-new-2").set(fresh()));
});

test("the admin still renames a household that has it", async () => {
  await reseed({ mealFit: "personSwap" });
  await assertSucceeds(householdAs(ADMIN_MEMBER).update({ name: "Nytt", updatedAt: serverTs() }));
});

async function run(): Promise<void> {
  console.log("household ingredient meanings rules tests\n");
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
