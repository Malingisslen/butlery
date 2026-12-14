/**
 * Firestore rules tests for `users/{uid}/counters` (BUT-2577).
 *
 * No client may read or write anything under `users/{uid}/counters`: not a
 * stranger, not the owner. The cases send the payloads the removed writers
 * (BUT-2443) sent. One allow control on the owner's own `users/{uid}` proves
 * the rules loaded and the owner's auth works.
 *
 * Prerequisite: Firestore emulator on 127.0.0.1:8080.
 * Run with: npm run test:rules:shared-content-counters
 */

import * as fs from "fs";
import * as http from "http";
import * as path from "path";
import {
  initializeTestEnvironment,
  RulesTestEnvironment,
  assertFails,
  assertSucceeds,
} from "@firebase/rules-unit-testing";
import { serverTimestamp, increment } from "firebase/firestore";

// MUTATION-PROBE SEAM (same contract as poll-votes-rules.test.ts).
const PROJECT_ID = process.env.PROBE_PROJECT_ID ?? "butlery-rules-counters";
const RULES_PATH =
  process.env.PROBE_RULES_PATH ??
  path.resolve(__dirname, "../../../firestore.rules");

const OWNER_UID = "ctr-owner-uid";
const SHARER_UID = "ctr-sharer-uid";

const RUN = Date.now().toString(36);

function counterPath(uid: string): string {
  return `users/${uid}/counters/shared_content`;
}

let env: RulesTestEnvironment;

function clearFirestore(): Promise<void> {
  return new Promise((resolve, reject) => {
    const req = http.request(
      {
        host: "127.0.0.1",
        port: 8080,
        method: "DELETE",
        path: `/emulator/v1/projects/${PROJECT_ID}/databases/(default)/documents`,
      },
      (res) => {
        res.on("data", () => undefined);
        res.on("end", resolve);
      }
    );
    req.on("error", reject);
    req.end();
  });
}

async function setup(): Promise<void> {
  const rules = fs.readFileSync(RULES_PATH, "utf8");
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules, host: "127.0.0.1", port: 8080 },
  });
  await clearFirestore();
}

async function teardown(): Promise<void> {
  if (env) await env.cleanup();
}

type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
function test(name: string, fn: TestFn): void {
  tests.push({ name, fn });
}

/** Seeds an existing counter row with rules disabled. */
async function seedCounter(
  uid: string,
  data: Record<string, unknown>
): Promise<void> {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(counterPath(uid)).set(data);
  });
}

/** `incrementUnreadCounter` verbatim: merge-set, two increments, server stamp. */
function shareIncrement(
  actor: string,
  target: string,
  field = "unreadSharedRecipes"
): Promise<void> {
  return env
    .authenticatedContext(actor)
    .firestore()
    .doc(counterPath(target))
    .set(
      {
        [field]: increment(1),
        totalSharedContent: increment(1),
        lastUpdated: serverTimestamp(),
      },
      { merge: true }
    );
}

/** `decrementUnreadCounter` verbatim: update, one -1, no totalSharedContent. */
function readDecrement(
  actor: string,
  target: string,
  field = "unreadSharedRecipes"
): Promise<void> {
  return env
    .authenticatedContext(actor)
    .firestore()
    .doc(counterPath(target))
    .update({ [field]: increment(-1), lastUpdated: serverTimestamp() });
}

const SEED = {
  unreadSharedRecipes: 1,
  totalSharedContent: 1,
  lastUpdated: new Date(),
};

function ownerOnUser(uid: string) {
  return env.authenticatedContext(uid).firestore();
}

test("control: the owner reads their own users/{uid} document", async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(`users/${OWNER_UID}`).set({ uid: OWNER_UID });
  });
  await assertSucceeds(ownerOnUser(OWNER_UID).doc(`users/${OWNER_UID}`).get());
});

test("a stranger's share increment cannot create the counter", async () => {
  await assertFails(shareIncrement(SHARER_UID, OWNER_UID));
});

test("a stranger's share increment cannot step an existing counter", async () => {
  await seedCounter(OWNER_UID, SEED);
  await assertFails(shareIncrement(SHARER_UID, OWNER_UID));
});

test("a stranger cannot create a counter under a made-up id", async () => {
  await assertFails(
    ownerOnUser(SHARER_UID)
      .doc(`users/${OWNER_UID}/counters/made_up_${RUN}`)
      .set({ unreadSharedRecipes: 1, lastUpdated: serverTimestamp() })
  );
});

test("a stranger cannot read the counter", async () => {
  await seedCounter(OWNER_UID, SEED);
  await assertFails(ownerOnUser(SHARER_UID).doc(counterPath(OWNER_UID)).get());
});

test("a stranger cannot delete the counter", async () => {
  await seedCounter(OWNER_UID, SEED);
  await assertFails(
    ownerOnUser(SHARER_UID).doc(counterPath(OWNER_UID)).delete()
  );
});

test("a signed-out client cannot read the counter", async () => {
  await seedCounter(OWNER_UID, SEED);
  await assertFails(
    env.unauthenticatedContext().firestore().doc(counterPath(OWNER_UID)).get()
  );
});

test("the owner cannot read their own counter", async () => {
  await seedCounter(OWNER_UID, SEED);
  await assertFails(ownerOnUser(OWNER_UID).doc(counterPath(OWNER_UID)).get());
});

test("the owner's own share increment cannot create the counter", async () => {
  await assertFails(shareIncrement(OWNER_UID, OWNER_UID));
});

test("the owner's read decrement cannot step their counter", async () => {
  await seedCounter(OWNER_UID, SEED);
  await assertFails(readDecrement(OWNER_UID, OWNER_UID));
});

test("the owner's absolute repair write is refused", async () => {
  await seedCounter(OWNER_UID, SEED);
  await assertFails(
    ownerOnUser(OWNER_UID).doc(counterPath(OWNER_UID)).set({
      unreadSharedRecipes: 0,
      unreadSharedMenus: 0,
      unreadSharedShoppingLists: 0,
      totalSharedContent: 0,
      lastUpdated: serverTimestamp(),
    })
  );
});

test("the owner cannot create a counter under a made-up id", async () => {
  await assertFails(
    ownerOnUser(OWNER_UID)
      .doc(`users/${OWNER_UID}/counters/made_up_${RUN}`)
      .set({ unreadSharedRecipes: 0, lastUpdated: serverTimestamp() })
  );
});

test("the owner cannot delete their counter", async () => {
  await seedCounter(OWNER_UID, SEED);
  await assertFails(ownerOnUser(OWNER_UID).doc(counterPath(OWNER_UID)).delete());
});

async function run(): Promise<void> {
  console.log(`counters rules tests (BUT-2577) — run ${RUN}\n`);
  console.log("========================================\n");
  await setup();
  let failed = 0;
  for (const t of tests) {
    await clearFirestore();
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
      (failed ? `, ${failed} failed` : "")
  );
  if (failed > 0) process.exit(1);
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
