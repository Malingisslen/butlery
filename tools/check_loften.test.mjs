import { test } from 'node:test';
import assert from 'node:assert/strict';
import { checkLedger, parseLedger } from './check_loften.mjs';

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
