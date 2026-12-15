/**
 * BUT-2490: the server's copy of a fixed day ("fast dag") and the checks a
 * GROUP's fixed days pass before `setGroupRecurringDayRules` stores them.
 *
 * `checkFixedDays` mirrors `RecurringDayRules` in
 * `lib/models/menu/recurring_day_rule.dart` and `FixedDayText` in
 * `lib/services/menu/fixed_days/fixed_day_text.dart`. The v1 row check
 * (`checkRecurringDayRules`) serves older apps.
 * `test/unit/security/group_recurring_day_rules_drift_test.dart` reads this
 * file and fails when it and the app disagree.
 *
 * A bad cell or row rejects the whole save rather than being dropped: the app
 * builds canonical cells, so a bad one comes from a hand-rolled client.
 *
 * The text is never interpreted here: it is checked for its characters and for
 * whole words from a fixed list.
 */

/** Seven days times lunch, middag and övrigt. */
export const MAX_FIXED_DAYS = 21;

export const FIXED_DAY_TEXT_MAX = 80;

/**
 * Letters, digits, space, comma, full stop, hyphen and slash: no control,
 * bidi or combining character, no `:` and no `@`. Every allowed character is
 * one UTF-16 unit, so `length` counts what the app counts.
 */
export const FIXED_DAY_TEXT_PATTERN = /^[A-Za-zÅÄÖåäöÉéÜü0-9 ,.\-/]+$/;

/** A dotted word ("www.x.se") would read as an address. */
export const FIXED_DAY_URL_GUARD = /[A-Za-z0-9]\.[A-Za-z]/;

export const FIXED_DAY_KEYS = [
  "1-lunch", "1-middag", "1-ovrigt",
  "2-lunch", "2-middag", "2-ovrigt",
  "3-lunch", "3-middag", "3-ovrigt",
  "4-lunch", "4-middag", "4-ovrigt",
  "5-lunch", "5-middag", "5-ovrigt",
  "6-lunch", "6-middag", "6-ovrigt",
  "7-lunch", "7-middag", "7-ovrigt",
] as const;

/** The allergen keys a group cell's `need` may name. */
export const ALLERGEN_KEYS = [
  "gluten",
  "mjölk",
  "laktos",
  "ägg",
  "nötter",
  "jordnötter",
  "trädnötter",
  "fisk",
  "skaldjur",
  "soja",
  "sesam",
  "selleri",
  "senap",
  "lupin",
  "sulfiter",
  "kräftdjur",
  "blötdjur",
  "kött",
  "fläsk",
  "nötkött",
  "alkohol",
] as const;

/**
 * Words a group's text may not hold as a whole word: the allergen-free stems
 * of the app's code lexicon. A word only the Firestore lexicon knows is not
 * here.
 */
export const GROUP_ALLERGEN_WORDS = [
  "glutenfri", "glutenfritt", "glutenfria",
  "mjölkfri", "mjolkfri", "mjölkfritt", "mjolkfritt", "mjölkfria", "mjolkfria",
  "laktosfri", "laktosfritt", "laktosfria",
  "äggfri", "aggfri", "äggfritt", "aggfritt",
  "fiskfri", "fiskfritt",
  "sojafri", "sojafritt",
  "sesamfri", "sesamfritt",
  "kräftdjursfri", "kraftdjursfri",
  "blötdjursfri", "blotdjursfri",
  "trädnötsfri", "tradnotsfri",
  "jordnötsfri", "jordnotsfri",
  "nötfri", "notfri",
  "sellerifri",
  "senapsfri",
  "lupinfri",
  "sulfitfri",
  "köttfri", "kottfri",
  "fläskfri", "flaskfri",
  "nötkötsfri", "notkotsfri",
  "alkoholfri",
  "skaldjursfri",
] as const;

/** The phrase a group cell with an allergen demand shows instead of it. */
export const GROUP_NEED_PHRASE = "anpassad kost";

/** Seven days times lunch and middag. */
export const MAX_RECURRING_DAY_RULES = 14;

export const RECURRING_RULE_KEYS = [
  "id",
  "weekday",
  "meal",
  "kind",
  "value",
  "quick",
  "paused",
] as const;

export const RECURRING_RULE_MEALS = ["lunch", "middag"] as const;

export const RECURRING_RULE_KINDS = [
  "tag",
  "proteinCategory",
  "dietary",
  "quick",
] as const;

/** Every food a non-quick rule may name, with the kind it is matched by. */
export const RECURRING_FOODS = [
  { kind: "proteinCategory", value: "fish" },
  { kind: "tag", value: "taco" },
  { kind: "dietary", value: "vegetarisk" },
  { kind: "tag", value: "pasta-dish" },
  { kind: "tag", value: "soppa" },
  { kind: "proteinCategory", value: "poultry" },
] as const;

export interface RecurringDayRuleRow {
  id: string;
  weekday: number;
  meal: string;
  kind: string;
  value: string;
  quick: boolean;
  paused: boolean;
}

export type RecurringDayRulesCheck =
  | { ok: true; rows: RecurringDayRuleRow[] }
  | { ok: false; problem: string };

function isPlainObject(value: unknown): value is Record<string, unknown> {
  if (value === null || typeof value !== "object" || Array.isArray(value)) {
    return false;
  }
  const proto = Object.getPrototypeOf(value);
  return proto === Object.prototype || proto === null;
}

function includes(list: readonly string[], value: unknown): value is string {
  return typeof value === "string" && list.includes(value);
}

/** An absent flag is false; anything but a boolean is refused. */
function flag(row: Record<string, unknown>, key: string): boolean | null {
  const value = row[key];
  if (value === undefined) return false;
  return typeof value === "boolean" ? value : null;
}

function checkRow(
  raw: unknown,
  index: number,
): { row: RecurringDayRuleRow } | { problem: string } {
  const at = `row ${index}`;
  if (!isPlainObject(raw)) return { problem: `${at}: not an object` };
  for (const key of Object.keys(raw)) {
    if (!includes(RECURRING_RULE_KEYS, key)) {
      return { problem: `${at}: unknown key` };
    }
  }
  const weekday = raw.weekday;
  if (
    typeof weekday !== "number" ||
    !Number.isInteger(weekday) ||
    weekday < 1 ||
    weekday > 7
  ) {
    return { problem: `${at}: weekday` };
  }
  const meal = raw.meal;
  if (!includes(RECURRING_RULE_MEALS, meal)) return { problem: `${at}: meal` };
  const kind = raw.kind;
  if (!includes(RECURRING_RULE_KINDS, kind)) return { problem: `${at}: kind` };
  const quick = flag(raw, "quick");
  const paused = flag(raw, "paused");
  if (quick === null || paused === null) return { problem: `${at}: flag` };
  const value = raw.value === undefined ? "" : raw.value;
  if (typeof value !== "string") return { problem: `${at}: value` };
  if (kind === "quick") {
    if (value !== "" || !quick) return { problem: `${at}: quick rule` };
  } else if (!RECURRING_FOODS.some((f) => f.kind === kind && f.value === value)) {
    return { problem: `${at}: value` };
  }
  const id = `${weekday}-${meal}`;
  if (raw.id !== id) return { problem: `${at}: id` };
  return { row: { id, weekday, meal, kind, value, quick, paused } };
}

/**
 * Checks [input] and returns the rows REBUILT from the checked fields, so what
 * is stored never carries the caller's bytes beyond the values listed above.
 */
export function checkRecurringDayRules(input: unknown): RecurringDayRulesCheck {
  if (!Array.isArray(input)) return { ok: false, problem: "not a list" };
  if (input.length > MAX_RECURRING_DAY_RULES) {
    return { ok: false, problem: "too many rules" };
  }
  const rows: RecurringDayRuleRow[] = [];
  const seen = new Set<string>();
  for (let i = 0; i < input.length; i++) {
    const result = checkRow(input[i], i);
    if ("problem" in result) return { ok: false, problem: result.problem };
    if (seen.has(result.row.id)) {
      return { ok: false, problem: `row ${i}: duplicate id` };
    }
    seen.add(result.row.id);
    rows.push(result.row);
  }
  return { ok: true, rows };
}

// Lower-cased text only; the letters are the pattern's letters.
const NEED_PHRASE = /(^|[^a-zåäöéü])anpassad +kost($|[^a-zåäöéü])/;
const WORD_SPLIT = /[^a-zåäöéü]+/;

export interface FixedDayCell {
  text: string;
  paused: boolean;
  need?: string[];
}

export type FixedDaysCheck =
  | { ok: true; cells: Record<string, FixedDayCell> }
  | { ok: false; problem: string };

export interface FixedDaysMode {
  /**
   * A group cell may carry `need`, its text may not hold a word from
   * `GROUP_ALLERGEN_WORDS`, and `need` and `GROUP_NEED_PHRASE` come together.
   * A personal cell is exactly `text` and `paused`.
   */
  group: boolean;
}

function fixedDayTextOk(text: unknown): text is string {
  return (
    typeof text === "string" &&
    text.length >= 1 &&
    text.length <= FIXED_DAY_TEXT_MAX &&
    FIXED_DAY_TEXT_PATTERN.test(text) &&
    !FIXED_DAY_URL_GUARD.test(text)
  );
}

/** The keys sorted, or null unless [raw] is a non-empty list of unique keys. */
function checkNeed(raw: unknown): string[] | null {
  if (!Array.isArray(raw) || raw.length === 0) return null;
  const seen = new Set<string>();
  for (const key of raw) {
    if (!includes(ALLERGEN_KEYS, key) || seen.has(key)) return null;
    seen.add(key);
  }
  return [...seen].sort();
}

function checkCell(
  key: string,
  raw: unknown,
  mode: FixedDaysMode,
): { cell: FixedDayCell } | { problem: string } {
  const at = `cell ${key}`;
  if (!isPlainObject(raw)) return { problem: `${at}: not an object` };
  const allowed = mode.group ? ["text", "paused", "need"] : ["text", "paused"];
  for (const k of Object.keys(raw)) {
    if (!allowed.includes(k)) return { problem: `${at}: unknown key` };
  }
  const text = raw.text;
  if (!fixedDayTextOk(text)) return { problem: `${at}: text` };
  const paused = flag(raw, "paused");
  if (paused === null) return { problem: `${at}: paused` };
  if (!mode.group) return { cell: { text, paused } };

  const lower = text.toLowerCase();
  if (lower.split(WORD_SPLIT).some((w) => includes(GROUP_ALLERGEN_WORDS, w))) {
    return { problem: `${at}: allergen word` };
  }
  const hasPhrase = NEED_PHRASE.test(lower);
  if (raw.need === undefined) {
    return hasPhrase
      ? { problem: `${at}: phrase without need` }
      : { cell: { text, paused } };
  }
  const need = checkNeed(raw.need);
  if (need === null) return { problem: `${at}: need` };
  if (!hasPhrase) return { problem: `${at}: need without phrase` };
  return { cell: { text, paused, need } };
}

/**
 * Checks a fixed-days map and returns it REBUILT from the checked fields, in
 * `FIXED_DAY_KEYS` order, so what is stored never carries the caller's bytes
 * beyond the values listed above.
 */
export function checkFixedDays(
  input: unknown,
  mode: FixedDaysMode,
): FixedDaysCheck {
  if (!isPlainObject(input)) return { ok: false, problem: "not a map" };
  const keys = Object.keys(input);
  if (keys.length > MAX_FIXED_DAYS) {
    return { ok: false, problem: "too many cells" };
  }
  if (!keys.every((k) => includes(FIXED_DAY_KEYS, k))) {
    return { ok: false, problem: "unknown cell key" };
  }
  const cells: Record<string, FixedDayCell> = {};
  for (const key of FIXED_DAY_KEYS) {
    if (!keys.includes(key)) continue;
    const result = checkCell(key, input[key], mode);
    if ("problem" in result) return { ok: false, problem: result.problem };
    cells[key] = result.cell;
  }
  return { ok: true, cells };
}
