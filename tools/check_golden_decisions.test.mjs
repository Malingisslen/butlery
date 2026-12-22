import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, mkdirSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { check, goldenName, touchedRows } from './check_golden_decisions.mjs';

const png = (n) => `test/views/golden_linux/goldens/${n}.png`;
const row = (id, source, evidence) => `| ${id} | Löfte | ${source} | BYGGT | ${evidence} |\n`;
const malin = 'Malin 2026-12-22, kort';

test('light and dark share a name, fixtures are no goldens', () => {
  assert.equal(goldenName(png('hem_dark')), 'hem');
  assert.equal(goldenName('test/widget/menu/goldens/veckobild.png'), 'veckobild');
  assert.equal(goldenName('test/views/golden_linux/fixtures/pasta.png'), null);
});
test('a golden without a row fails', () => {
  assert.deepEqual(check([png('hem_light')], []).missing, ['hem']);
});
test('a row for another golden does not cover it', () => {
  const rows = touchedRows('', row('U-1', malin, '`golden:hem_200`'));
  assert.deepEqual(check([png('hem_light')], rows).missing, ['hem']);
});
test('a pattern covers several goldens', () => {
  const rows = touchedRows('', row('U-1', malin, '`golden:hem*`'));
  assert.deepEqual(check([png('hem_light'), png('hem_200_dark'), png('meny_light')], rows).missing, ['meny']);
});
test('an old row left as it was does not count', () => {
  const old = row('U-1', malin, '`golden:hem`');
  assert.deepEqual(touchedRows(old, old + row('U-2', malin, 'x')).map((r) => r.id), ['U-2']);
});
test('a technical source passes and is reported', () => {
  const r = check([png('hem_light')], touchedRows('', row('U-1', 'Teknisk: ny Flutter', '`golden:hem`')));
  assert.deepEqual([r.missing, r.technical], [[], ['hem (U-1)']]);
});

test('run on real revisions: fails without the row, passes with it', () => {
  const cwd = mkdtempSync(join(tmpdir(), 'golden-'));
  const env = Object.fromEntries(Object.entries(process.env).filter(([k]) => !k.startsWith('GIT_')));
  const git = (...a) => execFileSync('git', ['-c', 'user.name=t', '-c', 'user.email=t@t', '-c', 'commit.gpgsign=false', '-c', 'core.hooksPath=/dev/null', ...a], { cwd, env, encoding: 'utf8' });
  const save = (files) => {
    for (const [f, s] of Object.entries(files)) {
      mkdirSync(dirname(join(cwd, f)), { recursive: true });
      writeFileSync(join(cwd, f), s);
    }
    git('add', '.');
    git('commit', '-qm', 'x');
  };
  const guard = () => {
    try {
      execFileSync('node', [join(import.meta.dirname, 'check_golden_decisions.mjs'), 'HEAD^', 'HEAD'], { cwd, env, stdio: 'pipe' });
      return 0;
    } catch (e) {
      return e.status;
    }
  };
  git('init', '-q');
  save({ [png('hem_light')]: 'a' });
  save({ [png('hem_light')]: 'b' });
  assert.equal(guard(), 1);
  save({ [png('hem_light')]: 'c', 'docs/loften/utseende.md': row('U-1', malin, '`golden:hem`') });
  assert.equal(guard(), 0);
});
