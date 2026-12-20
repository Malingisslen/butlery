/**
 * Integration test: the dish-wish cap (`onHouseholdDishWishCreated`'s core)
 * against the emulator's real `count()` aggregate. A household's 30th wish
 * is kept and its 31st deleted; another household's wishes neither count
 * nor go.
 *
 * Run: FIRESTORE_EMULATOR_HOST=localhost:8080 \
 *   ts-node src/__tests__/household-dish-wish-cap.integration.test.ts
 */

import { Timestamp, getFirestore } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";

process.env.FIRESTORE_EMULATOR_HOST =
  process.env.FIRESTORE_EMULATOR_HOST ?? "localhost:8080";
if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-household-dish-wish-cap" });
}
const db = getFirestore();

// eslint-disable-next-line @typescript-eslint/no-require-imports
const {
  HOUSEHOLD_DISH_WISH_CAP,
  handleHouseholdDishWishCreated,
} = require("../family/on-household-dish-wish-created");

const RUN = Date.now().toString(36);
// A server write: the cap alone, no read access (that is in
// household-recipe-access-wish.integration.test.ts). The create time is the
// wish document's own.
async function capOnly(householdId: string, wishId: string) {
  const snap = await db.doc(`households/${householdId}/dish_wishes/${wishId}`).get();
  return {
    wish: snap.data(),
    auth: { authType: "service_account", authId: undefined },
    createTime: new Date((snap.createTime as Timestamp).toMillis()),
    now: new Date(),
  };
}
const hid = (n: string) => `wishcap-${RUN}-${n}`;

let failed = 0;
function assert(cond: boolean, msg: string): void {
  console.log(`  ${cond ? "PASS" : "FAIL"}  ${msg}`);
  if (!cond) failed++;
}

async function seedWish(householdId: string, recipeId: string): Promise<string> {
  const wishId = `u1_${recipeId}`;
  await db.doc(`households/${householdId}/dish_wishes/${wishId}`).set({
    recipeId,
    recipeOwnerId: "u1",
    recipeTitle: "Soppa",
    proposedBy: "u1",
    votedInBy: ["u1"],
    forProfileIds: [],
    contributorUserIds: ["u1"],
    createdAt: Timestamp.now(),
    updatedAt: Timestamp.now(),
  });
  return wishId;
}

async function exists(householdId: string, wishId: string): Promise<boolean> {
  return (await db.doc(`households/${householdId}/dish_wishes/${wishId}`).get()).exists;
}

async function main(): Promise<void> {
  console.log("household-dish-wish-cap");
  const h = hid("a");
  const other = hid("b");
  // Another household full to the cap does not count toward this one's.
  for (let i = 0; i < HOUSEHOLD_DISH_WISH_CAP; i++) {
    await seedWish(other, `o${String(i).padStart(2, "0")}`);
  }
  for (let i = 0; i < HOUSEHOLD_DISH_WISH_CAP - 1; i++) {
    await seedWish(h, `r${String(i).padStart(2, "0")}`);
  }

  const atCap = await seedWish(h, "r29");
  const keptAtCap = await handleHouseholdDishWishCreated(db, { householdId: h, wishId: atCap }, await capOnly(h, atCap));
  assert(
    keptAtCap === true && (await exists(h, atCap)),
    "the 30th wish is kept"
  );

  const overCap = await seedWish(h, "r30");
  const keptOver = await handleHouseholdDishWishCreated(db, { householdId: h, wishId: overCap }, await capOnly(h, overCap));
  const left = (await db.collection(`households/${h}/dish_wishes`).count().get()).data().count;
  assert(
    keptOver === false && !(await exists(h, overCap)) && left === HOUSEHOLD_DISH_WISH_CAP,
    `the 31st wish is deleted and the 30 stay, got kept=${keptOver} left=${left}`
  );
  const otherLeft = (await db.collection(`households/${other}/dish_wishes`).count().get()).data().count;
  assert(
    otherLeft === HOUSEHOLD_DISH_WISH_CAP,
    `the other household's wishes stay, got ${otherLeft}`
  );

  console.log(failed === 0 ? "\nAll passed" : `\n${failed} failed`);
  if (failed > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
