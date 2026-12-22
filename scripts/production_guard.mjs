#!/usr/bin/env node
// Stops a production deploy that would delete something nobody named.
//
// Runs in deploy-firebase.yml after sign-in and before the first change:
//   node scripts/production_guard.mjs
// Env: FIREBASE_PROJECT_ID, DEPLOY_TARGET, FUNCTIONS_ONLY, GITHUB_REF,
//      ACCEPT_TTL (exact "collection.field" names, comma-separated).
//
// What it refuses, and why each one matters:
// - A ref other than main: that code has not passed main's checks.
// - A live function that is neither exported nor in retired_functions.txt:
//   `firebase deploy --force` deletes it without asking.
// - A TTL policy that is new, or live but gone from firestore.indexes.json:
//   a new one makes Firestore delete stored documents, a lost one keeps
//   personal data past its retention time.
//
// Everything that cannot be read is a refusal, never "nothing to delete".

import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const REPO = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const TTL_NAME = /\/collectionGroups\/([^/]+)\/fields\/(.+)$/;

/** Names exported by functions/src/index.ts; throws on a form it cannot read. */
export function parseExports(source) {
  const code = source.replace(/\/\*[\s\S]*?\*\//g, '').replace(/^\s*\/\/.*$/gm, '').replace(/\s\/\/.*$/gm, '');
  const names = new Set();
  const rest = code.replace(/\bexport\s*\{([^}]*)\}(\s*from\s*["'][^"']+["'])?/g, (_, body) => {
    for (const part of body.split(',').map((s) => s.trim()).filter(Boolean)) {
      const m = /^(\w+)(?:\s+as\s+(\w+))?$/.exec(part);
      if (!m) throw new Error(`cannot read the export "${part}" in functions/src/index.ts`);
      names.add(m[2] || m[1]);
    }
    return '';
  }).replace(/\bexport\s+const\s+(\w+)\s*=/g, (_, name) => { names.add(name); return ''; });
  const odd = /\bexport\b[^\n]*/.exec(rest);
  if (odd) throw new Error(`cannot read the export form "${odd[0].trim()}" in functions/src/index.ts`);
  if (!names.size) throw new Error('found no exports in functions/src/index.ts');
  return names;
}

export function parseNameList(text) {
  return new Set(text.split('\n').map((l) => l.replace(/#.*/, '').trim()).filter(Boolean));
}

/** Function names from `firebase functions:list --json`. */
export function parseLiveFunctions(json) {
  const list = JSON.parse(json)?.result;
  if (!Array.isArray(list) || !list.length) throw new Error('the live function list is empty or unreadable');
  return new Set(list.map((e) => {
    if (typeof e?.id !== 'string' || !e.id) throw new Error('a live function has no id');
    return e.id;
  }));
}

/** "collection.field" for each policy in `gcloud firestore fields ttls list --format=json`. */
export function parseLiveTtls(json) {
  const list = JSON.parse(json);
  if (!Array.isArray(list) || !list.length) throw new Error('the live TTL list is empty or unreadable');
  return new Set(list.map((e) => {
    const m = TTL_NAME.exec(e?.name || '');
    if (!m) throw new Error(`cannot read the TTL policy name "${e?.name}"`);
    return `${m[1]}.${m[2]}`;
  }));
}

export function declaredTtls(indexesJson) {
  const overrides = JSON.parse(indexesJson).fieldOverrides;
  if (!Array.isArray(overrides)) throw new Error('firestore.indexes.json has no fieldOverrides');
  return new Set(overrides.filter((f) => f.ttl === true).map((f) => `${f.collectionGroup}.${f.fieldPath}`));
}

export function checkRef(ref) {
  return ref === 'refs/heads/main' ? [] : [`Production deploys only from main, not from ${ref || 'an unknown ref'}.`];
}

export function checkFunctions({ exported, retired, live, only }) {
  const problems = [];
  const both = [...retired].filter((n) => exported.has(n));
  if (both.length) problems.push(`Exported and also in retired_functions.txt, so it would be deleted: ${both.join(', ')}.`);
  if (only.length) {
    // `--only functions:x --force` deletes x when it is live but not exported.
    const unknown = only.filter((n) => !exported.has(n));
    if (unknown.length) problems.push(`Not exported by functions/src/index.ts: ${unknown.join(', ')}.`);
    return problems;
  }
  const lost = [...live].filter((n) => !exported.has(n) && !retired.has(n));
  if (lost.length) {
    problems.push(`This deploy would DELETE functions that are live: ${lost.join(', ')}. `
      + 'If that is intended, add the names to scripts/retired_functions.txt in a reviewed change.');
  }
  return problems;
}

export function checkTtls({ declared, live, accepted }) {
  const added = [...declared].filter((n) => !live.has(n) && !accepted.has(n));
  const lost = [...live].filter((n) => !declared.has(n) && !accepted.has(n));
  const problems = [];
  if (added.length) {
    problems.push(`New TTL policies, which make Firestore delete stored documents: ${added.join(', ')}. `
      + 'Ask Malin, then run again with these exact names in accept_ttl.');
  }
  if (lost.length) {
    problems.push(`TTL policies live but missing from firestore.indexes.json, so their data would no longer be cleaned: ${lost.join(', ')}. `
      + 'Restore them. To end one, ask Malin, declare it with "ttl": false and run with its exact name in accept_ttl.');
  }
  return problems;
}

function run(cmd, args) {
  const r = spawnSync(cmd, args, { encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
  if (r.status !== 0) throw new Error(`${cmd} ${args.slice(0, 3).join(' ')} failed: ${(r.stderr || r.error?.message || '').trim()}`);
  return r.stdout;
}

function main() {
  const project = process.env.FIREBASE_PROJECT_ID;
  const target = process.env.DEPLOY_TARGET;
  if (!project || !target) throw new Error('FIREBASE_PROJECT_ID and DEPLOY_TARGET are required');
  const split = (s) => (s || '').split(',').map((x) => x.trim()).filter(Boolean);
  const read = (f) => fs.readFileSync(path.join(REPO, f), 'utf8');
  // `verify` deploys nothing and runs every check, so the guard can be tried live.
  const wants = (...t) => target === 'all' || target === 'verify' || t.includes(target);

  const problems = checkRef(process.env.GITHUB_REF);
  if (wants('functions')) {
    const live = parseLiveFunctions(run('firebase', ['functions:list', '--project', project, '--json']));
    const exported = parseExports(read('functions/src/index.ts'));
    const retired = parseNameList(read('scripts/retired_functions.txt'));
    // `functions_only` is read by the `functions` target alone.
    const only = target === 'functions' ? split(process.env.FUNCTIONS_ONLY) : [];
    problems.push(...checkFunctions({ exported, retired, live, only }));
    console.log(`Functions: ${live.size} live, ${exported.size} exported; retired and still live: ${[...retired].filter((n) => live.has(n)).join(', ') || 'none'}.`);
  }
  if (wants('indexes')) {
    const live = parseLiveTtls(run('gcloud', ['firestore', 'fields', 'ttls', 'list', '--project', project, '--format=json']));
    const declared = declaredTtls(read('firestore.indexes.json'));
    problems.push(...checkTtls({ declared, live, accepted: new Set(split(process.env.ACCEPT_TTL)) }));
    console.log(`TTL policies: ${live.size} live, ${declared.size} declared.`);
  }
  for (const p of problems) console.error(`::error::${p}`);
  if (problems.length) process.exit(1);
  console.log('Production guard passed.');
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try { main(); } catch (e) {
    console.error(`::error::Production guard could not check this deploy, so it stops: ${e.message}`);
    process.exit(1);
  }
}
