// Guards the promise ledgers in docs/loften (CLAUDE.md rule 12): a malformed or
// evidence-free row would let a surface count as "done" with nothing behind it.
import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';

export const STATUSES = ['BYGGT', 'DELVIS', 'EJ BYGGT', 'EJ BEVISAT', 'SKIPPAD'];
const ROW = /^\|\s*([A-Z]+-\d+)\s*\|(.*)$/;

export function parseLedger(text) {
  const rows = [];
  text.split('\n').forEach((line, i) => {
    const m = ROW.exec(line);
    if (!m) return;
    const body = line.replace(/<!--.*?-->/g, '').trim().replace(/^\||\|$/g, '');
    const cells = body.split('|').map((c) => c.trim());
    rows.push({ line: i + 1, id: cells[0], promise: cells[1], source: cells[2], status: cells[3], evidence: cells.slice(4).join('|').trim(), cells: cells.length });
  });
  return rows;
}

export function checkLedger(name, text) {
  const errors = [];
  const rows = parseLedger(text);
  if (rows.length === 0) errors.push(`${name}: no promise rows found`);
  const seen = new Set();
  let prefix = null;
  for (const r of rows) {
    const at = `${name}:${r.line} ${r.id}`;
    if (r.cells < 5) errors.push(`${at}: expected 5 columns (ID, Löfte, Källa, Status, Bevis/Saknas), got ${r.cells}`);
    if (seen.has(r.id)) errors.push(`${at}: duplicate id`);
    seen.add(r.id);
    const p = r.id.split('-')[0];
    if (prefix === null) prefix = p;
    else if (p !== prefix) errors.push(`${at}: id prefix ${p} differs from ${prefix}`);
    if (!STATUSES.includes(r.status)) errors.push(`${at}: status "${r.status}" is not one of ${STATUSES.join(', ')}`);
    if (!r.promise) errors.push(`${at}: empty promise`);
    if (!r.source) errors.push(`${at}: a promise needs its source (plan file, card or message)`);
    if (!r.evidence) errors.push(`${at}: ${r.status} needs evidence or what is missing`);
    if (r.status === 'SKIPPAD' && !/Malin[^|]{0,40}\d{4}-\d{2}-\d{2}/.test(r.evidence + ' ' + r.source)) errors.push(`${at}: SKIPPAD is Malin's decision; name her and the date`);
  }
  return errors;
}

export function checkRepo(root = '.') {
  const dir = join(root, 'docs/loften');
  const files = readdirSync(dir).filter((f) => f.endsWith('.md')).sort();
  const claude = readFileSync(join(root, 'CLAUDE.md'), 'utf8');
  const errors = [];
  const baseline = JSON.parse(readFileSync(join(root, 'tools/loften_baseline.json'), 'utf8'));
  const used = new Set();
  const covered = (e) => baseline.findIndex((b, i) => e.startsWith(`${b.file}:`) && e.includes(` ${b.id}: `) && e.includes(b.rule) && (used.add(i), true)) >= 0;
  for (const f of files) {
    errors.push(...checkLedger(f, readFileSync(join(dir, f), 'utf8')).filter((e) => !covered(e)));
    const base = f.replace(/\.md$/, '');
    if (!new RegExp(`[{,]${base}[,}]`).test(claude)) errors.push(`CLAUDE.md rule 12 does not list ${f}`);
  }
  baseline.forEach((b, i) => { if (!used.has(i)) errors.push(`loften_baseline.json: ${b.file} ${b.id} no longer fails; delete the entry`); });
  return { files, errors };
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const { files, errors } = checkRepo('.');
  if (process.argv.includes('--count')) {
    for (const f of files) {
      const rows = parseLedger(readFileSync(join('docs/loften', f), 'utf8'));
      const n = Object.fromEntries(STATUSES.map((s) => [s, rows.filter((r) => r.status === s).length]));
      console.log(f, rows.length, JSON.stringify(n));
    }
  }
  if (errors.length) {
    console.error(errors.join('\n'));
    process.exit(1);
  }
  console.log(`loften ok: ${files.length} ledgers`);
}
