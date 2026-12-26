/**
 * Integration test: a household's dish wishes are deleted 28 days after they
 * were created (Malin 2026-12-20), by `createdAt`, inside the family-data
 * sweep.
 *
 * Run: FIRESTORE_EMULATOR_HOST=localhost:8080 \
 *   ts-node src/__tests__/purge-old-household-dish-wishes.integration.test.ts
 */

import { Timestamp, getFirestore } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";

process.env.FIRESTORE_EMULATOR_HOST =
  process.env.FIRESTORE_EMULATOR_HOST ?? "localhost:8080";
if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-old-household-dish-wishes" });
}
const db = getFirestore();

// eslint-disable-next-line @typescript-eslint/no-require-imports
const {
  purgeOldHouseholdDishWishes,
  DISH_WISH_RETENTION_DAYS,
} = require("../family/purge-old-household-dish-wishes");
// eslint-disable-next-line @typescript-eslint/no-require-imports
const { runDormantFamilyPurge } = require("../family/purge-dormant-family-data");
// eslint-disable-next-line @typescript-eslint/no-require-imports
const { runHouseholdRetention } = require("../family/household-retention-pass");

const RUN = Date.now().toString(36);
const DAY = 24 * 60 * 60 * 1000;
const hid = (n: string) => `oldwishes-${RUN}-${n}`;
const NOW = new Date(Date.UTC(2027, 1, 15, 12));

// The emulator suite has neither Auth nor FCM.
const NO_AUTH_OR_PUSH = {
  newestMemberUse: async () => 0,
  push: async () => undefined,
};

let failed = 0;
function assert(cond: boolean, msg: string): void {
  console.log(`  ${cond ? "PASS" : "FAIL"}  ${msg}`);
  if (!cond) failed++;
}

async function seedHousehold(id: string): Promise<void> {
  await db.collection("households").doc(id).set({
    name: "HH",
    memberUserIds: ["u1"],
    members: [{ userId: "u1", permission: "admin" }],
    createdBy: "u1",
    updatedAt: Timestamp.fromMillis(NOW.getTime()),
  });
}

/** A wish created [ageMs] before [NOW]. */
async function seedWish(id: string, wishId: string, ageMs: number): Promise<void> {
  const at = Timestamp.fromMillis(NOW.getTime() - ageMs);
  await db.doc(`households/${id}/dish_wishes/${wishId}`).set({
    recipeId: wishId,
    recipeOwnerId: "u1",
    recipeTitle: "Soppa",
    proposedBy: "u1",
    votedInBy: ["u1"],
    forProfileIds: [],
    contributorUserIds: ["u1"],
    createdAt: at,
    updatedAt: at,
  });
}

async function wishIds(id: string): Promise<string[]> {
  const snap = await db.collection(`households/${id}/dish_wishes`).get();
  return snap.docs.map((d) => d.id).sort();
}

async function main(): Promise<void> {
  console.log("purge-old-household-dish-wishes");
  const cut = DISH_WISH_RETENTION_DAYS * DAY;

  assert(DISH_WISH_RETENTION_DAYS === 28, "four weeks");

  // The boundary: exactly 28 days old stays, a millisecond older goes.
  const a = hid("a");
  await seedHousehold(a);
  await seedWish(a, "u1_old", cut + 1);
  await seedWish(a, "u1_edge", cut);
  await seedWish(a, "u1_new", DAY);
  const deletedA = await purgeOldHouseholdDishWishes(
    db, db.collection("households").doc(a), NOW
  );
  const keptA = await wishIds(a);
  assert(
    deletedA === 1 && JSON.stringify(keptA) === JSON.stringify(["u1_edge", "u1_new"]),
    `only the wish older than 28 days is deleted, got ${deletedA} deleted, kept ${keptA}`
  );

  // Every page is walked: five old wishes, pages of two.
  const b = hid("b");
  await seedHousehold(b);
  for (let i = 0; i < 5; i++) await seedWish(b, `u1_old${i}`, cut + (i + 1) * DAY);
  await seedWish(b, "u1_new", DAY);
  const deletedB = await purgeOldHouseholdDishWishes(
    db, db.collection("households").doc(b), NOW, 2
  );
  assert(
    deletedB === 5 && JSON.stringify(await wishIds(b)) === JSON.stringify(["u1_new"]),
    `old wishes past the first page are deleted too, got ${deletedB}`
  );

  // Another household's wishes are untouched by a call for this one.
  const c = hid("c");
  await seedHousehold(c);
  await seedWish(c, "u1_old", cut + DAY);
  await purgeOldHouseholdDishWishes(db, db.collection("households").doc(a), NOW);
  assert(
    JSON.stringify(await wishIds(c)) === JSON.stringify(["u1_old"]),
    "a call for one household leaves another household's wishes"
  );

  // The retention pass counts what it deleted.
  const counts = { weeksDeleted: 0, weeksFailed: 0, boughtRowsDeleted: 0, boughtRowsFailed: 0 } as Record<string, number>;
  await runHouseholdRetention(db, db.collection("households").doc(c), NOW, counts);
  assert(
    counts.dishWishesDeleted === 1 && counts.dishWishesFailed === undefined &&
      (await wishIds(c)).length === 0,
    `the retention pass deletes and counts old wishes, got ${JSON.stringify(counts)}`
  );

  // The weekly sweep runs it for every household it visits.
  const d = hid("d");
  await seedHousehold(d);
  await seedWish(d, "u1_old", cut + DAY);
  const run = await runDormantFamilyPurge(db, NOW, undefined, undefined, NO_AUTH_OR_PUSH);
  assert(
    run.dishWishesDeleted >= 1 && (await wishIds(d)).length === 0,
    `the family sweep deletes old wishes, got dishWishesDeleted=${run.dishWishesDeleted}`
  );

  // A failed deletion is counted under its own name and does not stop the
  // steps before it.
  const e = hid("e");
  await seedHousehold(e);
  await seedWish(e, "u1_old", cut + DAY);
  const flaky = new Proxy(db, {
    get(target, prop, receiver) {
      if (prop !== "batch") {
        const v = Reflect.get(target, prop, receiver);
        return typeof v === "function" ? v.bind(target) : v;
      }
      return () => {
        const batch = target.batch();
        return new Proxy(batch, {
          get(bt, bp) {
            if (bp === "commit") {
              return async () => {
                throw Object.assign(new Error("injected"), { code: 14 });
              };
            }
            const v = Reflect.get(bt, bp);
            return typeof v === "function" ? v.bind(bt) : v;
          },
        });
      };
    },
  });
  const broken = { weeksDeleted: 0, weeksFailed: 0, boughtRowsDeleted: 0, boughtRowsFailed: 0 } as Record<string, number>;
  await runHouseholdRetention(flaky, db.collection("households").doc(e), NOW, broken);
  assert(
    broken.dishWishesFailed === 1 && broken.weeksFailed === 0 &&
      JSON.stringify(await wishIds(e)) === JSON.stringify(["u1_old"]),
    `a failed deletion is counted and the wish stays, got ${JSON.stringify(broken)}`
  );

  console.log(failed === 0 ? "\nAll passed" : `\n${failed} failed`);
  if (failed > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
