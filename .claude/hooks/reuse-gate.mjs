#!/usr/bin/env node
// PreToolUse (Write): stops the FIRST attempt to create a file under lib/ that does what an
// existing file does, and names that file. The second attempt passes, so a file that really is
// needed costs one retry. Copies made any other way are caught in CI by tools/code_hygiene.mjs.
// Any failure here lets the write through.

import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { tmpdir } from 'node:os';
import { dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

try {
  const root = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..');
  const input = JSON.parse(readFileSync(0, 'utf8'));
  const abs = resolve(input.cwd || root, input.tool_input?.file_path ?? '');
  const path = relative(root, abs).split('\\').join('/');
  const source = input.tool_input?.content ?? '';
  if (!/^lib\/.*\.dart$/.test(path) || /\.(g|freezed)\.dart$|^lib\/l10n\//.test(path) || existsSync(abs)) process.exit(0);

  const seen = join(tmpdir(), 'butlery-reuse-gate',
    createHash('sha1').update(`${input.session_id}|${abs}`).digest('hex'));
  if (existsSync(seen)) process.exit(0);

  const { ALIKE, readLib, similarFiles } = await import('../../tools/similar_code.mjs');
  const alike = similarFiles({ path, source }, readLib(root)).filter((s) => s.code >= ALIKE).slice(0, 3);
  if (!alike.length) process.exit(0);

  mkdirSync(dirname(seen), { recursive: true });
  writeFileSync(seen, '');
  process.stdout.write(JSON.stringify({
    decision: 'block',
    reason: `REUSE GATE: ${path} looks like something lib/ already has:\n`
      + alike.map((s) => `  ${s.path}`).join('\n')
      + '\nOpen it first. If it does the job, use or extend it; if both need the same block, move that block '
      + 'to one shared place. If this file is a move or a different job, send the same Write again and say '
      + 'why in the pull request.',
  }));
} catch {
  process.exit(0);
}
