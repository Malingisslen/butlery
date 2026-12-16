/**
 * TypeScript copy of `tools/nutrition_review_data.dart`: row keys and
 * signatures, Malin's review file and the bytes of
 * `docs/tagging/data/naring_granskning.json`. The function that applies her
 * nutrition review rebuilds the file with it; `nutrition-table.test.ts`
 * requires the committed bytes and the shared signature fixture.
 */

import { createHash } from "crypto";
import { byCodeUnit, DartJson, encodeDartJson, parseCsv } from "./nutrition-rules";

export const REVIEW_PATH = "docs/tagging/data/nutrition_malin_review.csv";
export const REVIEW_HEADER = "key,sig,status,comment,at";
export const REFS_PATH = "docs/tagging/data/nutrition_weight_refs.csv";
export const REVIEW_DATA_PATH = "docs/tagging/data/naring_granskning.json";
/** Corpus recipes per row (`key,uses`); a row it does not name has 0. */
export const USES_PATH = "docs/tagging/data/nutrition_row_uses.csv";

/** Livsmedelsverket's weights have no open licence and are never in the repo. */
export const PUBLIC_REF_SOURCES = ["mvt", "usda"];
export const FLAG_LIMIT = 0.15;
export const SIG_COLUMNS = [
  "ingredient_id", "name", "extra_names", "kind", "lv_food_id", "state", "g_per_dl", "units",
  "default_amount", "to_taste",
];

type Row = Record<string, string>;

export function rowKey(r: Row): string {
  const id = r.ingredient_id ?? "";
  return id !== "" ? id : `namn-${r.name}`;
}

const sha12 = (text: string) => createHash("sha256").update(text, "utf8").digest("hex").slice(0, 12);

export const rowSig = (r: Row): string => sha12(JSON.stringify(SIG_COLUMNS.map((c) => r[c] ?? "")));

/** The private review page's signature (food, state, weights, kind). */
export const legacyRowSig = (r: Row): string =>
  sha12([r.lv_food_id, r.state, r.g_per_dl, r.units, r.kind].map((v) => (v === undefined ? "null" : v)).join("|"));

export function csvCell(v: string): string {
  return /[",\r\n]/.test(v) || v !== v.trim() ? `"${v.split('"').join('""')}"` : v;
}

export function reviewViolations(rows: Row[], review: Row[]): string[] {
  const byKey = new Map(rows.map((r) => [rowKey(r), r]));
  const out: string[] = [];
  const seen = new Set<string>();
  for (const e of review) {
    const key = e.key ?? "";
    const row = byKey.get(key);
    const status = e.status ?? "";
    if (seen.has(key)) out.push(`${key}: granskad två gånger`);
    seen.add(key);
    if (row === undefined) out.push(`${key}: granskning för rad som inte finns`);
    else if (status === "ok" && e.sig !== rowSig(row)) out.push(`${key}: ändrad efter granskningen`);
    if (status !== "ok" && status !== "fel") out.push(`${key}: status "${status}" är ogiltig`);
    if (status === "fel" && (e.comment ?? "").trim() === "") out.push(`${key}: "fel" utan kommentar`);
    if (/[\x00-\x1f\x7f]/.test(e.comment ?? "")) out.push(`${key}: kommentaren har styrtecken`);
    if (!/^\d{4}-\d{2}-\d{2}$/.test(e.at ?? "")) out.push(`${key}: datum saknas`);
  }
  return out;
}

/** Dart's `round()`, as tools/nutrition_review_data.dart writes it out. */
export const roundHalfAway = (x: number): number => (x < 0 ? -Math.floor(-x + 0.5) : Math.floor(x + 0.5));

function ourWeights(r: Row): [string, string][] {
  const out: [string, string][] = [];
  if ((r.g_per_dl ?? "").trim() !== "") out.push(["dl", r.g_per_dl.trim()]);
  for (const part of (r.units ?? "").split(";")) {
    const kv = part.split(":");
    if (kv.length === 2) out.push([kv[0].trim(), kv[1].trim()]);
  }
  return out;
}

function grams(text: string): number {
  const g = parseFloat(text);
  if (!/^\d+(\.\d+)?$/.test(text) || g <= 0) throw new Error(`vikten "${text}" är inte ett positivt tal`);
  return g;
}

function compareUnit(unit: string, ours: string, src: string, refs: Row[]): Map<string, DartJson> {
  const o = grams(ours);
  let best = refs[0];
  for (const r of refs.slice(1)) {
    if (Math.abs(grams(r.grams) - o) < Math.abs(grams(best.grams) - o)) best = r;
  }
  const g = grams(best.grams);
  const dev = (o - g) / g;
  return new Map<string, DartJson>([
    ["unit", unit], ["src", src], ["ours", ours], ["g", best.grams], ["name", best.source_name],
    ["variant", best.variant ?? ""], ["approx", best.approx === "1"], ["all", refs.map((r) => r.grams)],
    ["dev", roundHalfAway(dev * 100)], ["flag", Math.abs(dev) > FLAG_LIMIT],
  ]);
}

function rowVerdict(cmp: Map<string, DartJson>[]): string {
  const byUnit = new Map<DartJson, Map<string, DartJson>[]>();
  for (const c of cmp) {
    const u = c.get("unit")!;
    if (!byUnit.has(u)) byUnit.set(u, []);
    byUnit.get(u)!.push(c);
  }
  for (const list of byUnit.values()) {
    const allOff = list.every((c) => c.get("flag") === true);
    const signs = new Set(list.map((c) => (c.get("dev") as number) > 0));
    if (allOff && signs.size === 1) return "flag";
  }
  return cmp.some((c) => c.get("flag") === true) ? "mixed" : "ok";
}

function byGroupNameKey(a: Map<string, DartJson>, b: Map<string, DartJson>): number {
  for (const k of ["group", "name", "id"]) {
    const c = byCodeUnit(a.get(k) as string, b.get(k) as string);
    if (c !== 0) return c;
  }
  return 0;
}

const NOT_COMPARABLE = new Set(["paket", "burk", "påse", "tub", "kruka"]);

export function buildReviewData(
  nutritionCsv: string, ingredientsCsv: string, refsCsv: string, reviewCsv: string, usesCsv: string,
): string {
  const uses = new Map(parseCsv(usesCsv).map((u): [string, number] => {
    if (!/^\d+$/.test(u.uses)) throw new Error(`uses for "${u.key}" is not a whole number`);
    return [u.key, Number(u.uses)];
  }));
  const rows = parseCsv(nutritionCsv);
  const groups = new Map<string, Row>();
  for (const r of parseCsv(ingredientsCsv)) groups.set(r.id.trim(), r);
  const refs = new Map<string, Row[]>();
  for (const r of parseCsv(refsCsv)) {
    if (!PUBLIC_REF_SOURCES.includes(r.source)) continue;
    const k = `${r.ingredient_id}|${r.source}|${r.unit}`;
    if (!refs.has(k)) refs.set(k, []);
    refs.get(k)!.push(r);
  }
  const review = new Map(parseCsv(reviewCsv).map((e) => [e.key, e]));

  let flagged = 0, mixed = 0, compared = 0, uncompared = 0, ok = 0, fel = 0, changed = 0;
  const out: Map<string, DartJson>[] = [];
  const keys = new Set<string>();
  for (const r of rows) {
    const key = rowKey(r);
    if (keys.has(key)) throw new Error(`raden "${key}" finns två gånger`);
    keys.add(key);
    const sig = rowSig(r);
    const cmp: Map<string, DartJson>[] = [];
    const weights = ourWeights(r);
    for (const [unit, ours] of weights) {
      for (const src of PUBLIC_REF_SOURCES) {
        const list = refs.get(`${key}|${src}|${unit}`);
        if (list !== undefined) cmp.push(compareUnit(unit, ours, src, list));
      }
    }
    const verdict = rowVerdict(cmp);
    const isUncompared = cmp.length === 0 && weights.some(([u]) => !NOT_COMPARABLE.has(u));
    if (verdict === "flag") flagged++;
    if (verdict === "mixed") mixed++;
    if (cmp.length > 0) compared++;
    if (isUncompared) uncompared++;
    const e = review.get(key);
    const current = e !== undefined && e.sig === sig;
    if (e !== undefined && !current) changed++;
    if (current && e!.status === "ok") ok++;
    if (current && e!.status === "fel") fel++;
    const id = r.ingredient_id ?? "";
    out.push(new Map<string, DartJson>([
      ["id", key], ["sig", sig], ["onlyNutrition", id === ""], ["name", r.name],
      ["group", (groups.get(id)?.group ?? "").trim()], ["kind", r.kind], ["foodId", r.lv_food_id],
      ["food", r.lv_food_name], ["state", r.state], ["gPerDl", r.g_per_dl], ["units", r.units],
      ["def", r.default_amount], ["taste", r.to_taste], ["extra", r.extra_names], ["ws", r.weight_source],
      ["check", r.check], ["note", r.note], ["cmp", cmp], ["verdict", verdict], ["uncompared", isUncompared],
      ["review", e === undefined ? null : new Map<string, DartJson>([
        ["status", e.status], ["comment", e.comment], ["at", e.at], ["current", current],
      ])],
      ["uses", uses.get(key) ?? 0],
    ]));
  }
  out.sort(byGroupNameKey);
  const known = new Set(rows.map(rowKey));
  const missing: Map<string, DartJson>[] = [];
  for (const ing of groups.values()) {
    const id = ing.id.trim();
    if (id !== "" && !known.has(id)) {
      missing.push(new Map<string, DartJson>([["id", id], ["name", ing.swedish.trim()], ["group", ing.group.trim()]]));
    }
  }
  missing.sort(byGroupNameKey);
  const summary = new Map<string, DartJson>([
    ["rows", out.length], ["flagged", flagged], ["sourcesDisagree", mixed], ["compared", compared],
    ["uncompared", uncompared], ["reviewedOk", ok], ["reviewedWrong", fel], ["reviewChanged", changed],
    ["withoutNutritionRow", missing.length], ["onlyInNutrition", out.filter((r) => r.get("onlyNutrition") === true).length],
  ]);
  const lines = (list: Map<string, DartJson>[]) =>
    list.length === 0 ? "[]" : "[\n" + list.map((x) => encodeDartJson(x)).join(",\n") + "\n]";
  return (
    '{"version":1,"generatedFrom":"tools/nutrition_table_build.dart",' +
    `"flagLimit":${Math.round(FLAG_LIMIT * 100)},` +
    `"summary":${encodeDartJson(summary)},\n` +
    `"rows":${lines(out)},\n` +
    `"missing":${lines(missing)}}\n`
  );
}
