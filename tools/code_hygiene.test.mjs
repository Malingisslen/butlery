import { test } from 'node:test';
import assert from 'node:assert/strict';
import { accepted, compare, pairsOf, updated } from './code_hygiene.mjs';

const clone = (a, b, lines) => ({ a, b, lines });
const known = [
  { a: 'lib/a.dart', b: 'lib/b.dart', lines: 20, decision: 'lämna', reason: 'olika saker' },
  { a: 'lib/c.dart', b: 'lib/d.dart', lines: 40, decision: 'slå ihop', reason: 'samma sak' },
];

test('a new copy is found even when an older, larger one was removed', () => {
  const r = compare(pairsOf([clone('lib/a.dart:1', 'lib/b.dart:9', 20), clone('lib/a.dart:50', 'lib/e.dart:9', 13)]), known);
  assert.deepEqual(r.fresh.map((p) => p.b), ['lib/e.dart']);
  assert.deepEqual(r.gone.map((p) => p.a), ['lib/c.dart']);
});
test('a judged copy that only moved, or is measured in the other order, passes', () => {
  const r = compare(pairsOf([clone('lib/b.dart:300', 'lib/a.dart:7', 21)]), known);
  assert.deepEqual([r.fresh, r.grew], [[], []]);
});
test('a second block between two known files counts as growth', () => {
  const r = compare(pairsOf([clone('lib/a.dart:1', 'lib/b.dart:1', 20), clone('lib/a.dart:90', 'lib/b.dart:90', 14)]), known);
  assert.equal(r.grew[0].lines, 34);
});
test('cleaning one file of three does not make the remaining pair new', () => {
  const family = [
    { a: 'lib/a.dart', b: 'lib/b.dart', lines: 20, decision: 'slå ihop', reason: 'samma sak' },
    { a: 'lib/a.dart', b: 'lib/c.dart', lines: 20, decision: 'slå ihop', reason: 'samma sak' },
  ];
  const left = pairsOf([clone('lib/b.dart:1', 'lib/c.dart:1', 20)]);
  assert.deepEqual(compare(left, family).fresh, []);
  assert.deepEqual(updated(left, family).map((k) => [k.a, k.b, k.decision]), [['lib/b.dart', 'lib/c.dart', 'slå ihop']]);
  assert.equal(compare(pairsOf([clone('lib/b.dart:1', 'lib/c.dart:1', 30)]), family).fresh.length, 1);
  const both = [clone('lib/a.dart:1', 'lib/b.dart:1', 20), clone('lib/a.dart:1', 'lib/c.dart:1', 20)];
  assert.equal(compare(pairsOf([...both, clone('lib/b.dart:1', 'lib/c.dart:1', 20)]), family).fresh.length, 1);
});
test('--update drops what is gone and never raises or adds', () => {
  const rows = updated(pairsOf([clone('lib/a.dart:1', 'lib/b.dart:1', 25), clone('lib/x.dart:1', 'lib/y.dart:1', 25)]), known);
  assert.deepEqual(rows, [known[0]]);
});
test('--accept needs a measured copy and a reason', () => {
  const pairs = pairsOf([clone('lib/x.dart:1', 'lib/y.dart:1', 25)]);
  assert.throws(() => accepted(pairs, known, 'lib/x.dart', 'lib/y.dart', 'ok'), /varför/);
  assert.throws(() => accepted(pairs, known, 'lib/x.dart', 'lib/z.dart', 'två olika saker'), /Ingen kopia/);
  assert.deepEqual(compare(pairs, accepted(pairs, known, 'lib/y.dart', 'lib/x.dart', 'två olika saker')).fresh, []);
});
