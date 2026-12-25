#!/usr/bin/env node
// Finds what lib/ already has, before something new is written.
//
//   node tools/similar_code.mjs invitation card        parts whose name or doc line match the words
//   node tools/similar_code.mjs --file <path.dart>     existing files that do what this file does
//
// The index is built from the source on every call, so there is no list to keep up to date.

import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { basename, dirname, join, posix, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const GENERATED = /\.(g|freezed|mocks|gr|config)\.dart$|^lib\/l10n\//;
const PART = /^(?:(?:abstract|base|final|sealed|interface)\s+)*(?:class|mixin|enum|extension(?: type)?)\s+([A-Z]\w*)|^(?:Future<[^=]*?>|Widget|void|bool|String|int|double|[A-Z][\w<>?, ]*)\??\s+([a-z]\w*)\(/;
// Below this the best match is usually only the same layer, not the same job.
export const ALIKE = 0.4;

export function words(text) {
  return (text.match(/[A-Z]+(?![a-z])|[A-Z]?[a-z]+/g) ?? [])
    .map((w) => w.toLowerCase().replace(/(?<=[a-z]{3})s$/, ''))
    .filter((w) => w.length > 2);
}

export function parts(source) {
  const lines = source.split('\n');
  const out = [];
  lines.forEach((line, i) => {
    const m = PART.exec(line);
    if (!m) return;
    let j = i - 1;
    while (j >= 0 && /^\s*(@|\/\/)/.test(lines[j])) j--;
    const doc = lines.slice(j + 1, i).find((l) => l.startsWith('///'));
    out.push({ name: m[1] ?? m[2], line: i + 1, doc: (doc ?? '').replace(/^\/\/\/\s*/, '') });
  });
  return out;
}

export function readLib(root = ROOT) {
  const files = [];
  const walk = (dir) => {
    for (const e of readdirSync(join(root, dir), { withFileTypes: true })) {
      const rel = posix.join(dir, e.name);
      if (e.isDirectory()) walk(rel);
      else if (rel.endsWith('.dart') && !GENERATED.test(rel)) {
        files.push({ path: rel, source: readFileSync(join(root, rel), 'utf8') });
      }
    }
  };
  if (existsSync(join(root, 'lib'))) walk('lib');
  return files;
}

const identifiers = (source) => new Set(
  source.replace(/^\s*(?:import|export|part)\b.*$|\/\/.*$/gm, '').replace(/'[^'\n]*'/g, '')
    .match(/[A-Za-z_]\w{2,}/g) ?? [],
);
const nameWords = (path) => new Set(words(basename(path, '.dart').replace(/_/g, ' ')));

function weigher(sets) {
  const df = new Map();
  for (const s of sets) for (const w of s) df.set(w, (df.get(w) ?? 0) + 1);
  const weight = (w) => Math.log((sets.length + 1) / (df.get(w) ?? 0.5));
  const norm = (s) => Math.sqrt([...s].reduce((n, w) => n + weight(w) ** 2, 0)) || 1;
  return (a, b) => {
    let sum = 0;
    for (const w of a) if (b.has(w)) sum += weight(w) ** 2;
    return sum / (norm(a) * norm(b));
  };
}

// Existing files ranked by how much of the rare vocabulary they share with `file`.
export function similarFiles(file, lib) {
  const others = lib.filter((f) => f.path !== file.path);
  const bodies = others.map((f) => identifiers(f.source));
  const names = others.map((f) => nameWords(f.path));
  const body = weigher(bodies);
  const name = weigher(names);
  const mine = identifiers(file.source);
  const myName = nameWords(file.path);
  return others
    .map((f, i) => ({ path: f.path, code: body(mine, bodies[i]), name: name(myName, names[i]) }))
    .sort((x, y) => (y.code + y.name / 2) - (x.code + x.name / 2));
}

// "confirm" also finds "confirmation".
const hit = (set, w) => set.has(w) || (w.length > 3 && [...set].some((x) => x.startsWith(w)));

export function search(query, lib) {
  const asked = [...new Set(words(query))];
  return lib
    .flatMap((f) => parts(f.source).map((p) => {
      const name = new Set(words(p.name));
      const rest = new Set([...words(p.doc), ...nameWords(f.path)]);
      const score = asked.reduce((n, w) => n + (hit(name, w) ? 2 : hit(rest, w) ? 1 : 0), 0);
      const shared = /^lib\/(?:widgets\/common|core|utils)\//.test(f.path);
      return { ...p, path: f.path, score: score + (shared && score ? 1 : 0), length: name.size };
    }))
    .filter((p) => p.score >= Math.max(2, asked.length))
    .sort((x, y) => y.score - x.score || x.length - y.length);
}

function main() {
  const argv = process.argv.slice(2);
  if (!argv.length) {
    console.error('node tools/similar_code.mjs <words>   or   --file <path.dart>');
    process.exit(2);
  }
  const lib = readLib();
  if (argv[0] === '--file') {
    const abs = resolve(argv[1] ?? '');
    const file = { path: relative(ROOT, abs).split('\\').join('/'), source: readFileSync(abs, 'utf8') };
    for (const s of similarFiles(file, lib).slice(0, 5)) {
      console.log(`${s.code >= ALIKE ? 'LIK  ' : '     '}${s.code.toFixed(2)}  ${s.path}`);
    }
    return;
  }
  const hits = search(argv.join(' '), lib);
  for (const p of hits.slice(0, 20)) console.log(`${p.name}  ${p.path}:${p.line}${p.doc ? `\n    ${p.doc}` : ''}`);
  console.log(hits.length > 20 ? `... ${hits.length - 20} fler, sök med fler ord` : `${hits.length} träffar`);
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) main();
