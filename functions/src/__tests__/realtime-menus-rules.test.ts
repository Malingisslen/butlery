/**
 * BUT-2799: Firestore rules tests for retired and read-only legacy collections
 * (replaces the pre-retirement BUT-773/BUT-2017 realtime_menus write tests).
 *
 * Verified in `lib/` before closing:
 *   - `realtime_menus`: top-level read stays open for owner/participants until
 *     UnifiedMenuService drops its legacy startup query (BUT-2802); all writes
 *     and all subcollections (`presence`, `votes`) are closed.
 *   - `notification_batches`: owner read stays open for Art. 15 export in
 *     FirebaseDataExportRepository; all client writes are closed.
 *   - `user_shared_shopping_lists`, `ingredient_substitutions`,
 *     `notification_metrics`: 0 active client readers/writers in `lib/` —
 *     closed completely (default deny).
 *   - `user_shared_menus`: still actively written by
 *     SocialMenuOperations.shareMenuWithFriends — stays open with block gate.
 *
 * Prerequisite: Firestore emulator running (`127.0.0.1:8080`).
 * Run with: npx ts-node src/__tests__/realtime-menus-rules.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import {
  initializeTestEnvironment,
  RulesTestEnvironment,
  assertFails,
  assertSucceeds,
} from "@firebase/rules-unit-testing";
import { serverTimestamp } from "firebase/firestore";

const PROJECT_ID = process.env.PROBE_PROJECT_ID ?? "butlery-rules-rt-menus";
const RULES_PATH =
  process.env.PROBE_RULES_PATH ??
  path.resolve(__dirname, "../../../firestore.rules");

const OWNER_UID = "rt-menu-owner";
const PARTICIPANT_UID = "rt-menu-participant";
const STRANGER_UID = "rt-menu-stranger";
const BLOCKED_UID = "rt-menu-blocked";
const MENU_ID = "rt-menu-1";

let env: RulesTestEnvironment;

async function setup(): Promise<void> {
  const rules = fs.readFileSync(RULES_PATH, "utf8");
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules, host: "127.0.0.1", port: 8080 },
  });
  await env.clearFirestore();

  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await db.doc(`realtime_menus/${MENU_ID}`).set({
      ownerId: OWNER_UID,
      participants: [
        { userId: OWNER_UID, joinedAt: new Date() },
        { userId: PARTICIPANT_UID, joinedAt: new Date() },
      ],
      participantIds: [OWNER_UID, PARTICIPANT_UID],
      createdAt: new Date(),
    });
    await db.doc(`realtime_menus/${MENU_ID}/votes/${OWNER_UID}`).set({
      userId: OWNER_UID,
      choice: "soup",
      createdAt: new Date(),
    });
    await db.doc(`realtime_menus/${MENU_ID}/presence/${OWNER_UID}`).set({
      isActive: true,
    });
    await db.doc(`notification_batches/b1`).set({
      userId: OWNER_UID,
      batchKey: "b1",
      notifications: [],
      count: 0,
      scheduledFor: new Date(),
    });
    await db.doc(`user_shared_shopping_lists/${OWNER_UID}/received_lists/l1`).set({
      sharedByUserId: PARTICIPANT_UID,
      listId: "l1",
      sharedAt: new Date(),
    });
    await db.doc(`ingredient_substitutions/sub-1`).set({
      from: "butter",
      to: "oil",
    });
    await db.doc(`notification_metrics/2026-12-29`).set({
      sent: 10,
    });
    await db.doc(`blocks/${OWNER_UID}_${BLOCKED_UID}`).set({
      blockerId: OWNER_UID,
      blockedId: BLOCKED_UID,
      blockedAt: new Date().toISOString(),
    });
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

// ----- realtime_menus: read-only top-level; writes + subcollections closed -----

test("BUT-2799: realtime_menus top-level read still works for owner and participant (UnifiedMenuService)", async () => {
  await assertSucceeds(
    env.authenticatedContext(OWNER_UID).firestore().doc(`realtime_menus/${MENU_ID}`).get()
  );
  await assertSucceeds(
    env.authenticatedContext(PARTICIPANT_UID).firestore().doc(`realtime_menus/${MENU_ID}`).get()
  );
  await assertFails(
    env.authenticatedContext(STRANGER_UID).firestore().doc(`realtime_menus/${MENU_ID}`).get()
  );
});

test("BUT-2799: realtime_menus create, update and delete are denied for everyone", async () => {
  const ownerDb = env.authenticatedContext(OWNER_UID).firestore();
  const partDb = env.authenticatedContext(PARTICIPANT_UID).firestore();
  await assertFails(
    ownerDb.doc("realtime_menus/new-menu").set({
      ownerId: OWNER_UID,
      participants: [],
      participantIds: [OWNER_UID],
      createdAt: new Date(),
    })
  );
  await assertFails(ownerDb.doc(`realtime_menus/${MENU_ID}`).update({ title: "Edited" }));
  await assertFails(partDb.doc(`realtime_menus/${MENU_ID}`).update({ title: "Edited" }));
  await assertFails(ownerDb.doc(`realtime_menus/${MENU_ID}`).delete());
});

test("BUT-2799: realtime_menus/votes writes and cross-user reads are denied, and presence is completely closed", async () => {
  const ownerDb = env.authenticatedContext(OWNER_UID).firestore();
  const partDb = env.authenticatedContext(PARTICIPANT_UID).firestore();
  // Cross-user read is denied (only own-vote read survives via the Art. 15
  // collection-group rule `/{path=**}/votes/{voteId}` for userId == auth.uid).
  await assertFails(partDb.doc(`realtime_menus/${MENU_ID}/votes/${OWNER_UID}`).get());
  await assertFails(
    partDb.doc(`realtime_menus/${MENU_ID}/votes/${PARTICIPANT_UID}`).set({
      userId: PARTICIPANT_UID,
      choice: "tacos",
      createdAt: new Date(),
    })
  );
  await assertFails(
    ownerDb.doc(`realtime_menus/${MENU_ID}/votes/${OWNER_UID}`).update({ choice: "salad" })
  );
  await assertFails(ownerDb.doc(`realtime_menus/${MENU_ID}/votes/${OWNER_UID}`).delete());
  await assertFails(ownerDb.doc(`realtime_menus/${MENU_ID}/presence/${OWNER_UID}`).get());
  await assertFails(
    ownerDb.doc(`realtime_menus/${MENU_ID}/presence/${OWNER_UID}`).set({ isActive: true })
  );
});

// ----- notification_batches: owner read open (GDPR export), writes closed -----

test("BUT-2799: notification_batches allows owner read only and denies all writes", async () => {
  const ownerDb = env.authenticatedContext(OWNER_UID).firestore();
  const strangerDb = env.authenticatedContext(STRANGER_UID).firestore();
  await assertSucceeds(ownerDb.doc("notification_batches/b1").get());
  await assertFails(strangerDb.doc("notification_batches/b1").get());
  await assertFails(
    ownerDb.doc("notification_batches/b2").set({
      userId: OWNER_UID,
      batchKey: "b2",
      notifications: [],
      count: 0,
      lastUpdated: new Date(),
      createdAt: new Date(),
      scheduledFor: new Date(),
    })
  );
  await assertFails(ownerDb.doc("notification_batches/b1").update({ count: 1 }));
  await assertFails(ownerDb.doc("notification_batches/b1").delete());
});

// ----- Completely retired collections: default deny -----

test("BUT-2799: user_shared_shopping_lists is completely closed (read and write)", async () => {
  const ownerDb = env.authenticatedContext(OWNER_UID).firestore();
  const partDb = env.authenticatedContext(PARTICIPANT_UID).firestore();
  await assertFails(
    ownerDb.doc(`user_shared_shopping_lists/${OWNER_UID}/received_lists/l1`).get()
  );
  await assertFails(
    ownerDb.doc(`user_shared_shopping_lists/${OWNER_UID}/received_lists/l1`).delete()
  );
  await assertFails(
    partDb.doc(`user_shared_shopping_lists/${OWNER_UID}/received_lists/l2`).set({
      sharedByUserId: PARTICIPANT_UID,
      listId: "l2",
      sharedAt: new Date(),
    })
  );
});

test("BUT-2799: ingredient_substitutions and notification_metrics are completely closed", async () => {
  const ownerDb = env.authenticatedContext(OWNER_UID).firestore();
  await assertFails(ownerDb.doc("ingredient_substitutions/sub-1").get());
  await assertFails(ownerDb.doc("ingredient_substitutions/sub-2").set({ from: "a", to: "b" }));
  await assertFails(ownerDb.doc("notification_metrics/2026-12-29").get());
  await assertFails(ownerDb.doc("notification_metrics/2026-12-30").set({ sent: 1 }));
});

// ----- user_shared_menus: active menu sharing stays open with block gate -----

test("BUT-2799: user_shared_menus allows non-blocked sender and denies blocked sender", async () => {
  const okDb = env.authenticatedContext(PARTICIPANT_UID).firestore();
  const okBatch = okDb.batch();
  okBatch.set(okDb.doc(`user_shared_menus/${OWNER_UID}/received_menus/m-ok`), {
    sharedByUserId: PARTICIPANT_UID,
    menuId: "m-ok",
    sharedAt: serverTimestamp(),
  });
  okBatch.set(
    okDb.doc(`users/${PARTICIPANT_UID}/rate_limits/received_menu`),
    {
      lastWrite: serverTimestamp(),
      expireAt: new Date(Date.now() + 2 * 24 * 60 * 60 * 1000),
      lastDocId: "m-ok",
    },
    { merge: true }
  );
  await assertSucceeds(okBatch.commit());

  const blockedDb = env.authenticatedContext(BLOCKED_UID).firestore();
  const blockedBatch = blockedDb.batch();
  blockedBatch.set(blockedDb.doc(`user_shared_menus/${OWNER_UID}/received_menus/m-blk`), {
    sharedByUserId: BLOCKED_UID,
    menuId: "m-blk",
    sharedAt: serverTimestamp(),
  });
  blockedBatch.set(
    blockedDb.doc(`users/${BLOCKED_UID}/rate_limits/received_menu`),
    {
      lastWrite: serverTimestamp(),
      expireAt: new Date(Date.now() + 2 * 24 * 60 * 60 * 1000),
      lastDocId: "m-blk",
    },
    { merge: true }
  );
  await assertFails(blockedBatch.commit());
});

async function run(): Promise<void> {
  console.log("BUT-2799: legacy & retired collections rules tests\n");
  console.log("==================================================\n");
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
      (failed ? `, ${failed} failed` : "")
  );
  if (failed > 0) process.exit(1);
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
