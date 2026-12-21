import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import {
  parseExports, parseNameList, parseLiveFunctions, parseLiveTtls, declaredTtls,
  checkRef, checkFunctions, checkTtls,
} from '../production_guard.mjs';

const REPO = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const read = (f) => fs.readFileSync(path.join(REPO, f), 'utf8');
const S = (...n) => new Set(n);
const ttlRow = (n) => ({ name: `projects/p/databases/(default)/collectionGroups/${n.split('.')[0]}/fields/${n.split('.')[1]}` });

test('exports: multi-line blocks and aliases are read, comments are not', () => {
  const names = parseExports('// export { ghost } from "./g";\n/* export { old } */\nexport {\n  a, // note\n  b as c,\n} from "./x";\nexport { d } from "./d";\nexport const e = onCall(\n  {});\n');
  assert.deepEqual([...names].sort(), ['a', 'c', 'd', 'e']);
});

test('exports: an unreadable form stops instead of counting as nothing', () => {
  for (const src of ['export * from "./x";', 'export let f = 1;', 'export const { f, g } = h;', 'export default f;', 'export { type T } from "./x";', '']) {
    assert.throws(() => parseExports(src), undefined, src);
  }
});

test('live lists: an error text, an empty list and a broken row all stop', () => {
  for (const bad of ['Error: no access', '{"status":"error"}', '{"result":[]}', '{"result":[{"region":"x"}]}']) {
    assert.throws(() => parseLiveFunctions(bad), undefined, bad);
  }
  for (const bad of ['ERROR', '[]', '[{"name":"x"}]']) assert.throws(() => parseLiveTtls(bad), undefined, bad);
});

test('ref: only main', () => {
  assert.equal(checkRef('refs/heads/main').length, 0);
  assert.equal(checkRef('refs/heads/claude/x').length, 1);
  assert.equal(checkRef(undefined).length, 1);
});

test('functions: a live function gone from the code stops a whole deploy', () => {
  const base = { exported: S('a'), retired: S('old'), only: [] };
  assert.match(checkFunctions({ ...base, live: S('a', 'gone') })[0], /DELETE.*gone/);
  assert.equal(checkFunctions({ ...base, live: S('a', 'old') }).length, 0);
});

test('functions: naming a live but unexported function stops, naming an exported one does not', () => {
  const base = { exported: S('a'), retired: S(), live: S('a', 'gone') };
  assert.match(checkFunctions({ ...base, only: ['gone'] })[0], /Not exported.*gone/);
  assert.equal(checkFunctions({ ...base, only: ['a'] }).length, 0);
});

test('functions: a name both exported and retired stops', () => {
  assert.match(checkFunctions({ exported: S('a'), retired: S('a'), live: S('a'), only: ['a'] })[0], /also in retired/);
});

test('ttl: new and lost policies stop until named exactly', () => {
  const args = { declared: S('x.e', 'new.e'), live: S('x.e', 'lost.e') };
  assert.equal(checkTtls({ ...args, accepted: S() }).length, 2);
  assert.equal(checkTtls({ ...args, accepted: S('new.e') }).length, 1);
  assert.equal(checkTtls({ ...args, accepted: S('new.e', 'lost.e') }).length, 0);
});

test('the real files are readable and consistent', () => {
  const exported = parseExports(read('functions/src/index.ts'));
  const retired = parseNameList(read('scripts/retired_functions.txt'));
  assert.ok(exported.has('structureRecipe') && exported.has('onUserDeleted'));
  assert.ok(retired.has('detectLapsedUsers'));
  assert.deepEqual([...retired].filter((n) => exported.has(n)), []);
  assert.ok(declaredTtls(read('firestore.indexes.json')).has('trash.expireAt'));
});

// The whole script, with stand-ins for the two command-line tools.
function runScript({ functions, ttls, env }) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'guard-'));
  const fake = (name, out) => {
    fs.writeFileSync(path.join(dir, `${name}.out`), out ?? '');
    fs.writeFileSync(path.join(dir, name), `#!/bin/sh\n${out == null ? 'exit 1' : `cat "${dir}/${name}.out"`}\n`, { mode: 0o755 });
  };
  fake('firebase', functions);
  fake('gcloud', ttls);
  const r = spawnSync(process.execPath, [path.join(REPO, 'scripts/production_guard.mjs')], {
    encoding: 'utf8',
    env: { PATH: `${dir}:${process.env.PATH}`, FIREBASE_PROJECT_ID: 'demo-x', GITHUB_REF: 'refs/heads/main', DEPLOY_TARGET: 'all', ...env },
  });
  fs.rmSync(dir, { recursive: true });
  return r;
}
const liveFns = (...extra) => JSON.stringify({ status: 'success', result: [...parseExports(read('functions/src/index.ts')), ...extra].map((id) => ({ id })) });
const liveTtls = (...drop) => JSON.stringify([...declaredTtls(read('firestore.indexes.json'))].filter((n) => !drop.includes(n)).map(ttlRow));

test('script: passes when nothing would be deleted', () => {
  const r = runScript({ functions: liveFns('detectLapsedUsers'), ttls: liveTtls() });
  assert.equal(r.status, 0, r.stderr);
});

test('script: stops for each reason', () => {
  const cases = {
    'would DELETE': { functions: liveFns('ghost'), ttls: liveTtls() },
    'New TTL': { functions: liveFns(), ttls: liveTtls('trash.expireAt') },
    'only from main': { functions: liveFns(), ttls: liveTtls(), env: { GITHUB_REF: 'refs/heads/x' } },
    'could not check': { functions: null, ttls: liveTtls() },
    'gcloud firestore': { functions: liveFns(), ttls: null },
    'are required': { functions: liveFns(), ttls: liveTtls(), env: { DEPLOY_TARGET: '' } },
  };
  for (const [text, input] of Object.entries(cases)) {
    const r = runScript(input);
    assert.equal(r.status, 1, text);
    assert.match(r.stderr, new RegExp(text), text);
  }
});

test('script: a stray functions_only does not switch off the check for target all', () => {
  const r = runScript({ functions: liveFns('ghost'), ttls: liveTtls(), env: { FUNCTIONS_ONLY: 'structureRecipe' } });
  assert.equal(r.status, 1);
});

test('workflow: the guard runs before anything is deleted or deployed, and indexes never get --force', () => {
  const yml = read('.github/workflows/deploy-firebase.yml');
  const guard = yml.indexOf('node scripts/production_guard.mjs');
  assert.ok(guard > 0);
  assert.ok(guard < yml.indexOf('firebase functions:delete "$f"'));
  assert.ok(guard < yml.indexOf('firebase deploy --only "$t"'));
  assert.match(yml, /firestore:indexes\) force=\(\) ;;/);
  assert.doesNotMatch(yml, /deploy_one "firestore"/);
});

test('the rollback step never deploys indexes, which the guard has not checked in their older form', () => {
  const yml = read('.github/workflows/deploy-firebase.yml');
  const step = yml.slice(yml.indexOf('- name: Auto-rollback'), yml.indexOf('- name: Upload rollback baseline'));
  assert.match(step, /firebase deploy --only firestore:rules/);
  assert.doesNotMatch(step, /firestore:indexes|--only firestore |--only firestore,|checkout[^\n]*firestore\.indexes/);
});
