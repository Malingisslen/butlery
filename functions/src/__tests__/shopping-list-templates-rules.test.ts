/**
 * Firestore rules tests for `shopping_list_templates`.
 *
 * These tests pin that every client operation is refused, including the
 * owner's own, a guest's and a document marked public.
 *
 * `PROBE_RULES_PATH` points the suite at another rules file.
 *
 * Run with: npx ts-node src/__tests__/shopping-list-templates-rules.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import {
  initializeTestEnvironment,
  RulesTestContext,
  RulesTestEnvironment,
  assertFails,
} from "@firebase/rules-unit-testing";

const PROJECT_ID = "butlery-rules-shopping-list-templates";
const RULES_PATH =
  process.env.PROBE_RULES_PATH ??
  path.resolve(__dirname, "../../../firestore.rules");
const COLLECTION = "shopping_list_templates";

const OWNER = "uidOwner";
const VICTIM = "uidVictim";
const STRANGER = "uidStranger";
const GUEST = "uidGuest";

let env: RulesTestEnvironment;

async function setup(): Promise<void> {
  const rules = fs.readFileSync(RULES_PATH, "utf8");
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules, host: "127.0.0.1", port: 8080 },
  });
  await env.clearFirestore();
}

async function teardown(): Promise<void> {
  if (env) await env.cleanup();
}

type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
function test(name: string, fn: TestFn): void {
  tests.push({ name, fn });
}

type Db = ReturnType<RulesTestContext["firestore"]>;

function ownerDb(): Db {
  return env.authenticatedContext(OWNER).firestore();
}

function strangerDb(): Db {
  return env.authenticatedContext(STRANGER).firestore();
}

// Replaces the default `firebase` claim, so `isGuest()` reads 'anonymous'.
function guestDb(): Db {
  return env
    .authenticatedContext(GUEST, {
      firebase: { sign_in_provider: "anonymous", identities: {} },
    })
    .firestore();
}

function template(
  ownerId: string,
  overrides: Record<string, unknown> = {},
): Record<string, unknown> {
  return {
    ownerId,
    ownerDisplayName: "Ägare",
    name: "Veckohandling",
    items: [],
    isPublic: false,
    createdAt: new Date(),
    ...overrides,
  };
}

// Each test gets its own seeded document, so no test sees another's write.
async function seedTemplate(
  id: string,
  ownerId: string,
  overrides: Record<string, unknown> = {},
): Promise<void> {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx
      .firestore()
      .doc(`${COLLECTION}/${id}`)
      .set(template(ownerId, overrides));
  });
}

test("T1 the owner cannot create a template as themselves", async () => {
  await assertFails(ownerDb().doc(`${COLLECTION}/t1-new`).set(template(OWNER)));
});

test("T2 a guest cannot create a template as themselves", async () => {
  await assertFails(guestDb().doc(`${COLLECTION}/t2-new`).set(template(GUEST)));
});

test("T3 the owner cannot read their own template", async () => {
  await seedTemplate("t3", OWNER);
  await assertFails(ownerDb().doc(`${COLLECTION}/t3`).get());
});

test("T4 a public template is not readable by another signed-in user", async () => {
  await seedTemplate("t4", OWNER, { isPublic: true });
  await assertFails(strangerDb().doc(`${COLLECTION}/t4`).get());
});

test("T5 the owner cannot list their templates by ownerId", async () => {
  await seedTemplate("t5", OWNER);
  await assertFails(
    ownerDb().collection(COLLECTION).where("ownerId", "==", OWNER).get(),
  );
});

test("T6 the owner cannot edit their template", async () => {
  await seedTemplate("t6", OWNER);
  await assertFails(ownerDb().doc(`${COLLECTION}/t6`).update({ name: "Fest" }));
});

test("T7 the owner cannot move the template to another uid", async () => {
  await seedTemplate("t7", OWNER);
  await assertFails(ownerDb().doc(`${COLLECTION}/t7`).update({ ownerId: VICTIM }));
});

test("T8 the owner cannot delete their template", async () => {
  await seedTemplate("t8", OWNER);
  await assertFails(ownerDb().doc(`${COLLECTION}/t8`).delete());
});

test("T9 a guest cannot delete their template", async () => {
  await seedTemplate("t9", GUEST);
  await assertFails(guestDb().doc(`${COLLECTION}/t9`).delete());
});

async function run(): Promise<void> {
  console.log("shopping_list_templates rules tests\n");
  console.log("===================================\n");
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
