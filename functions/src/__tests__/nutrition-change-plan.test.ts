/**
 * What the admin view's nutrition proposals do to the nutrition files: which
 * apply, which conflict with main and which are refused, on the repo's real
 * files. An edit changes only its own row's cells, a verdict lands in the
 * review file under the row's signature, and the rebuilt files pass the
 * builder's own checks.
 *
 * Run with: npx ts-node src/__tests__/nutrition-change-plan.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import {
  cleanComment, NutritionInputs, planNutritionChanges, QueuedNutritionProposal, readReview, swedishDate,
} from "../admin/nutrition-change-plan";
import { parseCsv } from "../admin/nutrition-rules";
import { REFS_PATH, REVIEW_DATA_PATH, REVIEW_PATH, rowKey, rowSig, reviewViolations, USES_PATH } from "../admin/nutrition-review-data";
import { FOODS_PATH, INGREDIENTS_CSV_PATH, NUTRITION_CSV_PATH, TABLE_PATH } from "../admin/nutrition-table";
import { assertEqual, runTests, UnitCase } from "./_unit-runner";

const repo = (p: string) => fs.readFileSync(path.resolve(__dirname, "../../..", p), "utf-8");
const INPUTS: NutritionInputs = {
  nutritionCsv: repo(NUTRITION_CSV_PATH),
  ingredientsCsv: repo(INGREDIENTS_CSV_PATH),
  foodsJson: repo(FOODS_PATH),
  refsCsv: repo(REFS_PATH),
  reviewCsv: repo(REVIEW_PATH),
  usesCsv: repo(USES_PATH),
};
const ROWS = new Map(parseCsv(INPUTS.nutritionCsv).map((r) => [rowKey(r), r]));
const NOW = new Date("2026-12-16T12:00:00Z");

function assert(cond: boolean, msg: string): void {
  if (!cond) throw new Error(msg);
}

let seq = 0;
function q(key: string, action: unknown, extra: Partial<QueuedNutritionProposal> = {}): QueuedNutritionProposal {
  seq++;
  const row = ROWS.get(key);
  return {
    id: `p${seq}`, rowKey: key, sig: row ? rowSig(row) : "000000000000", action,
    comment: null, edit: null, status: "pending", createdAtMs: seq, ...extra,
  };
}

const edit = (key: string, over: Record<string, string>) => {
  const r = ROWS.get(key)!;
  return { foodId: r.lv_food_id, state: r.state, gPerDl: r.g_per_dl, units: r.units, ...over };
};

const changedLines = (a: string, b: string) => {
  const x = a.split("\n");
  return b.split("\n").filter((l, i) => l !== x[i]);
};

const cases: UnitCase[] = [
  {
    name: "Stämmer adds a review line under the row's signature and leaves the CSV and table as main has them",
    fn: () => {
      const p = q("baguette", "ok", { comment: "  kollat mot mvt " });
      const plan = planNutritionChanges(INPUTS, [p], NOW);
      assertEqual(plan.appliedIds.join(), p.id, "applied");
      const f = plan.files!;
      assertEqual(f.nutritionCsv, INPUTS.nutritionCsv, "csv untouched");
      assertEqual(f.tableJson, repo(TABLE_PATH), "table as committed");
      const e = readReview(f.reviewCsv).get("baguette")!;
      assertEqual(`${e.sig},${e.status},${e.comment},${e.at}`, `${rowSig(ROWS.get("baguette")!)},ok,kollat mot mvt,2026-12-16`, "line");
      const reviewedOk = (json: string) => Number(/"reviewedOk":(\d+),/.exec(json)![1]);
      assert(!readReview(INPUTS.reviewCsv).has("baguette"), "premise: baguette not yet reviewed on main");
      assertEqual(reviewedOk(f.reviewDataJson), reviewedOk(repo(REVIEW_DATA_PATH)) + 1, "summary counts it");
    },
  },
  {
    name: "an edit changes only its own cells, keeps a quoted food name byte for byte and is reviewed under its new signature",
    fn: () => {
      const p = q("baguette", "edit", { edit: edit("baguette", { units: "st:250;skiva:30" }), comment: "egen mätning" });
      const plan = planNutritionChanges(INPUTS, [p], NOW);
      const f = plan.files!;
      const lines = changedLines(INPUTS.nutritionCsv, f.nutritionCsv);
      assertEqual(lines.join("|"), 'baguette,baguette,food,200,"Bröd vitt vete fibrer ca 2,5% typ baguette",-,,st:250;skiva:30,,,,v1,v1,', "one line");
      const after = new Map(parseCsv(f.nutritionCsv).map((r) => [rowKey(r), r]));
      const e = readReview(f.reviewCsv).get("baguette")!;
      assertEqual(e.sig, rowSig(after.get("baguette")!), "new signature");
      assert(e.sig !== rowSig(ROWS.get("baguette")!), "signature moved");
      assertEqual(reviewViolations([...after.values()], [...readReview(f.reviewCsv).values()]).length, 0, "builder accepts");
      const o = plan.outcomes.get(p.id)!;
      assertEqual(o.kind === "apply" ? o.diffs.map((d) => `${d.column}:${d.old}>${d.new}`).join() : "", "units:st:250;skiva:25>st:250;skiva:30", "diffs");
    },
  },
  {
    name: "a new food brings its own name from the food list, quoted when it holds a comma",
    fn: () => {
      const p = q("beer", "edit", { edit: edit("beer", { foodId: "150" }) });
      const f = planNutritionChanges(INPUTS, [p], NOW).files!;
      assertEqual(changedLines(INPUTS.nutritionCsv, f.nutritionCsv).join("|"), 'beer,öl,food,150,"Mellanmjölk fett 1,5% berikad",-,100,,,,,v1,v1,', "line");
    },
  },
  {
    name: "a row keyed by name (no id) can be edited",
    fn: () => {
      const p = q("namn-apelsinsaft", "edit", { edit: edit("namn-apelsinsaft", { gPerDl: "104" }) });
      const plan = planNutritionChanges(INPUTS, [p], NOW);
      assertEqual(plan.appliedIds.join(), p.id, "applied");
      assert(readReview(plan.files!.reviewCsv).has("namn-apelsinsaft"), "reviewed");
    },
  },
  {
    name: "a signature that is not main's is a conflict and writes nothing",
    fn: () => {
      const p = q("baguette", "ok", { sig: "abcdefabcdef" });
      const plan = planNutritionChanges(INPUTS, [p], NOW);
      const o = plan.outcomes.get(p.id)!;
      assertEqual(o.kind, "conflict", "kind");
      assertEqual(o.kind === "conflict" ? o.currentSig : "", rowSig(ROWS.get("baguette")!), "current");
      assertEqual(plan.files, null, "no files");
    },
  },
  {
    name: "Fel needs a comment, and the comment is one line with a formula prefix defused",
    fn: () => {
      const bare = q("beer", "fel");
      const said = q("milk-semi-skimmed", "fel", { comment: "=HYPERLINK(\"x\")\nnästa rad" });
      const plan = planNutritionChanges(INPUTS, [bare, said], NOW);
      const b = plan.outcomes.get(bare.id)!;
      assertEqual(b.kind === "rejected" ? b.reason : b.kind, "missing-comment", "bare");
      assertEqual(readReview(plan.files!.reviewCsv).get("milk-semi-skimmed")!.comment, "'=HYPERLINK(\"x\") nästa rad", "cleaned");
      assertEqual(cleanComment("-1 dl"), "'-1 dl", "minus");
      assertEqual(cleanComment("@x"), "'@x", "at");
    },
  },
  {
    name: "each edit field is checked again, whatever the client sent",
    fn: () => {
      const bad: Array<[Record<string, unknown>, string]> = [
        [{ ...edit("beer", {}), extra: "x" }, "wrong-type"],
        [{ ...edit("beer", {}), gPerDl: 100 }, "wrong-type"],
        [edit("beer", { foodId: "99999" }), "bad-food"],
        [edit("beer", { foodId: "1e3" }), "bad-food"],
        [edit("beer", { state: "rå" }), "bad-state"],
        [edit("beer", { gPerDl: "200" }), "bad-g-per-dl"],
        [edit("beer", { gPerDl: "100.0.0" }), "bad-g-per-dl"],
        [edit("beer", { units: "st:0" }), "bad-units"],
        [edit("beer", { units: "st:5;st:6" }), "bad-units"],
        [edit("beer", { units: "a,b:5" }), "bad-units"],
        [edit("beer", { units: "=cmd:5" }), "bad-units"],
        [edit("beer", { units: "st:5;@x:6" }), "bad-units"],
        [edit("beer", { foodId: "0150" }), "bad-food"],
        [edit("beer", { gPerDl: " 101" }), "wrong-type"],
        [edit("beer", { gPerDl: "101\n" }), "wrong-type"],
        [edit("beer", { units: "st:5\n" }), "wrong-type"],
        [edit("beer", { units: "st:5\n;skiva:6" }), "wrong-type"],
        [edit("beer", { state: "-\t" }), "wrong-type"],
      ];
      const ps = bad.map(([e]) => q("beer", "edit", { edit: e }));
      // One proposal per row is decided, so give each its own fresh queue.
      ps.forEach((p, i) => {
        const o = planNutritionChanges(INPUTS, [p], NOW).outcomes.get(p.id)!;
        assertEqual(o.kind === "rejected" ? o.reason : o.kind, bad[i][1], `case ${i}`);
      });
    },
  },
  {
    name: "a refused edit leaves the other proposals in the same run applying",
    fn: () => {
      const bad = q("beer", "edit", { edit: edit("beer", { gPerDl: "101\n" }) });
      const good = q("baguette", "ok");
      const plan = planNutritionChanges(INPUTS, [bad, good], NOW);
      assertEqual(plan.appliedIds.join(), good.id, "good applies");
      assertEqual(plan.files!.nutritionCsv, INPUTS.nutritionCsv, "csv untouched");
    },
  },
  {
    name: "a stale signature on a real edit is a conflict, but an edit or a verdict already on main is no change",
    fn: () => {
      const stale = "abcdefabcdef";
      const change = q("beer", "edit", { sig: stale, edit: edit("beer", { gPerDl: "101" }) });
      const a = planNutritionChanges(INPUTS, [change], NOW);
      const o = a.outcomes.get(change.id)!;
      assertEqual(o.kind, "conflict", "real edit");
      assertEqual(a.files, null, "nothing written");
      const same = q("beer", "edit", { sig: stale, edit: edit("beer", {}) });
      const b = planNutritionChanges(INPUTS, [same], NOW).outcomes.get(same.id)!;
      const reviewed = planNutritionChanges(INPUTS, [q("beer", "ok")], NOW).files!.reviewCsv;
      const again = q("beer", "ok", { sig: stale });
      const c = planNutritionChanges({ ...INPUTS, reviewCsv: reviewed }, [again], NOW).outcomes.get(again.id)!;
      assertEqual([b, c].map((x) => (x.kind === "rejected" ? x.reason : x.kind)).join(), "no-change,no-change", "already there");
    },
  },
  {
    name: "an edit on a row that is not a food, an unknown row, an unknown action and a long comment are refused",
    fn: () => {
      const neg = q("baking-soda", "edit", { edit: { foodId: "1", state: "-", gPerDl: "", units: "" } });
      const unknown = q("finns-inte", "ok");
      const action = q("beer", "delete");
      const long = q("milk-semi-skimmed", "ok", { comment: "x".repeat(501) });
      const plan = planNutritionChanges(INPUTS, [neg, unknown, action, long], NOW);
      const reasons = [neg, unknown, action, long].map((p) => {
        const o = plan.outcomes.get(p.id)!;
        return o.kind === "rejected" ? o.reason : o.kind;
      });
      assertEqual(reasons.join(), "not-food,unknown-row,unknown-action,comment-too-long", "reasons");
      assertEqual(plan.files, null, "nothing applied");
    },
  },
  {
    name: "the latest proposal for a row wins and the earlier one is superseded",
    fn: () => {
      const first = q("beer", "fel", { comment: "fel vikt" });
      const second = q("beer", "ok");
      const plan = planNutritionChanges(INPUTS, [second, first], NOW);
      const o = plan.outcomes.get(first.id)!;
      assertEqual(o.kind === "rejected" ? o.reason : o.kind, "superseded", "first");
      assertEqual(readReview(plan.files!.reviewCsv).get("beer")!.status, "ok", "second wins");
    },
  },
  {
    name: "an edit already on main and a verdict already in the file are no change, not a conflict",
    fn: () => {
      const same = q("beer", "edit", { edit: edit("beer", {}) });
      const once = planNutritionChanges(INPUTS, [q("beer", "ok")], NOW).files!;
      const again = q("beer", "ok");
      const inputs = { ...INPUTS, reviewCsv: once.reviewCsv };
      const a = planNutritionChanges(INPUTS, [same], NOW).outcomes.get(same.id)!;
      const b = planNutritionChanges(inputs, [again], NOW).outcomes.get(again.id)!;
      assertEqual([a, b].map((o) => (o.kind === "rejected" ? o.reason : o.kind)).join(), "no-change,no-change", "both");
    },
  },
  {
    name: "a review file with a short row is refused rather than read without it",
    fn: () => {
      let code = "";
      try {
        readReview("key,sig,status,comment,at\nbeer,abc\n");
      } catch (err) {
        code = (err as { code?: string }).code ?? "";
      }
      assertEqual(code, "review-row", "code");
    },
  },
  {
    name: "the review date is Sweden's calendar day",
    fn: () => {
      assertEqual(swedishDate(new Date("2026-12-16T23:30:00Z")), "2026-12-17", "after midnight in Stockholm");
      assertEqual(swedishDate(new Date("2026-06-30T21:59:00Z")), "2026-06-30", "summer time");
    },
  },
];

void runTests("nutrition-change-plan (admin-vy Näring)", cases);
