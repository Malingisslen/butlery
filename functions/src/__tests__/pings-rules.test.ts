/**
 * Firestore rules: `pings/{groupId}/pings/{pingId}` (BUT-2616).
 *
 * A ping reaches only somebody who has the sender as a friend, with no block
 * either way. Every deny case below is the allowed ping of the first case with
 * one thing changed.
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
import { deleteField, serverTimestamp } from "firebase/firestore";

const RULES_PATH = path.resolve(__dirname, "../../../firestore.rules");
const MINUTE_MS = 60 * 1000;
const CLAIMS = { ageCompliant: true, email_verified: true };
const GROUP = "pr-group";
const PING = `pings/${GROUP}/pings/p`;

const ANNA = "pr-anna"; // sends
const BO = "pr-bo"; // has Anna as a friend
const CILLA = "pr-cilla"; // knows neither

let env: RulesTestEnvironment;

type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
function test(name: string, fn: TestFn): void {
  tests.push({ name, fn });
}

type Body = Record<string, unknown>;

/** What `PingService.sendPing` writes, key for key. */
const body = (over: Body = {}): Body => ({
  groupId: GROUP,
  fromUserId: ANNA,
  toUserId: BO,
  type: "nudge",
  message: null,
  createdAt: serverTimestamp(),
  expiresAt: new Date(Date.now() + 10 * MINUTE_MS),
  acknowledged: false,
  ...over,
});

const db = (uid: string, claims: Body = CLAIMS) =>
  env.authenticatedContext(uid, claims).firestore();

function send(data: Body, claims: Body = CLAIMS, uid = ANNA): Promise<void> {
  const store = db(uid, claims);
  const batch = store.batch();
  batch.set(store.doc(PING), data);
  batch.set(store.doc(`users/${uid}/rate_limits/pings`), {
    lastWrite: serverTimestamp(),
    expireAt: new Date(Date.now() + 48 * 60 * MINUTE_MS),
    lastDocId: `${GROUP}/p`,
  });
  return batch.commit();
}

async function seed(docs: Record<string, Body | null>): Promise<void> {
  await env.withSecurityRulesDisabled(async (ctx) => {
    for (const [p, data] of Object.entries(docs)) {
      const ref = ctx.firestore().doc(p);
      await (data === null ? ref.delete() : ref.set(data));
    }
  });
}

const stored = (over: Body = {}): Body => ({
  ...body(),
  createdAt: new Date(),
  ...over,
});

test("create: a friend's ping, as the app writes it, is allowed", async () => {
  await assertSucceeds(send(body()));
});
test("create: with a message of 100 characters is allowed", async () => {
  await assertSucceeds(send(body({ message: "a".repeat(100) })));
});

test("create: refused when the recipient does not have the sender as a friend", async () => {
  await seed({ [`users/${BO}/friends/${ANNA}`]: null });
  // The sender can write this row themselves, so it must not count.
  await seed({ [`users/${ANNA}/friends/${BO}`]: { friendId: BO } });
  await assertFails(send(body()));
});
test("create: refused when the recipient has blocked the sender", async () => {
  await seed({ [`blocks/${BO}_${ANNA}`]: { blockerId: BO, blockedId: ANNA } });
  await assertFails(send(body()));
});
test("create: refused when the sender has blocked the recipient", async () => {
  await seed({ [`blocks/${ANNA}_${BO}`]: { blockerId: ANNA, blockedId: BO } });
  await assertFails(send(body()));
});
test("create: refused without the age claim, and to a guest", async () => {
  await assertFails(send(body(), { email_verified: true }));
  await assertFails(
    send(body(), { ...CLAIMS, firebase: { sign_in_provider: "anonymous" } })
  );
});
test("create: refused in somebody else's name", async () => {
  await seed({ [`users/${BO}/friends/${CILLA}`]: { friendId: CILLA } });
  await assertFails(send(body(), CLAIMS, CILLA));
});

const badBodies: [string, () => Body][] = [
  ["a ping to everybody", () => body({ toUserId: null })],
  ["a recipient left out", () => {
    const b = body();
    delete b.toUserId;
    return b;
  }],
  ["a ping to several people", () => body({ toUserId: [BO] })],
  ["another group's id", () => body({ groupId: "elsewhere" })],
  ["an unknown type", () => body({ type: "advert" })],
  ["a message of 101 characters", () => body({ message: "a".repeat(101) })],
  ["a message that is not text", () => body({ message: ["a"] })],
  ["an extra field", () => body({ imageUrl: "https://example.com/x.jpg" })],
  ["a backdated createdAt", () =>
    body({ createdAt: new Date(Date.now() - 120 * MINUTE_MS) })],
  ["an expiry in the past", () =>
    body({ expiresAt: new Date(Date.now() - MINUTE_MS) })],
  ["an expiry two hours ahead", () =>
    body({ expiresAt: new Date(Date.now() + 120 * MINUTE_MS) })],
  ["already acknowledged", () => body({ acknowledged: true })],
];
for (const [name, make] of badBodies) {
  test(`create: refused with ${name}`, () => assertFails(send(make())).then());
}

test("create: refused to oneself, also with oneself as a friend", async () => {
  await seed({ [`users/${ANNA}/friends/${ANNA}`]: { friendId: ANNA } });
  await assertFails(send(body({ toUserId: ANNA })));
});

test("read: the two people in it, nobody else", async () => {
  await seed({ [PING]: stored() });
  await assertSucceeds(db(ANNA).doc(PING).get());
  await assertSucceeds(db(BO).doc(PING).get());
  await assertFails(db(CILLA).doc(PING).get());
});
test("read: an old ping to everybody is no longer open to all", async () => {
  await seed({ [PING]: stored({ toUserId: null }) });
  await assertFails(db(CILLA).doc(PING).get());
});

test("update: the recipient acknowledges, the sender cannot", async () => {
  await seed({ [PING]: stored() });
  await assertFails(db(ANNA).doc(PING).update({ acknowledged: true }));
  await assertFails(db(CILLA).doc(PING).update({ acknowledged: true }));
  await assertSucceeds(db(BO).doc(PING).update({ acknowledged: true }));
});
test("update: an acknowledgement cannot be taken back", async () => {
  await seed({ [PING]: stored({ acknowledged: true }) });
  await assertFails(db(BO).doc(PING).update({ acknowledged: false }));
});
test("update: nothing but the acknowledgement can change", async () => {
  await seed({ [PING]: stored() });
  await assertFails(
    db(BO).doc(PING).update({ acknowledged: true, message: "x" })
  );
  await assertFails(db(BO).doc(PING).update({ toUserId: deleteField() }));
});

test("delete: the recipient can, the sender cannot (it would reset the hourly cap)", async () => {
  await seed({ [PING]: stored() });
  await assertFails(db(ANNA).doc(PING).delete());
  await assertFails(db(CILLA).doc(PING).delete());
  await assertSucceeds(db(BO).doc(PING).delete());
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
    await seed({ [`users/${BO}/friends/${ANNA}`]: { friendId: ANNA } });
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
