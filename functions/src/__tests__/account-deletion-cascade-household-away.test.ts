/**
 * Hushållet del 5b: account deletion reaches a member's own trips
 * (`households/{hid}/household_away/{uid}`,
 * `account/cascade/household-away.ts`).
 *
 * - The cascade deletes the user's trip in a household they are in and in
 *   one they left, across pages, and leaves other members' trips alone.
 * - A sole member's household is torn down with its trips.
 * - The probe counts what the leg still finds; a failed count is residue.
 * - A failed delete reports the step incomplete and the walk goes on.
 * - The query has its collection-group index declared.
 *
 * Run with: npx ts-node src/__tests__/account-deletion-cascade-household-away.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import { FakeFirestore } from "./_account-deletion-cascade-fake-firestore";
import {
  OTHER,
  UID,
  asDb,
  check,
  emptyResult,
  finishSuite,
  probeAfter,
  sawResidual,
} from "./_account-deletion-cascade-test-seeds";
import {
  AWAY_PAGE_SIZE,
  deleteHouseholdAway,
  probeHouseholdAway,
} from "../account/cascade/household-away";
import { Collections } from "../shared/collections";

// eslint-disable-next-line @typescript-eslint/no-require-imports
const { deleteFamilyData } = require("../account/account-deletion-cascade");

type Doc = Record<string, unknown>;

/** An Auth with no accounts. */
const noAccounts = {
  getUser: async () => {
    throw Object.assign(new Error("no user"), { code: "auth/user-not-found" });
  },
};

function json(v: unknown): string {
  return JSON.stringify(v);
}

/** A trip in the shape the rules accept. */
function trip(uid: string): Doc {
  return { uid, from: "2026-12-21", to: "2026-12-24", updatedAt: "updated-stamp" };
}

async function scenario_cascadeDeletesInEveryHousehold(): Promise<void> {
  const db = new FakeFirestore();
  db.set("households/shared", { memberUserIds: [UID, OTHER] });
  db.set("households/left", { memberUserIds: [OTHER] });
  db.set(`households/shared/household_away/${UID}`, trip(UID));
  // A household the user left whose leave trigger did not delete the trip.
  db.set(`households/left/household_away/${UID}`, trip(UID));
  db.set(`households/shared/household_away/${OTHER}`, trip(OTHER));

  const ok = await deleteHouseholdAway(asDb(db), UID);

  check("cascade: the step completes", ok === true);
  check(
    "cascade: the trip in a household the user is in is deleted",
    !db.has(`households/shared/household_away/${UID}`),
  );
  check(
    "cascade: the trip in a household the user left is deleted",
    !db.has(`households/left/household_away/${UID}`),
  );
  check(
    "cascade: another member's trip is untouched",
    json(db.get(`households/shared/household_away/${OTHER}`)) === json(trip(OTHER)),
  );
  check(
    "probe: nothing left after the cascade",
    (await probeHouseholdAway(asDb(db), UID)) === 0,
  );
}

async function scenario_teardownDeletesTrips(): Promise<void> {
  const db = new FakeFirestore();
  db.set("households/solo", {
    name: "Hemma",
    members: [{ userId: UID, permission: "admin" }],
    memberUserIds: [UID],
    createdBy: UID,
  });
  db.set(`households/solo/household_away/${UID}`, trip(UID));

  const ok = await deleteFamilyData(asDb(db), UID, noAccounts);

  check(
    "teardown: a sole member's household goes with its trips",
    ok === true && !db.has("households/solo") &&
      db.pathsUnder("households/solo/household_away").length === 0,
    `ok=${ok}; trips left: ${db.pathsUnder("households/solo/household_away").length}`,
  );
}

async function scenario_cascadeWalksEveryPage(): Promise<void> {
  const db = new FakeFirestore();
  const total = AWAY_PAGE_SIZE + 3;
  for (let i = 0; i < total; i++) {
    const id = String(i).padStart(3, "0");
    db.set(`households/h${id}/household_away/${UID}`, trip(UID));
  }

  const ok = await deleteHouseholdAway(asDb(db), UID);

  const left = Array.from({ length: total }, (_, i) =>
    db.pathsUnder(`households/h${String(i).padStart(3, "0")}/household_away`)).flat();
  check(
    "pages: every trip past the first page is deleted",
    ok === true && left.length === 0,
    `ok=${ok}; left ${left.length}`,
  );
}

async function scenario_failureReportsIncompleteAndGoesOn(): Promise<void> {
  const db = new FakeFirestore();
  const failing = `households/a/household_away/${UID}`;
  const after = `households/b/household_away/${UID}`;
  db.set(failing, trip(UID));
  db.set(after, trip(UID));
  db.deleteFailures.add(failing);

  const ok = await deleteHouseholdAway(asDb(db), UID);

  check("failure: the step reports incomplete", ok === false);
  check("failure: the trip whose delete failed is still there", db.has(failing));
  check("failure: the trip after it was still deleted", !db.has(after));
  check(
    "failure: an empty uid erases nothing and reports incomplete",
    (await deleteHouseholdAway(asDb(db), "")) === false,
  );
}

async function scenario_probe(): Promise<void> {
  const db = new FakeFirestore();
  check(
    "probe: a clean store counts zero",
    (await probeHouseholdAway(asDb(db), UID)) === 0,
  );
  db.set(`households/h/household_away/${OTHER}`, trip(OTHER));
  check(
    "probe: another member's trip does not count",
    (await probeHouseholdAway(asDb(db), UID)) === 0,
  );
  db.set(`households/h/household_away/${UID}`, trip(UID));
  check(
    "probe: the user's trip counts",
    (await probeHouseholdAway(asDb(db), UID)) === 1,
  );
  const failing = new FakeFirestore();
  failing.countFailures.add(Collections.householdAway);
  check(
    "probe: a failed count on a clean store counts as residue",
    (await probeHouseholdAway(asDb(failing), UID)) === 1,
  );
}

async function scenario_residualProbeSeesTrips(): Promise<void> {
  // The two stores differ only in whose trip it is, so the dirty flag can
  // come from the trip leg alone.
  const seed = (uid: string): FakeFirestore => {
    const db = new FakeFirestore();
    db.set(`households/x/household_away/${uid}`, trip(uid));
    return db;
  };
  const clean = emptyResult();
  await probeAfter(seed(OTHER), clean);
  check(
    "residual probe: another member's trip leaves the run clean",
    !sawResidual(clean),
    json(clean.failedCollections),
  );
  const dirty = emptyResult();
  await probeAfter(seed(UID), dirty);
  check(
    "residual probe: the user's trip is residual data",
    sawResidual(dirty),
    json(dirty.failedCollections),
  );
}

function scenario_indexDeclared(): void {
  const indexes = JSON.parse(
    fs.readFileSync(
      path.join(__dirname, "..", "..", "..", "firestore.indexes.json"),
      "utf8",
    ),
  ) as {
    fieldOverrides?: {
      collectionGroup: string;
      fieldPath: string;
      indexes?: { order?: string; queryScope?: string }[];
    }[];
  };
  const uid = (indexes.fieldOverrides ?? []).find(
    (o) => o.collectionGroup === Collections.householdAway && o.fieldPath === "uid",
  );
  check(
    "index: household_away.uid has a COLLECTION_GROUP ascending index",
    (uid?.indexes ?? []).some(
      (i) => i.queryScope === "COLLECTION_GROUP" && i.order === "ASCENDING",
    ),
    json(uid),
  );
  check(
    "index: household_away.uid keeps its COLLECTION ascending index",
    (uid?.indexes ?? []).some(
      (i) => i.queryScope === "COLLECTION" && i.order === "ASCENDING",
    ),
    json(uid),
  );
}

async function main(): Promise<void> {
  await scenario_cascadeDeletesInEveryHousehold();
  await scenario_teardownDeletesTrips();
  await scenario_cascadeWalksEveryPage();
  await scenario_failureReportsIncompleteAndGoesOn();
  await scenario_probe();
  await scenario_residualProbeSeesTrips();
  scenario_indexDeclared();
  finishSuite("Hushållet del 5b: household trips in the deletion cascade");
}

main().catch((err) => {
  console.error("Test runner crashed:", err);
  process.exit(1);
});
