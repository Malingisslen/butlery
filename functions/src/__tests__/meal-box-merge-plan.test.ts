/**
 * Hushållet del 4 (matlådorna): the pure half of
 * `mergeOwnMealBoxesIntoHousehold` (`family/meal-box-merge-plan.ts`), and a
 * source check that the callable's logs carry counts only.
 *
 * - A box is moved only inside the household rule's bounds; each bound that
 *   fails leaves it skipped. Take values the app would not count are dropped.
 * - Two boxes with one id: counts summed up to 99, the larger take per date,
 *   the household's name, recipe, place and date kept, the later `updatedAt`.
 * - More than 60 takes keep the 60 latest dates.
 * - Swaps move with the box; two boxes cooked with different swaps become one
 *   whose food cannot be told.
 * - `updatedAt` is carried over, never the time of the move.
 * - Every `logger` call in `merge-own-meal-boxes.ts` names only count keys
 *   (and the error code), never a uid, household id, dish name or recipe id.
 *
 * Run with: npx ts-node src/__tests__/meal-box-merge-plan.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import { Timestamp } from "firebase-admin/firestore";
import {
  MEAL_BOX_MAX_COUNT,
  MEAL_BOX_MAX_TAKES,
  boundTakes,
  mealBoxViewOf,
  planHouseholdBox,
} from "../family/meal-box-merge-plan";

let passed = 0;
let failed = 0;
function check(name: string, cond: boolean, detail = ""): void {
  if (cond) {
    passed++;
    console.log(`  PASS  ${name}`);
  } else {
    failed++;
    console.log(`  FAIL  ${name}${detail ? `\n        ${detail}` : ""}`);
  }
}

const json = (v: unknown) => JSON.stringify(v);
const T1 = Timestamp.fromMillis(1_700_000_000_000);
const T2 = Timestamp.fromMillis(1_700_000_500_000);
const STORED = Timestamp.fromMillis(1_699_000_000_000);

function box(over: Record<string, unknown> = {}): Record<string, unknown> {
  return {
    recipeId: "r1",
    recipeTitle: "Linssoppa",
    location: "freezer",
    storedOn: STORED,
    count: 3,
    takes: { "2026-12-21": 1 },
    updatedAt: T1,
    ...over,
  };
}

function scenario_bounds(): void {
  check("view: a box the app writes is accepted", mealBoxViewOf(box()) !== null);
  const bad: [string, Record<string, unknown>][] = [
    ["no title", box({ recipeTitle: undefined })],
    ["empty title", box({ recipeTitle: "" })],
    ["title over 200", box({ recipeTitle: "a".repeat(201) })],
    ["title not a string", box({ recipeTitle: 5 })],
    ["place outside fridge and freezer", box({ location: "pantry" })],
    ["no date", box({ storedOn: undefined })],
    ["date not a timestamp", box({ storedOn: "2026-12-01" })],
    ["count -1", box({ count: -1 })],
    ["count 100", box({ count: 100 })],
    ["count 1.5", box({ count: 1.5 })],
    ["recipe id over 128", box({ recipeId: "r".repeat(129) })],
    ["recipe id null", box({ recipeId: null })],
    ["takes not a map", box({ takes: ["2026-12-21"] })],
    ["61 takes", box({ takes: Object.fromEntries(
      Array.from({ length: 61 }, (_, i) => [`2026-10-${String(i).padStart(2, "0")}`, 1])) })],
  ];
  for (const [what, data] of bad) {
    check(`view: ${what} is skipped`, mealBoxViewOf(data) === null);
  }
  check("view: at the bounds (title 200, count 0 and 99, 60 takes) is accepted",
    mealBoxViewOf(box({ recipeTitle: "a".repeat(200), count: 0 })) !== null &&
    mealBoxViewOf(box({ count: MEAL_BOX_MAX_COUNT, takes: Object.fromEntries(
      Array.from({ length: 60 }, (_, i) => [`2026-10-${String(i).padStart(2, "0")}`, 1])) })) !== null);
  const recreated = mealBoxViewOf(box({ count: undefined, recipeId: undefined }));
  check("view: a box without count or recipe id (a take recreated it) is accepted",
    recreated !== null && recreated.count === null && recreated.recipeId === null);
  const odd = mealBoxViewOf(box({ takes: { a: 2, b: 0, c: -1, d: 1.5, e: "2" } }));
  check("view: take values the app does not count are dropped",
    json(odd?.takes) === json({ a: 2 }), json(odd?.takes));
}

function scenario_move(): void {
  const own = mealBoxViewOf(box())!;
  const plan = planHouseholdBox(own, null);
  check("move: a box with no household twin keeps every field and its updatedAt",
    json(plan.fields) === json({
      recipeTitle: "Linssoppa", location: "freezer", storedOn: STORED,
      takes: { "2026-12-21": 1 }, updatedAt: T1, recipeId: "r1", count: 3,
    }) && plan.droppedTakes === 0,
    json(plan.fields));
  const bare = planHouseholdBox(mealBoxViewOf(box({ count: undefined, recipeId: undefined }))!, null);
  check("move: no count and no recipe id stay absent",
    !("count" in bare.fields) && !("recipeId" in bare.fields));
  const unstamped = planHouseholdBox(mealBoxViewOf(box({ updatedAt: undefined }))!, null);
  check("move: a box without updatedAt gets its stored date, not the time of the move",
    unstamped.fields.updatedAt === STORED);
}

function scenario_join(): void {
  const own = mealBoxViewOf(box({ count: 60, takes: { "2026-12-21": 1, "2026-12-22": 3 }, updatedAt: T2 }))!;
  const there = mealBoxViewOf(box({
    recipeTitle: "Hushållets namn", location: "fridge", recipeId: "r9",
    count: 50, takes: { "2026-12-21": 2, "2026-12-23": 1 }, updatedAt: T1,
  }))!;
  const plan = planHouseholdBox(own, there);
  check("join: counts summed up to 99",
    plan.fields.count === MEAL_BOX_MAX_COUNT, String(plan.fields.count));
  check("join: the larger take per date, both sides' dates kept",
    json(plan.fields.takes) === json({ "2026-12-21": 2, "2026-12-23": 1, "2026-12-22": 3 }),
    json(plan.fields.takes));
  check("join: the household's name, place, recipe and date stay",
    plan.fields.recipeTitle === "Hushållets namn" && plan.fields.location === "fridge" &&
      plan.fields.recipeId === "r9" && plan.fields.storedOn === STORED);
  check("join: the later updatedAt of the two", plan.fields.updatedAt === T2);
  const small = planHouseholdBox(mealBoxViewOf(box({ count: 2 }))!, mealBoxViewOf(box({ count: 3 }))!);
  check("join: 2 + 3 = 5", small.fields.count === 5);
  const oneCount = planHouseholdBox(mealBoxViewOf(box({ count: 2 }))!,
    mealBoxViewOf(box({ count: undefined }))!);
  check("join: a missing count reads as 0", oneCount.fields.count === 2);
  const noCount = planHouseholdBox(mealBoxViewOf(box({ count: undefined }))!,
    mealBoxViewOf(box({ count: undefined }))!);
  check("join: two missing counts stay missing", !("count" in noCount.fields));
  const sameTwice = planHouseholdBox(own, mealBoxViewOf(box({ ...box(), count: 0, takes: {} }))!);
  check("join: joining onto an empty twin gives the own box's numbers",
    sameTwice.fields.count === 60 &&
      json(sameTwice.fields.takes) === json({ "2026-12-21": 1, "2026-12-22": 3 }));
}

function scenario_swaps(): void {
  const a = { ingredientIndex: 0, lineHash: "0123456789abcdef", chosen: "2 dl havregrädde" };
  const b = { ingredientIndex: 3, lineHash: "fedcba9876543210", chosen: "margarin" };
  // The same row with its keys stored in another order.
  const bTurned = { chosen: b.chosen, lineHash: b.lineHash, ingredientIndex: b.ingredientIndex };
  const unreadable = json([{ unreadable: true }]);
  const view = (swaps?: unknown) => mealBoxViewOf(box(swaps === undefined ? {} : { swaps }))!;
  const swapsOf = (own: unknown, there?: unknown) =>
    planHouseholdBox(view(own), view(there)).fields.swaps;

  for (const [what, swaps] of [
    ["a map", { 0: a }], ["a string", "x"], ["a null row", [a, null]], ["a string row", ["x"]],
    ["a list row", [[a]]], ["13 rows", Array(13).fill(a)],
  ] as [string, unknown][]) {
    check(`swaps: ${what} is skipped`, mealBoxViewOf(box({ swaps })) === null);
  }
  check("swaps: 12 rows are accepted", view(Array(12).fill(a)).swaps.length === 12);
  check("swaps: a box without them, or with null, reads as none",
    json(view().swaps) === "[]" && json(mealBoxViewOf(box({ swaps: null }))?.swaps) === "[]");

  const moved = planHouseholdBox(view([a, b]), null).fields;
  check("swaps: carried as stored when the household has no such box",
    json(moved.swaps) === json([a, b]), json(moved.swaps));
  check("swaps: the unreadable marker is carried too",
    json(planHouseholdBox(view([{ unreadable: true }]), null).fields.swaps) === unreadable);
  check("swaps: a box without them gets no key, moved or joined",
    !("swaps" in planHouseholdBox(view(), null).fields) &&
      !("swaps" in planHouseholdBox(view([]), null).fields) &&
      !("swaps" in planHouseholdBox(view(), view([])).fields));
  check("swaps: the same rows in another row and key order stay as they are",
    json(swapsOf([a, b], [bTurned, a])) === json([a, b]), json(swapsOf([a, b], [bTurned, a])));
  for (const [what, own, there] of [
    ["another replacement", [a], [{ ...a, chosen: "2 dl sojagrädde" }]],
    ["another row", [a], [{ ...a, ingredientIndex: 1 }]],
    ["one row more", [a], [a, b]],
    ["the same row twice", [a], [a, a]],
    ["only the own box", [a], undefined],
    ["only the household's box", undefined, [a]],
    ["the marker on one side", [{ unreadable: true }], [a]],
  ] as [string, unknown, unknown][]) {
    check(`swaps: ${what} makes the joined box's food unknown`,
      json(swapsOf(own, there)) === unreadable, json(swapsOf(own, there)));
  }
}

function scenario_takesBound(): void {
  const many = Object.fromEntries(
    Array.from({ length: 70 }, (_, i) => {
      const d = new Date(Date.UTC(2026, 9, 1) + i * 86_400_000).toISOString().slice(0, 10);
      return [d, 1];
    }));
  const { takes, dropped } = boundTakes(many);
  const keys = Object.keys(takes).sort();
  check("takes: above 60, the 60 latest dates stay and the 10 oldest go",
    keys.length === MEAL_BOX_MAX_TAKES && dropped === 10 && keys[0] === "2026-10-11" &&
      keys[keys.length - 1] === "2026-12-09", `${keys[0]}..${keys[keys.length - 1]} dropped ${dropped}`);
  const half = Object.fromEntries(Object.entries(many).slice(0, 40));
  const rest = Object.fromEntries(Object.entries(many).slice(30));
  const plan = planHouseholdBox(mealBoxViewOf(box({ takes: half }))!,
    mealBoxViewOf(box({ takes: rest }))!);
  check("takes: a join whose union passes 60 is bounded and reports what it dropped",
    Object.keys(plan.fields.takes).length === MEAL_BOX_MAX_TAKES && plan.droppedTakes === 10);
}

/** The text of each `logger.<level>(…)` call, parentheses balanced. */
function loggerCalls(src: string): string[] {
  const calls: string[] = [];
  const re = /logger\.(info|warn|error|debug|log)\(/g;
  let m: RegExpExecArray | null;
  while ((m = re.exec(src)) !== null) {
    let depth = 1;
    let i = m.index + m[0].length;
    while (i < src.length && depth > 0) {
      if (src[i] === "(") depth++;
      else if (src[i] === ")") depth--;
      i++;
    }
    calls.push(src.slice(m.index, i));
  }
  return calls;
}

function scenario_logsCarryCountsOnly(): void {
  const file = path.resolve(__dirname, "../family/merge-own-meal-boxes.ts");
  const src = fs.readFileSync(file, "utf8")
    .replace(/\/\*[\s\S]*?\*\//g, "").replace(/\/\/[^\n]*/g, "");
  const calls = loggerCalls(src);
  check("logs: the callable logs (a done line and a failed-box line)", calls.length === 2,
    String(calls.length));
  const allowed = new Set(["moved", "merged", "remaining", "skipped", "droppedTakes", "errCode"]);
  const forbidden = /uid|household|recipeTitle|recipeId|title|caller|\.id\b|path|ref\b/i;
  for (const call of calls) {
    const body = call.slice(call.indexOf(",") + 1);
    const keys = [...body.matchAll(/([A-Za-z_]+)\s*:/g)].map((k) => k[1]);
    const shorthand = [...body.matchAll(/[{,]\s*([A-Za-z_]+)\s*(?=[,}])/g)].map((k) => k[1]);
    const named = [...keys, ...shorthand];
    check(`logs: ${call.slice(0, 30)}… names only count keys`,
      named.length > 0 && named.every((k) => allowed.has(k)), json(named));
    check(`logs: ${call.slice(0, 30)}… mentions no uid, household, dish or recipe`,
      !forbidden.test(body.replace(/errCode: \(err as \{ code\?: unknown \} \| null\)\?\.code \?\? "unknown"/, "")),
      body);
  }
}

function main(): void {
  console.log("Hushållet del 4: meal box merge plan\n");
  scenario_bounds();
  scenario_move();
  scenario_join();
  scenario_swaps();
  scenario_takesBound();
  scenario_logsCarryCountsOnly();
  console.log(`\n${passed}/${passed + failed} passed`);
  if (failed > 0) process.exit(1);
}

main();
