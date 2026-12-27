/**
 * BUT-2729 — the rule for who eats and how many when people are gone
 * (`family/week-people-scrub.ts`), over the examples the app is to share
 * (`fixtures/week-departed-people.json`) and over random weeks.
 *
 * Run with: npm run test:week-people-scrub
 */

import * as fs from "fs";
import * as path from "path";
import { runTests, assertEqual, UnitCase } from "./_unit-runner";
import type { Firestore } from "firebase-admin/firestore";
import { planDepartedWeekScrub, scrubDepartedFromWeeks } from "../family/week-people-scrub";
import { planErasedWeekScrub } from "../account/cascade/household-weeks";

type Doc = Record<string, unknown>;
type BySlot<T> = Record<string, Record<string, T>>;

const PEOPLE_FIELDS = [
  "presenceBySlot", "awayBySlot", "usualEaters", "eaterCounts", "lunchboxes",
];

const { cases: examples } = JSON.parse(fs.readFileSync(
  path.resolve(__dirname, "fixtures/week-departed-people.json"), "utf8",
)) as { cases: { name: string; gone: string[]; week: Doc; after: Doc | null }[] };

const json = (v: unknown): string => JSON.stringify(v);

/** JSON with every map's keys sorted, so key order does not count. */
function canonical(v: unknown): string {
  return JSON.stringify(v, (_k, x) =>
    x !== null && typeof x === "object" && !Array.isArray(x)
      ? Object.fromEntries(Object.entries(x).sort(([a], [b]) => (a < b ? -1 : 1)))
      : x);
}

/** [week]'s people fields once [patch] is written. */
function applied(week: Doc, patch: object | null): Doc {
  const merged = { ...week, ...patch } as Doc;
  return Object.fromEntries(PEOPLE_FIELDS
    .filter((f) => f in merged).map((f) => [f, merged[f]]));
}

/** A small seeded generator, so a failure can be run again. */
function randomFrom(seed: number): () => number {
  let a = seed;
  return () => {
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

const PEOPLE = ["anna", "bo", "child", "teen", "gran"];
const DAYS = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"];

function randomWeek(random: () => number): Doc {
  const some = () => PEOPLE.filter(() => random() < 0.5);
  const slots = <T>(make: () => T): BySlot<T> => Object.fromEntries(
    DAYS.filter(() => random() < 0.6).map((day) => [day, Object.fromEntries(
      ["lunch", "middag"].filter(() => random() < 0.7).map((slot) => [slot, make()]))]));
  const boxes: Doc = {};
  for (const day of DAYS) {
    if (random() < 0.5) continue;
    boxes[random() < 0.5 ? day : `${day}_middag`] = {
      source: "leftovers",
      portions: 1 + Math.floor(random() * 5),
      takerIds: some(),
      ...(random() < 0.2 ? { mealBoxId: "box" } : {}),
      ...(random() < 0.2 ? { dinner: "asked" } : {}),
    };
  }
  return {
    presenceBySlot: slots(some),
    awayBySlot: slots(some),
    usualEaters: slots(some),
    eaterCounts: slots(() => 1 + Math.floor(random() * 8)),
    lunchboxes: boxes,
    revId: "old",
  };
}

const cases: UnitCase[] = [
  ...examples.map((example): UnitCase => ({
    name: `example: ${example.name}`,
    fn: () => {
      const gone = new Set(example.gone);
      const patch = planDepartedWeekScrub(example.week, gone, () => "new");
      if (example.after === null) {
        assertEqual(patch, null, "no patch");
        return;
      }
      if (patch === null) throw new Error("expected a patch");
      const after = applied(example.week, patch);
      assertEqual(canonical(after), canonical(example.after), "people fields");
      assertEqual(planDepartedWeekScrub(after, gone), null, "a second run writes nothing");
    },
  })),
  {
    name: "random weeks: only the gone disappear, and more than ticked stays more than ticked",
    fn: () => {
      for (let seed = 1; seed <= 500; seed++) {
        const random = randomFrom(seed);
        const week = randomWeek(random);
        const gone = new Set(PEOPLE.filter(() => random() < 0.4));
        const after = applied(week, planDepartedWeekScrub(week, gone));
        const kept = (ids: string[]) => ids.filter((id) => !gone.has(id));
        for (const field of ["presenceBySlot", "awayBySlot"]) {
          for (const [day, slots] of Object.entries(week[field] as BySlot<string[]>)) {
            for (const [slot, ids] of Object.entries(slots)) {
              const now = (after[field] as BySlot<string[]>)[day][slot];
              assertEqual(json(now), json(kept(ids)), `seed ${seed} ${field} ${day} ${slot}`);
              if (field !== "presenceBySlot") continue;
              const count = (week.eaterCounts as BySlot<number>)[day]?.[slot] ?? 0;
              const countNow = (after.eaterCounts as BySlot<number>)[day]?.[slot] ?? 0;
              assertEqual(countNow > now.length, count > ids.length, `seed ${seed} guests ${day} ${slot}`);
            }
          }
        }
        for (const [key, raw] of Object.entries(week.lunchboxes as Record<string, Doc>)) {
          const left = kept(raw.takerIds as string[]);
          const box = (after.lunchboxes as Record<string, Doc>)[key];
          if (box === undefined) {
            assertEqual(left.length === 0 && (raw.takerIds as string[]).length > 0, true, `seed ${seed} removed ${key}`);
            assertEqual("mealBoxId" in raw || "dinner" in raw, false, `seed ${seed} kept kinds ${key}`);
            continue;
          }
          assertEqual(json(box.takerIds), json(left), `seed ${seed} takers ${key}`);
          assertEqual((box.portions as number) >= 1, true, `seed ${seed} portions ${key}`);
        }
      }
    },
  },
  {
    name: "a stored count the app would ignore is left as it is",
    fn: () => {
      for (const count of [21, 0, 2.5, "4", null]) {
        const patch = planDepartedWeekScrub({
          presenceBySlot: { mon: { middag: ["anna", "child"] } },
          eaterCounts: { mon: { middag: count } },
        }, new Set(["child"]));
        assertEqual(patch !== null && !("eaterCounts" in patch), true, `count ${json(count)}`);
      }
    },
  },
  {
    name: "keepMarks: a child who cooks stays on the dish, and the change stamps stay",
    fn: () => {
      const week = {
        presenceBySlot: { mon: { middag: ["anna", "child"] } },
        entries: [{ id: "e1", cookId: "child", changedBy: "child" }],
        lastChangedBy: "child",
      };
      const gone = new Set(["child"]);
      const patch = planDepartedWeekScrub(week, gone, () => "new", { keepMarks: true });
      assertEqual(json(Object.keys(patch ?? {}).sort()), json(["baseRevId", "presenceBySlot", "revId"]), "keys");
      assertEqual(
        planDepartedWeekScrub({ entries: week.entries, lastChangedBy: "child" }, gone, () => "new", { keepMarks: true }),
        null, "a mark alone gives no patch");
    },
  },
  {
    name: "account deletion carries the count too",
    fn: () => {
      const patch = planErasedWeekScrub({
        presenceBySlot: { mon: { middag: ["anna", "bo"] } },
        eaterCounts: { mon: { middag: 4 } },
      }, "bo", () => "new");
      assertEqual(json(patch?.eaterCounts), json({ mon: { middag: 3 } }), "eaterCounts");
    },
  },
  {
    name: "nobody to take out reads no week",
    fn: async () => {
      // Any read of this one throws.
      const count = await scrubDepartedFromWeeks({} as Firestore, "hid", []);
      assertEqual(json(count), json({ scanned: 0, changed: 0 }), "count");
    },
  },
];

runTests("BUT-2729 — who eats and how many when people are gone", cases);
