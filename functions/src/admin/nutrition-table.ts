/**
 * TypeScript copy of `tools/nutrition_table_build.dart`'s output step: turns
 * NUTRITION.csv, INGREDIENTS.csv and the food list into the bytes of
 * `assets/data/naring_matchning.json`. The function that applies Malin's
 * nutrition changes rebuilds the table with it, so its pull request needs no
 * Dart toolchain. `nutrition-table.test.ts` runs both on the repo's real
 * files and requires the committed bytes.
 */

import { createHash } from "crypto";
import {
  CHECKS, DartJson, DartNum, defaultAmount, encodeDartJson, gPerDl, KINDS, lookupKey, MAX_G_PER_DL,
  MIN_G_PER_DL, parseCsv, splitNames, STATES, units as parseUnits, byCodeUnit,
} from "./nutrition-rules";

export const NUTRITION_CSV_PATH = "docs/tagging/data/Butlery_Ingredients_NUTRITION.csv";
export const INGREDIENTS_CSV_PATH = "docs/tagging/data/Butlery_Ingredients_INGREDIENTS.csv";
export const FOODS_PATH = "assets/data/livsmedel_naring.json";
export const TABLE_PATH = "assets/data/naring_matchning.json";

const PREPARATION_WORDS = new Set([
  "tärnat", "tärnad", "tärnade", "hackat", "hackad", "hackade", "finhackad", "finhackade",
  "skivat", "skivad", "skivade", "strimlat", "strimlad", "strimlade", "rivet", "riven", "rivna",
  "mald", "malet", "malda", "kokt", "kokta", "stekt", "stekta", "avrunna", "skalad", "skalade",
  "färsk", "färska", "fryst", "frysta", "rökt", "rökta", "torkad", "torkade", "grillad",
  "rostad", "rostade",
  "chopped", "diced", "sliced", "minced", "grated", "shredded", "crushed", "ground",
  "cooked", "boiled", "fried", "drained", "peeled", "fresh", "frozen", "smoked",
  "dried", "grilled", "roasted", "melted", "softened", "raw",
]);
const ALIAS_SEPARATOR = /;|,(?!\d)/;

export interface TableResult {
  json: Map<string, DartJson>;
  warnings: string[];
  errors: string[];
  rows: number;
}

export const csvSha256 = (text: string): string =>
  createHash("sha256").update(text.split("\r\n").join("\n"), "utf8").digest("hex");

interface DictEntry {
  swedish: string;
  aliases: string[];
  english: string;
  aliasesEn: string[];
  group: string;
}
type Target = { target: string; entry: Map<string, DartJson> };

const fmt = (m: Map<string, DartJson>) => encodeDartJson(m);

/** A food id: digits only, as the Dart builder accepts. */
function intOrNull(s: string): number | null {
  return /^\d+$/.test(s) ? parseInt(s, 10) : null;
}

function groupNames(entries: Iterable<DictEntry>): Map<string, DartJson> {
  const list = [...entries];
  const byName = new Map<string, string | null>();
  for (const e of list) {
    if (e.group === "") continue;
    for (const name of [e.swedish, ...e.aliases]) {
      const key = lookupKey(name);
      if (key === "") continue;
      byName.set(key, byName.has(key) && byName.get(key) !== e.group ? null : e.group);
    }
  }
  const swedishClaimed = new Set(byName.keys());
  for (const e of list) {
    if (e.group === "") continue;
    for (const name of [e.english, ...e.aliasesEn]) {
      const key = lookupKey(name);
      if (key === "" || swedishClaimed.has(key)) continue;
      byName.set(key, byName.has(key) && byName.get(key) !== e.group ? null : e.group);
    }
  }
  const groups = new Map<string, string[]>();
  for (const [key, group] of byName) {
    if (group === null) continue;
    if (!groups.has(group)) groups.set(group, []);
    groups.get(group)!.push(key);
  }
  const out = new Map<string, DartJson>();
  for (const g of [...groups.keys()].sort(byCodeUnit)) out.set(g, groups.get(g)!.sort(byCodeUnit));
  return out;
}

export function buildNutritionTable(nutritionCsv: string, ingredientsCsv: string, foodsJson: string): TableResult {
  const warnings: string[] = [];
  const errors: string[] = [];
  const foodsDoc = JSON.parse(foodsJson) as { version: string; foods: { id: number; name: string }[] };
  const foodNames = new Map<number, string>(foodsDoc.foods.map((f) => [f.id, f.name]));

  const dict = new Map<string, DictEntry>();
  for (const r of parseCsv(ingredientsCsv)) {
    if (r.id.trim() === "") continue;
    dict.set(r.id.trim(), {
      swedish: r.swedish.trim(),
      aliases: splitNames(r.aliases_sv, ALIAS_SEPARATOR),
      english: (r.english ?? "").trim(),
      aliasesEn: splitNames(r.aliases_en ?? "", ALIAS_SEPARATOR),
      group: r.group.trim(),
    });
  }

  const tierA = new Map<string, Map<string, DartJson>>();
  const tierAOwner = new Map<string, string>();
  const tierB = new Map<string, Target>();
  const tierC = new Map<string, Target>();
  const tierD = new Map<string, Target>();
  const tierE = new Map<string, Target>();
  const negAB = new Set<string>();
  const negC = new Set<string>();
  const negD = new Set<string>();
  const rows = parseCsv(nutritionCsv);
  let used = 0;
  const pendingB: [string, string, string][] = [];
  const pendingC: [string, string, string][] = [];
  const pendingD: [string, string, string][] = [];
  const pendingE: [string, string, string][] = [];

  rows.forEach((r, i) => {
    const label = `rad ${i + 2}`;
    const id = r.ingredient_id.trim();
    let name = r.name.trim();
    const kind = r.kind.trim();
    if (id !== "") {
      const d = dict.get(id);
      if (d === undefined) {
        warnings.push(`${label}: ingredient_id "${id}" saknas i INGREDIENTS.csv`);
        return;
      }
      if (name !== "" && name !== d.swedish) {
        warnings.push(`${label}: name "${name}" skiljer sig från swedish "${d.swedish}"`);
      }
      name = d.swedish;
    } else if (name === "") {
      errors.push(`${label}: varken ingredient_id eller name`);
      return;
    }
    if (!KINDS.has(kind)) {
      errors.push(`${label} (${name}): kind "${kind}" är ogiltigt`);
      return;
    }
    const state = r.state.trim();
    if (!STATES.has(state)) errors.push(`${label} (${name}): state "${state}" är ogiltigt`);
    const check = r.check.trim();
    if (!CHECKS.has(check)) errors.push(`${label} (${name}): check "${check}" är ogiltigt`);
    used++;
    const key = lookupKey(name);
    const extra = splitNames(r.extra_names, ";").map(lookupKey);
    const dictAliases = id === "" ? [] : dict.get(id)!.aliases.map(lookupKey);
    const dictEnglish = id === "" ? "" : lookupKey(dict.get(id)!.english);
    const dictAliasesEn = id === "" ? [] : dict.get(id)!.aliasesEn.map(lookupKey);

    if (kind !== "food") {
      negAB.add(key);
      extra.forEach((e) => negAB.add(e));
      dictAliases.forEach((a) => negC.add(a));
      if (dictEnglish !== "") negD.add(dictEnglish);
      dictAliasesEn.forEach((a) => {
        if (a !== "") negD.add(a);
      });
      return;
    }

    const foodId = intOrNull(r.lv_food_id.trim());
    if (foodId === null || !foodNames.has(foodId)) {
      errors.push(`${label} (${name}): lv_food_id "${r.lv_food_id}" finns inte`);
      return;
    }
    if (foodNames.get(foodId) !== r.lv_food_name) {
      errors.push(`${label} (${name}): lv_food_name "${r.lv_food_name}" är inte "${foodNames.get(foodId)}"`);
    }
    const entry = new Map<string, DartJson>([["food", foodId]]);
    const gText = r.g_per_dl.trim();
    if (gText !== "") {
      const g = gPerDl(gText);
      if (g === null) errors.push(`${label} (${name}): g_per_dl "${gText}" utanför ${MIN_G_PER_DL}-${MAX_G_PER_DL}`);
      else entry.set("gPerDl", g);
    }
    const u = parseUnits(r.units);
    if (u === null) {
      errors.push(`${label} (${name}): units "${r.units}" är ogiltigt`);
    } else if (u.size > 0) {
      const sorted = new Map<string, DartJson>();
      for (const k of [...u.keys()].sort(byCodeUnit)) sorted.set(k, u.get(k) as DartNum);
      entry.set("units", sorted);
    }
    const def = r.default_amount.trim();
    if (def !== "") {
      const parsed = defaultAmount(def);
      if (parsed === null) errors.push(`${label} (${name}): default_amount "${def}" är ogiltigt`);
      else entry.set("default", new Map<string, DartJson>([["amount", parsed.amount], ["unit", parsed.unit]]));
    }
    const toTaste = r.to_taste.trim();
    if (toTaste !== "" && toTaste !== "1") errors.push(`${label} (${name}): to_taste "${toTaste}" är ogiltigt`);
    if (toTaste === "1") entry.set("toTaste", true);

    const existing = tierA.get(key);
    if (existing !== undefined && fmt(existing) !== fmt(entry)) {
      errors.push(`${label} (${name}): nyckeln "${key}" finns redan med andra värden (${tierAOwner.get(key)})`);
    }
    tierA.set(key, entry);
    if (!tierAOwner.has(key)) tierAOwner.set(key, label);
    for (const e of extra) pendingB.push([label, e, key]);
    for (const a of dictAliases) pendingC.push([label, a, key]);
    if (dictEnglish !== "") pendingD.push([label, dictEnglish, key]);
    for (const a of dictAliasesEn) {
      if (a !== "") pendingE.push([label, a, key]);
    }
  });

  for (const [label, key, target] of pendingB) {
    if (key === target || tierA.has(key)) continue;
    const entry = tierA.get(target)!;
    const prev = tierB.get(key);
    if (prev !== undefined && fmt(prev.entry) !== fmt(entry)) {
      errors.push(`${label}: extra_names "${key}" pekar på "${target}" men finns redan mot "${prev.target}" med andra värden`);
      continue;
    }
    if (!tierB.has(key)) tierB.set(key, { target, entry });
  }
  for (const [label, key, target] of pendingC) {
    if (key === target || tierA.has(key) || tierB.has(key)) continue;
    if (negAB.has(key)) {
      warnings.push(`${label}: alias "${key}" hoppad, namnet är försumbart`);
      continue;
    }
    if (PREPARATION_WORDS.has(key)) {
      warnings.push(`${label}: alias "${key}" hoppad, ordet beskriver tillagning`);
      continue;
    }
    const entry = tierA.get(target)!;
    const prev = tierC.get(key);
    if (prev === undefined) {
      tierC.set(key, { target, entry });
    } else if (prev.target !== target && fmt(prev.entry) !== fmt(entry)) {
      warnings.push(`${label}: alias "${key}" går till "${prev.target}" (först i CSV), inte "${target}"`);
    }
  }
  for (const [, key, target] of pendingD) {
    if (key === "" || key === target || tierA.has(key) || tierB.has(key) || tierC.has(key) ||
      negAB.has(key) || negC.has(key) || PREPARATION_WORDS.has(key)) {
      continue;
    }
    const entry = tierA.get(target)!;
    if (!tierD.has(key)) tierD.set(key, { target, entry });
  }
  for (const [, key, target] of pendingE) {
    if (key === "" || key === target || tierA.has(key) || tierB.has(key) || tierC.has(key) ||
      tierD.has(key) || negAB.has(key) || negC.has(key) || PREPARATION_WORDS.has(key)) {
      continue;
    }
    const entry = tierA.get(target)!;
    if (!tierE.has(key)) tierE.set(key, { target, entry });
  }

  const aliases = new Map<string, string>();
  for (const [k, v] of tierB) aliases.set(k, v.target);
  for (const [k, v] of tierC) aliases.set(k, v.target);
  for (const [k, v] of tierD) aliases.set(k, v.target);
  for (const [k, v] of tierE) aliases.set(k, v.target);
  const foodKeys = new Set([...tierA.keys(), ...aliases.keys()]);
  for (const k of negAB) {
    if (foodKeys.has(k)) warnings.push(`"${k}" är både försumbart och har en näringsrad, näringsraden gäller`);
  }
  const negligible = [...new Set([...negAB, ...negC, ...negD])].filter((k) => !foodKeys.has(k)).sort(byCodeUnit);

  const ingredients = new Map<string, DartJson>();
  for (const k of [...tierA.keys()].sort(byCodeUnit)) ingredients.set(k, tierA.get(k)!);
  const aliasOut = new Map<string, DartJson>();
  for (const k of [...aliases.keys()].sort(byCodeUnit)) aliasOut.set(k, aliases.get(k)!);

  const json = new Map<string, DartJson>([
    ["version", 2],
    ["lvVersion", foodsDoc.version],
    ["generatedFrom", `tools/nutrition_table_build.dart: ${NUTRITION_CSV_PATH} + ${INGREDIENTS_CSV_PATH} + ${FOODS_PATH}`],
    ["nutritionCsvSha256", csvSha256(nutritionCsv)],
    ["ingredientsCsvSha256", csvSha256(ingredientsCsv)],
    ["ingredients", ingredients],
    ["aliases", aliasOut],
    ["negligible", negligible],
    ["groups", groupNames(dict.values())],
  ]);
  return { json, warnings, errors, rows: used };
}

export const encodeTable = (json: Map<string, DartJson>): string => encodeDartJson(json, "  ") + "\n";
