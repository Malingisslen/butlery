/**
 * Rules test, BUT-2651: `users/{owner}/member_recipes/{id}`, the copy the
 * people a recipe is shared with read. Who may read is decided on the recipe
 * itself, one document at a time, and no client writes a copy.
 *
 * Prerequisite: Firestore emulator (127.0.0.1:8080).
 * Run: npx ts-node src/__tests__/member-recipes-rules.test.ts
 */
import * as fs from "fs";
import * as path from "path";
import {
  initializeTestEnvironment,
  RulesTestEnvironment,
  assertFails,
  assertSucceeds,
} from "@firebase/rules-unit-testing";

const PROJECT_ID = "butlery-member-recipes-rules-test";
const RULES_PATH = path.resolve(__dirname, "../../../firestore.rules");
const OWNER = "owner-uid";
const MEMBER = "member-uid";
const STRANGER = "stranger-uid";
const RECIPE = `users/${OWNER}/recipes/r1`;
const COPY = `users/${OWNER}/member_recipes/r1`;

let env: RulesTestEnvironment;

/** The copy names both people, so only the recipe can tell them apart. */
async function seed(members: Record<string, number> | null, withCopy = true): Promise<void> {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    if (members) {
      await db.doc(RECIPE).set({
        core: { id: "r1", title: "Lasagne", rating: 2 },
        socialData: { ownerId: OWNER, memberPermissions: members },
      });
    }
    if (withCopy) {
      await db.doc(COPY).set({
        core: { id: "r1", title: "Lasagne" },
        socialData: { ownerId: OWNER, memberPermissions: { [MEMBER]: 1, [STRANGER]: 1 } },
      });
    }
  });
}
const as = (uid: string) => env.authenticatedContext(uid).firestore();

type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
const test = (name: string, fn: TestFn) => void tests.push({ name, fn });

test("a member reads the copy, viewer and editor alike", async () => {
  await seed({ [OWNER]: 2, [MEMBER]: 0 });
  await assertSucceeds(as(MEMBER).doc(COPY).get());
  await seed({ [OWNER]: 2, [MEMBER]: 1 });
  await assertSucceeds(as(MEMBER).doc(COPY).get());
});
test("a member may ask for a copy that is not written yet", async () => {
  await seed({ [MEMBER]: 1 }, false);
  await assertSucceeds(as(MEMBER).doc(COPY).get());
});
test("someone the recipe does not name is refused, whatever the copy says", async () => {
  await seed({ [OWNER]: 2, [MEMBER]: 1 });
  await assertFails(as(STRANGER).doc(COPY).get());
  await assertFails(env.unauthenticatedContext().firestore().doc(COPY).get());
});
test("a removed member is refused at once, while the copy still stands", async () => {
  await seed({ [OWNER]: 2, [MEMBER]: 1 });
  await assertSucceeds(as(MEMBER).doc(COPY).get());
  await seed({ [OWNER]: 2 });
  await assertFails(as(MEMBER).doc(COPY).get());
});
test("a copy whose recipe is gone is refused", async () => {
  await seed(null);
  await assertFails(as(MEMBER).doc(COPY).get());
});
test("a member cannot list the owner's copies", async () => {
  await seed({ [OWNER]: 2, [MEMBER]: 1 });
  await assertFails(as(MEMBER).collection(`users/${OWNER}/member_recipes`).get());
  await assertFails(as(MEMBER).collectionGroup("member_recipes").get());
});
test("no client writes a copy, the owner and an editor included", async () => {
  await seed({ [OWNER]: 2, [MEMBER]: 1 });
  for (const uid of [OWNER, MEMBER]) {
    await assertFails(as(uid).doc(COPY).update({ "core.title": "x" }));
    await assertFails(as(uid).doc(COPY).delete());
    await assertFails(as(uid).doc(`users/${OWNER}/member_recipes/r2`).set({ core: {} }));
  }
});

(async () => {
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules: fs.readFileSync(RULES_PATH, "utf8"), host: "127.0.0.1", port: 8080 },
  });
  let failed = 0;
  for (const t of tests) {
    try {
      await t.fn();
      console.log(`✓ ${t.name}`);
    } catch (e) {
      failed++;
      console.error(`✗ ${t.name}\n  ${e}`);
    }
  }
  await env.cleanup();
  process.exit(failed === 0 ? 0 : 1);
})();
