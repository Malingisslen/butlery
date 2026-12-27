/**
 * Integration test: a party's needs go once its day is over (BUT-2546), judged
 * from the week in the document id, in own weeks and household weeks alike.
 *
 * Run: FIRESTORE_EMULATOR_HOST=localhost:8080 \
 *   ts-node src/__tests__/purge-passed-party-needs.integration.test.ts
 */

import { Timestamp, getFirestore } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";

process.env.FIRESTORE_EMULATOR_HOST =
  process.env.FIRESTORE_EMULATOR_HOST ?? "localhost:8080";
if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-party-needs" });
}
const db = getFirestore();

import {
  mondayOfWeekId,
  purgePassedPartyNeeds,
  runPurgePassedPartyNeeds,
  withoutPassedNeeds,
} from "../family/purge-passed-party-needs";

const RUN = Date.now().toString(36);
// Monday 2027-01-11 08:00 UTC, 2027-W02.
const MONDAY = new Date(Date.UTC(2027, 0, 11, 8));
const SAVED = Timestamp.fromMillis(Date.UTC(2027, 0, 5));

let failed = 0;
function assert(cond: boolean, msg: string): void {
  console.log(`  ${cond ? "PASS" : "FAIL"}  ${msg}`);
  if (!cond) failed++;
}

async function clear(): Promise<void> {
  for (const col of ["weekly_menu_plans", "households", "other", "users", "diner_profiles", "household_allergen_shares"]) {
    await db.recursiveDelete(db.collection(col));
  }
}

const own = (n: string, week: string) => db.doc(`weekly_menu_plans/${RUN}${n}_${week}`);
const shared = (n: string, week: string) => db.doc(`households/${RUN}${n}/weeks/${week}`);
const week = (partyNeeds: string, extra: Record<string, unknown> = {}) => ({
  // The phone's midnight, a day off from the week in the id.
  weekStartDate: Timestamp.fromMillis(Date.UTC(2027, 0, 9)),
  entries: [{ id: "e1", day: "sat", slot: "ovrigt", course: "dessert" }],
  parties: "fri;sat;",
  partyNeeds,
  revId: "rev-old",
  updatedAt: SAVED,
  ...extra,
});

/** BUT-2748: what a dish was chosen for goes with the guests' need. */
async function reasonsGoWithTheNeeds(run: (from?: typeof db) => Promise<string>): Promise<void> {
  const row = (kind: string, reasonKey: string | null, i: number) => ({
    entryId: "e1", ingredientIndex: i, lineHash: "0123456789abcdef",
    chosen: "margarin", kind, reasonKey, auto: true, personId: null,
  });
  const rows = [row("choice", "mjölk", 0), row("swap", "mjölk", 1), row("portionSwap", "mjölk", 2), row("choice", "ägg", 3)];
  const [userId, hid] = [`${RUN}u`, `${RUN}h`];
  const mine = own("u", "2027-W01");
  const ourWeek = shared("h", "2027-W01");
  const seed = async (dish: Record<string, unknown> = {}) => {
    await clear();
    const entries = [{ id: "e1", day: "sat", slot: "ovrigt", course: "dessert", ...dish }];
    await mine.set(week("sat:mjölk;", { userId, variants: rows, entries }));
    await ourWeek.set(week("sat:mjölk;", { userId: hid, variants: rows, entries }));
    await db.doc(`households/${hid}`).set({ memberUserIds: [userId] });
    await db.doc(`users/${userId}/settings/preferences`).set({ allergenPreferences: { trackedAllergens: [], trackedDietary: [] } });
  };
  const kinds = async (ref: FirebaseFirestore.DocumentReference) =>
    ((await ref.get()).get("variants") as { kind: string; reasonKey: string }[])
      .map((r) => `${r.kind}:${r.reasonKey}`).join(" ");
  const all = rows.map((r) => `${r.kind}:${r.reasonKey}`).join(" ");

  await seed();
  assert(await run() === "", "the run with reasons finishes");
  assert(await kinds(mine) === "choice:null swap:null choice:ägg", `own week: the food stays, the guests' need goes (${await kinds(mine)})`);
  assert((await mine.get()).get("baseRevId") === "rev-old", "in the one revision that took the need");
  assert((await mine.get()).get("partyNeeds") === undefined, "and the need is gone too");
  assert(await kinds(ourWeek) === "swap:null choice:ägg", `the household's week: a choice without a reason goes (${await kinds(ourWeek)})`);

  await seed();
  await db.doc(`diner_profiles/${RUN}k`).set({ householdId: hid, allergenPreferences: { trackedAllergens: ["mjölk"] } });
  await run();
  assert(await kinds(mine) === all && await kinds(ourWeek) === all, "somebody at home has the need: every reason stays");
  assert((await mine.get()).get("partyNeeds") === undefined, "and only the guests' need goes");

  // The needs hold for the whole day, so a lunch or an övrigt dish that is none
  // of the party's can be chosen for a guest too.
  for (const slot of ["lunch", "ovrigt"]) {
    await seed({ slot, course: null });
    assert(await run() === "", `the run with a reason on the ${slot} finishes`);
    assert(await kinds(mine) === "choice:null swap:null choice:ägg" &&
      await kinds(ourWeek) === "swap:null choice:ägg", `the ${slot}: what it was chosen for goes with the need`);

    await seed({ slot, course: null });
    await db.doc(`diner_profiles/${RUN}k`).set({ householdId: hid, allergenPreferences: { trackedAllergens: ["mjölk"] } });
    await run();
    assert(await kinds(mine) === all && await kinds(ourWeek) === all,
      `the ${slot}: somebody at home has the need, so every reason stays`);
  }

  await seed();
  const blind = new Proxy(db, {
    get(target, key) {
      if (key === "collection") {
        return (name: string) => name !== "diner_profiles" ? target.collection(name) : {
          where: () => ({ get: async () => { throw Object.assign(new Error("unavailable"), { code: 14 }); } }),
        };
      }
      const value = Reflect.get(target, key);
      return typeof value === "function" ? value.bind(target) : value;
    },
  });
  assert((await run(blind)).includes("2 failed"), "who has the need cannot be read: the run fails");
  assert(await kinds(mine) === all && (await mine.get()).get("partyNeeds") === "sat:mjölk;",
    "and both the reason and the need are left, so the next run finds them");
  await run();
  assert(await kinds(mine) === "choice:null swap:null choice:ägg", "which it does");
}

async function main(): Promise<void> {
  const iso = (id: string) => {
    const ms = mondayOfWeekId(id);
    return ms === null ? null : new Date(ms).toISOString().slice(0, 10);
  };
  assert(iso("u_x_2027-W01") === "2027-01-04", "2027-W01 starts 4 January");
  assert(iso("2026-W53") === "2026-12-28", "2026 has a week 53");
  assert(iso("2025-W01") === "2024-12-30", "2025-W01 starts in December");
  assert(iso("2027-W54") === null && iso("x2027-W01") === null, "no week, no date");

  const w1 = mondayOfWeekId("2027-W01") as number;
  assert(
    withoutPassedNeeds("wed:ägg;fri:nötter,laktos;", w1, "2027-01-07") === "fri:nötter,laktos;",
    "only the passed day goes");
  assert(withoutPassedNeeds("thu:ägg;", w1, "2027-01-07") === null, "today stays");
  assert(withoutPassedNeeds("thu:ägg;", w1, "2027-01-08") === "", "yesterday goes");
  assert(withoutPassedNeeds("xxx:ägg;", w1, "2027-01-01") === "", "a part without a weekday goes");

  await clear();
  await own("a", "2027-W01").set(week("fri:nötter;sat:laktos;"));
  await own("b", "2027-W02").set(week("mon:ägg;sat:laktos;"));
  await own("c", "2027-W01").set(week("sun:ägg;", { revId: null }));
  await own("d", "2027-W01").set({ parties: "fri;", revId: "rev-old", updatedAt: SAVED });
  await shared("h", "2027-W01").set(week("sat:laktos;"));
  await shared("h", "2027-W03").set(week("sat:laktos;"));
  await db.doc(`other/x/weeks/2027-W01`).set(week("sat:laktos;"));

  const first = await purgePassedPartyNeeds(db, MONDAY, 2);
  assert(first.rewritten === 3 && first.failed === 0 && first.deferred === 0,
    `three weeks rewritten over several pages (${JSON.stringify(first)})`);

  const a = (await own("a", "2027-W01").get()).data()!;
  assert(!("partyNeeds" in a), "the field is gone when no day is left");
  assert(a.parties === "fri;sat;" && a.entries.length === 1, "the party itself stays");
  assert(a.revId !== "rev-old" && typeof a.revId === "string" && a.baseRevId === "rev-old",
    "a new revision built on the stored one");
  assert(SAVED.isEqual(a.updatedAt), "updatedAt is left as it was");
  const b = (await own("b", "2027-W02").get()).data()!;
  assert(b.partyNeeds === "mon:ägg;sat:laktos;" && b.revId === "rev-old",
    "today and later days are not rewritten");
  const c = (await own("c", "2027-W01").get()).data()!;
  assert(!("partyNeeds" in c) && c.baseRevId === null, "no stored revision gives a null base");
  assert((await own("d", "2027-W01").get()).get("revId") === "rev-old", "a week without needs is left");
  assert(!("partyNeeds" in (await shared("h", "2027-W01").get()).data()!), "a household's passed week too");
  assert((await shared("h", "2027-W03").get()).get("partyNeeds") === "sat:laktos;", "its coming week not");
  assert((await db.doc("other/x/weeks/2027-W01").get()).get("partyNeeds") === "sat:laktos;",
    "a `weeks` collection elsewhere is not ours");

  const second = await purgePassedPartyNeeds(db, MONDAY, 2);
  assert(second.rewritten === 0, "a second run writes nothing");

  // The day turns over in Stockholm, an hour before UTC in winter.
  await clear();
  await own("e", "2027-W01").set(week("sun:ägg;"));
  await purgePassedPartyNeeds(db, new Date(Date.UTC(2027, 0, 10, 22, 30)));
  assert((await own("e", "2027-W01").get()).get("partyNeeds") === "sun:ägg;", "Sunday 23:30 in Stockholm: kept");
  await purgePassedPartyNeeds(db, new Date(Date.UTC(2027, 0, 10, 23, 30)));
  assert((await own("e", "2027-W01").get()).get("partyNeeds") === undefined, "Monday 00:30 in Stockholm: gone");

  // A client can choose an own week's id, so one that is no week must neither
  // keep the needs for good nor fail every Monday's run.
  await clear();
  const odd = db.doc(`weekly_menu_plans/${RUN}-odd`);
  await odd.set(week("sat:ägg;"));
  const run = (from = db) => runPurgePassedPartyNeeds({ db: from, now: MONDAY })
    .then(() => "", (err: Error) => err.message);
  assert(await run() === "", "an id that is no week does not fail the task");
  assert((await odd.get()).get("partyNeeds") === undefined, "and its needs go");

  // One week that cannot be written fails the task, after the others.
  await clear();
  await own("f", "2027-W01").set(week("fri:nötter;"));
  await shared("h", "2027-W01").set(week("sat:laktos;"));
  let refused = false;
  const flaky = new Proxy(db, {
    get(target, key) {
      if (key === "runTransaction" && !refused) {
        return async () => {
          refused = true;
          throw Object.assign(new Error("internal"), { code: 13 });
        };
      }
      const value = Reflect.get(target, key);
      return typeof value === "function" ? value.bind(target) : value;
    },
  });
  assert((await run(flaky)).includes("1 failed"), "a refused week fails the task");
  assert(!("partyNeeds" in (await shared("h", "2027-W01").get()).data()!), "after the rest is done");
  assert((await own("f", "2027-W01").get()).get("partyNeeds") === "fri:nötter;", "and is still there");
  assert(await run() === "", "the next run takes it");
  assert((await own("f", "2027-W01").get()).get("partyNeeds") === undefined, "for good");

  await own("g", "2027-W01").set(week("fri:nötter;"));
  const late = await purgePassedPartyNeeds(db, MONDAY, 2, 0);
  assert(late.deferred === 1 && late.rewritten === 0, "out of time, a week is left and counted");
  // Sorts before the passed week, so the first page holds nothing to take.
  await own("i", "2027-W03").set(week("fri:fisk;"));
  const unread = await purgePassedPartyNeeds(db, MONDAY, 1, 0);
  assert(unread.deferred === 0 && unread.outOfTime, "pages left unread are told of");
  const spent = await runPurgePassedPartyNeeds({ db, now: MONDAY, budgetMs: 0 })
    .then(() => "", (err: Error) => err.message);
  assert(spent.includes("1 deferred"), "a run out of time fails the task");
  await clear();
  await reasonsGoWithTheNeeds(run);
  await clear();

  console.log(failed === 0 ? "\nAll passed" : `\n${failed} failed`);
  process.exit(failed === 0 ? 0 : 1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
