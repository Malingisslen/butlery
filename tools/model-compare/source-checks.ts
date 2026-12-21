/**
 * Checks an answer against the recipe text it came from, so they need no gold:
 * is every amount the one written on the ingredient's own line, and is every
 * ingredient name in the text at all.
 */

export interface AnswerIngredient {
  amount?: number | null;
  unit?: string | null;
  name: string;
}

const FRACTIONS: Record<string, number> = { "½": 0.5, "¼": 0.25, "¾": 0.75, "⅓": 1 / 3, "⅔": 2 / 3 };
const UNITS = "dl|cl|ml|l|liter|msk|tsk|krm|st|g|gram|kg|hg|nypa|klyfta|klyftor|skiva|skivor|burk|burkar|paket|pkt|förp|knippe|kruka|näve";
const AMOUNT_LINE = new RegExp(
  "^[\\s\\-•*–]*(?:ca\\.?\\s+)?(\\d+(?:[.,]\\d+)?(?:\\s*/\\s*\\d+)?)?\\s*([½¼¾⅓⅔])?" +
    `(\\s*[-–]\\s*\\d+(?:[.,]\\d+)?)?\\s*(?:(${UNITS})\\b\\.?)?\\s*(.*)$`,
  "i"
);

const norm = (s: string): string => s.trim().toLowerCase();

interface SourceAmount {
  amount: number | null;
  /** The upper end of a range; either end or the middle counts as right. */
  upper: number | null;
}

function readLine(line: string): SourceAmount {
  const m = AMOUNT_LINE.exec(line);
  if (!m || (!m[1] && !m[2])) return { amount: null, upper: null };
  let amount = 0;
  if (m[1]) {
    const [a, b] = m[1].split("/").map((p) => Number(p.trim().replace(",", ".")));
    amount = b ? a / b : a;
  }
  if (m[2]) amount += FRACTIONS[m[2]];
  const upper = m[3] ? Number(m[3].replace(/[-–\s]/g, "").replace(",", ".")) : null;
  return { amount, upper };
}

const close = (a: number, b: number): boolean => Math.abs(a - b) <= 0.02 * Math.max(1, b);

/**
 * Compares amounts for the gold ingredients whose text has exactly one short
 * line naming them; running text and ingredients named on several lines are
 * left out, because there the right amount cannot be read off mechanically.
 */
export function amountErrors(
  text: string,
  keys: string[],
  answer: AnswerIngredient[]
): { checked: number; wrong: string[] } {
  const lines = text.split("\n").map((l) => l.trim()).filter((l) => l.length > 0 && l.length <= 60 && !/[.!?]$/.test(l));
  let checked = 0;
  const wrong: string[] = [];
  for (const key of keys) {
    const at = lines.filter((l) => norm(l).includes(norm(key)));
    const got = answer.filter((i) => norm(i.name).includes(norm(key)));
    if (at.length !== 1 || got.length !== 1) continue;
    const { amount, upper } = readLine(at[0]);
    // An amount written after the name ("mjölk 2 dl") is not read above.
    if (amount === null && /\d|[½¼¾⅓⅔]/.test(at[0])) continue;
    checked++;
    const value = got[0].amount ?? 0;
    const right =
      amount === null
        ? value === 0 || value === 1
        : close(value, amount) || (upper !== null && value >= amount && value <= upper);
    if (!right) wrong.push(`${key}: "${at[0]}" blev ${value} ${got[0].unit ?? ""}`.trim());
  }
  return { checked, wrong };
}

/** Names where no word of four letters or more is found in the text. */
export function inventedNames(text: string, answer: AnswerIngredient[]): string[] {
  const haystack = norm(text);
  return answer
    .map((i) => i.name)
    .filter((name) => {
      const words = norm(name).split(/[^\p{L}]+/u).filter(Boolean);
      const long = words.filter((w) => w.length >= 4);
      const check = long.length ? long : words;
      return check.length > 0 && !check.some((w) => haystack.includes(w.slice(0, Math.max(4, w.length - 2))));
    });
}
