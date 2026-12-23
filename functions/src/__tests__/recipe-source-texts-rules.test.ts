/**
 * Firestore rules tests for users/{uid}/recipe_source_texts/{recipeId}
 * (källtext, Malin 2026-12-09): the page text a link import read, kept
 * for the recipe's owner only.
 *
 * Rules contract:
 *   - Only the owner reads, lists, writes and deletes. A recipient of the
 *     recipe and an admin are refused, and no collection-group read exists.
 *   - A write holds exactly `text` and `updatedAt`; `text` is a non-empty
 *     string of at most 20 000 UTF-16 units (what `string.size()` counts);
 *     `updatedAt` is the server's time.
 *   - A write is allowed only while the recipe exists (`existsAfter`); a
 *     delete is not bound to the recipe.
 *
 * The write map is the one `RecipeSourceTextOperations.writeMap` sends.
 *
 * Prerequisite: Firestore emulator running locally
 *   (`firebase emulators:start --only firestore`).
 *
 * Run with: npx ts-node src/__tests__/recipe-source-texts-rules.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import {
  initializeTestEnvironment,
  RulesTestEnvironment,
  assertFails,
  assertSucceeds,
} from "@firebase/rules-unit-testing";
// The client SDK's sentinel: the test context only recognises its own.
import { serverTimestamp } from "firebase/firestore";

const PROJECT_ID = "butlery-rules-recipe-source-texts";
const RULES_PATH = path.resolve(__dirname, "../../../firestore.rules");

/** `kMaxSourceTextChars` in lib/services/import/source_text_capture.dart. */
const LIMIT = 20000;

const OWNER = "user-owner";
const RECIPIENT = "user-recipient";
const STRANGER = "user-stranger";
const ADMIN = "user-admin";

const textDoc = (uid: string, id: string): string =>
  `users/${uid}/recipe_source_texts/${id}`;
const recipeDoc = (uid: string, id: string): string =>
  `users/${uid}/recipes/${id}`;

let env: RulesTestEnvironment;
let seq = 0;
const freshId = (): string => `r${Date.now()}${seq++}`;

async function setup(): Promise<void> {
  const rules = fs.readFileSync(RULES_PATH, "utf8");
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules, host: "127.0.0.1", port: 8080 },
  });
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(`admins/${ADMIN}`).set({ role: "admin" });
  });
}

async function teardown(): Promise<void> {
  if (env) await env.cleanup();
}

type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
function test(name: string, fn: TestFn): void {
  tests.push({ name, fn });
}

const as = (uid: string) => env.authenticatedContext(uid).firestore();

/** `RecipeSourceTextOperations.writeMap`. */
function written(overrides: Record<string, unknown> = {}): Record<string, unknown> {
  return { text: "Kanelbullar\n5 dl vetemjöl", updatedAt: serverTimestamp(), ...overrides };
}

/** A recipe shared with RECIPIENT, and its stored page text. */
async function seed(id: string, withText = true): Promise<void> {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await db.doc(recipeDoc(OWNER, id)).set({
      core: { title: "Kanelbullar", createdBy: OWNER },
      socialData: { ownerId: OWNER, memberPermissions: { [RECIPIENT]: "read" } },
    });
    if (withText) {
      await db.doc(textDoc(OWNER, id)).set({ text: "Sidtext", updatedAt: new Date() });
    }
  });
}

// ── reads ──

test("a recipient: DENY reading the text | ALLOW reading the members' copy", async () => {
  const id = freshId();
  await seed(id);
  const copy = `users/${OWNER}/member_recipes/${id}`;
  await env.withSecurityRulesDisabled((ctx) =>
    ctx.firestore().doc(copy).set({ core: { title: "Kanelbullar" } }));
  await assertFails(as(RECIPIENT).doc(textDoc(OWNER, id)).get());
  await assertSucceeds(as(RECIPIENT).doc(copy).get());
});

test("a stranger: DENY reading | the owner: ALLOW reading the same document", async () => {
  const id = freshId();
  await seed(id);
  await assertFails(as(STRANGER).doc(textDoc(OWNER, id)).get());
  await assertSucceeds(as(OWNER).doc(textDoc(OWNER, id)).get());
});

test("an admin: DENY reading the text | ALLOW reading the recipe", async () => {
  const id = freshId();
  await seed(id);
  await assertFails(as(ADMIN).doc(textDoc(OWNER, id)).get());
  await assertSucceeds(as(ADMIN).doc(recipeDoc(OWNER, id)).get());
});

test("a recipient: DENY listing | the owner: ALLOW listing (the export's query)", async () => {
  await seed(freshId());
  await assertFails(as(RECIPIENT).collection(`users/${OWNER}/recipe_source_texts`).get());
  await assertSucceeds(
    as(OWNER).collection(`users/${OWNER}/recipe_source_texts`).limit(2001).get(),
  );
});

test("the owner: DENY a collection-group query | ALLOW the same query on the own collection", async () => {
  await seed(freshId());
  await assertFails(as(OWNER).collectionGroup("recipe_source_texts").get());
  await assertSucceeds(as(OWNER).collection(`users/${OWNER}/recipe_source_texts`).get());
});

test("an admin and a stranger: DENY a collection-group query", async () => {
  await seed(freshId());
  await assertFails(as(ADMIN).collectionGroup("recipe_source_texts").get());
  await assertFails(as(STRANGER).collectionGroup("recipe_source_texts").get());
});

// ── writes ──

test("a stranger: DENY writing on the owner's path | the owner: ALLOW the same map", async () => {
  const id = freshId();
  await seed(id, false);
  await assertFails(as(STRANGER).doc(textDoc(OWNER, id)).set(written()));
  await assertSucceeds(as(OWNER).doc(textDoc(OWNER, id)).set(written()));
});

test("a recipient: DENY writing | the owner: ALLOW overwriting", async () => {
  const id = freshId();
  await seed(id);
  await assertFails(as(RECIPIENT).doc(textDoc(OWNER, id)).set(written()));
  await assertSucceeds(as(OWNER).doc(textDoc(OWNER, id)).set(written()));
});

test("GRÄNS+1 characters: DENY | GRÄNS: ALLOW", async () => {
  const id = freshId();
  await seed(id, false);
  await assertFails(
    as(OWNER).doc(textDoc(OWNER, id)).set(written({ text: "a".repeat(LIMIT + 1) })),
  );
  await assertSucceeds(
    as(OWNER).doc(textDoc(OWNER, id)).set(written({ text: "a".repeat(LIMIT) })),
  );
});

// å is 2 UTF-8 bytes, an emoji 4 UTF-8 bytes and 2 UTF-16 units. Byte
// counting would refuse both texts below.
test("size() counts characters, not UTF-8 bytes: 20 000 å ALLOW", async () => {
  const id = freshId();
  await seed(id, false);
  await assertSucceeds(
    as(OWNER).doc(textDoc(OWNER, id)).set(written({ text: "å".repeat(LIMIT) })),
  );
});

test("size() counts characters, not UTF-8 bytes: 10 000 emoji (20 000 UTF-16 units) ALLOW", async () => {
  const id = freshId();
  await seed(id, false);
  await assertSucceeds(
    as(OWNER).doc(textDoc(OWNER, id)).set(written({ text: "🍰".repeat(LIMIT / 2) })),
  );
});

// 20 000 code points but 40 000 UTF-16 units: refused, so `size()` counts
// UTF-16 units, the unit `captureSourceText` cuts in.
test("size() counts UTF-16 units: 20 000 emoji DENY | 10 000 emoji ALLOW", async () => {
  const id = freshId();
  await seed(id, false);
  await assertFails(
    as(OWNER).doc(textDoc(OWNER, id)).set(written({ text: "🍰".repeat(LIMIT) })),
  );
  await assertSucceeds(
    as(OWNER).doc(textDoc(OWNER, id)).set(written({ text: "🍰".repeat(LIMIT / 2) })),
  );
});

test("an empty text: DENY | one character: ALLOW", async () => {
  const id = freshId();
  await seed(id, false);
  await assertFails(as(OWNER).doc(textDoc(OWNER, id)).set(written({ text: "" })));
  await assertSucceeds(as(OWNER).doc(textDoc(OWNER, id)).set(written({ text: "x" })));
});

test("a text that is not a string: DENY | a string: ALLOW", async () => {
  const id = freshId();
  await seed(id, false);
  await assertFails(as(OWNER).doc(textDoc(OWNER, id)).set(written({ text: 42 })));
  await assertFails(as(OWNER).doc(textDoc(OWNER, id)).set(written({ text: ["Sidtext"] })));
  await assertFails(as(OWNER).doc(textDoc(OWNER, id)).set(written({ text: { a: "Sidtext" } })));
  await assertSucceeds(as(OWNER).doc(textDoc(OWNER, id)).set(written({ text: "42" })));
});

test("an extra key: DENY | the same map without it: ALLOW", async () => {
  const id = freshId();
  await seed(id, false);
  await assertFails(as(OWNER).doc(textDoc(OWNER, id)).set(written({ sharedWith: RECIPIENT })));
  await assertSucceeds(as(OWNER).doc(textDoc(OWNER, id)).set(written()));
});

test("a missing updatedAt: DENY | with updatedAt: ALLOW", async () => {
  const id = freshId();
  await seed(id, false);
  await assertFails(as(OWNER).doc(textDoc(OWNER, id)).set({ text: "Sidtext" }));
  await assertSucceeds(as(OWNER).doc(textDoc(OWNER, id)).set(written()));
});

test("a missing text: DENY | with text: ALLOW", async () => {
  const id = freshId();
  await seed(id, false);
  await assertFails(as(OWNER).doc(textDoc(OWNER, id)).set({ updatedAt: serverTimestamp() }));
  await assertSucceeds(as(OWNER).doc(textDoc(OWNER, id)).set(written()));
});

test("a client updatedAt: DENY | serverTimestamp(): ALLOW", async () => {
  const id = freshId();
  await seed(id, false);
  await assertFails(as(OWNER).doc(textDoc(OWNER, id)).set(written({ updatedAt: new Date() })));
  await assertSucceeds(as(OWNER).doc(textDoc(OWNER, id)).set(written()));
});

test("a text without its recipe: DENY | the same text in the recipe's create batch: ALLOW", async () => {
  const id = freshId();
  await assertFails(as(OWNER).doc(textDoc(OWNER, id)).set(written()));
  const db = as(OWNER);
  const batch = db.batch();
  batch.set(db.doc(recipeDoc(OWNER, id)), {
    core: { title: "Kanelbullar", createdBy: OWNER },
  });
  batch.set(db.doc(textDoc(OWNER, id)), written());
  await assertSucceeds(batch.commit());
});

test("an update after the recipe is gone: DENY | while it exists: ALLOW", async () => {
  const id = freshId();
  await seed(id);
  await assertSucceeds(as(OWNER).doc(textDoc(OWNER, id)).update(written()));
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(recipeDoc(OWNER, id)).delete();
  });
  await assertFails(as(OWNER).doc(textDoc(OWNER, id)).update(written()));
});

// ── deletes ──

test("a recipient: DENY deleting | the owner: ALLOW deleting", async () => {
  const id = freshId();
  await seed(id);
  await assertFails(as(RECIPIENT).doc(textDoc(OWNER, id)).delete());
  await assertSucceeds(as(OWNER).doc(textDoc(OWNER, id)).delete());
});

test("an admin: DENY deleting | the owner: ALLOW deleting", async () => {
  const id = freshId();
  await seed(id);
  await assertFails(as(ADMIN).doc(textDoc(OWNER, id)).delete());
  await assertSucceeds(as(OWNER).doc(textDoc(OWNER, id)).delete());
});

test("the owner deletes a text whose recipe is already gone: ALLOW", async () => {
  const id = freshId();
  await seed(id);
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(recipeDoc(OWNER, id)).delete();
  });
  await assertSucceeds(as(OWNER).doc(textDoc(OWNER, id)).delete());
});

async function run(): Promise<void> {
  console.log("Recipe source texts rules tests (källtext)\n");
  console.log("========================================\n");
  await setup();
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
  await teardown();
  console.log(
    `\n${tests.length - failed}/${tests.length} passed` +
      (failed ? `, ${failed} failed` : ""),
  );
  if (failed > 0) process.exit(1);
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
