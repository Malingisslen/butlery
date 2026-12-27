/**
 * Integration test: a household's weeks are deleted two years after the week
 * (BUT-2561), by key, inside the family-data sweep.
 *
 * Run: FIRESTORE_EMULATOR_HOST=localhost:8080 \
 *   ts-node src/__tests__/purge-old-household-weeks.integration.test.ts
 */

import { Timestamp, getFirestore } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";

process.env.FIRESTORE_EMULATOR_HOST =
  process.env.FIRESTORE_EMULATOR_HOST ?? "localhost:8080";
if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-old-household-weeks" });
}
const db = getFirestore();

// eslint-disable-next-line @typescript-eslint/no-require-imports
const {
  purgeOldHouseholdWeeks,
  oldestKeptWeekKey,
} = require("../family/purge-old-household-weeks");
// eslint-disable-next-line @typescript-eslint/no-require-imports
const {
  runDormantFamilyPurge,
  purgeRunFailure,
} = require("../family/purge-dormant-family-data");

const RUN = Date.now().toString(36);
const DAY = 24 * 60 * 60 * 1000;
const hid = (n: string) => `oldweeks-${RUN}-${n}`;

// now − 730 days is Sunday 2026-12-27, the last day of 2026-W52: one day later
// the cut would fall in 2026-W53.
const SUNDAY_CUT = new Date(Date.UTC(2028, 11, 26, 12));
// now − 730 days is Thursday 2026-01-01, inside 2026-W01 (29 Dec 2025–4 Jan).
const YEAR_TURN = new Date(Date.UTC(2028, 0, 1, 12));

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

async function seedWeeks(id: string, keys: string[]): Promise<void> {
  await db.collection("households").doc(id).set({
    name: "HH",
    memberUserIds: ["u1"],
    members: [{ userId: "u1", permission: "admin" }],
    createdBy: "u1",
    updatedAt: Timestamp.fromMillis(Date.UTC(2028, 0, 1)),
  });
  for (const key of keys) {
    await db.doc(`households/${id}/weeks/${key}`).set({
      userId: id,
      householdId: id,
      entries: [],
    });
  }
}

async function weekKeys(id: string): Promise<string[]> {
  const snap = await db.collection(`households/${id}/weeks`).get();
  return snap.docs.map((d) => d.id).sort();
}

async function main(): Promise<void> {
  console.log("purge-old-household-weeks");

  assert(
    oldestKeptWeekKey(SUNDAY_CUT) === "2026-W52",
    `the kept boundary is the week holding now − 730 days, got ${oldestKeptWeekKey(SUNDAY_CUT)}`
  );
  assert(
    oldestKeptWeekKey(YEAR_TURN) === "2026-W01",
    `a cut on 1 January falls in the ISO week that began in December, got ${oldestKeptWeekKey(YEAR_TURN)}`
  );

  // The boundary: the week holding the cut stays, the week before it goes.
  const a = hid("a");
  await seedWeeks(a, ["2026-W51", "2026-W52", "2026-W53", "2027-W10"]);
  const deletedA = await purgeOldHouseholdWeeks(
    db, db.collection("households").doc(a), SUNDAY_CUT
  );
  const keptA = await weekKeys(a);
  assert(
    deletedA === 1 &&
      JSON.stringify(keptA) === JSON.stringify(["2026-W52", "2026-W53", "2027-W10"]),
    `only the week before the cut's week is deleted, got ${deletedA} deleted, kept ${keptA}`
  );

  // Across the year turn: 2025-W52 goes, 2026-W01 (which began in 2025) stays.
  const b = hid("b");
  await seedWeeks(b, ["2025-W52", "2026-W01", "2026-W02"]);
  await purgeOldHouseholdWeeks(db, db.collection("households").doc(b), YEAR_TURN);
  const keptB = await weekKeys(b);
  assert(
    JSON.stringify(keptB) === JSON.stringify(["2026-W01", "2026-W02"]),
    `the year-turn week is judged by its ISO key, kept ${keptB}`
  );

  // An id that is not a week key is left alone, even when it sorts as old.
  const c = hid("c");
  await seedWeeks(c, ["2024-legacy", "2024-W05"]);
  await purgeOldHouseholdWeeks(db, db.collection("households").doc(c), SUNDAY_CUT);
  const keptC = await weekKeys(c);
  assert(
    JSON.stringify(keptC) === JSON.stringify(["2024-legacy"]),
    `an id outside the key pattern is not deleted, kept ${keptC}`
  );

  // Every page is walked: five old weeks, pages of two.
  const d = hid("d");
  const old = ["2023-W01", "2023-W02", "2023-W03", "2023-W04", "2023-W05"];
  await seedWeeks(d, [...old, "2028-W01"]);
  const deletedD = await purgeOldHouseholdWeeks(
    db, db.collection("households").doc(d), SUNDAY_CUT, 2
  );
  const keptD = await weekKeys(d);
  assert(
    deletedD === 5 && JSON.stringify(keptD) === JSON.stringify(["2028-W01"]),
    `old weeks past the first page are deleted too, got ${deletedD}, kept ${keptD}`
  );

  // Another household's weeks are untouched by a call for this one.
  const e = hid("e");
  await seedWeeks(e, ["2023-W01"]);
  await purgeOldHouseholdWeeks(db, db.collection("households").doc(a), SUNDAY_CUT);
  assert(
    JSON.stringify(await weekKeys(e)) === JSON.stringify(["2023-W01"]),
    "a call for one household leaves another household's weeks"
  );

  // The weekly sweep runs it for every household it visits.
  const run = await runDormantFamilyPurge(db, SUNDAY_CUT, undefined, undefined, NO_AUTH_OR_PUSH);
  assert(
    run.weeksDeleted >= 1 && run.weeksFailed === 0 &&
      (await weekKeys(e)).length === 0,
    `the family sweep deletes old weeks, got weeksDeleted=${run.weeksDeleted} weeksFailed=${run.weeksFailed}`
  );

  assert(
    purgeRunFailure({ ...run, failed: 0, overdue: false, weeksFailed: 1 }) !== null,
    "a household whose old weeks could not be deleted fails the run"
  );
  assert(
    purgeRunFailure({ ...run, failed: 0, overdue: false, weeksFailed: 0 }) === null,
    "a run with nothing failed is not recorded failed"
  );

  // A failed deletion inside the sweep is counted, fails the run, and the
  // household is still judged for dormancy.
  const f = hid("f");
  const longAgo = Timestamp.fromMillis(SUNDAY_CUT.getTime() - 800 * DAY);
  await seedWeeks(f, ["2023-W01"]);
  await db.collection("households").doc(f).update({ updatedAt: longAgo });
  await db.collection("diner_profiles").doc(`${f}|dp`).set({
    householdId: f, name: "Emma", createdBy: "u1", updatedAt: longAgo,
  });
  await db.collection("family_ratings").doc(`${f}|fr`).set({
    householdId: f, recipeId: "r1", memberId: `${f}|dp`, memberType: "profile",
    stars: 4, enteredByUid: "u1", lastUpdatedAt: longAgo,
  });
  let thrown = false;
  const flaky = new Proxy(db, {
    get(target, prop, receiver) {
      if (prop !== "batch") {
        const v = Reflect.get(target, prop, receiver);
        return typeof v === "function" ? v.bind(target) : v;
      }
      return () => {
        const batch = target.batch();
        let deletes = false;
        return new Proxy(batch, {
          get(bt, bp) {
            if (bp === "delete") deletes = true;
            // Only the first batch that deletes: the warning is a batch too.
            if (bp === "commit" && deletes && !thrown) {
              return async () => {
                thrown = true;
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
  const broken = await runDormantFamilyPurge(flaky, SUNDAY_CUT, undefined, undefined, NO_AUTH_OR_PUSH);
  const fDoc = (await db.collection("households").doc(f).get()).data();
  assert(
    broken.weeksFailed === 1 &&
      JSON.stringify(await weekKeys(f)) === JSON.stringify(["2023-W01"]),
    `a failed deletion is counted and the week stays, got weeksFailed=${broken.weeksFailed}`
  );
  assert(
    fDoc?.familyDataPurgeScheduledAt !== undefined && broken.warned === 1,
    "the household whose weeks failed was still judged dormant and warned"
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
