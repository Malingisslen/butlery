import { test } from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { ALIKE, parts, readLib, search, similarFiles } from './similar_code.mjs';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const lib = readLib();
const BOX = 'lib/widgets/common/butlery_search_box.dart';

test('a renamed copy points at the file it was copied from', () => {
  const source = lib.find((f) => f.path === BOX).source.replaceAll('ButlerySearchBox', 'MenuFinder');
  const top = similarFiles({ path: 'lib/widgets/menu/menu_finder.dart', source }, lib)[0];
  assert.equal(top.path, BOX);
  assert.ok(top.code >= ALIKE, `${top.code}`);
});
test('search finds a shared part by its words', () => {
  assert.ok(search('sheet header', lib).slice(0, 5).some((p) => p.name === 'ButlerySheetHeader'));
});
test('parts reads the name and its doc line', () => {
  assert.deepEqual(parts('/// One row.\n@immutable\nclass FooRow extends X {}\n'), [{ name: 'FooRow', line: 3, doc: 'One row.' }]);
});

const gate = (path, content, session) => spawnSync('node', ['.claude/hooks/reuse-gate.mjs'], {
  cwd: ROOT,
  encoding: 'utf8',
  input: JSON.stringify({ session_id: session, cwd: ROOT, tool_input: { file_path: resolve(ROOT, path), content } }),
}).stdout;

test('the gate stops a lookalike once, then lets it through', () => {
  const session = `t${process.pid}`;
  const content = readFileSync(resolve(ROOT, BOX), 'utf8');
  const first = JSON.parse(gate('lib/widgets/menu/menu_finder.dart', content, session));
  assert.equal(first.decision, 'block');
  assert.match(first.reason, /butlery_search_box/);
  assert.equal(gate('lib/widgets/menu/menu_finder.dart', content, session), '');
});
test('the gate ignores existing files, tests and files unlike anything else', () => {
  const content = readFileSync(resolve(ROOT, BOX), 'utf8');
  assert.equal(gate(BOX, content, 'x1'), '');
  assert.equal(gate('test/unit/foo_test.dart', content, 'x2'), '');
  assert.equal(gate('lib/utils/moon_phase.dart', 'double moonPhase(int julianDay) => (julianDay % 29.53) / 29.53;\n', 'x3'), '');
});
