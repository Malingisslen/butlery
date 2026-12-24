/**
 * Firestore rules: no client may touch `pings` (BUT-2648). The feature is gone,
 * but app 0.9.0+30 still holds the code that sends one, so each refusal below is
 * a request the removed rules allowed.
 *
 * Prerequisite: Firestore emulator on 127.0.0.1:8080.
 * Run with: npx ts-node src/__tests__/pings-rules.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
  RulesTestEnvironment,
} from "@firebase/rules-unit-testing";
import { serverTimestamp } from "firebase/firestore";

const RULES_PATH = path.resolve(__dirname, "../../../firestore.rules");
const MINUTE_MS = 60 * 1000;
const CLAIMS = { ageCompliant: true, email_verified: true };
const GROUP = "pr-group";
const PING = `pings/${GROUP}/pings/p`;

const ANNA = "pr-anna"; // sends
const BO = "pr-bo"; // has Anna as a friend

let env: RulesTestEnvironment;

type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
function test(name: string, fn: TestFn): void {
  tests.push({ name, fn });
}

type Body = Record<string, unknown>;

/** What app 0.9.0+30 writes, key for key. */
const body = (createdAt: unknown): Body => ({
  groupId: GROUP,
  fromUserId: ANNA,
  toUserId: BO,
  type: "nudge",
  message: null,
  createdAt,
  expiresAt: new Date(Date.now() + 10 * MINUTE_MS),
  acknowledged: false,
});

const db = (uid: string) => env.authenticatedContext(uid, CLAIMS).firestore();

const stamp = (): Body => ({
  lastWrite: serverTimestamp(),
  expireAt: new Date(Date.now() + 48 * 60 * MINUTE_MS),
  lastDocId: `${GROUP}/p`,
});

async function seed(p: string, data: Body): Promise<void> {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(p).set(data);
  });
}

test("create: a friend's ping is refused, while its stamp alone is allowed", async () => {
  const store = db(ANNA);
  const stampPath = `users/${ANNA}/rate_limits/pings`;
  const batch = store.batch();
  batch.set(store.doc(PING), body(serverTimestamp()));
  batch.set(store.doc(stampPath), stamp());
  await assertFails(batch.commit());
  await assertSucceeds(store.doc(stampPath).set(stamp()));
});

test("read: refused to the sender and to the recipient", async () => {
  await seed(PING, body(new Date()));
  await assertFails(db(ANNA).doc(PING).get());
  await assertFails(db(BO).doc(PING).get());
});

test("list: refused in one group and across groups", async () => {
  await seed(PING, body(new Date()));
  await assertFails(
    db(BO).collection(`pings/${GROUP}/pings`).where("toUserId", "==", BO).get()
  );
  await assertFails(
    db(ANNA).collectionGroup("pings").where("fromUserId", "==", ANNA).get()
  );
});

test("update and delete: refused to the recipient", async () => {
  await seed(PING, body(new Date()));
  await assertFails(db(BO).doc(PING).update({ acknowledged: true }));
  await assertFails(db(BO).doc(PING).delete());
});

async function run(): Promise<void> {
  console.log("pings rules tests\n=================\n");
  env = await initializeTestEnvironment({
    projectId: "butlery-rules-pings",
    firestore: {
      rules: fs.readFileSync(RULES_PATH, "utf8"),
      host: "127.0.0.1",
      port: 8080,
    },
  });
  let failed = 0;
  for (const t of tests) {
    await env.clearFirestore();
    await seed(`users/${BO}/friends/${ANNA}`, { friendId: ANNA });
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
