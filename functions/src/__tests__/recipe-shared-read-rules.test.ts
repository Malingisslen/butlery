/**
 * Rules test: a recipe under /users/{ownerId}/recipes/{id} is readable by its
 * owner. The people in socialData.memberPermissions are refused it and read
 * the copy without the owner's private fields (BUT-2651). Writes stay
 * owner-only.
 * Prerequisite: Firestore emulator (127.0.0.1:8080).
 * Run: npx ts-node src/__tests__/recipe-shared-read-rules.test.ts
 */
import * as fs from "fs";
import * as path from "path";
import {
  initializeTestEnvironment,
  RulesTestEnvironment,
  assertFails,
  assertSucceeds,
} from "@firebase/rules-unit-testing";

const PROJECT_ID = "butlery-recipe-shared-read-test";
const RULES_PATH = path.resolve(__dirname, "../../../firestore.rules");
const OWNER = "owner-uid";
const MEMBER = "member-uid";
const STRANGER = "stranger-uid";
const RECIPE = "recipe-1";
const DOC = `users/${OWNER}/recipes/${RECIPE}`;

let env: RulesTestEnvironment;

async function setup(): Promise<void> {
  const rules = fs.readFileSync(RULES_PATH, "utf8");
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules, host: "127.0.0.1", port: 8080 },
  });
  // Suites share one long-lived emulator; leftovers from an earlier run
  // turn a create-only write into a denied update.
  await env.clearFirestore();
}
async function teardown(): Promise<void> {
  if (env) await env.cleanup();
}
async function seedRecipe(): Promise<void> {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(DOC).set({
      core: { id: RECIPE, title: "Pannkakor", tagResult: { version: 1 } },
      socialData: { ownerId: OWNER, memberPermissions: { [MEMBER]: 2 } },
      type: "collaborative",
    });
  });
}

type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
function test(name: string, fn: TestFn): void { tests.push({ name, fn }); }

test("owner can read own recipe", async () => {
  await seedRecipe();
  await assertSucceeds(env.authenticatedContext(OWNER).firestore().doc(DOC).get());
});
test("shared member is refused the recipe and reads the copy", async () => {
  await seedRecipe();
  const copy = `users/${OWNER}/member_recipes/${RECIPE}`;
  await env.withSecurityRulesDisabled((ctx) =>
    ctx.firestore().doc(copy).set({ core: { id: RECIPE, title: "Pannkakor" } }));
  const db = env.authenticatedContext(MEMBER).firestore();
  await assertFails(db.doc(DOC).get());
  await assertSucceeds(db.doc(copy).get());
});
test("shared member cannot list the owner's recipes by membership", async () => {
  await seedRecipe();
  await assertFails(
    env.authenticatedContext(MEMBER).firestore().collection(`users/${OWNER}/recipes`)
      .where(`socialData.memberPermissions.${MEMBER}`, "==", 2).get());
});
test("a member who also holds a household grant opens the whole recipe", async () => {
  await seedRecipe();
  await env.withSecurityRulesDisabled((ctx) =>
    ctx.firestore().doc(`recipe_household_access/${OWNER}/household_recipe_grants/${RECIPE}`)
      .set({ readerUntil: { [MEMBER]: new Date(Date.now() + 3600_000) } }));
  await assertSucceeds(env.authenticatedContext(MEMBER).firestore().doc(DOC).get());
});
test("stranger (not in memberPermissions) is denied read", async () => {
  await seedRecipe();
  await assertFails(env.authenticatedContext(STRANGER).firestore().doc(DOC).get());
});
test("shared member CANNOT write the recipe", async () => {
  await seedRecipe();
  await assertFails(
    env.authenticatedContext(MEMBER).firestore().doc(DOC).update({ "core.title": "hacked" })
  );
});
// Q6-08 = A: a member with edit permission still never
// writes the owner's recipe; their edit becomes a suggestion instead.
async function seedRecipeWithEditor(): Promise<void> {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(DOC).set({
      core: {
        id: RECIPE,
        title: "Pannkakor",
        ingredients: ["3 dl mjöl"],
        instructions: ["Vispa"],
        tagResult: { version: 1 },
      },
      // ResourcePermission.editor is index 1.
      socialData: { ownerId: OWNER, memberPermissions: { [MEMBER]: 1 } },
      type: "collaborative",
    });
  });
}
test("Q6-08: an editor member CANNOT write the recipe's content fields", async () => {
  await seedRecipeWithEditor();
  const db = env.authenticatedContext(MEMBER).firestore();
  await assertFails(db.doc(DOC).update({ "core.title": "Mias pannkakor" }));
  await assertFails(db.doc(DOC).update({ "core.ingredients": ["4 dl mjöl"] }));
  await assertFails(db.doc(DOC).update({ "core.instructions": ["Stek"] }));
});
test("Q6-08: an editor member cannot widen the sharing either", async () => {
  await seedRecipeWithEditor();
  await assertFails(
    env.authenticatedContext(MEMBER).firestore().doc(DOC).update({
      [`socialData.memberPermissions.${STRANGER}`]: 1,
    })
  );
});
// SR5: unauthenticated request is always denied — isAuthenticated() guard
test("unauthenticated user cannot read any recipe", async () => {
  await seedRecipe();
  await assertFails(env.unauthenticatedContext().firestore().doc(DOC).get());
});
// SR6: recipe with no socialData field — member-lookup returns {}; stranger denied
async function seedRecipeNoSocialData(): Promise<void> {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(`users/${OWNER}/recipes/recipe-nosocial`).set({
      core: { id: "recipe-nosocial", title: "Grönsakssoppa", tagResult: { version: 1 } },
    });
  });
}
test("stranger denied on recipe with no socialData (empty-map default)", async () => {
  await seedRecipeNoSocialData();
  await assertFails(
    env.authenticatedContext(STRANGER).firestore().doc(`users/${OWNER}/recipes/recipe-nosocial`).get()
  );
});

(async () => {
  await setup();
  let failed = 0;
  for (const t of tests) {
    try { await t.fn(); console.log(`✓ ${t.name}`); }
    catch (e) { failed++; console.error(`✗ ${t.name}\n  ${e}`); }
  }
  await teardown();
  process.exit(failed === 0 ? 0 : 1);
})();
