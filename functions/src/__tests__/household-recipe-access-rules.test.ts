/**
 * Firestore rules tests for hushållet del 3a: a recipe in a household's week.
 *  - `users/{owner}/recipes/{id}`: a reader named in the recipe's grant
 *    (`recipe_household_access/{owner}/household_recipe_grants/{id}`
 *    `.readerUntil.{uid}`, a timestamp ahead of now) may GET it; never LIST,
 *    never write. Missing grant, missing key, wrong type or expired: no.
 *    A grant held open only by the owner's own wish (del 6: no week, a
 *    `wishUntil`) is read the same way.
 *  - The grant documents: no client read, list or write, the owner's included.
 *
 * Prerequisite: Firestore emulator on 127.0.0.1:8080.
 * Run with: npm run test:rules:household-recipe-access  (from functions/)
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

const PROJECT_ID = "butlery-rules-household-recipe-access";
const RULES_PATH = path.resolve(__dirname, "../../../firestore.rules");

const OWNER = "hra-owner";
const READER = "hra-reader";
const EXPIRED = "hra-expired";
const WRONG_TYPE = "hra-wrong-type";
const OUTSIDER = "hra-outsider";
const RECIPE = "r-granted";
const NO_GRANT = "r-no-grant";
const WISHED = "r-wished";

const DAY = 24 * 60 * 60 * 1000;

let env: RulesTestEnvironment;

function recipeBody(): Record<string, unknown> {
  return { core: { title: "Kycklinggryta" }, userId: OWNER };
}

async function seed(): Promise<void> {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    const ts = firebase.firestore.Timestamp;
    await db.doc(`users/${OWNER}/recipes/${RECIPE}`).set(recipeBody());
    await db.doc(`users/${OWNER}/recipes/${NO_GRANT}`).set(recipeBody());
    await db.doc(`users/${OWNER}/recipes/${WISHED}`).set(recipeBody());
    await db.doc(`recipe_household_access/${OWNER}/household_recipe_grants/${WISHED}`).set({
      schemaVersion: 1,
      ownerId: OWNER,
      recipeId: WISHED,
      byHousehold: {
        h1: { weeks: {}, readers: [READER, EXPIRED], wishUntil: ts.fromMillis(Date.now() + 3 * DAY) },
      },
      householdIds: ["h1"],
      readerUntil: {
        [READER]: ts.fromMillis(Date.now() + 3 * DAY),
        [EXPIRED]: ts.fromMillis(Date.now() - DAY),
      },
      readerIds: [EXPIRED, READER],
      extendAfter: null,
      expireAt: ts.fromMillis(Date.now() + 10 * DAY),
    });
    await db.doc(`recipe_household_access/${OWNER}/household_recipe_grants/${RECIPE}`).set({
      schemaVersion: 1,
      ownerId: OWNER,
      recipeId: RECIPE,
      byHousehold: { h1: { weeks: { "2026-W50": "owner" }, readers: [READER, EXPIRED] } },
      householdIds: ["h1"],
      readerUntil: {
        [READER]: ts.fromMillis(Date.now() + 3 * DAY),
        [EXPIRED]: ts.fromMillis(Date.now() - DAY),
        [WRONG_TYPE]: "2099-01-01",
      },
      readerIds: [EXPIRED, READER, WRONG_TYPE],
      extendAfter: null,
      expireAt: ts.fromMillis(Date.now() + 10 * DAY),
    });
  });
}

function as(uid: string) {
  return env.authenticatedContext(uid, { ageCompliant: true }).firestore();
}

const grantPath = `recipe_household_access/${OWNER}/household_recipe_grants/${RECIPE}`;

const tests: Array<[string, () => Promise<unknown>]> = [
  ["a reader inside the window may get the recipe",
    () => assertSucceeds(as(READER).doc(`users/${OWNER}/recipes/${RECIPE}`).get())],
  ["the owner still gets their own recipe",
    () => assertSucceeds(as(OWNER).doc(`users/${OWNER}/recipes/${RECIPE}`).get())],
  ["a reader may not list the owner's recipes",
    () => assertFails(as(READER).collection(`users/${OWNER}/recipes`).get())],
  // A whole-collection list is refused by the ungranted rows alone; a list
  // narrowed to the granted id is what tells `get` from `read`.
  ["a reader may not list even the granted recipe by id",
    () => assertFails(as(READER).collection(`users/${OWNER}/recipes`)
      .where(firebase.firestore.FieldPath.documentId(), "==", RECIPE).get())],
  ["a reader may get a recipe a wish holds open, with no week",
    () => assertSucceeds(as(READER).doc(`users/${OWNER}/recipes/${WISHED}`).get())],
  ["a reader whose time from the wish has passed may not get it",
    () => assertFails(as(EXPIRED).doc(`users/${OWNER}/recipes/${WISHED}`).get())],
  ["a reader may not get a recipe without a grant",
    () => assertFails(as(READER).doc(`users/${OWNER}/recipes/${NO_GRANT}`).get())],
  ["an expired reader may not get the recipe",
    () => assertFails(as(EXPIRED).doc(`users/${OWNER}/recipes/${RECIPE}`).get())],
  ["a non-timestamp until is a no",
    () => assertFails(as(WRONG_TYPE).doc(`users/${OWNER}/recipes/${RECIPE}`).get())],
  ["someone not named in the grant may not get the recipe",
    () => assertFails(as(OUTSIDER).doc(`users/${OWNER}/recipes/${RECIPE}`).get())],
  ["signed out may not get the recipe",
    () => assertFails(env.unauthenticatedContext().firestore()
      .doc(`users/${OWNER}/recipes/${RECIPE}`).get())],
  ["a reader may not update the recipe",
    () => assertFails(as(READER).doc(`users/${OWNER}/recipes/${RECIPE}`)
      .update({ "core.title": "x" }))],
  ["a reader may not delete the recipe",
    () => assertFails(as(READER).doc(`users/${OWNER}/recipes/${RECIPE}`).delete())],
  ["the owner may not read their grant",
    () => assertFails(as(OWNER).doc(grantPath).get())],
  ["a reader may not read the grant",
    () => assertFails(as(READER).doc(grantPath).get())],
  ["nobody may list grants across owners",
    () => assertFails(as(READER).collectionGroup("household_recipe_grants").get())],
  ["a reader may not write a grant for themselves",
    () => assertFails(as(OUTSIDER).doc(grantPath).set({
      readerUntil: { [OUTSIDER]: firebase.firestore.Timestamp.fromMillis(Date.now() + DAY) },
    }))],
  ["the owner may not write a grant",
    () => assertFails(as(OWNER).doc(`recipe_household_access/${OWNER}/household_recipe_grants/${NO_GRANT}`)
      .set({ readerUntil: {} }))],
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
  console.log(`\nHousehold recipe access rules: ${tests.length - failed}/${tests.length} passed`);
  if (failed > 0) process.exit(1);
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
