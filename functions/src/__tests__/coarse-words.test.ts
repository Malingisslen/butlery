/**
 * BUT-681: the server's copy of the app's word filter for shared recipes is
 * the same as the app's. The app's files are the source.
 *
 * Run: npx ts-node src/__tests__/coarse-words.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import {
  DIACRITICS,
  ENGLISH_WORDS,
  LEET,
  MILD_WORDS,
  SWEDISH_WORDS,
  hasCoarseWord,
} from "../moderation/coarse-words";
import { assertGuardTriggersCoverItsDartInputs } from "./_dart-guard-triggers";

const ROOT = path.join(__dirname, "..", "..", "..");
const WORDS = path.join(ROOT, "lib", "services", "moderation", "content_filter_words.dart");
const SERVICE = path.join(ROOT, "lib", "services", "moderation", "content_filter_service.dart");

let total = 0;
let failed = 0;
function check(name: string, ok: boolean, detail?: string): void {
  total++;
  if (!ok) failed++;
  console.log(`  ${ok ? "PASS" : "FAIL"}  ${name}${!ok && detail ? ` — ${detail}` : ""}`);
}

/** The lines of the literal that starts at [opening], comments left out. */
function literal(source: string, opening: string, closing: string): string {
  const at = source.indexOf(opening);
  if (at < 0) throw new Error(`not found: ${opening}`);
  return source
    .slice(at + opening.length, source.indexOf(closing, at))
    .split("\n")
    .filter((line) => !line.trim().startsWith("//"))
    .join("\n");
}
const strings = (text: string): string[] => [...text.matchAll(/'([^']+)'/g)].map((m) => m[1]);
const same = (a: readonly string[], b: readonly string[]): boolean =>
  JSON.stringify([...a].sort()) === JSON.stringify([...b].sort());

const words = fs.readFileSync(WORDS, "utf8");
const service = fs.readFileSync(SERVICE, "utf8");

for (const [name, opening, closing, mine] of [
  ["mild words", "const Set<String> mildWords = {", "};", MILD_WORDS],
  ["Swedish words", "const List<String> swedishProfanity = [", "];", SWEDISH_WORDS],
  ["English words", "const List<String> englishProfanity = [", "];", ENGLISH_WORDS],
] as const) {
  const theirs = strings(literal(words, opening, closing));
  check(`${name}: the same as the app's`, theirs.length > 5 && same(theirs, mine),
    `app only: ${theirs.filter((w) => !mine.includes(w))}; server only: ${mine.filter((w) => !theirs.includes(w))}`);
}

for (const [name, opening, mine] of [
  ["accents", "_diacriticMap = {", DIACRITICS],
  ["digits for letters", "_leetMap = {", LEET],
] as const) {
  const flat = strings(literal(service, opening, "};"));
  const pairs = flat.filter((_, i) => i % 2 === 0).map((k, i) => `${k}${flat[i * 2 + 1]}`);
  check(`${name}: the same as the app's`,
    pairs.length > 5 && same(pairs, Object.entries(mine).map(([k, v]) => `${k}${v}`)));
}

for (const text of ["Fuuuck den här såsen", "En jävla h0ra", "Bög!", "fitta"]) {
  check(`refuses "${text}"`, hasCoarseWord(text));
}
for (const text of [
  "Rör ner grädden på slutet, till slut", "Bake in a fan oven", "Skit gott", "Hårda bröd",
  "Horapasta", "Kukuruza", "1 dl mjölk", "",
]) {
  check(`lets "${text}" through`, !hasCoarseWord(text));
}

assertGuardTriggersCoverItsDartInputs(ROOT, [WORDS, SERVICE], check);

console.log(`\n${total - failed}/${total} passed`);
if (failed > 0) process.exit(1);
