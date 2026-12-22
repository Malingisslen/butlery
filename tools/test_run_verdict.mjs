// Tells a real test failure apart from a test that never ran, for the two
// gates that depend on that difference (check_fix_has_red_test.sh and
// mutation_probe.sh).
//
//   node test_run_verdict.mjs flutter <json-reporter-log>
//   node test_run_verdict.mjs ts <log> <exit-code>
//
// Output: `VERDICT\tred|green|load`, then `FAIL`/`PASS` rows (suite, name) for
// flutter and `LOAD` rows with the first line of what broke.

import { readFileSync } from 'node:fs';

const [kind, log, exitCode] = process.argv.slice(2);
const text = readFileSync(log, 'utf8');
const rows = [];
let verdict;

if (kind === 'flutter') {
  const suites = new Map();
  const tests = new Map();
  const errors = new Map();
  let done;
  let failed = 0;
  let loadFailed = 0;
  let ran = 0;
  for (const line of text.split('\n')) {
    if (!line.startsWith('{')) continue;
    let e;
    try {
      e = JSON.parse(line);
    } catch {
      continue;
    }
    if (e.type === 'suite') suites.set(e.suite.id, e.suite.path);
    if (e.type === 'testStart') tests.set(e.test.id, e.test);
    if (e.type === 'error' && !errors.has(e.testID)) {
      errors.set(e.testID, String(e.error).split('\n')[0]);
    }
    if (e.type === 'done') done = e;
    if (e.type !== 'testDone') continue;
    const t = tests.get(e.testID);
    if (!t) continue;
    const suite = suites.get(t.suiteID) ?? '?';
    const name = t.name.replace(/[\t\n]/g, ' ');
    // The loading pseudo-test belongs to no group; a real test in a group
    // called "loading ..." does.
    const loading = name.startsWith('loading ') && !(t.groupIDs?.length);
    if (e.skipped) continue;
    if (e.result === 'success') {
      if (!loading) rows.push(`PASS\t${suite}\t${name}`);
      if (!e.hidden) ran++;
    } else if (loading) {
      loadFailed++;
      rows.push(`LOAD\t${suite}: ${errors.get(e.testID) ?? 'failed to load'}`);
    } else {
      failed++;
      rows.push(`FAIL\t${suite}\t${name}`);
    }
  }
  if (failed > 0) verdict = 'red';
  else if (loadFailed > 0 || !done || done.success === false || ran === 0) verdict = 'load';
  else verdict = 'green';
  if (verdict === 'load' && loadFailed === 0) rows.push('LOAD\tthe run reported no test');
} else if (kind === 'ts') {
  // The functions suites are plain ts-node scripts: exit status is the result.
  const broken = text.match(/^.*(TSError|Unable to compile TypeScript|error TS\d+|Cannot find module).*$/m);
  if (exitCode === '0') verdict = 'green';
  else if (broken || exitCode === '124' || exitCode === '127') {
    verdict = 'load';
    rows.push(`LOAD\t${broken ? broken[0].trim() : `exit ${exitCode}`}`);
  } else verdict = 'red';
} else {
  console.error('usage: test_run_verdict.mjs flutter <log> | ts <log> <exit>');
  process.exit(2);
}

console.log([`VERDICT\t${verdict}`, ...rows].join('\n'));
