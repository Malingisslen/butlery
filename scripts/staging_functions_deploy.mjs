#!/usr/bin/env node
// Sends Cloud Functions to the STAGING project: only what changed, in batches.
//
// Deploying all of them at once exceeds two Google limits: the Cloud Functions
// API refuses some updates (429), and Cloud Run services end up not Ready. The
// CLI does not repair the second kind by itself, because it skips a function
// whose source is unchanged; a function named in `--only` is always sent.
//
// Env: FIREBASE_PROJECT_ID, FUNCTIONS_ONLY (names; blank = what changed;
//      ALL = every function), STATE_FILE (JSON written here, read if present).
//
// STATE_FILE holds the fingerprint of what last landed, per function. A name is
// removed before it is sent and put back when it landed, so a run that dies
// half-way leaves the rest marked as not sent. The workflow stores an empty state
// before this starts, so a lost runner means that every function is sent again.

import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { parseExports } from './production_guard.mjs';
import { fingerprints, selectFunctions } from './staging_functions_plan.mjs';

const REPO = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const REGION = 'europe-west1';
/** Batch size per round. What one round leaves behind goes to the next. */
const ROUNDS = [15, 5, 1];
const ROUND_PAUSE_MS = 90_000;
const DEADLINE_MS = 70 * 60_000;
/** A batch that is still going this long after the deadline is stopped: the job ends at 90 minutes. */
const OVERRUN_MS = 8 * 60_000;
const READY_POLLS = 6;
const READY_POLL_MS = 10_000;

/** Names the CLI confirmed. An exit code of 0 does not prove that all were sent. */
export function confirmedNames(output) {
  const plain = output.replace(/\u001b\[[0-9;]*m/g, '');
  return new Set([...plain.matchAll(/functions\[([\w-]+)\([\w-]+\)\] Successful (?:create|update) operation/g)].map((m) => m[1]));
}

/** Live functions as name → Cloud Run service, or null for a gen1 function. */
export function parseLive(json) {
  const list = JSON.parse(json)?.result;
  if (!Array.isArray(list)) throw new Error('the live function list is unreadable');
  return new Map(list.map((f) => {
    if (!f?.id || !f.platform) throw new Error('a live function has no id or platform');
    return [f.id, f.platform === 'gcfv1' ? null : f.runServiceId || f.id.toLowerCase()];
  }));
}

/**
 * Live functions that are no longer in the code. `remove` holds those this
 * codebase's CLI deploys put there; anything else is not ours to delete.
 */
export function goneFunctions(json, wanted) {
  const gone = JSON.parse(json).result.filter((f) => !wanted.has(f.id));
  const ours = (f) => f.codebase === 'default' && f.region === REGION
    && String(f.labels?.['deployment-tool'] || '').startsWith('cli-firebase');
  return { remove: gone.filter(ours).map((f) => f.id), foreign: gone.filter((f) => !ours(f)).map((f) => f.id) };
}

/** Names of the services whose newest revision serves. */
export function parseReady(json) {
  const list = JSON.parse(json);
  if (!Array.isArray(list)) throw new Error('the Cloud Run service list is unreadable');
  return new Set(list
    .filter((s) => s.status?.conditions?.some((c) => c.type === 'Ready' && c.status === 'True'))
    .map((s) => s.metadata.name));
}

export function notReadyNames(live, ready) {
  return new Set([...live].filter(([, service]) => service && !ready.has(service)).map(([name]) => name));
}

/** Refuses every project except the one `.firebaserc` calls staging. */
export function requireStaging(project, firebaserc) {
  const staging = JSON.parse(firebaserc).projects?.staging;
  if (!staging || project !== staging) throw new Error(`this deploys only to staging, not to "${project || ''}"`);
}

export function readState(file) {
  if (!file || !fs.existsSync(file)) return {};
  const landed = JSON.parse(fs.readFileSync(file, 'utf8'))?.landed;
  return landed && typeof landed === 'object' ? landed : {};
}

const chunk = (list, size) => Array.from({ length: Math.ceil(list.length / size) }, (_, i) => list.slice(i * size, (i + 1) * size));

/**
 * Sends `names` in batches and returns those that never landed.
 * `io`: deploy(names) → { ok, output }, observe() → { live, ready }, save(landed),
 * sleep(ms), now(), log(text).
 */
export async function deployInBatches({ names, wanted, landed, io, rounds = ROUNDS, deadline = Infinity }) {
  let left = [...names];
  for (const [round, size] of rounds.entries()) {
    if (!left.length) break;
    if (round) {
      io.log(`Round ${round + 1}: ${left.length} left, ${size} at a time, after a pause.`);
      await io.sleep(ROUND_PAUSE_MS);
    }
    const missed = [];
    let emptyInARow = 0;
    const batches = chunk(left, size);
    for (const [i, batch] of batches.entries()) {
      if (io.now() > deadline) {
        io.log('Out of time. What is left is sent by the next run.');
        return [...missed, ...batches.slice(i).flat()];
      }
      io.log(`Sending ${batch.length}: ${batch.join(', ')}`);
      for (const n of batch) delete landed[n];
      io.save(landed);
      const { ok, output } = await io.deploy(batch);
      const confirmed = confirmedNames(output);
      const sent = batch.filter((n) => confirmed.has(n));
      let broken = new Set(sent);
      for (let poll = 0; broken.size && poll < READY_POLLS; poll++) {
        if (poll) await io.sleep(READY_POLL_MS);
        const { live, ready } = await io.observe();
        const notReady = notReadyNames(live, ready);
        broken = new Set(sent.filter((n) => !live.has(n) || notReady.has(n)));
      }
      const good = sent.filter((n) => !broken.has(n));
      for (const n of good) landed[n] = wanted.get(n);
      io.save(landed);
      missed.push(...batch.filter((n) => !good.includes(n)));
      io.log(`Landed ${good.length} of ${batch.length} (CLI ${ok ? 'ok' : 'failed'}, ${batch.length - sent.length} not confirmed, ${broken.size} not Ready).`);
      // Code that cannot deploy fails every batch the same way.
      emptyInARow = sent.length ? 0 : emptyInARow + 1;
      if (size > 1 && emptyInARow === 2) {
        io.log('Two batches in a row sent nothing. Stopping.');
        return [...missed, ...batches.slice(i + 1).flat()];
      }
    }
    left = missed;
  }
  return left;
}

function capture(cmd, args) {
  const r = spawnSync(cmd, args, { cwd: REPO, encoding: 'utf8', maxBuffer: 256 * 1024 * 1024 });
  if (r.status !== 0) throw new Error(`${cmd} ${args.slice(0, 2).join(' ')} failed: ${(r.stderr || r.error?.message || '').trim()}`);
  return r.stdout;
}

/** Runs firebase.json's predeploy steps once and returns a config without them. */
function buildOnce() {
  const config = JSON.parse(fs.readFileSync(path.join(REPO, 'firebase.json'), 'utf8'));
  for (const command of config.functions.predeploy) {
    const r = spawnSync(command, { cwd: REPO, shell: true, stdio: 'inherit' });
    if (r.status !== 0) throw new Error(`predeploy step failed: ${command}`);
  }
  delete config.functions.predeploy;
  const file = path.join(REPO, 'firebase.staging-batches.json');
  fs.writeFileSync(file, JSON.stringify(config));
  return file;
}

async function main() {
  const project = process.env.FIREBASE_PROJECT_ID;
  requireStaging(project, fs.readFileSync(path.join(REPO, '.firebaserc'), 'utf8'));
  const stateFile = process.env.STATE_FILE;
  if (!stateFile) throw new Error('STATE_FILE is required');

  const listFunctions = () => capture('firebase', ['functions:list', '--project', project, '--json']);
  const observe = () => ({
    live: parseLive(listFunctions()),
    ready: parseReady(capture('gcloud', ['run', 'services', 'list', '--region', REGION, '--project', project, '--format=json'])),
  });
  const save = (landed) => fs.writeFileSync(stateFile, JSON.stringify({ landed }));

  // The list belongs to the `functions` target; `all` means everything.
  const only = (process.env.DEPLOY_TARGET === 'all' ? '' : process.env.FUNCTIONS_ONLY || '').split(',').map((s) => s.trim()).filter(Boolean);
  const all = only.length === 1 && only[0] === 'ALL';
  const named = all ? [] : only;
  const exported = parseExports(fs.readFileSync(path.join(REPO, 'functions/src/index.ts'), 'utf8'));
  const unknown = named.filter((n) => !exported.has(n));
  if (unknown.length) throw new Error(`not exported by functions/src/index.ts: ${unknown.join(', ')}`);

  const config = buildOnce();
  process.on('exit', () => fs.rmSync(config, { force: true }));
  const wanted = fingerprints(REPO);
  const landed = readState(stateFile);
  const { live, ready } = observe();
  // Deleted by hand, or by a run that ended before it could say so.
  for (const n of Object.keys(landed)) if (!wanted.has(n) && !live.has(n)) delete landed[n];
  const pending = ({ live: l, ready: r }) => selectFunctions({ wanted, landed, live: l, notReady: notReadyNames(l, r) });

  let names = named;
  if (!named.length) {
    // The whole-codebase deploy this replaces removed them too. A retired
    // function left behind keeps running its old code on its old trigger.
    const { remove, foreign } = goneFunctions(listFunctions(), wanted);
    if (foreign.length) console.log(`::warning::Live on staging but not deployed from this code, left alone: ${foreign.join(', ')}`);
    if (remove.length) {
      console.log(`Deleting from staging, no longer in the code: ${remove.join(', ')}`);
      console.log(capture('firebase', ['functions:delete', ...remove, '--region', REGION, '--project', project, '--force']));
      // The CLI exits 0 even when a deletion failed.
      const still = goneFunctions(listFunctions(), wanted).remove;
      if (still.length) throw new Error(`could not delete from staging: ${still.join(', ')}`);
      for (const n of remove) delete landed[n];
    }
    const picked = selectFunctions({ wanted, landed, live, notReady: notReadyNames(live, ready), all });
    names = [...picked.keys()];
    for (const why of ['new', 'changed', 'not ready']) {
      const list = [...picked].filter(([, w]) => w === why).map(([n]) => n);
      if (list.length) console.log(`${why}: ${list.join(', ')}`);
    }
  }
  console.log(`Sending ${names.length} of ${wanted.size} functions to staging.`);
  save(landed);

  const started = Date.now();
  const left = await deployInBatches({
    names,
    wanted,
    landed,
    deadline: started + DEADLINE_MS,
    io: {
      observe,
      save,
      now: () => Date.now(),
      sleep: (ms) => new Promise((r) => setTimeout(r, ms)),
      log: (text) => console.log(text),
      deploy: (batch) => {
        const r = spawnSync('firebase', ['deploy', '--config', config, '--only', batch.map((n) => `functions:${n}`).join(','),
          '--project', project, '--non-interactive', '--force'], {
          cwd: REPO, encoding: 'utf8', maxBuffer: 256 * 1024 * 1024,
          timeout: Math.max(started + DEADLINE_MS + OVERRUN_MS - Date.now(), 1000),
        });
        const output = `${r.stdout || ''}\n${r.stderr || ''}`;
        console.log(output);
        return { ok: r.status === 0, output };
      },
    },
  });
  if (left.length) throw new Error(`${left.length} functions did not land on staging: ${left.join(', ')}`);
  // A green run makes the production gate trust this commit, so it may only end
  // green when all of staging runs this commit's code, also after a named deploy.
  const extra = goneFunctions(listFunctions(), wanted).remove;
  if (extra.length) throw new Error(`staging still runs functions that are no longer in the code: ${extra.join(', ')}. Run again with functions_only blank.`);
  const rest = [...pending(observe()).keys()];
  if (rest.length) {
    throw new Error(`the selected functions landed, but staging still lacks this code for: ${rest.join(', ')}. `
      + 'Run again with functions_only blank.');
  }
  console.log('Staging runs this code, and every service is Ready.');
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main().catch((e) => {
    console.error(`::error::${e.message}`);
    process.exit(1);
  });
}
