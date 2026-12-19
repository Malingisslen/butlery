#!/usr/bin/env node
// The lab's "original" must be the app's tokens. defaults() in designlabb-core.js and
// SPACE_DEFAULTS in designlabb-extra.js are literals, so nothing else ties them to
// tokens.json: a token change that skips the lab leaves it showing an old original.
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const read = p => readFileSync(join(root, p), 'utf8');
const tokens = JSON.parse(read('tokens.json'));
const core = read('mockup-kit/designlabb-core.js');
const extra = read('mockup-kit/designlabb-extra.js');

const pick = (src, name) => {
  const m = src.match(new RegExp('\\b' + name + ':\\s*(\\d+)'));
  if (!m) throw new Error(`lab default "${name}" not found`);
  return Number(m[1]);
};

const checks = [
  ['card', pick(core, 'card'), tokens.space.radius.card],
  ['control', pick(core, 'control'), tokens.space.radius.control],
  ['margin', pick(core, 'margin'), tokens.space.layoutMargin['360-430']],
  ['touch', pick(extra, 'touch'), tokens.touchTarget.min],
];

let bad = 0;
for (const [name, lab, token] of checks) {
  const ok = lab === token;
  if (!ok) bad++;
  console.log(`${ok ? 'LAB-DEFAULT ok ' : 'LAB-DEFAULT DRIFT'} ${name}: lab ${lab}, tokens.json ${token}`);
}
if (bad) {
  console.error(`Labbets original har glidit från tokens.json (${bad}). Flytta labbets defaults och höj LAB_BASE i designlabb-core.js i samma ändring.`);
  process.exit(1);
}
