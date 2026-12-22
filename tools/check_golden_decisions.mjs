// A golden is taken from the app, so it cannot show that the app drifted from what
// Malin chose. A PR that adds, changes or deletes a golden must therefore add or
// change a row in docs/loften whose last column holds `golden:<name>`; the row's
// source column says which decision the new picture follows.
//   node tools/check_golden_decisions.mjs <base> <head>
import { execFileSync } from 'node:child_process';
import { parseLedger } from './check_loften.mjs';

const GOLDEN = /^test\/(?:.+\/)?goldens\/(?:.+\/)?([^/]+)\.png$/;
const REF = /`golden:([\w*-]+)`/g;
const TECHNICAL = /^Teknisk:\s*\S/;

/** `test/…/goldens/hem_dark.png` → `hem`; null for any other file. */
export function goldenName(path) {
  const m = GOLDEN.exec(path);
  return m ? m[1].replace(/_(light|dark)$/, '') : null;
}

/** Rows of [after] that are new or differ from the same id in [before]. */
export function touchedRows(before, after) {
  const key = (r) => [r.promise, r.source, r.status, r.evidence].join('|');
  const old = new Map(parseLedger(before).map((r) => [r.id, key(r)]));
  return parseLedger(after).filter((r) => old.get(r.id) !== key(r));
}

export function check(changedPaths, rows) {
  const names = [...new Set(changedPaths.map(goldenName).filter(Boolean))].sort();
  const refs = rows.flatMap((row) => [...row.evidence.matchAll(REF)].map((m) => ({
    row,
    pattern: new RegExp(`^${m[1].replaceAll('*', '.*')}$`),
  })));
  const missing = [];
  const technical = [];
  for (const name of names) {
    const hits = refs.filter((r) => r.pattern.test(name)).map((r) => r.row);
    if (hits.length === 0) missing.push(name);
    else if (hits.every((r) => TECHNICAL.test(r.source))) technical.push(`${name} (${hits.map((r) => r.id).join(', ')})`);
  }
  return { names, missing, technical };
}

function git(...args) {
  return execFileSync('git', args, { encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
}

export function run(base, head) {
  const diff = git('diff', '--name-only', '--no-renames', '-z', base, head).split('\0').filter(Boolean);
  const ledgers = (ref) => new Set(git('ls-tree', '-r', '-z', '--name-only', ref, 'docs/loften/').split('\0'));
  const inBase = ledgers(base);
  const inHead = ledgers(head);
  const rows = diff
    .filter((f) => f.endsWith('.md') && inHead.has(f))
    .flatMap((f) => touchedRows(inBase.has(f) ? git('show', `${base}:${f}`) : '', git('show', `${head}:${f}`)));
  return check(diff, rows);
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const [base, head] = process.argv.slice(2);
  if (!base || !head) {
    console.error('usage: node tools/check_golden_decisions.mjs <base> <head>');
    process.exit(2);
  }
  const { names, missing, technical } = run(base, head);
  if (technical.length) console.log(`Changed for a technical reason only, look at the pictures: ${technical.join(', ')}`);
  if (missing.length) {
    console.error(`These goldens changed without a decision behind them: ${missing.join(', ')}

Add or update the row in docs/loften that the change follows, in this PR, and put
\`golden:<name>\` (without _light/_dark; * is allowed) in its last column.
  - Malin decided it: the source column names the card or message and the date.
  - Nothing about the look was decided (new Flutter version, new test data): the
    source column starts with "Teknisk:" and says why. Use utseende.md.
  - Otherwise the look must not change: fix the app, or ask Malin first.
Rule: .claude/rules/design-system.md, "What a view is measured against".`);
    process.exit(1);
  }
  console.log(`golden decisions ok: ${names.length} goldens changed`);
}
