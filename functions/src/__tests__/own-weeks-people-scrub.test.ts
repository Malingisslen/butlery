/**
 * BUT-2729 — what accounts keep for themselves when people are gone: the last
 * step of `onHouseholdWritten` when a member leaves
 * (`family/own-weeks-people-scrub.ts`) and `onDinerProfileDeleted`.
 *
 * - A deleted diner profile leaves the household's weeks, every member's own
 *   weeks and all their usual weeks; it stays as cook.
 * - A profile whose id is an account's, or a member's by the time a pass
 *   starts, changes nothing.
 * - A leave goes both ways, except between people who still share a household.
 * - A failed week does not stop the others, a repeat lowers nothing twice, and
 *   a week or an account deleted meanwhile is not created again.
 * - No log row and no error holds an id.
 *
 * Run with: npm run test:own-weeks-people-scrub
 */

import * as logger from "firebase-functions/logger";
import { Timestamp } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";
import { runTests, assertEqual, UnitCase } from "./_unit-runner";
import { FakeFirestore, FakeFirestoreOptions } from "./_fake-firestore";
import { handleDinerProfileDeleted } from "../family/on-diner-profile-deleted";
import { handleHouseholdWritten } from "../family/on-household-written";
import { mayWriteOver } from "../family/household-week-handover";
import { scrubPeopleFromOwnWeeks } from "../family/own-weeks-people-scrub";
import { WEEK_PAGE_SIZE } from "../family/week-people-scrub";
import { CASCADE_MAX_EVENT_AGE_MS, CASCADE_TIMEOUT_MS } from "../shared/with-timeout";

if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-own-weeks-people-scrub" });
}

type Doc = Record<string, unknown>;

const HID = "household-id-1";
const OTHER_HID = "household-id-2";
const ANNA = "uid-anna";
const BO = "uid-bo";
const CILLA = "uid-cilla";
const CHILD = "diner-child";
const STAMP = Timestamp.fromMillis(1_790_000_000_000);
const NOW = new Date("2026-12-27T12:00:00Z");

const json = (v: unknown): string => JSON.stringify(v);

const household = (members: string[], extra: Doc = {}): Doc => ({
  name: "Hemma",
  memberUserIds: members,
  members: members.map((userId) => ({ userId })),
  createdBy: members[0],
  updatedAt: STAMP,
  ...extra,
});

/** A week naming everyone in [ids] in every people field. */
const week = (userId: string, ids: string[], extra: Doc = {}): Doc => ({
  userId,
  entries: [{ id: "e1", day: "mon", slot: "middag", recipeId: "r1", recipeTitle: "Soppa", cookId: CHILD }],
  presenceBySlot: { mon: { middag: ids } },
  awayBySlot: { tue: { middag: ids } },
  usualEaters: { wed: { middag: ids } },
  lunchboxes: { mon: { source: "leftovers", fromDay: "sun", portions: ids.length, takerIds: ids } },
  eaterCounts: { mon: { middag: ids.length + 2 }, fri: { middag: 5 } },
  updatedAt: STAMP,
  revId: "old",
  ...extra,
});

const usual = (away: string[], epoch: number): Doc => ({
  weeks: [{ id: "w1", name: "Barnvecka", away: [] }, { id: "w2", name: "Egen", away }],
  people: away,
  epoch,
});

const prefs = (away: string[], epoch: number): Doc => ({
  theme: "dark",
  allergenPreferences: { trackedAllergens: ["gluten"], consentVersion: "v1", consentGrantedAt: STAMP },
  usualWeeks: usual(away, epoch),
  usualWeeksEpoch: epoch,
});

const own = (uid: string, key = "2026-W52") => `weekly_menu_plans/${uid}_${key}`;
const prefsOf = (uid: string) => `users/${uid}/settings/preferences`;
const shared = (key = "2026-W52") => `households/${HID}/weeks/${key}`;

/** Two adults and a child, who has just been deleted. */
function family(options: FakeFirestoreOptions = {}, everyone = [ANNA, BO, CHILD]): FakeFirestore {
  const fs = new FakeFirestore(options);
  fs.seed(`households/${HID}`, household([ANNA, BO], {
    usualWeeks: usual([BO, CHILD], 3), usualWeeksEpoch: 3,
  }));
  fs.seed(shared(), week(HID, everyone));
  for (const uid of [ANNA, BO]) {
    fs.seed(`users/${uid}`, { displayName: uid });
    fs.seed(prefsOf(uid), prefs([CHILD], 2));
    fs.seed(own(uid), week(uid, everyone));
    fs.seed(own(uid, "2025-W10"), week(uid, everyone));
  }
  return fs;
}

const snapshot = (fs: FakeFirestore): string =>
  json([...fs.docs.entries()].sort(([a], [b]) => (a < b ? -1 : 1)));

const deleteChild = (fs: FakeFirestore, id = CHILD) =>
  handleDinerProfileDeleted(fs.db, id, { householdId: HID, name: "Kim" });

const names = (doc: Doc | undefined, id: string): boolean => {
  // The cook stays (H-86) and is checked by itself.
  const { entries: _entries, ...rest } = doc ?? {};
  return json(rest).includes(`"${id}"`);
};

async function failureOf(run: Promise<unknown>): Promise<string> {
  try {
    await run;
  } catch (err) {
    return `${(err as Error).name}: ${(err as Error).message}\n${(err as Error).stack}`;
  }
  return "";
}

/** Everything written to stdout and stderr while [run] runs. */
async function logged(run: () => Promise<unknown>): Promise<string> {
  let out = "";
  const streams = [process.stdout, process.stderr];
  const real = streams.map((s) => s.write);
  streams.forEach((s) => {
    s.write = ((chunk: unknown) => {
      out += String(chunk);
      return true;
    }) as typeof s.write;
  });
  try {
    await run();
  } finally {
    streams.forEach((s, i) => { s.write = real[i]; });
  }
  return out;
}

function checkScrubbed(before: Doc, after: Doc | undefined, id: string, label: string): void {
  if (after === undefined) throw new Error(`${label} is gone`);
  assertEqual(names(after, id), false, `${label} names nobody who is gone`);
  assertEqual((after.updatedAt as Timestamp).isEqual(STAMP), true, `${label} updatedAt`);
  assertEqual(after.baseRevId, "old", `${label} baseRevId`);
  assertEqual(json(after.entries), json(before.entries), `${label} dishes and cook`);
}

const cases: UnitCase[] = [
  {
    name: "a deleted diner profile leaves every week and usual week, and stays as cook",
    fn: async () => {
      const fs = family();
      const before = week("x", [ANNA, BO, CHILD]);
      await deleteChild(fs);

      for (const path of [shared(), ...[ANNA, BO].flatMap((u) => [own(u), own(u, "2025-W10")])]) {
        const stored = fs.read(path);
        checkScrubbed(before, stored, CHILD, path);
        assertEqual(json(stored?.presenceBySlot), json({ mon: { middag: [ANNA, BO] } }), `${path} presence`);
        assertEqual(json(stored?.eaterCounts), json({ mon: { middag: 4 }, fri: { middag: 5 } }), `${path} counts`);
        assertEqual(((stored?.lunchboxes as Doc).mon as Doc).portions, 2, `${path} boxes`);
      }

      const hh = fs.read(`households/${HID}`) as Doc;
      assertEqual(json(hh.usualWeeks), json(usual([BO], 4)), "the household's usual weeks");
      assertEqual(hh.usualWeeksEpoch, 4, "the household's epoch");
      assertEqual((hh.updatedAt as Timestamp).isEqual(STAMP), true, "the household's activity stamp");
      for (const uid of [ANNA, BO]) {
        const { usualWeeks, usualWeeksEpoch, ...rest } = fs.read(prefsOf(uid)) as Doc;
        const { usualWeeks: _w, usualWeeksEpoch: _e, ...restBefore } = prefs([CHILD], 2);
        assertEqual(json(usualWeeks), json(usual([], 3)), `${uid} usual weeks`);
        assertEqual(usualWeeksEpoch, 3, `${uid} epoch`);
        assertEqual(json(rest), json(restBefore), `${uid} allergens, consent and the rest`);
      }
      const written = fs.writes.filter((w) => w.path.endsWith("/preferences"));
      assertEqual(
        written.every((w) => w.op === "update" &&
          json(Object.keys(w.data as Doc).sort()) === json(["usualWeeks", "usualWeeksEpoch"])),
        true, "the usual weeks and the epoch in one update, nothing else");
    },
  },
  {
    name: "the usual weeks are written before the weeks",
    fn: async () => {
      const fs = family();
      await deleteChild(fs);
      const kinds = fs.writes.map((w) =>
        w.path === `households/${HID}` || w.path.startsWith("users/") ? "usual" : "week");
      assertEqual(kinds.lastIndexOf("usual") < kinds.indexOf("week"), true, kinds.join(","));
    },
  },
  {
    name: "the epoch is raised when no usual week names the child, and no settings document is created",
    fn: async () => {
      const fs = family();
      fs.seed(prefsOf(ANNA), { theme: "dark" });
      fs.docs.delete(prefsOf(BO));
      await deleteChild(fs);
      assertEqual(json(fs.read(prefsOf(ANNA))), json({ theme: "dark", usualWeeksEpoch: 1 }), "epoch only");
      assertEqual(fs.has(prefsOf(BO)), false, "no document created");
    },
  },
  {
    name: "a repeated delivery changes no week",
    fn: async () => {
      const fs = family();
      await deleteChild(fs);
      const weeks = () => json([...fs.docs.entries()].filter(([p]) => p.includes("20")));
      const once = weeks();
      await deleteChild(fs);
      assertEqual(weeks(), once, "weeks");
    },
  },
  {
    name: "the number is worked out from the week as the transaction reads it",
    fn: async () => {
      let edited = false;
      const fs = family({
        retryTransactions: 2,
        // Someone changes the count between the first try and the second.
        onTransactionAttempt: (_n, store) => {
          const doc = store.docs.get(shared()) as Doc;
          if (!edited) doc.eaterCounts = { mon: { middag: 9 } };
          edited = true;
        },
      });
      await deleteChild(fs);
      assertEqual(json(fs.read(shared())?.eaterCounts), json({ mon: { middag: 8 } }), "one less than the new count");
    },
  },
  {
    name: "a profile with an account's id changes nothing: a co-member's, or someone's from another household",
    fn: async () => {
      for (const id of [BO, CILLA]) {
        const fs = family({}, [ANNA, BO, CILLA]);
        fs.seed(`users/${CILLA}`, { displayName: "Cilla" });
        fs.seed(`households/${OTHER_HID}`, household([ANNA, CILLA]));
        const before = snapshot(fs);
        await deleteChild(fs, id);
        assertEqual(snapshot(fs), before, `${id} untouched`);
      }
    },
  },
  {
    name: "an id that becomes a member's between two passes is let go from then on",
    fn: async () => {
      const fs = family({
        retryTransactions: 2,
        onTransactionAttempt: (_n, store) => {
          // During the first pass, over the household's usual weeks.
          (store.docs.get(`households/${HID}`) as Doc).memberUserIds = [ANNA, BO, CHILD];
        },
      });
      await deleteChild(fs);
      assertEqual(fs.writes.length, 0, json(fs.writes));
    },
  },
  {
    name: "nothing is done when the profile exists again or the household is gone",
    fn: async () => {
      const back = family();
      back.seed(`diner_profiles/${CHILD}`, { householdId: HID });
      await deleteChild(back);
      assertEqual(back.writes.length, 0, "profile back");
      const gone = family();
      gone.docs.delete(`households/${HID}`);
      await deleteChild(gone);
      assertEqual(gone.writes.length, 0, "household gone");
      await handleDinerProfileDeleted(family().db, CHILD, undefined);
      await handleDinerProfileDeleted(family().db, CHILD, { householdId: "a/b" });
    },
  },
  {
    name: "a week that cannot be written stops no other, and the next run finishes without lowering twice",
    fn: async () => {
      let broken = true;
      // Anna's first week in reading order, so a run that stops at it leaves
      // her next one untouched.
      const first = own(ANNA, "2025-W10");
      const fs = family({ failUpdateAt: (p) => broken && (p === first || p === shared()) });
      const failure = await failureOf(deleteChild(fs));
      assertEqual(failure.startsWith("ScrubStepError"), true, failure);
      for (const path of [own(ANNA), own(BO), own(BO, "2025-W10")]) {
        assertEqual(names(fs.read(path), CHILD), false, `${path} scrubbed`);
      }
      assertEqual(names(fs.read(first), CHILD), true, "the broken week");
      broken = false;
      await deleteChild(fs);
      for (const path of [shared(), first, own(ANNA), own(BO), own(BO, "2025-W10")]) {
        assertEqual(names(fs.read(path), CHILD), false, `${path} scrubbed`);
        assertEqual(json((fs.read(path)?.eaterCounts as Doc).mon), json({ middag: 4 }), `${path} lowered once`);
      }
    },
  },
  {
    name: "no log row and no error holds an id",
    fn: async () => {
      const ids = [HID, ANNA, BO, CILLA, CHILD];
      const runs: [string, () => Promise<unknown>][] = [
        ["success", () => deleteChild(family())],
        ["account id", () => deleteChild(family(), BO)],
        ["failure", () => failureOf(deleteChild(family({ failUpdateAt: () => true })))],
      ];
      for (const [label, run] of runs) {
        const out = await logged(run);
        assertEqual(out.length > 0 || label === "failure", true, `${label} logs`);
        for (const id of ids) assertEqual(out.includes(id), false, `${label}: ${out}`);
      }
      const failure = await failureOf(deleteChild(family({ failUpdateAt: () => true })));
      assertEqual(failure.includes("code 13"), true, failure);
      for (const id of ids) assertEqual(failure.includes(id), false, failure);
      logger.debug("log capture restored");
    },
  },
  {
    name: "a week or an account deleted meanwhile is not created again",
    fn: async () => {
      const fs = family({
        retryTransactions: 2,
        onTransactionAttempt: (_n, store) => {
          store.docs.delete(own(ANNA));
          store.docs.delete(prefsOf(ANNA));
        },
      });
      await deleteChild(fs);
      assertEqual(fs.has(own(ANNA)) || fs.has(prefsOf(ANNA)), false, "still gone");
      assertEqual(names(fs.read(own(BO)), CHILD), false, "the others are done");
    },
  },
  {
    name: "when the time is out the run fails, and the next one takes over without rewriting finished weeks",
    fn: async () => {
      const fs = new FakeFirestore();
      const total = WEEK_PAGE_SIZE + 10;
      for (let i = 0; i < total; i++) {
        fs.seed(own(ANNA, `k${String(i).padStart(3, "0")}`), week(ANNA, [ANNA, CHILD]));
      }
      let ticks = 0;
      const failure = await failureOf(scrubPeopleFromOwnWeeks(
        fs.db, ANNA, new Set([CHILD]), { clock: () => ticks++, endsAtMs: 20 }));
      assertEqual(failure.includes("out of time"), true, failure);
      const done = fs.writes.length;
      assertEqual(done > 0 && done < total, true, `${done} written before the time was out`);
      await scrubPeopleFromOwnWeeks(fs.db, ANNA, new Set([CHILD]));
      assertEqual(fs.writes.length, total, "each week written once");
    },
  },
  {
    name: "a leave goes both ways, and the leaver loses the household's children too",
    fn: async () => {
      const fs = family();
      fs.seed(`diner_profiles/${CHILD}`, { householdId: HID });
      fs.seed(`households/${HID}`, household([ANNA]));
      const before = week("x", [ANNA, BO, CHILD]);
      await handleHouseholdWritten(fs.db, HID, household([ANNA, BO]), household([ANNA]), NOW);

      const annas = fs.read(own(ANNA));
      checkScrubbed(before, annas, BO, "Anna's week");
      assertEqual(json(annas?.presenceBySlot), json({ mon: { middag: [ANNA, CHILD] } }), "Anna keeps the child");
      assertEqual(json((annas?.eaterCounts as Doc).mon), json({ middag: 4 }), "Anna's count");
      const bos = fs.read(own(BO));
      checkScrubbed(before, bos, ANNA, "Bo's week");
      assertEqual(json(bos?.presenceBySlot), json({ mon: { middag: [BO] } }), "Bo is alone");
      assertEqual(json((bos?.eaterCounts as Doc).mon), json({ middag: 3 }), "Bo's count");
      assertEqual(json((fs.read(prefsOf(BO)) as Doc).usualWeeks), json(usual([], 3)), "Bo's usual weeks");
      assertEqual((fs.read(prefsOf(ANNA)) as Doc).usualWeeksEpoch, 3, "Anna's epoch");
      const since = STAMP.toMillis() + 60 * 60 * 1000;
      assertEqual(mayWriteOver(annas, since), mayWriteOver(before, since), "a handover decides as before");
    },
  },
  {
    name: "two who share another household keep each other",
    fn: async () => {
      const fs = family();
      fs.seed(`diner_profiles/${CHILD}`, { householdId: HID });
      fs.seed(`households/${HID}`, household([ANNA]));
      fs.seed(`households/${OTHER_HID}`, household([ANNA, BO]));
      const annas = json(fs.read(own(ANNA)));
      await handleHouseholdWritten(fs.db, HID, household([ANNA, BO]), household([ANNA]), NOW);
      assertEqual(json(fs.read(own(ANNA))), annas, "Anna's week as it was");
      assertEqual(
        json(fs.read(own(BO))?.presenceBySlot), json({ mon: { middag: [ANNA, BO] } }),
        "Bo loses only the household's child");
    },
  },
  {
    name: "someone who is back is left in every week, theirs included",
    fn: async () => {
      const fs = family();
      fs.seed(`diner_profiles/${CHILD}`, { householdId: HID });
      const before = snapshot(fs);
      await handleHouseholdWritten(fs.db, HID, household([ANNA, BO]), household([ANNA]), NOW);
      assertEqual(snapshot(fs), before, "nothing changed");
    },
  },
  {
    name: "a planted profile with the leaver's own id does not take them out of their own weeks",
    fn: async () => {
      const fs = family();
      fs.seed(`diner_profiles/${BO}`, { householdId: HID });
      fs.seed(`households/${HID}`, household([ANNA]));
      await handleHouseholdWritten(fs.db, HID, household([ANNA, BO]), household([ANNA]), NOW);
      assertEqual(json(fs.read(own(BO))?.presenceBySlot), json({ mon: { middag: [BO, CHILD] } }), "Bo is still there");
    },
  },
  {
    name: "a leave more than an hour old skips the own weeks only, and one out of time fails",
    fn: async () => {
      const left = () => {
        const fs = family();
        fs.seed(`households/${HID}`, household([ANNA]));
        return fs;
      };
      const run = (fs: FakeFirestore, options: Parameters<typeof handleHouseholdWritten>[5]) =>
        handleHouseholdWritten(fs.db, HID, household([ANNA, BO]), household([ANNA]), NOW, options);

      const old = left();
      await run(old, { eventTime: new Date(Date.now() - CASCADE_MAX_EVENT_AGE_MS - 60_000).toISOString() });
      assertEqual(names(old.read(shared()), BO), false, "the household's week is scrubbed");
      assertEqual(names(old.read(own(ANNA)), BO), true, "the own week is not");

      const late = left();
      let clock = 0;
      const failure = await failureOf(run(late, {
        startedAtMs: 0,
        // The household's own weeks are done before the time is out.
        clock: () => (late.read(shared())?.revId === "old" ? clock : (clock = CASCADE_TIMEOUT_MS)),
      }));
      assertEqual(failure.includes("out of time"), true, failure);
      assertEqual(names(late.read(own(ANNA)), BO), true, "the own week waits for the next run");
    },
  },
];

runTests("BUT-2729 — own weeks when people are gone", cases);
