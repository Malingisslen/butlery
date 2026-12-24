/**
 * Firestore rules tests for what a household says an ingredient the app does
 * not know is (BUT-2483).
 *
 * `households/{hid}.ingredientMeanings` maps an ingredient line's key to an id
 * in `ingredients`. Each write names the one key it changes in
 * `ingredientMeaningKey`. Any adult member may write, a view member included;
 * a teen, a guest and a stranger may not, and an admin only through the same
 * narrow update.
 *
 * Prerequisite: Firestore emulator on 127.0.0.1:8080.
 * Run with: npm run test:rules:household-ingredient-meanings  (from functions/)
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

const PROJECT_ID = "butlery-rules-household-meanings";
const RULES_PATH = path.resolve(__dirname, "../../../firestore.rules");

const ADMIN_MEMBER = "hm-admin-uid";
const EDITOR = "hm-editor-uid";
const VIEWER = "hm-viewer-uid";
const TEEN = "hm-teen-uid";
const NO_YEAR_MINOR = "hm-minor-uid";
const NO_PROFILE = "hm-no-profile-uid";
const STRANGER = "hm-stranger-uid";
const MEMBERS = [ADMIN_MEMBER, EDITOR, VIEWER, TEEN, NO_YEAR_MINOR, NO_PROFILE];
const HOUSEHOLD_ID = "hm-household";

let env: RulesTestEnvironment;

type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
function test(name: string, fn: TestFn): void {
  tests.push({ name, fn });
}

const serverTs = () => firebase.firestore.FieldValue.serverTimestamp();
const removed = () => firebase.firestore.FieldValue.delete();
const meaning = (key: string) =>
  new firebase.firestore.FieldPath("ingredientMeanings", key);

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

// Every test starts from the same stored household with one existing answer.
async function reseed(extra: Record<string, unknown> = {}): Promise<void> {
  await env.withSecurityRulesDisabled(async (admin) => {
    await admin.firestore().doc(`households/${HOUSEHOLD_ID}`).set(
      householdBody({
        ingredientMeanings: { mirepoix: "lök" },
        ingredientMeaningKey: "mirepoix",
        ...extra,
      })
    );
  });
}

async function seedPeopleAndRegistry(): Promise<void> {
  await env.withSecurityRulesDisabled(async (admin) => {
    const db = admin.firestore();
    const year = new Date().getUTCFullYear();
    for (const uid of [ADMIN_MEMBER, EDITOR, VIEWER, STRANGER]) {
      await db.doc(`users/${uid}`).set({ birthYear: year - 40 });
    }
    await db.doc(`users/${TEEN}`).set({ birthYear: year - 16 });
    await db.doc(`users/${NO_YEAR_MINOR}`).set({ isMinor: true });
    await db.doc("ingredients/lök").set({ swedish: "lök", status: "validated" });
    await db.doc("ingredients/creme_fraiche").set({ swedish: "crème fraiche" });
    await db.doc("ingredients/utgången").set({ swedish: "x", status: "deleted" });
  });
}

function householdAs(uid: string, token: Record<string, unknown> = {}) {
  return env.authenticatedContext(uid, { ageCompliant: true, ...token })
    .firestore().doc(`households/${HOUSEHOLD_ID}`);
}

const answer = (uid: string, key: string, id: unknown) =>
  householdAs(uid).update(
    meaning(key), id,
    "ingredientMeaningKey", key,
    "updatedAt", serverTs(),
  );

test("every adult member sets a new answer, a view member included", async () => {
  for (const uid of [ADMIN_MEMBER, EDITOR, VIEWER]) {
    await reseed();
    await assertSucceeds(answer(uid, "creme_fraiche_lätt", "creme_fraiche"));
  }
});

test("a member changes and removes another member's answer", async () => {
  await reseed();
  await assertSucceeds(answer(VIEWER, "mirepoix", "creme_fraiche"));
  await assertSucceeds(answer(EDITOR, "mirepoix", removed()));
});

test("first answer in a household that has none", async () => {
  await env.withSecurityRulesDisabled(async (admin) => {
    await admin.firestore().doc(`households/${HOUSEHOLD_ID}`).set(householdBody());
  });
  await assertSucceeds(answer(VIEWER, "sambal", "lök"));
});

test("an ingredient a removed answer named may be gone", async () => {
  await reseed({ ingredientMeanings: { sambal: "utgången" } });
  await assertSucceeds(answer(EDITOR, "sambal", removed()));
});

test("a teen, a minor without a birth year and a member without a profile cannot write", async () => {
  for (const uid of [TEEN, NO_YEAR_MINOR, NO_PROFILE]) {
    await reseed();
    await assertFails(answer(uid, "sambal", "lök"));
    await assertFails(answer(uid, "mirepoix", removed()));
  }
});

test("a guest, an account without the age claim, a stranger and nobody cannot write", async () => {
  await reseed();
  const write = (ref: firebase.firestore.DocumentReference) => ref.update(
    meaning("sambal"), "lök",
    "ingredientMeaningKey", "sambal",
    "updatedAt", serverTs(),
  );
  await assertFails(write(householdAs(EDITOR, {
    firebase: { sign_in_provider: "anonymous" },
  })));
  await assertFails(write(householdAs(EDITOR, { ageCompliant: false })));
  await assertFails(write(householdAs(STRANGER)));
  await assertFails(write(env.unauthenticatedContext().firestore()
    .doc(`households/${HOUSEHOLD_ID}`)));
});

test("the ingredient must exist and not be deleted", async () => {
  await reseed();
  await assertFails(answer(EDITOR, "sambal", "finns_inte"));
  await assertFails(answer(EDITOR, "sambal", "utgången"));
});

test("the ingredient id must be a string without a slash", async () => {
  await reseed();
  for (const id of ["", "lök/sub/x", "../users/x", 1, null, true, ["lök"],
    { id: "lök" }, "a".repeat(129)]) {
    await assertFails(answer(EDITOR, "sambal", id));
  }
});

test("a malformed key is denied", async () => {
  await reseed();
  for (const key of ["Sambal", "röd sambal", "a/b", "a".repeat(61), "crème"]) {
    await assertFails(answer(EDITOR, key, "lök"));
  }
});

test("one write changes one key only", async () => {
  await reseed();
  await assertFails(householdAs(EDITOR).update(
    meaning("sambal"), "lök",
    meaning("dukkah"), "lök",
    "ingredientMeaningKey", "sambal",
    "updatedAt", serverTs(),
  ));
  await assertFails(householdAs(EDITOR).update(
    meaning("sambal"), "lök",
    "ingredientMeaningKey", "dukkah",
    "updatedAt", serverTs(),
  ));
});

test("the whole map cannot be replaced, emptied or removed", async () => {
  for (const value of [
    { sambal: "lök" },
    {},
    removed(),
  ]) {
    await reseed({ ingredientMeanings: { mirepoix: "lök", dukkah: "lök" } });
    await assertFails(householdAs(EDITOR).update({
      ingredientMeanings: value,
      ingredientMeaningKey: "sambal",
      updatedAt: serverTs(),
    }));
  }
  await assertFails(householdAs(EDITOR).update({
    ingredientMeanings: "lök",
    ingredientMeaningKey: "sambal",
    updatedAt: serverTs(),
  }));
});

test("updatedAt must be the server's time", async () => {
  await reseed();
  await assertFails(householdAs(EDITOR).update(
    meaning("sambal"), "lök",
    "ingredientMeaningKey", "sambal",
    "updatedAt", new Date(2020, 1, 1),
  ));
});

test("300 answers is the limit; a full map can still be changed", async () => {
  const many = (n: number) => Object.fromEntries(
    Array.from({ length: n }, (_, i) => [`key_${i}`, "lök"]));
  await reseed({ ingredientMeanings: many(299) });
  await assertSucceeds(answer(EDITOR, "sambal", "lök"));
  await assertFails(answer(EDITOR, "dukkah", "lök"));
  await assertSucceeds(answer(EDITOR, "sambal", "creme_fraiche"));
  await assertSucceeds(answer(EDITOR, "key_1", removed()));
});

test("an answer cannot ride along with another household field", async () => {
  for (const [field, value] of [
    ["name", "Nytt namn"],
    ["memberUserIds", [EDITOR]],
    ["memberPermissions", { [EDITOR]: "admin" }],
    ["nutritionChoiceKey", "x"],
  ] as [string, unknown][]) {
    await reseed();
    for (const uid of [EDITOR, ADMIN_MEMBER]) {
      await assertFails(householdAs(uid).update(
        meaning("sambal"), "lök",
        "ingredientMeaningKey", "sambal",
        "updatedAt", serverTs(),
        field, value,
      ));
    }
  }
});

test("the admin's own update cannot touch the answers", async () => {
  await reseed();
  await assertSucceeds(householdAs(ADMIN_MEMBER).update({
    name: "Berg", updatedAt: serverTs(),
  }));
  await assertFails(householdAs(ADMIN_MEMBER).update({
    name: "Berg 2", ingredientMeanings: {}, updatedAt: serverTs(),
  }));
  await assertFails(householdAs(ADMIN_MEMBER).update({
    name: "Berg 3", ingredientMeaningKey: "sambal", updatedAt: serverTs(),
  }));
});

test("a household cannot be created with answers", async () => {
  const uid = "hm-creator-uid";
  const ctx = env.authenticatedContext(uid, { ageCompliant: true }).firestore();
  const solo = {
    ...householdBody(),
    members: [{ userId: uid, permission: "admin", addedAt: new Date() }],
    memberUserIds: [uid],
    memberPermissions: { [uid]: "admin" },
    createdBy: uid,
  };
  await assertSucceeds(ctx.doc("households/hm-new").set(solo));
  await assertFails(ctx.doc("households/hm-new-map").set({
    ...solo, ingredientMeanings: { sambal: "lök" },
  }));
  await assertFails(ctx.doc("households/hm-new-key").set({
    ...solo, ingredientMeaningKey: "sambal",
  }));
});

async function run(): Promise<void> {
  console.log("household ingredient meanings rules tests\n");
  const rules = fs.readFileSync(RULES_PATH, "utf8");
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules, host: "127.0.0.1", port: 8080 },
  });
  await env.clearFirestore();
  await seedPeopleAndRegistry();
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
