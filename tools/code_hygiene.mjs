#!/usr/bin/env node
// Measures copy-pasted blocks in lib/ and functions/src/, and lib files that nothing reaches.
//
//   node tools/code_hygiene.mjs              print the report, write JSON to build/code_hygiene.json
//   node tools/code_hygiene.mjs --check      also exit 1 on a copy that is not in known_clones.json,
//                                            or on more dead files than the baseline
//   node tools/code_hygiene.mjs --update     drop copies that are gone, lower what shrank
//   node tools/code_hygiene.mjs --accept <file> <file> "<reason>"   let a new copy stay
//
// tools/known_clones.json holds one row per pair of files that share a copied block, with the
// decision taken about it. A total would let a new copy hide behind an old one being removed;
// that is how copies got in while the total fell. Rows whose copy is gone never fail a build.

import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { dirname, join, posix, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const BASELINE = join(ROOT, 'tools', 'code_hygiene_baseline.json');
const OUT_DIR = join(ROOT, 'build', 'code_hygiene');
// Pinned: a floating version would let a new upstream release change the counts the
// ratchet compares against.
const JSCPD = 'jscpd@5.3.3';
const KNOWN = join(ROOT, 'tools', 'known_clones.json');
// Formatting moves the measured length of an unchanged copy by a line or two.
const SLACK = 3;
const PACKAGE = 'butlery';
const ENTRY_POINTS = ['lib/main.dart', 'lib/admin_main.dart'];
const GENERATED = /\.(g|freezed|mocks|gr|config)\.dart$|^lib\/l10n\//;
const SEARCH_ROOTS = ['lib', 'test', 'integration_test', 'tools', 'test_driver'];

const argv = process.argv.slice(2);
const args = new Set(argv);
const toPosix = (p) => p.split('\\').join('/');

function walk(dir) {
  const abs = join(ROOT, dir);
  if (!existsSync(abs)) return [];
  const out = [];
  for (const name of readdirSync(abs)) {
    const rel = posix.join(dir, name);
    const st = statSync(join(ROOT, rel));
    if (st.isDirectory()) out.push(...walk(rel));
    else if (name.endsWith('.dart')) out.push(rel);
  }
  return out;
}

// import / export / part directives, including every branch of a conditional import.
const DIRECTIVE = /^\s*(?:import|export|part)\s+((?:'[^']*'|"[^"]*"|[^;])*);/gm;
const URI = /'([^']*)'|"([^"]*)"/g;

function targetsOf(file, source) {
  const targets = [];
  for (const m of source.matchAll(DIRECTIVE)) {
    if (/^\s*part\s+of\b/.test(m[0])) continue;
    for (const u of m[1].matchAll(URI)) {
      const uri = u[1] ?? u[2];
      if (uri.startsWith(`package:${PACKAGE}/`)) {
        targets.push(`lib/${uri.slice(PACKAGE.length + 9)}`);
      } else if (!uri.includes(':')) {
        targets.push(posix.normalize(posix.join(posix.dirname(file), uri)));
      }
    }
  }
  return targets;
}

function deadCode() {
  const files = SEARCH_ROOTS.flatMap(walk);
  const edges = new Map();
  for (const f of files) edges.set(f, targetsOf(f, readFileSync(join(ROOT, f), 'utf8')));

  const reach = (starts) => {
    const seen = new Set();
    const stack = [...starts];
    while (stack.length) {
      const f = stack.pop();
      if (seen.has(f) || !edges.has(f)) continue;
      seen.add(f);
      stack.push(...edges.get(f));
    }
    return seen;
  };

  const fromApp = reach(ENTRY_POINTS);
  const fromAnything = reach(files.filter((f) => !f.startsWith('lib/')));
  const libFiles = files.filter((f) => f.startsWith('lib/') && !GENERATED.test(f));
  const unreachable = libFiles.filter((f) => !fromApp.has(f));
  return {
    // Nothing imports these at all — not the app, not a test, not a tool.
    orphans: unreachable.filter((f) => !fromAnything.has(f)).sort(),
    // Only tests or tools keep these alive; the shipped app never loads them.
    testOnly: unreachable.filter((f) => fromAnything.has(f)).sort(),
  };
}

function duplicatesIn(dir, format, ignore) {
  const out = join(OUT_DIR, format);
  mkdirSync(out, { recursive: true });
  const npx = process.platform === 'win32' ? 'npx.cmd' : 'npx';
  execFileSync(npx, [
    '--yes', JSCPD, dir,
    '--format', format,
    '--min-lines', '12',
    '--min-tokens', '80',
    '--ignore', ignore,
    '--reporters', 'json',
    '--output', out,
    '--silent',
  ], { cwd: ROOT, stdio: ['ignore', 'ignore', 'inherit'], shell: process.platform === 'win32' });
  const report = JSON.parse(readFileSync(join(out, 'jscpd-report.json'), 'utf8'));
  return report.duplicates.map((d) => ({
    lines: d.lines,
    a: `${posix.join(dir, toPosix(d.firstFile.name))}:${d.firstFile.start}`,
    b: `${posix.join(dir, toPosix(d.secondFile.name))}:${d.secondFile.start}`,
  }));
}

function duplicates() {
  rmSync(OUT_DIR, { recursive: true, force: true });
  return [
    ...duplicatesIn('lib', 'dart', '**/*.g.dart,**/*.freezed.dart,**/*.mocks.dart,**/l10n/**'),
    ...duplicatesIn('functions/src', 'typescript', '**/__tests__/**'),
  ].sort((x, y) => y.lines - x.lines);
}

const keyOf = (a, b) => [a, b].sort().join(' | ');

// One entry per pair of files: moving a block inside a file must not look like a new copy.
export function pairsOf(clones) {
  const pairs = new Map();
  for (const c of clones) {
    const [a, b] = [c.a, c.b].map((p) => p.replace(/:\d+$/, '')).sort();
    const pair = pairs.get(keyOf(a, b)) ?? { a, b, lines: 0, at: [] };
    pair.lines += c.lines;
    pair.at.push(`${c.a} ≈ ${c.b}`);
    pairs.set(keyOf(a, b), pair);
  }
  return pairs;
}

// When three files share a block the tool reports two of the pairs. Clean the file both pairs
// have in common and it reports the third pair instead: the same old copy, not a new one.
export function withFamilies(pairs, known) {
  const rows = new Map(known.map((k) => [keyOf(k.a, k.b), k]));
  const cleaned = known.filter((k) => k.a !== k.b && !pairs.has(keyOf(k.a, k.b)));
  const extra = [];
  for (const [key, pair] of pairs) {
    if (rows.has(key) || pair.a === pair.b) continue;
    const other = (row, file) => (row.a === file ? row.b : row.b === file ? row.a : null);
    for (const left of cleaned) {
      const shared = other(left, pair.a);
      const right = shared && cleaned.find((k) => keyOf(k.a, k.b) === keyOf(shared, pair.b));
      if (!right || pair.lines > Math.min(left.lines, right.lines) + SLACK) continue;
      const from = left.decision === 'lämna' ? right : left;
      extra.push({ a: pair.a, b: pair.b, lines: pair.lines, decision: from.decision, reason: from.reason });
      break;
    }
  }
  return [...known, ...extra];
}

export function compare(pairs, listed) {
  const known = withFamilies(pairs, listed);
  const rows = new Map(known.map((k) => [keyOf(k.a, k.b), k]));
  const fresh = [];
  const grew = [];
  for (const [key, pair] of pairs) {
    const row = rows.get(key);
    if (!row) fresh.push(pair);
    else if (pair.lines > row.lines + SLACK) grew.push({ ...pair, was: row.lines });
  }
  return { fresh, grew, gone: known.filter((k) => !pairs.has(keyOf(k.a, k.b))) };
}

export function updated(pairs, known) {
  return withFamilies(pairs, known)
    .filter((k) => pairs.has(keyOf(k.a, k.b)))
    .map((k) => ({ ...k, lines: Math.min(k.lines, pairs.get(keyOf(k.a, k.b)).lines) }));
}

export function accepted(pairs, known, a, b, reason) {
  const pair = pairs.get(keyOf(a, b));
  if (!pair) throw new Error(`Ingen kopia mätt mellan ${a} och ${b}.`);
  if (!reason || reason.trim().length < 15) throw new Error('Skriv varför kopian ska stå kvar.');
  const rest = known.filter((k) => keyOf(k.a, k.b) !== keyOf(a, b));
  return [...rest, { a: pair.a, b: pair.b, lines: pair.lines, decision: 'lämna', reason: reason.trim() }];
}

const readKnown = () => JSON.parse(readFileSync(KNOWN, 'utf8'));
// One row per line keeps two pull requests that touch different rows from conflicting.
function writeKnown(rows) {
  const sorted = [...rows].sort((x, y) => (keyOf(x.a, x.b) < keyOf(y.a, y.b) ? -1 : 1));
  writeFileSync(KNOWN, `[\n${sorted.map((r) => `  ${JSON.stringify(r)}`).join(',\n')}\n]\n`);
}

function main() {
  const dead = deadCode();
  const clones = duplicates();
  const pairs = pairsOf(clones);
  let known = readKnown();
  const measured = { orphanFiles: dead.orphans.length, testOnlyFiles: dead.testOnly.length };
  let baseline = JSON.parse(readFileSync(BASELINE, 'utf8'));

  if (args.has('--accept')) {
    const [a, b, reason] = argv.slice(argv.indexOf('--accept') + 1);
    known = accepted(pairs, known, toPosix(a ?? ''), toPosix(b ?? ''), reason);
    writeKnown(known);
  }
  if (args.has('--update') || args.has('--update-baseline')) {
    known = updated(pairs, known);
    writeKnown(known);
    baseline = Object.fromEntries(Object.keys(measured).map((k) => [k, Math.min(measured[k], baseline[k])]));
    writeFileSync(BASELINE, `${JSON.stringify(baseline, null, 2)}\n`);
  }

  const { fresh, grew, gone } = compare(pairs, known);
  mkdirSync(join(ROOT, 'build'), { recursive: true });
  writeFileSync(join(ROOT, 'build', 'code_hygiene.json'), JSON.stringify({
    measured, orphans: dead.orphans, testOnly: dead.testOnly, clones, fresh, grew, gone,
  }, null, 2));

  const by = (decision) => known.filter((k) => k.decision === decision && pairs.has(keyOf(k.a, k.b)));
  console.log(`Kopior: ${pairs.size} filpar. Redan bedömda: ${by('lämna').length} ska lämnas, `
    + `${by('slå ihop').length} ska slås ihop, ${by('obedömd').length} obedömda.`);
  console.log('Rapportera inte de bedömda som nya fynd. Besluten står i tools/known_clones.json.');
  for (const k of by('slå ihop')) console.log(`  slå ihop: ${k.a} ≈ ${k.b} (${k.reason})`);
  if (gone.length) console.log(`${gone.length} rader gäller kopior som är borta, ta bort dem med --update.`);
  console.log(`Filer som inget importerar: ${measured.orphanFiles}`);
  console.log(`Filer som bara tester/verktyg använder: ${measured.testOnlyFiles}`);
  for (const f of [...dead.orphans, ...dead.testOnly].slice(0, 5)) console.log(`  oanvänd: ${f}`);

  const problems = [
    ...fresh.map((p) => `NY KOPIA, ${p.lines} rader:\n    ${p.at.join('\n    ')}`),
    ...grew.map((p) => `KOPIAN VÄXTE, ${p.was} → ${p.lines} rader:\n    ${p.at.join('\n    ')}`),
    ...Object.keys(measured).filter((k) => measured[k] > baseline[k])
      .map((k) => `ÖKADE: ${k} ${baseline[k]} → ${measured[k]}`),
  ];
  for (const p of problems) console.error(p);
  if (!args.has('--check')) return;
  if (problems.length) {
    console.error('Använd den befintliga koden, eller flytta blocket till ett gemensamt ställe som båda använder. '
      + 'Sök med: node tools/similar_code.mjs <ord>. Ska kopian verkligen stå kvar (olika saker som råkar likna '
      + 'varandra, eller en fil som bytt namn): node tools/code_hygiene.mjs --accept <fil> <fil> "<skäl>".');
    process.exit(1);
  }
  console.log('Inga nya kopior.');
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) main();
