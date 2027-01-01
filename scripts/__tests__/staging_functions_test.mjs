// Run: node --test scripts/__tests__/staging_functions_test.mjs
// Needs functions/node_modules (TypeScript reads the code).
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { fingerprints, productionPackages, selectFunctions } from '../staging_functions_plan.mjs';
import {
  confirmedNames, deployInBatches, goneFunctions, notReadyNames, parseLive, parseReady, readState, requireStaging,
} from '../staging_functions_deploy.mjs';

const REPO = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');

const BASE = {
  'src/index.ts': `import { setGlobalOptions } from "firebase-functions/v2/options";
import { make } from "pkg";
import "./boot";
import { helper } from "./helper";
import { other } from "./other";
setGlobalOptions({ maxInstances: 3 });
export { alpha } from "./alpha";
export { inner as beta } from "./beta";
export const gamma = make(() => helper());
export const delta = make(() => other());
`,
  'src/alpha.ts': 'import { shared } from "./lib/shared";\nexport const alpha = shared;\n',
  'src/beta.ts': 'export const inner = async () => (await import("./lazy")).lazy;\n',
  'src/lazy.ts': 'export const lazy = 1;\n',
  'src/helper.ts': 'export const helper = () => 1;\n',
  'src/other.ts': 'export const other = () => 1;\n',
  'src/lib/shared.ts': 'export const shared = 1;\n',
  'src/boot.ts': 'globalThis.x = 1;\n',
  'src/alpha.test.ts': 'test;\n',
  'package.json': JSON.stringify({ scripts: { a: 'x' }, dependencies: { p: '1' }, engines: { node: '22' } }),
  'package-lock.json': JSON.stringify({ packages: { '': {}, 'node_modules/p': { version: '1' }, 'node_modules/t': { version: '1', dev: true } } }),
  'tsconfig.json': JSON.stringify({ compilerOptions: { target: 'es2022' } }),
  'firebase.json': JSON.stringify({ functions: { runtime: 'nodejs22', predeploy: ['a'] } }),
};
const index = (from, to) => ({ 'src/index.ts': BASE['src/index.ts'].replace(from, to) });

function checkout(t, change = {}) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'plan-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  for (const [f, text] of Object.entries({ ...BASE, ...change })) {
    const file = path.join(dir, f === 'firebase.json' ? '' : 'functions', f);
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(file, text);
  }
  fs.symlinkSync(path.join(REPO, 'functions/node_modules'), path.join(dir, 'functions/node_modules'), 'junction');
  return dir;
}

function changed(t, change) {
  const before = fingerprints(checkout(t));
  const after = fingerprints(checkout(t, change));
  return [...after].filter(([n, h]) => before.get(n) !== h).map(([n]) => n).sort().join();
}

const ALL = 'alpha,beta,delta,gamma';
const BASE_PACKAGE = BASE['package.json'];
for (const [name, change, want] of [
  ['nothing', {}, ''],
  ['a module reached through another', { 'src/lib/shared.ts': 'export const shared = 2;\n' }, 'alpha'],
  ['a module imported at run time', { 'src/lazy.ts': 'export const lazy = 2;\n' }, 'beta'],
  ['a module only one inline function uses', { 'src/helper.ts': 'export const helper = () => 2;\n' }, 'gamma'],
  ['one inline function', { 'src/index.ts': BASE['src/index.ts'].replace('() => other()', '() => other() + 1') }, 'delta'],
  ['the global options', { 'src/index.ts': BASE['src/index.ts'].replace('maxInstances: 3', 'maxInstances: 4') }, ALL],
  ['a module imported only for its effect', { 'src/boot.ts': 'globalThis.x = 2;\n' }, ALL],
  ['the package an inline function is made with', index('from "pkg"', 'from "pkg/v2"'), 'delta,gamma'],
  ['which export of a module is used', index('{ helper }', '{ better as helper }'), 'gamma'],
  ['which export is published', index('{ inner as beta }', '{ other as beta }'), 'beta'],
  ['the runtime', { 'firebase.json': JSON.stringify({ functions: { runtime: 'nodejs24', predeploy: ['a'] } }) }, ALL],
  ['a predeploy step', { 'firebase.json': JSON.stringify({ functions: { runtime: 'nodejs22', predeploy: ['b'] } }) }, ''],
  ['the Node version', { 'package.json': BASE_PACKAGE.replace('"22"', '"24"') }, ALL],
  ['a new export', { 'src/index.ts': `${BASE['src/index.ts']}export { shared } from "./lib/shared";\n` }, 'shared'],
  ['a comment', { 'src/lib/shared.ts': '// why\nexport const shared = 1;\n' }, ''],
  ['a type', { 'src/lib/shared.ts': 'export type T = string;\nexport const shared = 1;\n' }, ''],
  ['a test', { 'src/alpha.test.ts': 'other;\n' }, ''],
  ['a package script', { 'package.json': JSON.stringify({ scripts: { a: 'y' }, dependencies: { p: '1' }, engines: { node: '22' } }) }, ''],
  ['a test tool', { 'package-lock.json': BASE['package-lock.json'].replace('"version":"1","dev"', '"version":"2","dev"') }, ''],
  ['a production package', { 'package-lock.json': BASE['package-lock.json'].replace('"version":"1"', '"version":"2"') }, ALL],
  ['the compiler options', { 'tsconfig.json': JSON.stringify({ compilerOptions: { target: 'es2023' } }) }, ALL],
]) {
  test(`changing ${name} selects: ${want || 'nothing'}`, (t) => assert.equal(changed(t, change), want));
}

test('an import that cannot be found throws', (t) => {
  assert.throws(() => fingerprints(checkout(t, { 'src/alpha.ts': 'import "./gone";\nexport const alpha = 1;\n' })), /cannot resolve/);
});

test('a deployed module that reads a file throws', (t) => {
  assert.throws(() => fingerprints(checkout(t, { 'src/helper.ts': 'import fs from "fs";\nexport const helper = () => fs.readFileSync("x");\n' })), /cannot follow/);
});

test('only a direct lazy production package is covered by the lockfile', (t) => {
  const helper = (expr) => ({ 'src/helper.ts': `export const helper = () => ${expr};\n` });
  assert.equal(changed(t, helper('require("p")')), 'gamma');
  for (const expr of ['require("./lazy")', 'require(name)', 'require("t")', 'require("p/sub")', 'require']) {
    assert.throws(() => fingerprints(checkout(t, helper(expr))), /cannot follow/, expr);
  }
});

test('the real code can be read', () => {
  const prints = fingerprints(REPO);
  assert.ok(prints.has('schedulerTick') && prints.has('onRatingCreated'));
  assert.ok(new Set(prints.values()).size > 1);
});

test('production packages leave out the root and test tools', () => {
  assert.deepEqual(productionPackages(JSON.parse(BASE['package-lock.json'])), ['node_modules/p@1@']);
});

test('selects new, changed and not Ready functions, and nothing else', () => {
  const wanted = new Map(Object.entries({ same: '1', edited: '2', fresh: '1', broken: '1', unknown: '1' }));
  const args = {
    wanted, landed: { same: '1', edited: '1', fresh: '1', broken: '1' },
    live: new Map([['same'], ['edited'], ['broken'], ['unknown']]), notReady: new Set(['broken']),
  };
  assert.deepEqual([...selectFunctions(args)], [['edited', 'changed'], ['fresh', 'new'], ['broken', 'not ready'], ['unknown', 'changed']]);
  assert.equal(selectFunctions({ ...args, all: true }).size, 5);
});

test('reads the CLI, the function list and the service list', () => {
  const out = '\u001b[32m✔  functions[aB(europe-west1)]\u001b[39m Successful update operation.\n✔  functions[c(europe-west1)] Successful create operation.\n⚠  functions: failed to update function projects/x/functions/d';
  assert.deepEqual([...confirmedNames(out)], ['aB', 'c']);
  const live = parseLive(JSON.stringify({ result: [
    { id: 'aB', platform: 'gcfv2', runServiceId: 'ab' }, { id: 'c', platform: 'gcfv2' }, { id: 'old', platform: 'gcfv1' }] }));
  const ready = parseReady(JSON.stringify([
    { metadata: { name: 'ab' }, status: { conditions: [{ type: 'Ready', status: 'True' }] } },
    { metadata: { name: 'c' }, status: { conditions: [{ type: 'Ready', status: 'Unknown' }] } }]));
  assert.deepEqual([...notReadyNames(live, ready)], ['c']);
  assert.throws(() => parseLive('{"status":"error"}'), /unreadable/);
});

test('deletes only what this code once deployed', () => {
  const f = (id, over = {}) => ({ id, codebase: 'default', region: 'europe-west1', labels: { 'deployment-tool': 'cli-firebase--action' }, ...over });
  const json = JSON.stringify({ result: [f('kept'), f('old'), f('ext', { labels: {} }), f('far', { region: 'us-central1' }), f('otherbase', { codebase: 'x' })] });
  assert.deepEqual(goneFunctions(json, new Map([['kept', '1']])), { remove: ['old'], foreign: ['ext', 'far', 'otherbase'] });
});

test('refuses every project except staging', () => {
  const rc = JSON.stringify({ projects: { staging: 's', production: 'p' } });
  requireStaging('s', rc);
  for (const p of ['p', '', undefined]) assert.throws(() => requireStaging(p, rc), /only to staging/);
  assert.throws(() => requireStaging(undefined, '{"projects":{}}'), /only to staging/);
});

test('the script itself stops for production before it runs anything', () => {
  const { projects } = JSON.parse(fs.readFileSync(path.join(REPO, '.firebaserc'), 'utf8'));
  const r = spawnSync(process.execPath, [path.join(REPO, 'scripts/staging_functions_deploy.mjs')], {
    encoding: 'utf8', env: { PATH: '', FIREBASE_PROJECT_ID: projects.production, STATE_FILE: 'x' } });
  assert.equal(r.status, 1);
  assert.match(r.stderr, /only to staging/);
});

test('a missing state file means that nothing has landed', () => assert.deepEqual(readState('/nonexistent'), {}));

/** Fake project: `behave(name, attempt)` → 'ok', 'refused' (429) or 'broken' (not Ready). */
function fake(names, behave) {
  const tries = {}, batches = [], saves = [], broken = new Set();
  let clock = 0;
  const io = {
    deploy: async (batch) => {
      batches.push(batch);
      clock += 1;
      let output = '';
      for (const n of batch) {
        const how = behave(n, (tries[n] = (tries[n] || 0) + 1));
        if (how === 'refused') continue;
        output += `✔  functions[${n}(europe-west1)] Successful update operation.\n`;
        if (how === 'broken') broken.add(n); else broken.delete(n);
      }
      return { ok: true, output };
    },
    observe: async () => ({ live: new Map(names.map((n) => [n, n])), ready: new Set(names.filter((n) => !broken.has(n))) }),
    save: (landed) => saves.push({ ...landed }),
    sleep: async () => {},
    now: () => clock,
    log: () => {},
  };
  return { io, batches, saves, wanted: new Map(names.map((n) => [n, `new-${n}`])) };
}
const NAMES = ['a', 'b', 'c', 'd', 'e'];

test('retries what was refused or not Ready, in smaller batches', async () => {
  const f = fake(NAMES, (n, i) => (i > 1 ? 'ok' : { b: 'refused', d: 'broken' }[n] || 'ok'));
  const landed = {};
  assert.deepEqual(await deployInBatches({ names: NAMES, landed, rounds: [3, 1], ...f }), []);
  assert.deepEqual(f.batches, [['a', 'b', 'c'], ['d', 'e'], ['b'], ['d']]);
  assert.equal(Object.keys(landed).length, 5);
});

test('what never lands is returned and is not recorded, even when the CLI says ok', async () => {
  const f = fake(NAMES, (n) => ({ b: 'refused', d: 'broken' }[n] || 'ok'));
  const landed = { b: 'old', d: 'old' };
  assert.deepEqual(await deployInBatches({ names: NAMES, landed, rounds: [3, 1], ...f }), ['b', 'd']);
  assert.deepEqual(Object.keys(landed).sort(), ['a', 'c', 'e']);
});

test('a name leaves the state before it is sent', async () => {
  const f = fake(['a'], () => 'ok');
  await deployInBatches({ names: ['a'], landed: { a: 'old' }, rounds: [1], ...f });
  assert.deepEqual(f.saves[0], {});
});

test('stops when two batches in a row send nothing, and at the deadline', async () => {
  const dead = fake(NAMES, () => 'refused');
  assert.deepEqual(await deployInBatches({ names: NAMES, landed: {}, rounds: [2, 1], ...dead }), NAMES);
  assert.equal(dead.batches.length, 2);
  const slow = fake(NAMES, () => 'ok');
  assert.deepEqual(await deployInBatches({ names: NAMES, landed: {}, rounds: [2], deadline: 1, ...slow }), ['e']);
});

/** Runs the real script against this repository's code, with a fake `firebase`, `gcloud` and `npm`. */
function runScript(t, { env = {}, landed = {}, deleteWorks = true, retired = ['retiredOne'] }) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'deploy-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const prints = fingerprints(REPO);
  const entry = (id) => ({ id, platform: 'gcfv2', codebase: 'default', region: 'europe-west1', labels: { 'deployment-tool': 'cli-firebase' } });
  const at = (f) => path.join(dir, f);
  fs.writeFileSync(at('live.json'), JSON.stringify([...prints.keys(), ...retired].map(entry)));
  fs.writeFileSync(at('state.json'), JSON.stringify({ landed: landed === 'current' ? Object.fromEntries(prints) : landed }));
  fs.writeFileSync(at('calls'), '');
  const bin = (name, body) => fs.writeFileSync(at(name), `#!${process.execPath}\nconst fs = require('fs'); const a = process.argv.slice(2); const D = ${JSON.stringify(dir)};
const live = () => JSON.parse(fs.readFileSync(D + '/live.json', 'utf8'));\n${body}`, { mode: 0o755 });
  bin('npm', '');
  bin('gcloud', "console.log(JSON.stringify(live().map((f) => ({ metadata: { name: f.id.toLowerCase() }, status: { conditions: [{ type: 'Ready', status: 'True' }] } }))));");
  bin('firebase', `if (a[0] === 'functions:list') console.log(JSON.stringify({ status: 'success', result: live() }));
if (a[0] === 'functions:delete') { fs.appendFileSync(D + '/calls', 'delete ' + a[1] + '\\n'); if (${deleteWorks}) fs.writeFileSync(D + '/live.json', JSON.stringify(live().filter((f) => f.id !== a[1]))); }
if (a[0] === 'deploy') { const names = a[a.indexOf('--only') + 1].split(',').map((n) => n.replace('functions:', ''));
  fs.appendFileSync(D + '/calls', 'deploy ' + names.length + '\\n'); for (const n of names) console.log('functions[' + n + '(europe-west1)] Successful update operation.'); }`);
  const { projects } = JSON.parse(fs.readFileSync(path.join(REPO, '.firebaserc'), 'utf8'));
  // A PATH prefix cannot isolate shell commands on Windows. Dispatch only
  // to our test programs, with no fallback to installed tools on any host.
  const fixture = at('tools.cjs');
  fs.writeFileSync(fixture, `
    const child = require('node:child_process');
    const run = child.spawnSync;
    child.spawnSync = (command, args, options) => {
      if (command.startsWith('npm ')) {
        return run(process.execPath, [${JSON.stringify(at('npm'))}], { encoding: 'utf8' });
      }
      if (command !== 'gcloud' && command !== 'firebase') throw Error('Unexpected tool: ' + command);
      const file = require('node:path').join(__dirname, command);
      return run(process.execPath, [file, ...args], { ...options, shell: false });
    };
    require('node:module').syncBuiltinESMExports();
  `);
  const r = spawnSync(process.execPath, ['--require', fixture, path.join(REPO, 'scripts/staging_functions_deploy.mjs')], {
    encoding: 'utf8', env: { PATH: dir, FIREBASE_PROJECT_ID: projects.staging, STATE_FILE: at('state.json'), DEPLOY_TARGET: 'functions', ...env } });
  return { ...r, prints, calls: fs.readFileSync(at('calls'), 'utf8').trim().split('\n'), state: readState(at('state.json')) };
}

test('a first run sends everything, deletes the retired function and records all', (t) => {
  const r = runScript(t, {});
  assert.equal(r.status, 0, r.stderr);
  assert.equal(r.calls[0], 'delete retiredOne');
  assert.equal(r.calls.slice(1).reduce((n, c) => n + Number(c.split(' ')[1]), 0), r.prints.size);
  assert.deepEqual(r.state, Object.fromEntries(r.prints));
});

test('a function deleted by hand leaves the state', (t) => {
  const r = runScript(t, { landed: { goneByHand: 'x' }, retired: [] });
  assert.equal(r.status, 0, r.stderr);
  assert.ok(!('goneByHand' in r.state));
});

test('a deletion the CLI only logs as failed ends the run red', (t) => {
  const r = runScript(t, { landed: 'current', deleteWorks: false });
  assert.equal(r.status, 1);
  assert.match(r.stderr, /could not delete from staging: retiredOne/);
});

test('a named deploy sends only that function, and is red while others lack the code', (t) => {
  const env = { FUNCTIONS_ONLY: 'schedulerTick' };
  const red = runScript(t, { env, retired: [] });
  assert.equal(red.status, 1);
  assert.deepEqual(red.calls, ['deploy 1']);
  assert.match(red.stderr, /still lacks this code/);
  assert.equal(runScript(t, { env, landed: 'current', retired: [] }).status, 0);
  const extra = runScript(t, { env, landed: 'current' });
  assert.equal(extra.status, 1);
  assert.match(extra.stderr, /no longer in the code: retiredOne/);
});

test('ALL and target "all" send everything; an unknown name sends nothing', (t) => {
  const total = (r) => r.calls.filter((c) => c.startsWith('deploy')).reduce((n, c) => n + Number(c.split(' ')[1]), 0);
  const all = runScript(t, { env: { FUNCTIONS_ONLY: 'ALL' }, landed: 'current' });
  assert.equal(total(all), all.prints.size);
  const target = runScript(t, { env: { DEPLOY_TARGET: 'all', FUNCTIONS_ONLY: 'schedulerTick' } });
  assert.equal(total(target), target.prints.size);
  const typo = runScript(t, { env: { FUNCTIONS_ONLY: 'schedulerTik' } });
  assert.equal(typo.status, 1);
  assert.deepEqual(typo.calls, ['']);
});

test('staging counts as current only when every function landed with this code', (t) => {
  const file = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'current-')), 'state.json');
  t.after(() => fs.rmSync(path.dirname(file), { recursive: true, force: true }));
  const current = (landed) => {
    if (landed) fs.writeFileSync(file, JSON.stringify({ landed }));
    const r = spawnSync(process.execPath, [path.join(REPO, 'scripts/staging_functions_current.mjs')], { encoding: 'utf8', env: { ...process.env, STATE_FILE: file } });
    assert.equal(r.status, 0, r.stderr);
    return r.stdout.trim();
  };
  const all = Object.fromEntries(fingerprints(REPO));
  assert.equal(current(null), 'false');
  assert.equal(current(all), 'true');
  assert.equal(current({ ...all, schedulerTick: 'old' }), 'false');
  assert.equal(current({ ...all, retiredOne: 'old' }), 'false');
  const { schedulerTick, ...missing } = all;
  assert.equal(current(missing), 'false');
});
