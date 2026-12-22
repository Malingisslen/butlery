/**
 * BUT-1392: CI unit-test runner for Cloud Functions DI-seam (non-emulator) tests.
 *
 * Mirrors run-all-tests.js auto-discovery logic (all test:* scripts except
 * test:rules* and test:integration:*). CI_EXCLUDE below is the escape hatch for
 * a suite with a pre-existing failure on main — keep it empty when the suite is
 * green; add an entry (with the fix needed) only to avoid a red CI gate, and
 * remove it once fixed.
 *
 * Suites run in parallel, one per CPU core (CI_UNIT_CONCURRENCY overrides it).
 * Each is its own process, and one that writes files must use its own mkdtemp
 * directory. A suite's output is printed whole when it ends.
 *
 * ts-node does not type-check here: the job's `npm run build` step has already
 * checked src/__tests__ with the same tsconfig. Run that build first locally.
 *
 * Invoked by the cloud-functions-unit CI job:
 *   node scripts/run-ci-unit-tests.js
 */

const { spawn, spawnSync } = require("child_process");
const os = require("os");
const path = require("path");

const IS_WINDOWS = process.platform === "win32";

const EXCLUDE_PREFIXES = ["test:rules", "test:integration:"];

/**
 * Suites excluded from CI because they have pre-existing failures on main.
 * Document the fix needed next to each entry. Remove the entry once fixed.
 */
const CI_EXCLUDE = new Set([
  // (empty — no suite is currently excluded; see header for the contract)
]);

// A suite that hangs is stopped and fails by name.
const SUITE_TIMEOUT_MS = 4 * 60 * 1000;

function discoverSuites(scripts) {
  return Object.keys(scripts)
    .filter((name) => name.startsWith("test:"))
    .filter((name) => !EXCLUDE_PREFIXES.some((p) => name.startsWith(p)))
    .filter((name) => !CI_EXCLUDE.has(name));
}

function resolveConcurrency(raw, cores) {
  if (raw === undefined || raw === "") return Math.max(1, cores);
  if (!/^[1-9]\d*$/.test(raw)) {
    throw new Error(`CI_UNIT_CONCURRENCY must be a positive integer, got "${raw}"`);
  }
  return Number(raw);
}

function killTree(child) {
  if (IS_WINDOWS) {
    spawnSync("taskkill", ["/pid", String(child.pid), "/T", "/F"]);
    return;
  }
  try {
    process.kill(-child.pid, "SIGKILL");
  } catch {
    child.kill("SIGKILL");
  }
}

/** Resolves, never rejects: `error` is null only for a clean exit 0. */
function runSuite(suite, { cwd, timeoutMs }) {
  return new Promise((resolve) => {
    const startedAt = Date.now();
    const chunks = [];
    let timedOut = false;
    let settled = false;
    const child = spawn(`npm run ${suite}`, {
      cwd,
      // Windows resolves npm only through a shell.
      shell: true,
      // Its own process group, so a timeout also stops npm's children.
      detached: !IS_WINDOWS,
      env: { ...process.env, TS_NODE_TRANSPILE_ONLY: "true" },
      stdio: ["ignore", "pipe", "pipe"],
    });
    const timer = setTimeout(() => {
      timedOut = true;
      killTree(child);
    }, timeoutMs);
    const finish = (error) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      resolve({
        suite,
        error,
        output: Buffer.concat(chunks).toString("utf8"),
        ms: Date.now() - startedAt,
      });
    };
    child.stdout.on("data", (c) => chunks.push(c));
    child.stderr.on("data", (c) => chunks.push(c));
    child.on("error", (e) => finish(`could not start: ${e.message}`));
    child.on("close", (code, signal) => {
      if (timedOut) finish(`timed out after ${timeoutMs / 1000}s`);
      else if (code !== 0) finish(signal ? `signal ${signal}` : `exit ${code}`);
      else finish(null);
    });
  });
}

/** Runs every suite, at most `concurrency` at a time; a failure stops none. */
async function runAll(suites, { cwd, concurrency, timeoutMs = SUITE_TIMEOUT_MS, onDone }) {
  const results = [];
  let next = 0;
  const worker = async () => {
    while (next < suites.length) {
      const result = await runSuite(suites[next++], { cwd, timeoutMs });
      results.push(result);
      onDone?.(result);
    }
  };
  await Promise.all(Array.from({ length: Math.min(concurrency, suites.length) }, worker));
  return results;
}

async function main(root, { timeoutMs } = {}) {
  const suites = discoverSuites(require(path.join(root, "package.json")).scripts);
  if (suites.length === 0) {
    console.error("run-ci-unit-tests: no test:* suites discovered — refusing to pass vacuously.");
    return 1;
  }
  const concurrency = resolveConcurrency(process.env.CI_UNIT_CONCURRENCY, os.cpus().length);
  console.log(
    `Running ${suites.length} DI-seam unit suites, ${concurrency} at a time ` +
      `(${CI_EXCLUDE.size} excluded — see header).`,
  );

  const startedAt = Date.now();
  const results = await runAll(suites, {
    cwd: root,
    concurrency,
    timeoutMs,
    onDone: ({ suite, error, output, ms }) => {
      console.log(`\n=== ${suite} (${(ms / 1000).toFixed(1)}s) ===\n${output}`);
      if (error) console.error(`### ${suite} FAILED (${error})`);
    },
  });

  const failed = results.filter((r) => r.error);
  const seconds = Math.round((Date.now() - startedAt) / 1000);
  console.log(`\n========================================`);
  console.log(`Suites: ${results.length - failed.length}/${suites.length} passed (${seconds}s)`);
  const slowest = [...results].sort((a, b) => b.ms - a.ms).slice(0, 5);
  console.log(`Slowest: ${slowest.map((r) => `${r.suite} ${(r.ms / 1000).toFixed(1)}s`).join(", ")}`);
  if (failed.length > 0) {
    console.error(`Failed suites:`);
    for (const f of failed) console.error(`  - ${f.suite} (${f.error})`);
    return 1;
  }
  if (results.length !== suites.length) {
    console.error(`Only ${results.length} of ${suites.length} suites reported.`);
    return 1;
  }
  console.log("All CI suites green.");
  return 0;
}

module.exports = { discoverSuites, main, resolveConcurrency, runAll };

if (require.main === module) {
  main(path.join(__dirname, "..")).then(
    (code) => {
      process.exitCode = code;
    },
    (e) => {
      console.error(e);
      process.exitCode = 1;
    },
  );
}
