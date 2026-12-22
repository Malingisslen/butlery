#!/usr/bin/env node
// Prints true when what last landed on staging is exactly this checkout's functions
// and code, else false. staging-verify.yml gives no verdict on false: a green rules
// deploy must not vouch for a revision whose functions never arrived.
//
// Env: STATE_FILE (see scripts/staging_functions_deploy.mjs).

import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { readState } from './staging_functions_deploy.mjs';
import { fingerprints } from './staging_functions_plan.mjs';

const REPO = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const landed = readState(process.env.STATE_FILE);
const wanted = fingerprints(REPO);
const behind = [...wanted].filter(([name, print]) => landed[name] !== print).map(([name]) => name);
const extra = Object.keys(landed).filter((name) => !wanted.has(name));
if (behind.length) console.error(`Staging does not have this code yet for: ${behind.join(', ')}`);
if (extra.length) console.error(`No longer in the code, but not known to be gone from staging: ${extra.join(', ')}`);
console.log(!behind.length && !extra.length);
