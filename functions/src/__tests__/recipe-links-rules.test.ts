/**
 * Firestore rules for the open recipe links (BUT-681).
 *
 *   - `users/{uid}/recipe_links/{recipeId}`: the owner reads and lists their
 *     own rows. Nobody writes one.
 *   - `recipe_links/{code}`: no client reads, lists or writes one, the owner
 *     included.
 *
 * Prerequisite: Firestore emulator running (127.0.0.1:8080).
 * Run: npx ts-node src/__tests__/recipe-links-rules.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import {
  RulesTestEnvironment,
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from "@firebase/rules-unit-testing";

const OWNER = "link-owner";
const STRANGER = "link-stranger";
const ADMIN = "link-admin";
const CODE = "Abcdefghij0123456789Zz";
const ROW = `users/${OWNER}/recipe_links/r1`;
const LINK = `recipe_links/${CODE}`;
const link = { open: true, blockedBy: [] as string[] };

let env: RulesTestEnvironment;
const claims = { ageCompliant: true, email_verified: true };
const as = (uid: string) => env.authenticatedContext(uid, claims).firestore();
const guest = () => env.unauthenticatedContext().firestore();

const tests: Array<[string, () => Promise<unknown>]> = [
  ["the owner reads their row", () => assertSucceeds(as(OWNER).doc(ROW).get())],
  ["the owner lists their rows", () =>
    assertSucceeds(as(OWNER).collection(`users/${OWNER}/recipe_links`).get())],
  ["the owner asks for a row that is not there", () =>
    assertSucceeds(as(OWNER).doc(`users/${OWNER}/recipe_links/none`).get())],
  ["a stranger does not read the row", () => assertFails(as(STRANGER).doc(ROW).get())],
  ["an admin does not read the row", () => assertFails(as(ADMIN).doc(ROW).get())],
  ["someone signed out does not read the row", () => assertFails(guest().doc(ROW).get())],
  ["nobody lists rows across accounts", () =>
    assertFails(as(OWNER).collectionGroup("recipe_links").where("open", "==", true).get())],
  ["the owner does not create a row", () =>
    assertFails(as(OWNER).doc(`users/${OWNER}/recipe_links/r2`).set({ code: CODE, ...link }))],
  ["the owner does not lift a stop", () =>
    assertFails(as(OWNER).doc(ROW).update({ blockedBy: [], open: true }))],
  ["the owner does not delete a row", () => assertFails(as(OWNER).doc(ROW).delete())],
  ["the owner does not read the public half", () => assertFails(as(OWNER).doc(LINK).get())],
  ["someone signed out does not read the public half", () => assertFails(guest().doc(LINK).get())],
  ["an admin does not read the public half", () => assertFails(as(ADMIN).doc(LINK).get())],
  ["the owner does not list the public half", () =>
    assertFails(as(OWNER).collection("recipe_links").where("ownerId", "==", OWNER).get())],
  ["nobody creates a link of their own", () =>
    assertFails(as(OWNER).doc("recipe_links/mine").set({ ownerId: OWNER, recipeId: "r1", ...link }))],
  ["nobody changes a link", () => assertFails(as(OWNER).doc(LINK).update({ recipeId: "r9" }))],
  ["nobody deletes a link", () => assertFails(as(OWNER).doc(LINK).delete())],
];

async function main(): Promise<void> {
  env = await initializeTestEnvironment({
    projectId: "butlery-rules-recipe-links",
    firestore: {
      rules: fs.readFileSync(path.resolve(__dirname, "../../../firestore.rules"), "utf8"),
      host: "127.0.0.1",
      port: 8080,
    },
  });
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await db.doc(`admins/${ADMIN}`).set({ role: "admin" });
    await db.doc(ROW).set({ code: CODE, ...link, blockedBy: ["moderator"] });
    await db.doc(LINK).set({ ownerId: OWNER, recipeId: "r1", ...link, blockedBy: ["moderator"] });
  });
  let failed = 0;
  for (const [name, run] of tests) {
    try {
      await run();
      console.log(`  PASS  ${name}`);
    } catch (err) {
      failed++;
      console.log(`  FAIL  ${name} — ${(err as Error).message}`);
    }
  }
  await env.cleanup();
  console.log(`\n${tests.length - failed}/${tests.length} passed`);
  if (failed > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
