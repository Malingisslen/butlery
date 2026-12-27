/**
 * Integration test, BUT-2753: the clean-up run by hand after a cleanup gave up,
 * against the Firestore emulator.
 *
 * NOT covered: that production's own index answers the order by `variants`;
 * the emulator answers any query.
 *
 * Run: npm run test:integration:rerun-week-reason-cleanup
 */

import { Firestore, Timestamp, getFirestore } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";
import { UnitCase, assertEqual, runTests } from "./_unit-runner";

process.env.FIRESTORE_EMULATOR_HOST =
  process.env.FIRESTORE_EMULATOR_HOST ?? "127.0.0.1:8080";
if (!getApps().length) initializeApp({ projectId: "butlery-test-rerun-week-reasons" });
const db = getFirestore();

/* eslint-disable @typescript-eslint/no-require-imports */
const { rerunWeekReasonCleanup } = require("../family/rerun-week-reason-cleanup");
/* eslint-enable @typescript-eslint/no-require-imports */

type Doc = Record<string, unknown>;
const HID = "rwr-household";
const ANNA = "rwr-anna";
const LEFT = "rwr-left";
const OLD = Timestamp.fromDate(new Date("2024-01-01T00:00:00Z"));
/** A week that is not over whenever this runs. */
const COMING = "2090-W03";
const PAST = "2024-W03";

const row = (kind: string, reasonKey: string | null, ingredientIndex: number): Doc => ({
  entryId: "e1", ingredientIndex, lineHash: "0123456789abcdef",
  chosen: "margarin", kind, reasonKey, auto: true, personId: null,
});
const week = (userId: string | undefined, variants: Doc[] | undefined, extra: Doc = {}): Doc => ({
  ...(userId === undefined ? {} : { userId }),
  ...(variants === undefined ? {} : { variants }),
  entries: [{ id: "e1", day: "wed", slot: "middag", recipeId: "r1", recipeTitle: "Kaka" }],
  createdAt: OLD, updatedAt: OLD, revId: "old", ...extra,
});

const ANNAS = `weekly_menu_plans/${ANNA}_${PAST}`;
const PARTY = `weekly_menu_plans/${ANNA}_${COMING}`;
const LEAVERS = `weekly_menu_plans/${LEFT}_${PAST}`;
const OURS = `households/${HID}/weeks/${PAST}`;
const GONE = "rwr-deleted-household";

/**
 * Anna shares gluten, keeps nötter to herself and lives with a child who avoids
 * mjölk. Nobody has soja any more. LEFT lives with nobody.
 */
async function seed(): Promise<void> {
  for (const c of ["households", "household_allergen_shares", "diner_profiles", "weekly_menu_plans", "users"]) {
    await db.recursiveDelete(db.collection(c));
  }
  const docs: Record<string, Doc> = {
    [`households/${HID}`]: { memberUserIds: [ANNA] },
    [`household_allergen_shares/${HID}_${ANNA}`]: {
      householdId: HID, userId: ANNA, trackedAllergens: ["gluten"], trackedDietary: [],
    },
    ["diner_profiles/rwr-kid"]: {
      householdId: HID, allergenPreferences: { trackedAllergens: ["mjölk"], trackedDietary: [] },
    },
    [`users/${ANNA}/settings/preferences`]: {
      allergenPreferences: { trackedAllergens: ["gluten", "nötter"], trackedDietary: [] },
    },
    [ANNAS]: week(ANNA, [
      row("choice", "soja", 0), row("swap", "soja", 1), row("portionSwap", "soja", 2),
      row("choice", "gluten", 3), row("portionSwap", "mjölk", 4), row("choice", "nötter", 5),
    ]),
    // The guests that day still need it, so there is nothing to do here.
    [PARTY]: week(ANNA, [row("portionSwap", "soja", 0)], { partyNeeds: "wed:soja" }),
    [LEAVERS]: week(LEFT, [row("choice", "gluten", 0)]),
    [`weekly_menu_plans/${ANNA}_2024-W04`]: week(ANNA, undefined),
    [`weekly_menu_plans/${ANNA}_2024-W05`]: week(ANNA, [row("swap", null, 0)]),
    ["weekly_menu_plans/rwr-nobody"]: week(undefined, [row("choice", "soja", 0)]),
    [OURS]: week(HID, [row("choice", "soja", 0), row("choice", "mjölk", 1), row("swap", "soja", 2)]),
  };
  for (const [at, data] of Object.entries(docs)) await db.doc(at).set(data);
}

const read = async (at: string) => (await db.doc(at).get()).data() as Doc;
const sorted = (v: unknown): string => JSON.stringify(v, (_k, x) =>
  x !== null && typeof x === "object" && !Array.isArray(x) ?
    Object.fromEntries(Object.entries(x).sort(([a], [b]) => (a < b ? -1 : 1))) : x);
async function everything(): Promise<string> {
  const own = await db.collection("weekly_menu_plans").get();
  return sorted([...own.docs, await db.doc(OURS).get()].map((d) => [d.ref.path, d.data()]));
}
const noWait = async () => undefined;
const orphaned = (found: number, deleted: number, failed = 0) => ({ found, deleted, failed });
const count = (withReasons: number, found: number, cleaned: number, skipped: number, failed: number) =>
  ({ withReasons, found, cleaned, skipped, failed });

const cases: UnitCase[] = [
  {
    name: "without apply it counts and writes nothing",
    fn: async () => {
      await seed();
      const before = await everything();
      const report = await rerunWeekReasonCleanup(db, {
        apply: false, wait: async () => { throw new Error("a dry run has nothing to wait for"); },
      });
      assertEqual(sorted(report), sorted({
        ownWeeks: count(4, 2, 0, 1, 0), householdWeeks: count(1, 1, 0, 0, 0), orphanedWeeks: orphaned(0, 0),
      }), "the report");
      assertEqual(await everything(), before, "the weeks");
    },
  },
  {
    name: "with apply only what nobody has goes, the food stays, and a second run finds nothing",
    fn: async () => {
      await seed();
      const party = sorted(await read(PARTY));
      const report = await rerunWeekReasonCleanup(db, { apply: true, wait: noWait });
      assertEqual(sorted(report), sorted({
        ownWeeks: count(4, 2, 2, 1, 0), householdWeeks: count(1, 1, 1, 0, 0), orphanedWeeks: orphaned(0, 0),
      }), "the report");
      const annas = await read(ANNAS);
      assertEqual(sorted(annas.variants), sorted([
        row("choice", null, 0), row("swap", null, 1),
        row("choice", "gluten", 3), row("portionSwap", "mjölk", 4), row("choice", "nötter", 5),
      ]), "Anna's own week");
      assertEqual(annas.baseRevId, "old", "a phone holding the week from before is refused");
      assertEqual((annas.updatedAt as Timestamp).isEqual(OLD), true, "updatedAt is left alone");
      assertEqual(sorted((await read(LEAVERS)).variants), sorted([row("choice", null, 0)]), "the leaver's");
      assertEqual(sorted((await read(OURS)).variants),
        sorted([row("choice", "mjölk", 1), row("swap", null, 2)]), "the household's");
      assertEqual(sorted(await read(PARTY)), party, "a coming party's week");

      const after = await everything();
      const again = await rerunWeekReasonCleanup(db, { apply: true, wait: noWait });
      assertEqual(again.ownWeeks.found + again.householdWeeks.found, 0, "found again");
      assertEqual(await everything(), after, "the weeks after a second run");
    },
  },
  {
    name: "a consent that is back after the wait costs nothing",
    fn: async () => {
      await seed();
      const ours = sorted(await read(OURS));
      const report = await rerunWeekReasonCleanup(db, {
        apply: true,
        wait: async () => {
          await db.doc(`household_allergen_shares/${HID}_${ANNA}`).update({ trackedAllergens: ["gluten", "soja"] });
        },
      });
      assertEqual(report.householdWeeks.found, 1, "found before the wait");
      assertEqual(report.householdWeeks.cleaned, 0, "cleaned after it");
      assertEqual(sorted(await read(OURS)), ours, "the household's week");
      assertEqual(sorted((await read(ANNAS)).revId), sorted("old"), "Anna's own week");
    },
  },
  {
    name: "weeks under a deleted household are counted, and with apply deleted, and nothing else is",
    fn: async () => {
      await seed();
      for (const key of [PAST, COMING]) {
        await db.doc(`households/${GONE}/weeks/${key}`).set(week(GONE, [row("choice", "gluten", 0)]));
      }
      await db.doc(`households/${GONE}/household_pantry/salt`).set({ name: "salt" });
      const left = async () => (await db.collection(`households/${GONE}/weeks`).get()).size;

      const dry = await rerunWeekReasonCleanup(db, { apply: false });
      assertEqual(sorted(dry.orphanedWeeks), sorted(orphaned(2, 0)), "counted");
      assertEqual(sorted(dry.householdWeeks), sorted(count(1, 1, 0, 0, 0)), "not among the living ones");
      assertEqual(await left(), 2, "a dry run deletes nothing");

      const back = await rerunWeekReasonCleanup(db, {
        apply: true,
        wait: async () => { await db.doc(`households/${GONE}`).set({ memberUserIds: [ANNA] }); },
      });
      assertEqual(sorted(back.orphanedWeeks), sorted(orphaned(2, 0)), "a household that is back keeps its weeks");
      assertEqual(await left(), 2, "they stand");
      await db.doc(`households/${GONE}`).delete();

      const done = await rerunWeekReasonCleanup(db, { apply: true, wait: noWait });
      assertEqual(sorted(done.orphanedWeeks), sorted(orphaned(2, 2)), "deleted");
      assertEqual(await left(), 0, "none is left");
      assertEqual((await db.doc(OURS).get()).exists, true, "the living household's week stands");
      assertEqual((await db.doc(`households/${GONE}/household_pantry/salt`).get()).exists, true, "the pantry is left");
    },
  },
  {
    name: "a need that comes back while the run is writing is seen for the weeks after it",
    fn: async () => {
      await seed();
      const both = [OURS, `households/${HID}/weeks/2024-W04`];
      await db.doc(both[1]).set(week(HID, [row("choice", "soja", 0)]));
      const untouched = async () =>
        (await Promise.all(both.map(read))).filter((w) => w.revId === "old").length;
      let isBack = false;
      const during = new Proxy(db, {
        get(target, key) {
          const value = Reflect.get(target, key) as unknown;
          if (key !== "runTransaction") return typeof value === "function" ? value.bind(target) : value;
          return async (...args: Parameters<typeof db.runTransaction>) => {
            const answer = await target.runTransaction(...args);
            // Once the first of the household's two weeks is written.
            if (!isBack && await untouched() === 1) {
              isBack = true;
              await db.doc(`household_allergen_shares/${HID}_${ANNA}`)
                .update({ trackedAllergens: ["gluten", "soja"] });
            }
            return answer;
          };
        },
      });
      const report = await rerunWeekReasonCleanup(during, { apply: true, wait: noWait });
      assertEqual(isBack, true, "the need came back between the two");
      assertEqual(sorted(report.householdWeeks), sorted(count(2, 2, 1, 0, 0)), "the second is kept");
      assertEqual(await untouched(), 1, "it is as it was");
    },
  },
  {
    name: "a source that cannot be read takes nothing, is counted, and stops no other week",
    fn: async () => {
      await seed();
      const before = [sorted(await read(OURS)), sorted(await read(ANNAS))].join();
      const refused = Object.assign(new Error(`household_allergen_shares/${HID}`), { code: 14 });
      const half = {
        collection: (name: string) => name !== "household_allergen_shares" ? db.collection(name) :
          { where: () => ({ get: async () => { throw refused; } }) },
        runTransaction: db.runTransaction.bind(db),
      } as unknown as Firestore;
      const report = await rerunWeekReasonCleanup(half, { apply: true, wait: noWait });
      assertEqual(sorted(report), sorted({
        ownWeeks: count(4, 1, 1, 1, 2), householdWeeks: count(1, 0, 0, 0, 1), orphanedWeeks: orphaned(0, 0),
      }), "the report");
      assertEqual([sorted(await read(OURS)), sorted(await read(ANNAS))].join(), before, "the unread ones");
      assertEqual(sorted((await read(LEAVERS)).variants), sorted([row("choice", null, 0)]), "the leaver's");
    },
  },
];

void runTests("BUT-2753: the clean-up run by hand", cases);
