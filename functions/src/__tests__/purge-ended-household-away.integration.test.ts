/**
 * Integration test: a member's trip (`households/{hid}/household_away/{uid}`,
 * del 5b) is deleted once its `to` lies before yesterday by the Stockholm
 * calendar, inside the family-data sweep. A trip that ended yesterday, an
 * ongoing one and a coming one are kept.
 *
 * Run: FIRESTORE_EMULATOR_HOST=localhost:8080 \
 *   ts-node src/__tests__/purge-ended-household-away.integration.test.ts
 */

import { Timestamp, getFirestore } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";

process.env.FIRESTORE_EMULATOR_HOST =
  process.env.FIRESTORE_EMULATOR_HOST ?? "localhost:8080";
if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-ended-household-away" });
}
const db = getFirestore();

// eslint-disable-next-line @typescript-eslint/no-require-imports
const {
  purgeEndedHouseholdAway,
  awayRetentionCutoff,
  stockholmDay,
} = require("../family/household-away");
// eslint-disable-next-line @typescript-eslint/no-require-imports
const { runDormantFamilyPurge } = require("../family/purge-dormant-family-data");
// eslint-disable-next-line @typescript-eslint/no-require-imports
const { runHouseholdRetention } = require("../family/household-retention-pass");

const RUN = Date.now().toString(36);
const hid = (n: string) => `endedaway-${RUN}-${n}`;
// Midday in Stockholm on 2027-02-15: yesterday is 2027-02-14.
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
    memberUserIds: ["u1", "u2", "u3", "u4"],
    members: [{ userId: "u1", permission: "admin" }],
    createdBy: "u1",
    updatedAt: Timestamp.fromMillis(NOW.getTime()),
  });
}

async function seedTrip(id: string, uid: string, from: string, to: string): Promise<void> {
  await db.doc(`households/${id}/household_away/${uid}`).set({
    uid,
    from,
    to,
    updatedAt: Timestamp.fromMillis(NOW.getTime()),
  });
}

async function tripIds(id: string): Promise<string[]> {
  const snap = await db.collection(`households/${id}/household_away`).get();
  return snap.docs.map((d) => d.id).sort();
}

function unitCases(): void {
  assert(stockholmDay(NOW) === "2027-02-15", `Stockholm day at midday, got ${stockholmDay(NOW)}`);
  assert(awayRetentionCutoff(NOW) === "2027-02-14", `cutoff is yesterday, got ${awayRetentionCutoff(NOW)}`);
  // 23:30 UTC in winter is 00:30 the next day in Stockholm.
  const lateWinter = new Date(Date.UTC(2027, 1, 15, 23, 30));
  assert(
    awayRetentionCutoff(lateWinter) === "2027-02-15",
    `after Stockholm midnight the cutoff moves though UTC has not, got ${awayRetentionCutoff(lateWinter)}`,
  );
  // 22:30 UTC in summer is 00:30 the next day in Stockholm (UTC+2).
  const lateSummer = new Date(Date.UTC(2027, 6, 1, 22, 30));
  assert(
    awayRetentionCutoff(lateSummer) === "2027-07-01",
    `summer time is followed, got ${awayRetentionCutoff(lateSummer)}`,
  );
  assert(
    awayRetentionCutoff(new Date(Date.UTC(2027, 0, 1, 12))) === "2026-12-31",
    "the cutoff crosses a year end",
  );
}

async function main(): Promise<void> {
  console.log("purge-ended-household-away");
  unitCases();

  // The boundary: ended the day before yesterday goes; yesterday, today
  // (ongoing) and later stay.
  const a = hid("a");
  await seedHousehold(a);
  await seedTrip(a, "u1", "2027-02-01", "2027-02-13");
  await seedTrip(a, "u2", "2027-02-10", "2027-02-14");
  await seedTrip(a, "u3", "2027-02-12", "2027-02-20");
  await seedTrip(a, "u4", "2027-03-01", "2027-03-05");
  const deletedA = await purgeEndedHouseholdAway(
    db, db.collection("households").doc(a), NOW
  );
  const keptA = await tripIds(a);
  assert(
    deletedA === 1 && JSON.stringify(keptA) === JSON.stringify(["u2", "u3", "u4"]),
    `only the trip that ended before yesterday is deleted, got ${deletedA} deleted, kept ${keptA}`
  );

  // Every page is walked: five ended trips, pages of two.
  const b = hid("b");
  await seedHousehold(b);
  for (let i = 0; i < 5; i++) await seedTrip(b, `old${i}`, "2027-01-01", `2027-01-0${i + 1}`);
  await seedTrip(b, "now", "2027-02-14", "2027-02-16");
  const deletedB = await purgeEndedHouseholdAway(
    db, db.collection("households").doc(b), NOW, 2
  );
  assert(
    deletedB === 5 && JSON.stringify(await tripIds(b)) === JSON.stringify(["now"]),
    `ended trips past the first page are deleted too, got ${deletedB}`
  );

  // Another household's trips are untouched by a call for this one.
  const c = hid("c");
  await seedHousehold(c);
  await seedTrip(c, "u1", "2027-01-01", "2027-01-05");
  await purgeEndedHouseholdAway(db, db.collection("households").doc(a), NOW);
  assert(
    JSON.stringify(await tripIds(c)) === JSON.stringify(["u1"]),
    "a call for one household leaves another household's trips"
  );

  // The retention pass counts what it deleted.
  const counts = { weeksDeleted: 0, weeksFailed: 0, boughtRowsDeleted: 0, boughtRowsFailed: 0 } as Record<string, number>;
  await runHouseholdRetention(db, db.collection("households").doc(c), NOW, counts);
  assert(
    counts.awayDeleted === 1 && counts.awayFailed === undefined &&
      (await tripIds(c)).length === 0,
    `the retention pass deletes and counts ended trips, got ${JSON.stringify(counts)}`
  );

  // The weekly sweep runs it for every household it visits.
  const d = hid("d");
  await seedHousehold(d);
  await seedTrip(d, "u1", "2027-01-01", "2027-01-05");
  const run = await runDormantFamilyPurge(db, NOW, undefined, undefined, NO_AUTH_OR_PUSH);
  assert(
    run.awayDeleted >= 1 && (await tripIds(d)).length === 0,
    `the family sweep deletes ended trips, got awayDeleted=${run.awayDeleted}`
  );

  // A failed deletion is counted under its own name and does not stop the
  // steps before it.
  const e = hid("e");
  await seedHousehold(e);
  await seedTrip(e, "u1", "2027-01-01", "2027-01-05");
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
    broken.awayFailed === 1 && broken.weeksFailed === 0 &&
      JSON.stringify(await tripIds(e)) === JSON.stringify(["u1"]),
    `a failed deletion is counted and the trip stays, got ${JSON.stringify(broken)}`
  );

  console.log(failed === 0 ? "\nAll passed" : `\n${failed} failed`);
  if (failed > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
