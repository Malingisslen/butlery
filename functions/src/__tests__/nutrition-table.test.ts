/**
 * The TypeScript copy of the nutrition table builder must give the bytes
 * the Dart builder committed, on the repo's real files, and answer the shared
 * rule and signature fixtures as Dart does. The function that applies
 * Malin's nutrition review rebuilds both files with this copy; a drift would
 * put a table in her pull request that the app's own build disagrees with.
 *
 * Run with: npx ts-node src/__tests__/nutrition-table.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import {
  checkRow, defaultAmount, DartDouble, DartJson, encodeDartJson, gPerDl, lookupKey,
  parseCsv, units,
} from "../admin/nutrition-rules";
import {
  buildReviewData, legacyRowSig, REFS_PATH, REVIEW_DATA_PATH, REVIEW_PATH, reviewViolations, roundHalfAway, USES_PATH,
  rowKey, rowSig,
} from "../admin/nutrition-review-data";
import {
  buildNutritionTable, encodeTable, FOODS_PATH, INGREDIENTS_CSV_PATH, NUTRITION_CSV_PATH, TABLE_PATH,
} from "../admin/nutrition-table";
import { assertEqual, runTests, UnitCase } from "./_unit-runner";

const repo = (p: string) => fs.readFileSync(path.resolve(__dirname, "../../..", p), "utf-8");
const fixture = (name: string) => JSON.parse(repo(`test/fixtures/nutrition/${name}`));

function assert(cond: boolean, msg: string): void {
  if (!cond) throw new Error(msg);
}

function firstDiff(a: string, b: string): string {
  let i = 0;
  while (i < a.length && a[i] === b[i]) i++;
  return `first difference at ${i}: ${JSON.stringify(a.slice(i, i + 80))} vs ${JSON.stringify(b.slice(i, i + 80))}`;
}

const cases: UnitCase[] = [
  {
    name: "naring_matchning.json: same bytes as the Dart build",
    fn: () => {
      const result = buildNutritionTable(repo(NUTRITION_CSV_PATH), repo(INGREDIENTS_CSV_PATH), repo(FOODS_PATH));
      assertEqual(result.errors.length, 0, `errors: ${result.errors.slice(0, 3).join("; ")}`);
      const built = encodeTable(result.json);
      const committed = repo(TABLE_PATH);
      assert(built === committed, firstDiff(built, committed));
    },
  },
  {
    name: "naring_granskning.json: same bytes as the Dart build",
    fn: () => {
      const built = buildReviewData(
        repo(NUTRITION_CSV_PATH), repo(INGREDIENTS_CSV_PATH), repo(REFS_PATH), repo(REVIEW_PATH), repo(USES_PATH)
      );
      const committed = repo(REVIEW_DATA_PATH);
      assert(built === committed, firstDiff(built, committed));
    },
  },
  {
    name: "the review file agrees with the table",
    fn: () => {
      const v = reviewViolations(parseCsv(repo(NUTRITION_CSV_PATH)), parseCsv(repo(REVIEW_PATH)));
      assertEqual(v.length, 0, `violations: ${v.slice(0, 3).join("; ")}`);
    },
  },
  {
    name: "row rules: the shared fixture",
    fn: () => {
      const f = fixture("row_rules_cases.json");
      const enc = (v: DartJson | null) => (v === null ? null : encodeDartJson(v));
      for (const [input, want] of f.gPerDl) {
        assertEqual(enc(gPerDl(input)), want, `gPerDl ${JSON.stringify(input)}`);
      }
      for (const [input, want] of f.units) {
        assertEqual(enc(units(input) as Map<string, DartJson> | null), want, `units ${JSON.stringify(input)}`);
      }
      for (const [input, want] of f.defaultAmount) {
        const got = defaultAmount(input);
        const m = got === null ? null : new Map<string, DartJson>([["amount", got.amount], ["unit", got.unit]]);
        assertEqual(enc(m), want, `defaultAmount ${JSON.stringify(input)}`);
      }
      for (const c of f.rows) {
        assertEqual(JSON.stringify(checkRow(c.row)), JSON.stringify(c.issues), `row ${JSON.stringify(c.row)}`);
      }
    },
  },
  {
    name: "row signatures: the shared fixture",
    fn: () => {
      for (const c of fixture("row_sig_cases.json").cases) {
        assertEqual(rowKey(c.row), c.key, "key");
        assertEqual(rowSig(c.row), c.sig, `sig ${JSON.stringify(c.row)}`);
        assertEqual(legacyRowSig(c.row), c.legacySig, `legacy sig ${JSON.stringify(c.row)}`);
      }
    },
  },
  {
    name: "Dart number and JSON printing",
    fn: () => {
      assertEqual(encodeDartJson(new DartDouble(140)), "140.0", "integral double");
      assertEqual(encodeDartJson(new DartDouble(97.5)), "97.5", "fraction");
      assertEqual(encodeDartJson(140), "140", "int");
      assertEqual(encodeDartJson(new Map<string, DartJson>([["10", 1], ["a", []]])), '{"10":1,"a":[]}', "map order kept");
      assertEqual(encodeDartJson([new Map<string, DartJson>()], "  "), "[\n  {}\n]", "indent");
      assertEqual(roundHalfAway(-2.5), -3, "negative half away from zero");
      assertEqual(roundHalfAway(2.5), 3, "positive half");
    },
  },
  {
    name: "CSV: read as the Dart builder reads it (shared fixture)",
    fn: () => {
      for (const c of fixture("csv_cases.json").cases) {
        assertEqual(JSON.stringify(parseCsv(c.text)), JSON.stringify(c.rows), JSON.stringify(c.text));
      }
    },
  },
  {
    name: "lookupKey folds accents and decomposed letters like Dart",
    fn: () => {
      assertEqual(lookupKey("Crème  Fraiche,"), "creme fraiche", "accents and punctuation");
      assertEqual(lookupKey("Räka"), "räka", "decomposed ä");
      assertEqual(lookupKey("Smör 3%"), "smör 3%", "percent kept");
    },
  },
];

runTests("Nutrition table: TypeScript copy of the Dart builder", cases);
