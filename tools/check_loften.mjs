// Guards the promise ledgers in docs/loften (CLAUDE.md rule 12): a malformed or
// evidence-free row would let a surface count as "done" with nothing behind it.
import { execFileSync } from 'node:child_process';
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

const OPEN = ['DELVIS', 'EJ BYGGT', 'EJ BEVISAT'];
const FILE = /[\w.-]+\.(?:arb|css|csv|dart|html|js|json|md|mjs|py|rules|sh|ts|yaml|yml)\b/g;

// What one pull request did to the ledgers. `before` and `after` map a ledger
// file name to its text, `changed` is the list of paths the request touches,
// `text` its title, description and commit messages, `tracked` the file names
// that exist after it.
export function checkChange({ before, after, changed, text, tracked }) {
  const errors = [];
  const old = new Map(Object.values(before).flatMap(parseLedger).map((r) => [r.id, r]));
  const now = new Map(Object.values(after).flatMap(parseLedger).map((r) => [r.id, r]));
  const touched = (id) => JSON.stringify({ ...old.get(id), line: 0 }) !== JSON.stringify({ ...now.get(id), line: 0 });

  if (changed.some((f) => /^(lib|functions\/src)\//.test(f))) {
    const excused = new Set([...text.matchAll(/^Loften-unchanged:(.*)$/gm)].flatMap((m) => m[1].match(/[A-Z]+-\d+/g) ?? []));
    for (const id of new Set(text.match(/\b[A-Z]+-\d+\b/g) ?? [])) {
      if (!OPEN.includes(old.get(id)?.status) || touched(id) || excused.has(id)) continue;
      errors.push(`${id}: named by this change and still ${old.get(id).status}, but its row is not updated. Update status and evidence in docs/loften, or add a commit line "Loften-unchanged: ${id} <why>"`);
    }
  }

  for (const [id, r] of now) {
    if (r.status !== 'BYGGT' || old.get(id)?.status === 'BYGGT') continue;
    const proof = (r.evidence.match(FILE) ?? []).some((f) => tracked.has(f)) || /golden:|#\d+|körning \d+/.test(r.evidence);
    if (!proof) errors.push(`${id}: newly BYGGT, so the evidence must name a file that exists, a golden, a pull request (#123) or a run (körning 123)`);
  }
  return errors;
}

export function checkPullRequest(base, head, text, root = '.') {
  const git = (...args) => execFileSync('git', args, { cwd: root, encoding: 'utf8', maxBuffer: 1 << 26 });
  const lines = (...args) => git(...args).split('\n').filter(Boolean);
  const ledgers = (rev) => Object.fromEntries(lines('ls-tree', '--name-only', rev, 'docs/loften/').filter((f) => f.endsWith('.md')).map((f) => [f, git('show', `${rev}:${f}`)]));
  return checkChange({
    before: ledgers(base),
    after: ledgers(head),
    changed: lines('diff', '--name-only', base, head),
    text,
    tracked: new Set(lines('ls-tree', '-r', '--name-only', head).map((f) => f.split('/').pop())),
  });
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const { files, errors } = checkRepo('.');
  const pr = process.argv.indexOf('--pr');
  if (pr >= 0) errors.push(...checkPullRequest(process.argv[pr + 1], process.argv[pr + 2], process.env.PR_TEXT ?? ''));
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
