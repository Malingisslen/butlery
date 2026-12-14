/**
 * Firestore rules tests for `shopping_list_templates`.
 *
 * The app no longer creates or edits templates, so the rules refuse every
 * client create and update, the owner's and a guest's included. Stored
 * documents stay readable (owner, or anyone signed in when public) and
 * deletable by their owner.
 *
 * Each W test sends a create or update the previous rules allowed: the
 * owner writing as themselves with every required field, and for a guest a
 * private template. W3 and W4 differ from D1, and W6 from D3, only in the
 * operation.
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
  assertSucceeds,
} from "@firebase/rules-unit-testing";

const PROJECT_ID = "butlery-rules-shopping-list-templates";
const RULES_PATH =
  process.env.PROBE_RULES_PATH ??
  path.resolve(__dirname, "../../../firestore.rules");
const COLLECTION = "shopping_list_templates";

const OWNER = "uidOwner";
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

test("W1 the owner cannot create a private template as themselves", async () => {
  await assertFails(ownerDb().doc(`${COLLECTION}/w1-new`).set(template(OWNER)));
});

test("W2 the owner cannot create a public template as themselves", async () => {
  await assertFails(
    ownerDb()
      .doc(`${COLLECTION}/w2-new`)
      .set(template(OWNER, { isPublic: true })),
  );
});

test("W3 the owner cannot rename their template", async () => {
  await seedTemplate("w3", OWNER);
  await assertFails(ownerDb().doc(`${COLLECTION}/w3`).update({ name: "Fest" }));
});

test("W4 the owner cannot rewrite their template keeping ownerId", async () => {
  await seedTemplate("w4", OWNER);
  await assertFails(
    ownerDb()
      .doc(`${COLLECTION}/w4`)
      .set(template(OWNER, { name: "Ny" })),
  );
});

test("W5 a guest cannot create a private template as themselves", async () => {
  await assertFails(guestDb().doc(`${COLLECTION}/w5-new`).set(template(GUEST)));
});

test("W6 a guest cannot rename their private template", async () => {
  await seedTemplate("w6", GUEST);
  await assertFails(guestDb().doc(`${COLLECTION}/w6`).update({ name: "Fest" }));
});

test("R1 the owner can read their private template", async () => {
  await seedTemplate("r1", OWNER);
  await assertSucceeds(ownerDb().doc(`${COLLECTION}/r1`).get());
});

test("R2 another user can read a public template", async () => {
  await seedTemplate("r2", OWNER, { isPublic: true });
  await assertSucceeds(strangerDb().doc(`${COLLECTION}/r2`).get());
});

test("R3 another user cannot read a private template", async () => {
  await seedTemplate("r3", OWNER);
  await assertFails(strangerDb().doc(`${COLLECTION}/r3`).get());
});

test("R4 the owner can list their templates by ownerId", async () => {
  await seedTemplate("r4", OWNER);
  await assertSucceeds(
    ownerDb().collection(COLLECTION).where("ownerId", "==", OWNER).get(),
  );
});

test("D1 the owner can delete their template", async () => {
  await seedTemplate("d1", OWNER);
  await assertSucceeds(ownerDb().doc(`${COLLECTION}/d1`).delete());
});

test("D2 another user cannot delete the template", async () => {
  await seedTemplate("d2", OWNER);
  await assertFails(strangerDb().doc(`${COLLECTION}/d2`).delete());
});

test("D3 a guest can delete their private template", async () => {
  await seedTemplate("d3", GUEST);
  await assertSucceeds(guestDb().doc(`${COLLECTION}/d3`).delete());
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
