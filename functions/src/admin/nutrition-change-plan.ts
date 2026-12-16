/**
 * Decides what the admin view's nutrition proposals (`kind: 'nutrition'` in
 * `ingredient_change_requests`) do to the nutrition files, without any I/O.
 *
 * A proposal marks one row of `Butlery_Ingredients_NUTRITION.csv`:
 * "ok" (correct as shown), "fel" (wrong, with a comment Claude acts on) or
 * "edit" (new food, state, weight per dl or unit weights). Every field is
 * checked again here: the queue is input from a client, whatever the rules
 * allow. Malin's verdicts go to `nutrition_malin_review.csv` under the row's
 * signature; an edit is written cell by cell into the CSV, keeping every other
 * byte, and counts as reviewed under its new signature. Both generated files
 * are rebuilt with the TypeScript port of tools/nutrition_table_build.dart,
 * so the bot's commit passes the same freshness checks a Dart build would.
 */

import { SelfCheckError } from "./ingredient-change-plan";
import { STATES, checkRow, decodeCsv, gPerDl, parseCsv, units, type RowIssue, byCodeUnit } from "./nutrition-rules";
import { buildNutritionTable, encodeTable } from "./nutrition-table";
import { REVIEW_HEADER, buildReviewData, csvCell, reviewViolations, rowKey, rowSig } from "./nutrition-review-data";

export const NUTRITION_KIND = "nutrition";
export const NUTRITION_ACTIONS = ["ok", "fel", "edit"] as const;
export type NutritionAction = (typeof NUTRITION_ACTIONS)[number];
export const EDIT_FIELDS = ["foodId", "state", "gPerDl", "units"] as const;
export const MAX_COMMENT_LENGTH = 500;
export const MAX_ROW_KEY_LENGTH = 120;
export const MAX_UNITS_TEXT_LENGTH = 400;
const SIG = /^[0-9a-f]{12}$/;
const FOOD_ID = /^[1-9]\d{0,5}$/;

export type NutritionRejectReason =
  | "wrong-type"
  | "unknown-action"
  | "unknown-row"
  | "missing-comment"
  | "comment-too-long"
  | "not-food"
  | "bad-food"
  | "bad-state"
  | "bad-g-per-dl"
  | "bad-units"
  | "bad-row"
  | "no-change"
  | "superseded";

export interface QueuedNutritionProposal {
  id: string;
  rowKey: unknown;
  sig: unknown;
  action: unknown;
  comment: unknown;
  edit: unknown;
  status: "pending" | "inReview";
  createdAtMs: number;
}

export interface CellDiff {
  column: string;
  old: string;
  new: string;
}

export type NutritionOutcome =
  | { kind: "apply"; rowKey: string; name: string; action: NutritionAction; comment: string; diffs: CellDiff[] }
  | { kind: "conflict"; rowKey: string; currentSig: string }
  | { kind: "rejected"; reason: NutritionRejectReason; rowKey: string | null };

export interface NutritionInputs {
  nutritionCsv: string;
  ingredientsCsv: string;
  foodsJson: string;
  refsCsv: string;
  reviewCsv: string;
  usesCsv: string;
}

export interface NutritionFiles {
  nutritionCsv: string;
  reviewCsv: string;
  tableJson: string;
  reviewDataJson: string;
}

export interface NutritionPlan {
  outcomes: Map<string, NutritionOutcome>;
  // Ids in the order they were decided.
  order: string[];
  appliedIds: string[];
  // Null when nothing applies.
  files: NutritionFiles | null;
}

/** One line, no control characters, a spreadsheet formula prefix defused (tools/nutrition_review_apply.dart). */
export function cleanComment(text: string): string {
  const flat = text.replace(/[\x00-\x1f\x7f]+/g, " ").replace(/ +/g, " ").trim();
  return /^[=+\-@]/.test(flat) ? `'${flat}` : flat;
}

/** The calendar date in Sweden, as the review file's `at` column holds it. */
export function swedishDate(now: Date): string {
  return new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Stockholm" }).format(now);
}

const ISSUE_REASON: Record<RowIssue, NutritionRejectReason> = {
  kind: "bad-row",
  state: "bad-state",
  check: "bad-row",
  gPerDl: "bad-g-per-dl",
  unit: "bad-units",
  defaultAmount: "bad-units",
  toTaste: "bad-row",
};

type Edit = Record<(typeof EDIT_FIELDS)[number], string>;

/** The edit's four cell texts, or the reason it is not acceptable on its own. */
export function validateEdit(edit: unknown, foodNames: ReadonlyMap<number, string>): Edit | NutritionRejectReason {
  if (edit === null || typeof edit !== "object" || Array.isArray(edit)) return "wrong-type";
  const e = edit as Record<string, unknown>;
  const keys = Object.keys(e);
  if (keys.length !== EDIT_FIELDS.length || !EDIT_FIELDS.every((f) => typeof e[f] === "string")) return "wrong-type";
  const out = e as Edit;
  // The checks below trim, but the text is written as sent: a blank or a
  // line break around a value would reach the CSV or break its line.
  if (EDIT_FIELDS.some((f) => out[f] !== out[f].trim() || /[\x00-\x1f\x7f]/.test(out[f]))) return "wrong-type";
  if (!FOOD_ID.test(out.foodId) || !foodNames.has(Number(out.foodId))) return "bad-food";
  if (!STATES.has(out.state)) return "bad-state";
  if (out.gPerDl !== "" && gPerDl(out.gPerDl) === null) return "bad-g-per-dl";
  if (out.units.length > MAX_UNITS_TEXT_LENGTH || (out.units !== "" && units(out.units) === null)) return "bad-units";
  // A spreadsheet would read a cell opening with one of these as a formula.
  if (out.units.split(";").some((u) => /^[=+\-@]/.test(u))) return "bad-units";
  return out;
}

interface CsvLines {
  header: string[];
  lines: string[];
  // rowKey → index into `lines`.
  byKey: Map<string, number>;
  rows: Map<string, Record<string, string>>;
}

/** Cuts one line at the commas decodeCsv cuts at, keeping each cell's raw text. */
function rawCells(line: string): string[] {
  const cells: string[] = [];
  let start = 0;
  let quoted = false;
  let fresh = true;
  for (let i = 0; i < line.length; i++) {
    const c = line[i];
    if (quoted) {
      if (c === '"' && line[i + 1] === '"') i++;
      else if (c === '"' && (i + 1 >= line.length || line[i + 1] === "," || line[i + 1] === "\r")) quoted = false;
    } else if (c === '"' && fresh) {
      quoted = true;
      fresh = false;
    } else if (c === ",") {
      cells.push(line.slice(start, i));
      start = i + 1;
      fresh = true;
    } else {
      fresh = false;
    }
  }
  cells.push(line.slice(start));
  return cells;
}

const decodeLine = (line: string): string[] => decodeCsv(line)[0] ?? [];

function sameCells(a: readonly string[], b: readonly string[]): boolean {
  return a.length === b.length && a.every((v, i) => v === b[i]);
}

/** Maps every data line to its row, refusing a file the line-wise view would misread. */
function readCsvLines(text: string): CsvLines {
  const lines = text.split("\n");
  const parsed = decodeCsv(text);
  if (parsed.length === 0) throw new SelfCheckError("nutrition-empty", "NUTRITION.csv is empty");
  const header = parsed[0];
  if (!sameCells(decodeLine(lines[0]), header)) throw new SelfCheckError("nutrition-header", "Header is not on the first line");
  const byKey = new Map<string, number>();
  const rows = new Map<string, Record<string, string>>();
  let n = 1;
  for (let i = 1; i < lines.length; i++) {
    const body = lines[i].endsWith("\r") ? lines[i].slice(0, -1) : lines[i];
    const cells = decodeLine(body);
    if (cells.length === 0) continue;
    if (!sameCells(cells, parsed[n] ?? []) || cells.length !== header.length || rawCells(body).length !== header.length) {
      throw new SelfCheckError("nutrition-lines", `Line ${i + 1} is not one whole row`);
    }
    const row = Object.fromEntries(header.map((h, j) => [h, cells[j]]));
    const key = rowKey(row);
    if (byKey.has(key)) throw new SelfCheckError("nutrition-duplicate", `Row ${key} appears twice`);
    byKey.set(key, i);
    rows.set(key, row);
    n++;
  }
  if (n !== parsed.length) throw new SelfCheckError("nutrition-lines", "Rows and lines disagree");
  return { header, lines, byKey, rows };
}

/** The review file as key → row; every row must have all five cells. */
export function readReview(text: string): Map<string, Record<string, string>> {
  const table = decodeCsv(text);
  const header = REVIEW_HEADER.split(",");
  if (table.length === 0 || !sameCells(table[0], header)) throw new SelfCheckError("review-header", "Review file header differs");
  const out = new Map<string, Record<string, string>>();
  for (const cells of table.slice(1)) {
    if (cells.length !== header.length) throw new SelfCheckError("review-row", "A review row does not have five cells");
    const e = Object.fromEntries(header.map((h, j) => [h, cells[j]]));
    if (out.has(e.key)) throw new SelfCheckError("review-duplicate", `Review for ${e.key} appears twice`);
    out.set(e.key, e);
  }
  return out;
}

function serializeReview(review: ReadonlyMap<string, Record<string, string>>): string {
  const header = REVIEW_HEADER.split(",");
  const keys = [...review.keys()].sort(byCodeUnit);
  return [REVIEW_HEADER, ...keys.map((k) => header.map((c) => csvCell(review.get(k)![c] ?? "")).join(","))].join("\n") + "\n";
}

const EDIT_COLUMNS: Record<(typeof EDIT_FIELDS)[number], string> = {
  foodId: "lv_food_id",
  state: "state",
  gPerDl: "g_per_dl",
  units: "units",
};

export function planNutritionChanges(
  inputs: NutritionInputs,
  proposals: readonly QueuedNutritionProposal[],
  now: Date,
): NutritionPlan {
  const csv = readCsvLines(inputs.nutritionCsv);
  const review = readReview(inputs.reviewCsv);
  const foodsDoc = JSON.parse(inputs.foodsJson) as { foods: { id: number; name: string }[] };
  const foodNames = new Map<number, string>(foodsDoc.foods.map((f) => [f.id, f.name]));
  const today = swedishDate(now);

  const sorted = [...proposals].sort((a, b) => a.createdAtMs - b.createdAtMs || byCodeUnit(a.id, b.id));
  // The latest proposal for a row wins; an earlier one is superseded.
  const latest = new Map<string, string>();
  for (const p of sorted) if (typeof p.rowKey === "string") latest.set(p.rowKey, p.id);

  const outcomes = new Map<string, NutritionOutcome>();
  const order: string[] = [];
  const appliedIds: string[] = [];
  const nextRows = new Map<string, Record<string, string>>();
  const nextReview = new Map(review);

  for (const p of sorted) {
    order.push(p.id);
    const reject = (reason: NutritionRejectReason, key: string | null = null) =>
      outcomes.set(p.id, { kind: "rejected", reason, rowKey: key });
    if (typeof p.rowKey !== "string" || p.rowKey.length > MAX_ROW_KEY_LENGTH || typeof p.sig !== "string" || !SIG.test(p.sig)) {
      reject("wrong-type");
      continue;
    }
    const key = p.rowKey;
    if (latest.get(key) !== p.id) {
      reject("superseded", key);
      continue;
    }
    if (typeof p.action !== "string" || !(NUTRITION_ACTIONS as readonly string[]).includes(p.action)) {
      reject("unknown-action", key);
      continue;
    }
    const action = p.action as NutritionAction;
    if (p.comment !== undefined && p.comment !== null && typeof p.comment !== "string") {
      reject("wrong-type", key);
      continue;
    }
    const rawComment = typeof p.comment === "string" ? p.comment : "";
    if (rawComment.length > MAX_COMMENT_LENGTH) {
      reject("comment-too-long", key);
      continue;
    }
    const comment = cleanComment(rawComment);
    if (action === "fel" && comment === "") {
      reject("missing-comment", key);
      continue;
    }
    if (action !== "edit" && p.edit !== undefined && p.edit !== null) {
      reject("wrong-type", key);
      continue;
    }
    const row = csv.rows.get(key);
    if (row === undefined) {
      reject("unknown-row", key);
      continue;
    }
    const currentSig = rowSig(row);

    if (action !== "edit") {
      const before = review.get(key);
      if (before && before.status === action && before.sig === currentSig && before.comment === comment) {
        reject("no-change", key);
        continue;
      }
      if (p.sig !== currentSig) {
        outcomes.set(p.id, { kind: "conflict", rowKey: key, currentSig });
        continue;
      }
      nextReview.set(key, { key, sig: currentSig, status: action, comment, at: today });
      appliedIds.push(p.id);
      outcomes.set(p.id, { kind: "apply", rowKey: key, name: row.name, action, comment, diffs: [] });
      continue;
    }

    if (row.kind.trim() !== "food") {
      reject("not-food", key);
      continue;
    }
    const edit = validateEdit(p.edit, foodNames);
    if (typeof edit === "string") {
      reject(edit, key);
      continue;
    }
    const next: Record<string, string> = { ...row };
    for (const f of EDIT_FIELDS) next[EDIT_COLUMNS[f]] = edit[f];
    next.lv_food_name = foodNames.get(Number(edit.foodId))!;
    const diffs: CellDiff[] = csv.header
      .filter((c) => next[c] !== row[c])
      .map((c) => ({ column: c, old: row[c], new: next[c] }));
    // Checked before the signature: an edit already on main (its PR merged
    // before its status was written) is not a conflict.
    if (diffs.length === 0) {
      reject("no-change", key);
      continue;
    }
    if (p.sig !== currentSig) {
      outcomes.set(p.id, { kind: "conflict", rowKey: key, currentSig });
      continue;
    }
    const issues = checkRow(next);
    if (issues.length > 0) {
      reject(ISSUE_REASON[issues[0]], key);
      continue;
    }
    nextRows.set(key, next);
    nextReview.set(key, { key, sig: rowSig(next), status: "ok", comment, at: today });
    appliedIds.push(p.id);
    outcomes.set(p.id, { kind: "apply", rowKey: key, name: row.name, action, comment, diffs });
  }

  if (appliedIds.length === 0) return { outcomes, order, appliedIds, files: null };

  const lines = [...csv.lines];
  for (const [key, next] of nextRows) {
    const i = csv.byKey.get(key)!;
    const cr = lines[i].endsWith("\r") ? "\r" : "";
    const body = cr ? lines[i].slice(0, -1) : lines[i];
    const raw = rawCells(body);
    const before = csv.rows.get(key)!;
    csv.header.forEach((c, j) => {
      if (next[c] !== before[c]) raw[j] = csvCell(next[c]);
    });
    lines[i] = raw.join(",") + cr;
  }
  const nutritionCsv = lines.join("\n");
  const reviewCsv = serializeReview(nextReview);
  const table = buildNutritionTable(nutritionCsv, inputs.ingredientsCsv, inputs.foodsJson);
  if (table.errors.length > 0) throw new SelfCheckError("nutrition-build", `The table build fails: ${table.errors.length} errors`);
  const files: NutritionFiles = {
    nutritionCsv,
    reviewCsv,
    tableJson: encodeTable(table.json),
    reviewDataJson: buildReviewData(nutritionCsv, inputs.ingredientsCsv, inputs.refsCsv, reviewCsv, inputs.usesCsv),
  };
  selfCheck(inputs, files, csv, nextRows, nextReview);
  return { outcomes, order, appliedIds, files };
}

/**
 * The written CSV must hold every edited row as intended and every other line
 * byte for byte as main had it, and the review file must read back as written
 * and pass the builder's review checks.
 */
export function selfCheck(
  inputs: NutritionInputs,
  files: NutritionFiles,
  before: CsvLines,
  edited: ReadonlyMap<string, Record<string, string>>,
  review: ReadonlyMap<string, Record<string, string>>,
): void {
  let after: CsvLines;
  try {
    after = readCsvLines(files.nutritionCsv);
  } catch (err) {
    throw new SelfCheckError("nutrition-reparse", err instanceof Error ? err.message : "reparse");
  }
  if (after.lines.length !== before.lines.length || !sameCells(after.header, before.header)) {
    throw new SelfCheckError("nutrition-shape", "Line count or header changed");
  }
  for (let i = 0; i < before.lines.length; i++) {
    if (after.lines[i] === before.lines[i]) continue;
    const key = [...edited.keys()].find((k) => before.byKey.get(k) === i);
    if (key === undefined) throw new SelfCheckError("nutrition-untouched", `Line ${i + 1} changed without an edit`);
  }
  for (const [key, intended] of edited) {
    const got = after.rows.get(key);
    if (got === undefined || before.header.some((c) => got[c] !== intended[c])) {
      throw new SelfCheckError("nutrition-edit", `Row ${key} was not written as intended`);
    }
  }
  const reread = readReview(files.reviewCsv);
  if (reread.size !== review.size || [...review].some(([k, e]) => REVIEW_HEADER.split(",").some((c) => reread.get(k)?.[c] !== e[c]))) {
    throw new SelfCheckError("review-reparse", "The review file does not read back as written");
  }
  const violations = reviewViolations(parseCsv(files.nutritionCsv), [...reread.values()]);
  if (violations.length > 0) throw new SelfCheckError("review-invalid", `${violations.length} review violations`);
  if (parseCsv(files.nutritionCsv).length !== parseCsv(inputs.nutritionCsv).length) {
    throw new SelfCheckError("nutrition-rows", "Row count changed");
  }
}
