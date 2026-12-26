/**
 * BUT-2539: account deletion takes the user out of the usual weeks of
 * households they are in or have left and of other people's accounts, raises
 * the epoch so that an offline phone cannot write them back, and the probe
 * counts what is left. The accounts leg is a collection-group query on a
 * field, which Firestore answers only with a declared index.
 *
 * Run with: npm run test:account-erasure-usual-weeks
 */

import * as fs from "fs";
import * as path from "path";
import { FakeFirestore } from "./_account-deletion-cascade-fake-firestore";
import {
  OTHER,
  THIRD,
  UID,
  asDb,
  check,
  finishSuite,
} from "./_account-deletion-cascade-test-seeds";
import { probeResidualData } from "../account/cascade/residual-probe";
import {
  MAX_USUAL_WEEKS_DOCS,
  eraseUidFromUsualWeeks,
  isPreferencesPath,
  probeUsualWeeks,
} from "../account/cascade/usual-weeks";
import { deleteFamilyData } from "../account/cascade/family";
import { usualWeeksWithout } from "../family/usual-weeks-scrub";

type Doc = Record<string, unknown>;

const json = (v: unknown): string => JSON.stringify(v);

const usual = (away: string[], epoch = 2): Doc => ({
  weeks: [
    { id: "w1", name: "Barnvecka", dinners: "1234567", lunchboxes: "", away: [] },
    { id: "w2", name: "Egen vecka", dinners: "135", lunchboxes: "2", away },
  ],
  pattern: { start: "2026-12-28", first: "w1", second: "w2" },
  picks: { "2027-W01": "flip" },
  leftovers: true,
  people: away,
  epoch,
});

const household = (members: string[], extra: Doc = {}): Doc => ({
  name: "Hemma",
  members: members.map((userId) => ({ userId, permission: "view" })),
  memberUserIds: members,
  createdBy: members[0],
  ...extra,
});

const noAccounts = {
  getUser: async () => {
    throw Object.assign(new Error("no user"), { code: "auth/user-not-found" });
  },
} as never;

const LEFT = "households/left";
const PREFS = `users/${OTHER}/settings/preferences`;

function seeded(): FakeFirestore {
  const db = new FakeFirestore();
  db.set(LEFT, household([OTHER], {
    usualWeeks: usual([UID, THIRD]), usualWeeksEpoch: 2, updatedAt: "hh-stamp",
  }));
  db.set("households/other", household([OTHER], { usualWeeks: usual([THIRD]), usualWeeksEpoch: 2 }));
  db.set(PREFS, { theme: "dark", usualWeeks: usual([UID], 0) });
  return db;
}

async function scenario_erased(): Promise<void> {
  const db = seeded();
  check("the probe sees the household and the account", (await probeUsualWeeks(asDb(db), UID)) === 2);
  check("the step succeeds", await eraseUidFromUsualWeeks(asDb(db), UID));
  const left = db.get(LEFT) as Doc;
  check("a left household: only the user is gone", json(left.usualWeeks) === json(usual([THIRD], 3)), json(left));
  check("its epoch is raised, its activity stamp is not", left.usualWeeksEpoch === 3 && left.updatedAt === "hh-stamp");
  const prefs = db.get(PREFS) as Doc;
  check(
    "another account: the user is gone and the other settings stay",
    json(prefs.usualWeeks) === json(usual([], 1)) && prefs.usualWeeksEpoch === 1 && prefs.theme === "dark",
    json(prefs),
  );
  check("a household not naming the user is left alone", (db.get("households/other") as Doc).usualWeeksEpoch === 2);
  check("nothing is left for the probe", (await probeUsualWeeks(asDb(db), UID)) === 0);
}

async function scenario_onlyPreferencesDocuments(): Promise<void> {
  const db = new FakeFirestore();
  const elsewhere = `users/${OTHER}/settings/other`;
  db.set(elsewhere, { usualWeeks: usual([UID]) });
  await eraseUidFromUsualWeeks(asDb(db), UID);
  check("another settings document is not rewritten", json(db.get(elsewhere)) === json({ usualWeeks: usual([UID]) }));
  check("only the app's own path counts", isPreferencesPath(PREFS) &&
    !isPreferencesPath(elsewhere) && !isPreferencesPath("x/y/settings/preferences"));
}

async function scenario_failureIsReported(): Promise<void> {
  const db = seeded();
  db.updateFailures.set(LEFT, 14);
  check("a failed household write fails the step", !(await eraseUidFromUsualWeeks(asDb(db), UID)));
  check("the account after it is still erased", !json(db.get(PREFS)).includes(`"${UID}"`));
  check("the probe reports what the failure left", (await probeUsualWeeks(asDb(db), UID)) === 1);

  const broken = {
    collection: () => ({ where: () => { throw new Error("no index"); } }),
    collectionGroup: () => ({ where: () => ({ limit: () => ({ get: async () => { throw new Error("no index"); } }) }) }),
  };
  let threw = false;
  try {
    await probeUsualWeeks(broken as never, UID);
  } catch {
    threw = true;
  }
  check("a query that cannot be built is not swallowed as clean", threw);
  const noIndex = { limit: () => ({ get: async () => { throw new Error("no index"); } }) };
  const failing = { collection: () => ({ where: () => noIndex }), collectionGroup: () => ({ where: () => noIndex }) };
  check("a failed query fails the step", !(await eraseUidFromUsualWeeks(failing as never, UID)));
  check("a failed probe query reads as residue", (await probeUsualWeeks(failing as never, UID)) === 2);
}

async function scenario_implausibleCount(): Promise<void> {
  const db = new FakeFirestore();
  for (let i = 0; i <= MAX_USUAL_WEEKS_DOCS; i++) {
    db.set(`users/u${i}/settings/preferences`, { usualWeeks: usual([UID]) });
  }
  check("above the cap the step declines", !(await eraseUidFromUsualWeeks(asDb(db), UID)));
  check("and writes nothing", json(db.get("users/u0/settings/preferences")).includes(`"${UID}"`));
  db.set("users/u0/settings/preferences", { theme: "dark" });
  check("at the cap it erases", await eraseUidFromUsualWeeks(asDb(db), UID));
  check("every one of them", (await probeUsualWeeks(asDb(db), UID)) === 0);
}

async function scenario_currentHousehold(): Promise<void> {
  const db = new FakeFirestore();
  db.set("households/shared", household([OTHER, UID], { usualWeeks: usual([UID]), usualWeeksEpoch: 2 }));
  check("the family step succeeds", await deleteFamilyData(asDb(db), UID, noAccounts));
  const shared = db.get("households/shared") as Doc;
  check(
    "a household the user is in: gone from the usual weeks with the membership",
    json(shared.memberUserIds) === json([OTHER]) && !json(shared.usualWeeks).includes(`"${UID}"`),
    json(shared),
  );
}

async function scenario_residualProbe(): Promise<void> {
  const run = async (db: FakeFirestore): Promise<boolean> => {
    const result = { deletedCollections: [], failedCollections: [] as string[], errors: [], retained: [] };
    await probeResidualData(asDb(db), UID, result as never);
    return result.failedCollections.includes("residual_data_detected");
  };
  const clean = new FakeFirestore();
  clean.set(PREFS, { usualWeeks: usual([THIRD]) });
  check("residual probe: weeks not naming the user are clean", !(await run(clean)));
  clean.set(PREFS, { usualWeeks: usual([UID]) });
  check("residual probe: weeks naming the user are residue", await run(clean));
}

function scenario_malformed(): void {
  const gone = new Set([UID]);
  check("a field that is not a map is left alone", usualWeeksWithout("x", gone) === null &&
    usualWeeksWithout([UID], gone) === null && usualWeeksWithout(undefined, gone) === null);
  check(
    "odd rows stay as they are beside a scrubbed one",
    json(usualWeeksWithout({ weeks: [1, { away: "x" }, { away: [UID, 7] }] }, gone)) ===
      json({ weeks: [1, { away: "x" }, { away: [7] }] }),
  );
}

function scenario_index(): void {
  const file = path.resolve(__dirname, "..", "..", "..", "firestore.indexes.json");
  const overrides = JSON.parse(fs.readFileSync(file, "utf8")).fieldOverrides as {
    collectionGroup: string; fieldPath: string; indexes: { arrayConfig?: string; queryScope: string }[];
  }[];
  const own = overrides.find((o) => o.collectionGroup === "settings" && o.fieldPath === "usualWeeks.people");
  check(
    "the accounts query has its collection-group index",
    own?.indexes.some((i) => i.arrayConfig === "CONTAINS" && i.queryScope === "COLLECTION_GROUP") === true,
  );
}

async function main(): Promise<void> {
  scenario_malformed();
  scenario_index();
  await scenario_erased();
  await scenario_onlyPreferencesDocuments();
  await scenario_failureIsReported();
  await scenario_implausibleCount();
  await scenario_currentHousehold();
  await scenario_residualProbe();
  finishSuite("account-erasure-usual-weeks");
}

main().catch((err) => {
  console.error("Test runner crashed:", err);
  process.exit(1);
});
