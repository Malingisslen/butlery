import { test } from 'node:test';
import assert from 'node:assert/strict';
import { checkChange, checkLedger, parseLedger } from './check_loften.mjs';

const ok = '| X-01 | Löfte | plan.md | BYGGT | lib/a.dart |\n';

test('a complete row passes', () => {
  assert.deepEqual(checkLedger('x.md', ok), []);
});
test('unknown status fails', () => {
  assert.match(checkLedger('x.md', ok.replace('BYGGT', 'KLAR'))[0], /status "KLAR"/);
});
test('missing source fails', () => {
  assert.match(checkLedger('x.md', '| X-01 | Löfte |  | BYGGT | lib/a.dart |\n')[0], /source/);
});
test('missing evidence fails', () => {
  assert.match(checkLedger('x.md', '| X-01 | Löfte | plan.md | EJ BYGGT |  |\n')[0], /needs evidence/);
});
test('SKIPPAD without Malin fails, with her passes', () => {
  const row = '| X-01 | Löfte | plan.md | SKIPPAD | plan sköt upp |\n';
  assert.match(checkLedger('x.md', row)[0], /SKIPPAD/);
  assert.deepEqual(checkLedger('x.md', row.replace('plan sköt upp', 'Malin 2026-12-20, kort cmsg_1')), []);
});
test('duplicate id fails', () => {
  assert.match(checkLedger('x.md', ok + ok)[0], /duplicate/);
});
test('trailing html comment is not a column', () => {
  assert.equal(parseLedger(ok.trim() + ' <!-- c -->\n')[0].cells, 5);
});
import { checkRepo } from './check_loften.mjs';
import { mkdtempSync, mkdirSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

function fixture(ledger, baseline) {
  const root = mkdtempSync(join(tmpdir(), 'loften-'));
  mkdirSync(join(root, 'docs/loften'), { recursive: true });
  mkdirSync(join(root, 'tools'));
  writeFileSync(join(root, 'docs/loften/x.md'), ledger);
  writeFileSync(join(root, 'CLAUDE.md'), '`docs/loften/{x}.md`');
  writeFileSync(join(root, 'tools/loften_baseline.json'), JSON.stringify(baseline));
  return root;
}
const bad = '| X-01 | L | s | SKIPPAD | plan sköt |\n';
const entry = { file: 'x.md', id: 'X-01', rule: 'SKIPPAD is Malin' };

test('a baselined error is suppressed', () => {
  assert.deepEqual(checkRepo(fixture(bad, [entry])).errors, []);
});
test('an unbaselined error fails', () => {
  assert.equal(checkRepo(fixture(bad, [])).errors.length, 1);
});
test('a stale baseline entry fails', () => {
  const good = '| X-01 | L | s | SKIPPAD | Malin 2026-12-20 |\n';
  assert.match(checkRepo(fixture(good, [entry])).errors[0], /delete the entry/);
});

const row = (status, evidence = 'lib/a.dart') => ({ 'docs/loften/x.md': `| X-01 | Löfte | plan.md | ${status} | ${evidence} |\n` });
const change = (over) => checkChange({ before: row('DELVIS'), after: row('DELVIS'), changed: ['lib/a.dart'], text: 'feat: X-01', tracked: new Set(['a.dart']), ...over });

test('an open row named by a code change must be updated', () => {
  assert.match(change({})[0], /X-01: named by this change/);
});
test('an updated, excused, finished or unnamed row passes, and so does a change without code', () => {
  assert.deepEqual(change({ after: row('BYGGT') }), []);
  assert.deepEqual(change({ text: 'feat: X-01\nLoften-unchanged: X-01 waits for a phone' }), []);
  assert.deepEqual(change({ before: row('BYGGT'), after: row('BYGGT') }), []);
  assert.deepEqual(change({ text: 'feat: something else' }), []);
  assert.deepEqual(change({ changed: ['docs/a.md'] }), []);
});
test('a newly built row needs proof that can be checked', () => {
  assert.match(change({ after: row('BYGGT', 'det är klart') })[0], /newly BYGGT/);
  assert.match(change({ after: row('BYGGT', 'lib/borta.dart') })[0], /newly BYGGT/);
  assert.deepEqual(change({ after: row('BYGGT', 'körning 123') }), []);
});
