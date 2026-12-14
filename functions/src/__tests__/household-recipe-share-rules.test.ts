/**
 * Firestore rules tests for hushållet del 3b: a shared recipe collection.
 *  - `users/{owner}/recipes/{id}`: a uid in the owner's
 *    `recipe_household_share/{owner}.readerIds` may GET any of the owner's
 *    recipes; never LIST, never write. A former member, a non-member, a teen
 *    (never in `readerIds`) and a guest may not.
 *  - `recipe_household_index/{owner}`: the same readers may GET it; nobody
 *    lists it, nobody writes it, the owner included.
 *  - `recipe_household_share/{owner}`: no client read or write.
 *  - `households/{hid}.recipeSharerIds`: an admin may not write it, and a
 *    household may not be created with it.
 *
 * Every deny case has an allow control differing in one variable: READER vs
 * the denied actor on the same document, or the same household write without
 * `recipeSharerIds`.
 *
 * Prerequisite: Firestore emulator on 127.0.0.1:8080.
 * Run with: npm run test:rules:household-recipe-share  (from functions/)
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

const PROJECT_ID = "butlery-rules-household-recipe-share";
const RULES_PATH = path.resolve(__dirname, "../../../firestore.rules");

const OWNER = "hrs-owner";
const READER = "hrs-reader";
const FORMER = "hrs-former";
const OUTSIDER = "hrs-outsider";
const TEEN = "hrs-teen";
const NO_SHARE_OWNER = "hrs-not-sharing";
const RECIPE = "r1";
const HID = "hrs-h1";

let env: RulesTestEnvironment;

async function seed(): Promise<void> {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    const recipe = { core: { title: "Kycklinggryta" }, userId: OWNER };
    await db.doc(`users/${OWNER}/recipes/${RECIPE}`).set(recipe);
    await db.doc(`users/${NO_SHARE_OWNER}/recipes/${RECIPE}`).set(recipe);
    await db.doc(`recipe_household_share/${OWNER}`).set({
      schemaVersion: 1,
      ownerId: OWNER,
      householdIds: [HID],
      readers: { [HID]: [READER] },
      readerIds: [READER],
      dirty: {},
      hasDirty: false,
    });
    await db.doc(`recipe_household_index/${OWNER}`).set({
      schemaVersion: 1,
      recipes: { [RECIPE]: { core: { title: "Kycklinggryta" } } },
      count: 1,
      truncated: false,
    });
    // A share whose readers field is not a list.
    await db.doc(`recipe_household_share/${NO_SHARE_OWNER}`).set({ readerIds: { [READER]: true } });
    await db.doc(`recipe_household_index/${NO_SHARE_OWNER}`).set({ recipes: {}, count: 0 });
    await db.doc(`households/${HID}`).set({
      name: "Vårt hushåll",
      members: [],
      memberUserIds: [OWNER, READER, TEEN],
      memberPermissions: { [OWNER]: "admin", [READER]: "view", [TEEN]: "view" },
      createdBy: OWNER,
      createdAt: firebase.firestore.Timestamp.now(),
      updatedAt: firebase.firestore.Timestamp.now(),
    });
  });
}

function as(uid: string) {
  return env.authenticatedContext(uid, { ageCompliant: true }).firestore();
}

function asGuest(uid: string) {
  return env.authenticatedContext(uid, {
    ageCompliant: true,
    firebase: { sign_in_provider: "anonymous" },
  }).firestore();
}

const recipePath = `users/${OWNER}/recipes/${RECIPE}`;
const indexPath = `recipe_household_index/${OWNER}`;
const sharePath = `recipe_household_share/${OWNER}`;

function newHousehold(uid: string, extra: Record<string, unknown> = {}) {
  const now = firebase.firestore.FieldValue.serverTimestamp();
  return {
    name: "Nytt",
    members: [{ userId: uid, permission: "admin" }],
    memberUserIds: [uid],
    memberPermissions: { [uid]: "admin" },
    createdBy: uid,
    createdAt: now,
    updatedAt: now,
    ...extra,
  };
}

const tests: Array<[string, () => Promise<unknown>]> = [
  ["a reader may get any recipe of the sharing owner",
    () => assertSucceeds(as(READER).doc(recipePath).get())],
  ["a reader may not list the owner's recipes",
    () => assertFails(as(READER).collection(`users/${OWNER}/recipes`)
      .where(firebase.firestore.FieldPath.documentId(), "==", RECIPE).get())],
  ["a former member (not in readerIds) may not get the recipe",
    () => assertFails(as(FORMER).doc(recipePath).get())],
  ["a non-member may not get the recipe",
    () => assertFails(as(OUTSIDER).doc(recipePath).get())],
  ["a teen member (never in readerIds) may not get the recipe",
    () => assertFails(as(TEEN).doc(recipePath).get())],
  ["a guest named in readerIds may not get the recipe",
    () => assertFails(asGuest(READER).doc(recipePath).get())],
  ["a readerIds that is not a list opens nothing",
    () => assertFails(as(READER).doc(`users/${NO_SHARE_OWNER}/recipes/${RECIPE}`).get())],
  ["a reader may not update the owner's recipe",
    () => assertFails(as(READER).doc(recipePath).update({ "core.title": "x" }))],
  ["a reader may get the owner's index",
    () => assertSucceeds(as(READER).doc(indexPath).get())],
  ["a non-member may not get the index",
    () => assertFails(as(OUTSIDER).doc(indexPath).get())],
  ["a teen may not get the index",
    () => assertFails(as(TEEN).doc(indexPath).get())],
  ["a guest named in readerIds may not get the index",
    () => assertFails(asGuest(READER).doc(indexPath).get())],
  ["the owner may not get their own index (they read their recipes)",
    () => assertFails(as(OWNER).doc(indexPath).get())],
  ["nobody lists the index collection",
    () => assertFails(as(READER).collection("recipe_household_index")
      .where(firebase.firestore.FieldPath.documentId(), "==", OWNER).get())],
  ["an index with a non-list readerIds is closed",
    () => assertFails(as(READER).doc(`recipe_household_index/${NO_SHARE_OWNER}`).get())],
  ["a reader may not write the index",
    () => assertFails(as(READER).doc(indexPath).set({ recipes: {} }))],
  ["the owner may not write the index",
    () => assertFails(as(OWNER).doc(indexPath).update({ count: 0 }))],
  ["the owner may not read their share",
    () => assertFails(as(OWNER).doc(sharePath).get())],
  ["a reader may not read the share",
    () => assertFails(as(READER).doc(sharePath).get())],
  ["an outsider may not add themselves to a share",
    () => assertFails(as(OUTSIDER).doc(sharePath).update({ readerIds: [READER, OUTSIDER] }))],
  ["nobody may create a share of their own",
    () => assertFails(as(OUTSIDER).doc(`recipe_household_share/${OUTSIDER}`).set({ readerIds: [] }))],
  ["control: the admin may rename the household",
    () => assertSucceeds(as(OWNER).doc(`households/${HID}`).update({ name: "Hemma" }))],
  ["the admin may not write recipeSharerIds",
    () => assertFails(as(OWNER).doc(`households/${HID}`)
      .update({ name: "Hemma", recipeSharerIds: [OWNER] }))],
  ["control: a household may be created without recipeSharerIds",
    () => assertSucceeds(as(OUTSIDER).doc("households/hrs-new").set(newHousehold(OUTSIDER)))],
  ["a household may not be created with recipeSharerIds",
    () => assertFails(as(OUTSIDER).doc("households/hrs-new")
      .set(newHousehold(OUTSIDER, { recipeSharerIds: [OUTSIDER] })))],
];

async function run(): Promise<void> {
  const rules = fs.readFileSync(RULES_PATH, "utf8");
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules, host: "127.0.0.1", port: 8080 },
  });
  let failed = 0;
  for (const [name, fn] of tests) {
    await seed();
    try {
      await fn();
      console.log(`  PASS  ${name}`);
    } catch (err) {
      failed++;
      console.log(`  FAIL  ${name}: ${(err as Error).message}`);
    }
  }
  await env.cleanup();
  console.log(`\nHousehold recipe share rules: ${tests.length - failed}/${tests.length} passed`);
  if (failed > 0) process.exit(1);
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
