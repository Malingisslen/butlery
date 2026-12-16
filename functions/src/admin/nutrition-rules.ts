/**
 * The nutrition table's row rules and the text handling the table builder
 * needs, written to answer exactly as the Dart side does:
 * `lib/services/nutrition/nutrition_row_rules.dart`, `nutrition_key.dart`,
 * the `csv` package's decoder and Dart's `JsonEncoder`. The shared fixtures
 * under `test/fixtures/nutrition/` and the byte comparison with the committed
 * tables (`nutrition-table.test.ts`) hold the two copies together.
 */

/** A Dart `double`: printed with a fraction ("140.0") where JS prints "140". */
export class DartDouble {
  constructor(readonly value: number) {}
}

/** A number as Dart's `num.parse` would type it. */
export type DartNum = number | DartDouble;

export const numValue = (n: DartNum): number => (n instanceof DartDouble ? n.value : n);

export const KINDS = new Set(["food", "negligible", "nonfood"]);
export const STATES = new Set(["ra", "kokt", "torkad", "burk", "pulver", "fryst", "tillagad", "-"]);
export const CHECKS = new Set(["v1", "utkast", "agent"]);
export const MIN_G_PER_DL = 5;
export const MAX_G_PER_DL = 150;
export const MAX_UNITS = 12;
export const MAX_UNIT_NAME_LENGTH = 30;
export const MAX_UNIT_GRAMS = 5000;

export type RowIssue = "kind" | "state" | "check" | "gPerDl" | "unit" | "defaultAmount" | "toTaste";

/** A plain decimal ("140", "97.5"); null for anything else. */
export function plainNumber(text: string): DartNum | null {
  if (!/^\d+(\.\d+)?$/.test(text)) return null;
  return text.includes(".") ? new DartDouble(parseFloat(text)) : parseInt(text, 10);
}

export function gPerDl(text: string): DartNum | null {
  const g = plainNumber(text.trim());
  if (g === null) return null;
  const v = numValue(g);
  return v < MIN_G_PER_DL || v > MAX_G_PER_DL ? null : g;
}

export function unitNameOk(name: string): boolean {
  return name.length > 0 && name.length <= MAX_UNIT_NAME_LENGTH && !/[;:,\r\n]/.test(name);
}

/** The units cell as name → grams in written order; null when refused. */
export function units(text: string): Map<string, DartNum> | null {
  const out = new Map<string, DartNum>();
  for (const raw of text.split(";")) {
    const part = raw.trim();
    if (part === "") continue;
    const kv = part.split(":");
    if (kv.length !== 2) return null;
    const name = kv[0].trim();
    const grams = plainNumber(kv[1].trim());
    if (!unitNameOk(name) || out.has(name)) return null;
    if (grams === null || numValue(grams) <= 0 || numValue(grams) > MAX_UNIT_GRAMS) return null;
    out.set(name, grams);
  }
  return out.size > MAX_UNITS ? null : out;
}

export function defaultAmount(text: string): { amount: DartNum; unit: string } | null {
  const parts = text.trim().split(/\s+/);
  if (parts.length !== 2) return null;
  const amount = plainNumber(parts[0]);
  if (amount === null || numValue(amount) <= 0 || numValue(amount) > MAX_UNIT_GRAMS) return null;
  return { amount, unit: parts[1] };
}

export function checkRow(row: Record<string, string>): RowIssue[] {
  const cell = (k: string) => (row[k] ?? "").trim();
  const out: RowIssue[] = [];
  if (!KINDS.has(cell("kind"))) out.push("kind");
  if (!STATES.has(cell("state"))) out.push("state");
  if (!CHECKS.has(cell("check"))) out.push("check");
  if (cell("g_per_dl") !== "" && gPerDl(cell("g_per_dl")) === null) out.push("gPerDl");
  if (units(cell("units")) === null) out.push("unit");
  if (cell("default_amount") !== "" && defaultAmount(cell("default_amount")) === null) out.push("defaultAmount");
  if (cell("to_taste") !== "" && cell("to_taste") !== "1") out.push("toTaste");
  return out;
}

// Dart NutritionKey.lookupKey.
const DECOMPOSED: [string, string][] = [
  ["å", "å"],
  ["ä", "ä"],
  ["ö", "ö"],
  ["é", "é"],
  ["è", "è"],
  ["ü", "ü"],
];
const ACCENTS: [string, string][] = [
  ["é", "e"], ["è", "e"], ["ê", "e"], ["à", "a"], ["á", "a"], ["â", "a"],
  ["ü", "u"], ["ú", "u"], ["ï", "i"], ["í", "i"], ["ñ", "n"], ["ç", "c"],
  ["ô", "o"], ["ó", "o"], ["ò", "o"], ["ø", "ö"], ["æ", "ä"], ["î", "i"],
  ["ì", "i"], ["û", "u"], ["ù", "u"], ["ë", "e"], ["ã", "a"], ["œ", "oe"],
  ["ß", "ss"],
];

export function lookupKey(name: string): string {
  let s = name.toLowerCase();
  for (const [from, to] of DECOMPOSED) s = s.split(from).join(to);
  for (const [from, to] of ACCENTS) s = s.split(from).join(to);
  s = s.replace(/[^a-zåäö0-9%\- ]/g, " ");
  return s.replace(/\s+/g, " ").trim();
}

/**
 * Comma-separated cells as `Csv(autoDetect: false)` from package:csv 8 reads
 * them: a leading BOM is dropped, a quote opens a cell only at its start and
 * closes it only before a comma, a line end or the end of the text (else it
 * is a literal quote), `""` inside quotes is one quote, any line ending ends
 * a row, and a row whose every cell is empty is skipped.
 */
export function decodeCsv(input: string): string[][] {
  const text = input.startsWith("\uFEFF") ? input.slice(1) : input;
  const table: string[][] = [];
  let row: string[] = [];
  let cell = "";
  let quoted = false;
  let fresh = true;
  const isEnd = (k: number) => k >= text.length || text[k] === "," || text[k] === "\r" || text[k] === "\n";
  const endRow = () => {
    row.push(cell);
    if (row.some((c) => c !== "")) table.push(row);
    row = [];
    cell = "";
    fresh = true;
  };
  let i = 0;
  while (i < text.length) {
    const c = text[i];
    if (quoted) {
      if (c === '"' && text[i + 1] === '"') {
        cell += '"';
        i += 2;
      } else if (c === '"' && isEnd(i + 1)) {
        quoted = false;
        i++;
      } else {
        cell += c;
        i++;
      }
    } else if (c === '"' && fresh) {
      quoted = true;
      fresh = false;
      i++;
    } else if (c === ",") {
      row.push(cell);
      cell = "";
      fresh = true;
      i++;
    } else if (c === "\r" || c === "\n") {
      endRow();
      i += c === "\r" && text[i + 1] === "\n" ? 2 : 1;
    } else {
      cell += c;
      fresh = false;
      i++;
    }
  }
  if (!fresh || cell !== "" || row.length > 0) endRow();
  return table;
}

/** Dart `parseCsv` in tools/nutrition_table_build.dart: short rows dropped. */
export function parseCsv(text: string): Record<string, string>[] {
  const table = decodeCsv(text);
  if (table.length === 0) return [];
  const header = table[0];
  return table
    .slice(1)
    .filter((cells) => cells.length >= header.length)
    .map((cells) => Object.fromEntries(header.map((h, i) => [h, cells[i]])));
}

export function splitNames(value: string, separator: string | RegExp): string[] {
  return value
    .split(separator)
    .map((s) => s.trim())
    .filter((s) => s !== "");
}

/** Code-unit order, as Dart's `String.compareTo`. */
export const byCodeUnit = (a: string, b: string): number => (a < b ? -1 : a > b ? 1 : 0);

/** A value Dart's `jsonEncode` would print. Maps keep insertion order. */
export type DartJson =
  | null
  | boolean
  | string
  | DartNum
  | DartJson[]
  | Map<string, DartJson>;

function numText(n: DartNum): string {
  if (n instanceof DartDouble) {
    const v = n.value;
    return Number.isInteger(v) && Math.abs(v) < 1e21 ? `${v}.0` : String(v);
  }
  return String(n);
}

/** Dart's `JsonEncoder` (compact), or `withIndent(indent)` when given. */
export function encodeDartJson(v: DartJson, indent?: string, depth = 0): string {
  if (v === null || typeof v === "boolean") return String(v);
  if (typeof v === "string") return JSON.stringify(v);
  if (typeof v === "number" || v instanceof DartDouble) return numText(v);
  const pad = indent === undefined ? "" : "\n" + indent.repeat(depth + 1);
  const end = indent === undefined ? "" : "\n" + indent.repeat(depth);
  const colon = indent === undefined ? ":" : ": ";
  const items = Array.isArray(v)
    ? v.map((x) => encodeDartJson(x, indent, depth + 1))
    : [...v.entries()].map(([k, x]) => JSON.stringify(k) + colon + encodeDartJson(x, indent, depth + 1));
  const [open, close] = Array.isArray(v) ? ["[", "]"] : ["{", "}"];
  if (items.length === 0) return open + close;
  return open + pad + items.join("," + pad) + end + close;
}
