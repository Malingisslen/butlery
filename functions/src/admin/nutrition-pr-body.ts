/**
 * The text of the admin view's rolling nutrition PR. The repository is
 * public, so the body carries row names, cell values and Malin's review
 * comments, which the review file in the same commit holds anyway; never a
 * uid or an admin's name. Every value goes through the ingredient PR's
 * `neutralize` inside inline code, so none can form a mention, link, image,
 * HTML tag or table break.
 */

import { neutralize } from "./ingredient-pr-body";
import type { NutritionOutcome } from "./nutrition-change-plan";

export const NUTRITION_PR_TITLE = "Näringsgranskning från adminvyn";

// A GitHub PR body is capped at 65536 characters; the rest is in the diff.
const MAX_BODY_CHARS = 60000;

const code = (text: string) => (text === "" ? "*(tom)*" : "`" + neutralize(text) + "`");
const ACTION_LABEL = { ok: "Stämmer", fel: "Fel", edit: "Ändrad" } as const;

type Applied = Extract<NutritionOutcome, { kind: "apply" }>;

function appliedLines(o: Applied): string[] {
  const lines = [`- ${code(o.name)} (${code(o.rowKey)}): ${ACTION_LABEL[o.action]}`];
  for (const d of o.diffs) lines.push(`  - ${code(d.column)}: ${code(d.old)} → ${code(d.new)}`);
  if (o.comment) lines.push(`  - Kommentar: ${code(o.comment)}`);
  return lines;
}

function capped(items: string[][], budget: { left: number }, noun: string): string[] {
  const out: string[] = [];
  let shown = 0;
  for (const lines of items) {
    const size = lines.reduce((n, l) => n + l.length + 1, 0);
    if (size > budget.left) break;
    out.push(...lines);
    budget.left -= size;
    shown++;
  }
  if (shown < items.length) out.push(`- … och ${items.length - shown} ${noun} till, se diffen.`);
  return out;
}

export function buildNutritionPrBody(outcomes: readonly NutritionOutcome[]): string {
  const applied = outcomes.filter((o): o is Applied => o.kind === "apply");
  const conflicts = outcomes.filter((o): o is Extract<NutritionOutcome, { kind: "conflict" }> => o.kind === "conflict");
  const rejected = outcomes.filter((o): o is Extract<NutritionOutcome, { kind: "rejected" }> => o.kind === "rejected");
  const wrong = applied.filter((o) => o.action === "fel");
  const out: string[] = [
    "Malins granskning av näringslistan från adminvyns flik Näring: " +
      `${applied.length} rader med, ${conflicts.length} konflikter, ${rejected.length} nekade.`,
    "",
    "Commiten ändrar `docs/tagging/data/Butlery_Ingredients_NUTRITION.csv` (bara ändrade rader), " +
      "`docs/tagging/data/nutrition_malin_review.csv` och de två genererade filerna " +
      "`assets/data/naring_matchning.json` och `docs/tagging/data/naring_granskning.json`, " +
      "byggda av funktionen som `tools/nutrition_table_build.dart` bygger dem.",
    "",
  ];
  if (wrong.length) {
    out.push(`- [ ] Claude rättar de ${wrong.length} rader som är markerade **Fel** i en egen ändring.`, "");
  }
  const budget = { left: MAX_BODY_CHARS - out.join("\n").length - 2000 };
  if (applied.length) {
    out.push("## Rader", "", ...capped(applied.map(appliedLines), budget, "rader"), "");
  }
  if (conflicts.length) {
    const items = conflicts.map((o) => [`- ${code(o.rowKey)}: raden har ändrats sedan den granskades.`]);
    out.push("## Konflikter (inte med i ändringen)", "", ...capped(items, budget, "konflikter"), "");
  }
  if (rejected.length) {
    const items = rejected.map((o) => [`- ${o.rowKey ? code(o.rowKey) : "*(okänd rad)*"}: ${code(o.reason)}`]);
    out.push("## Nekade av servern (inte med i ändringen)", "", ...capped(items, budget, "nekade"), "");
  }
  return out.join("\n");
}
