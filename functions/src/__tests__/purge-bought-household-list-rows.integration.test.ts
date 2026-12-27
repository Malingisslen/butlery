/**
 * Integration test: the household list's ticked rows are deleted 30 days after
 * the tick (BUT-2561, Malin 2026-12-19), inside the family-data sweep.
 *
 * Run: FIRESTORE_EMULATOR_HOST=localhost:8080 \
 *   ts-node src/__tests__/purge-bought-household-list-rows.integration.test.ts
 */

import { Timestamp, getFirestore } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";

process.env.FIRESTORE_EMULATOR_HOST =
  process.env.FIRESTORE_EMULATOR_HOST ?? "localhost:8080";
if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-bought-household-rows" });
}
const db = getFirestore();

// eslint-disable-next-line @typescript-eslint/no-require-imports
const {
  purgeBoughtHouseholdListRows,
} = require("../family/purge-bought-household-list-rows");
// eslint-disable-next-line @typescript-eslint/no-require-imports
const {
  runDormantFamilyPurge,
  purgeRunFailure,
} = require("../family/purge-dormant-family-data");

const RUN = Date.now().toString(36);
const DAY = 24 * 60 * 60 * 1000;
const hid = (n: string) => `boughtrows-${RUN}-${n}`;
const NOW = new Date(Date.UTC(2027, 2, 10, 12));
const ago = (days: number) => Timestamp.fromMillis(NOW.getTime() - days * DAY);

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

interface Row {
  bought: boolean;
  purchasedAt: Timestamp | null;
  updatedAt: Timestamp;
}

async function seed(id: string, rows: Record<string, Row>): Promise<void> {
  await db.collection("households").doc(id).set({
    name: "HH",
    memberUserIds: ["u1", "u2"],
    members: [
      { userId: "u1", permission: "admin" },
      { userId: "u2", permission: "view" },
    ],
    createdBy: "u1",
    updatedAt: Timestamp.fromDate(NOW),
  });
  for (const [rowId, row] of Object.entries(rows)) {
    await db
      .doc(`households/${id}/lists/main/household_list_items/${rowId}`)
      .set({
        name: rowId,
        addedByUserId: "u1",
        addedByDisplayName: "Anna",
        purchasedByUserId: row.bought ? "u2" : null,
        purchasedByDisplayName: row.bought ? "Erik" : null,
        ...row,
      });
  }
}

async function rowIds(id: string): Promise<string[]> {
  const snap = await db
    .collection(`households/${id}/lists/main/household_list_items`)
    .get();
  return snap.docs.map((d) => d.id).sort();
}

async function main(): Promise<void> {
  console.log("purge-bought-household-list-rows");

  const a = hid("a");
  await seed(a, {
    old: { bought: true, purchasedAt: ago(31), updatedAt: ago(31) },
    fresh: { bought: true, purchasedAt: ago(29), updatedAt: ago(29) },
    unticked: { bought: false, purchasedAt: null, updatedAt: ago(90) },
    // A phone clock far behind wrote an old purchasedAt; the server's
    // updatedAt says the tick is recent, so the row stays.
    skewed: { bought: true, purchasedAt: ago(60), updatedAt: ago(2) },
  });
  const resultA = await purgeBoughtHouseholdListRows(
    db, db.collection("households").doc(a), NOW
  );
  const keptA = await rowIds(a);
  assert(
    resultA.deleted === 1 && resultA.skipped === 1 && !resultA.truncated &&
      JSON.stringify(keptA) === JSON.stringify(["fresh", "skewed", "unticked"]),
    `only a row ticked more than 30 days ago by both clocks is deleted, got ${JSON.stringify(resultA)}, kept ${keptA}`
  );

  // Every page is walked: five old ticked rows, pages of two.
  const b = hid("b");
  const old: Record<string, Row> = {};
  for (let i = 0; i < 5; i++) {
    old[`o${i}`] = { bought: true, purchasedAt: ago(40 + i), updatedAt: ago(40 + i) };
  }
  await seed(b, { ...old, keep: { bought: false, purchasedAt: null, updatedAt: ago(1) } });
  const resultB = await purgeBoughtHouseholdListRows(
    db, db.collection("households").doc(b), NOW, 2
  );
  assert(
    resultB.deleted === 5 && !resultB.truncated &&
      JSON.stringify(await rowIds(b)) === JSON.stringify(["keep"]),
    `old ticked rows past the first page are deleted too, got ${JSON.stringify(resultB)}`
  );

  // The page cap bounds one household's share of a run: seven old rows, pages
  // of two, at most two pages, so four go now and three wait for next week.
  const g = hid("g");
  const many: Record<string, Row> = {};
  for (let i = 0; i < 7; i++) {
    many[`m${i}`] = { bought: true, purchasedAt: ago(50 + i), updatedAt: ago(50 + i) };
  }
  await seed(g, many);
  const capped = await purgeBoughtHouseholdListRows(
    db, db.collection("households").doc(g), NOW, 2, 2
  );
  assert(
    capped.deleted === 4 && capped.truncated && (await rowIds(g)).length === 3,
    `the walk stops at the page cap and leaves the rest, got ${JSON.stringify(capped)}`
  );

  // Another household's rows are untouched by a call for this one.
  const c = hid("c");
  await seed(c, { old: { bought: true, purchasedAt: ago(45), updatedAt: ago(45) } });
  await purgeBoughtHouseholdListRows(db, db.collection("households").doc(a), NOW);
  assert(
    JSON.stringify(await rowIds(c)) === JSON.stringify(["old"]),
    "a call for one household leaves another household's rows"
  );

  // The weekly sweep runs it for every household it visits.
  const run = await runDormantFamilyPurge(db, NOW, undefined, undefined, NO_AUTH_OR_PUSH);
  assert(
    run.boughtRowsDeleted >= 1 && run.boughtRowsFailed === 0 &&
      (await rowIds(c)).length === 0,
    `the family sweep deletes old ticked rows, got boughtRowsDeleted=${run.boughtRowsDeleted} boughtRowsFailed=${run.boughtRowsFailed}`
  );
  assert(
    purgeRunFailure({ ...run, failed: 0, overdue: false, weeksFailed: 0, boughtRowsFailed: 0 }) === null,
    "a run with nothing failed is not recorded failed"
  );

  // A failed deletion inside the sweep is counted, fails the run and keeps the
  // row, and the next household's old row is still deleted in the same run.
  const f = hid("f");
  const h = hid("h");
  await seed(f, { old: { bought: true, purchasedAt: ago(45), updatedAt: ago(45) } });
  await seed(h, { old: { bought: true, purchasedAt: ago(45), updatedAt: ago(45) } });
  let armed = true;
  const flaky = new Proxy(db, {
    get(target, prop, receiver) {
      if (prop !== "batch") {
        const v = Reflect.get(target, prop, receiver);
        return typeof v === "function" ? v.bind(target) : v;
      }
      return () => {
        const batch = target.batch();
        let hitsF = false;
        return new Proxy(batch, {
          get(bt, bp) {
            if (bp === "delete") {
              return (ref: FirebaseFirestore.DocumentReference) => {
                if (ref.path.startsWith(`households/${f}/lists/`)) hitsF = true;
                return bt.delete(ref);
              };
            }
            if (bp === "commit" && hitsF && armed) {
              return async () => {
                armed = false;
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
  const broken = await runDormantFamilyPurge(flaky, NOW, undefined, undefined, NO_AUTH_OR_PUSH);
  assert(
    broken.boughtRowsFailed === 1 &&
      JSON.stringify(await rowIds(f)) === JSON.stringify(["old"]),
    `a failed deletion is counted and the row stays, got boughtRowsFailed=${broken.boughtRowsFailed}`
  );
  assert(
    (await rowIds(h)).length === 0,
    "the next household's old ticked row is deleted in the same run"
  );
  assert(
    purgeRunFailure(broken) !== null,
    "the run with a failed deletion is recorded failed"
  );

  if (failed > 0) {
    console.error(`${failed} check(s) failed`);
    process.exit(1);
  }
  console.log("all checks passed");
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
