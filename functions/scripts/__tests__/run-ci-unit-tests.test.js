/**
 * Tests for the CF unit-suite runner: it runs suites in parallel, and must
 * still run every suite, name every red one and never pass on a partial run.
 *
 * The suites are npm scripts of a throwaway package, so the real `npm run`
 * path is exercised without ts-node.
 *
 * Plain Node + node:assert, run by `npm run test:script-ci-unit-runner`, which
 * run-ci-unit-tests.js discovers and the CF unit-test job executes.
 */

const assert = require("assert");
const fs = require("fs");
const os = require("os");
const path = require("path");

const {
  discoverSuites,
  main,
  resolveConcurrency,
  runAll,
} = require("../run-ci-unit-tests.js");

const checks = [];
const test = (name, fn) => checks.push({ name, fn });

/** A throwaway package whose `test:<name>` scripts run the given node code. */
async function withPackage(suites, fn) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "ci-unit-runner-"));
  try {
    const scripts = {};
    for (const [name, code] of Object.entries(suites)) {
      fs.writeFileSync(path.join(dir, `${name}.js`), code);
      scripts[`test:${name}`] = `node ${name}.js`;
    }
    fs.writeFileSync(
      path.join(dir, "package.json"),
      JSON.stringify({ name: "fixture", version: "1.0.0", scripts }),
    );
    return await fn(dir, Object.keys(scripts));
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
}

/** Runs `fn` with console output captured; returns { value, text }. */
async function captured(fn) {
  const { log, error } = console;
  const lines = [];
  console.log = (...a) => lines.push(a.join(" "));
  console.error = (...a) => lines.push(a.join(" "));
  try {
    const value = await fn();
    return { value, text: lines.join("\n") };
  } finally {
    console.log = log;
    console.error = error;
  }
}

/** Passes only if `count` suites are alive together before a 20 s deadline. */
const rendezvous = (count) => `
  const fs = require("fs");
  fs.writeFileSync("alive-" + process.pid, "");
  const deadline = Date.now() + 20000;
  const poll = () => {
    if (fs.readdirSync(".").filter((f) => f.startsWith("alive-")).length >= ${count}) return;
    if (Date.now() > deadline) process.exit(1);
    setTimeout(poll, 20);
  };
  poll();
`;

test("discovers unit suites and skips rules and integration ones", () => {
  assert.deepStrictEqual(
    discoverSuites({
      build: "x",
      "test:a": "x",
      "test:rules": "x",
      "test:rules:b": "x",
      "test:integration:c": "x",
      "test:script-d": "x",
    }),
    ["test:a", "test:script-d"],
  );
});

test("a bad CI_UNIT_CONCURRENCY is refused, never read as zero workers", () => {
  assert.strictEqual(resolveConcurrency(undefined, 4), 4);
  assert.strictEqual(resolveConcurrency("", 4), 4);
  assert.strictEqual(resolveConcurrency("2", 4), 2);
  for (const bad of ["0", "-1", "two", "1.5"]) {
    assert.throws(() => resolveConcurrency(bad, 4), /positive integer/);
  }
});

test("suites run at the same time", () =>
  withPackage({ a: rendezvous(3), b: rendezvous(3), c: rendezvous(3) }, async (cwd, suites) => {
    const results = await runAll(suites, { cwd, concurrency: 3 });
    assert.deepStrictEqual(results.map((r) => r.error), [null, null, null]);
  }));

test("never more than the given number at once", () => {
  // Each suite fails if it finds another one's lock.
  const exclusive = `
    const fs = require("fs");
    fs.mkdirSync("lock");
    setTimeout(() => fs.rmdirSync("lock"), 150);
  `;
  return withPackage({ a: exclusive, b: exclusive, c: exclusive }, async (cwd, suites) => {
    const results = await runAll(suites, { cwd, concurrency: 1 });
    assert.deepStrictEqual(results.map((r) => r.error), [null, null, null]);
  });
});

test("one red suite fails the run, is named, and stops no other suite", () =>
  withPackage(
    {
      red: 'console.error("RED OUTPUT"); process.exit(3);',
      green1: 'console.log("GREEN1 RAN");',
      green2: 'console.log("GREEN2 RAN");',
    },
    async (cwd) => {
      const { value, text } = await captured(() => main(cwd));
      assert.strictEqual(value, 1);
      assert.match(text, /- test:red \(exit 3\)/);
      assert.match(text, /RED OUTPUT/);
      assert.match(text, /GREEN1 RAN/);
      assert.match(text, /GREEN2 RAN/);
      assert.match(text, /Suites: 2\/3 passed/);
    },
  ));

test("an all-green run passes", () =>
  withPackage({ a: "", b: "" }, async (cwd) => {
    const { value, text } = await captured(() => main(cwd));
    assert.strictEqual(value, 0);
    assert.match(text, /Suites: 2\/2 passed/);
  }));

test("no suites is a failure", () =>
  withPackage({}, async (cwd) => {
    const { value, text } = await captured(() => main(cwd));
    assert.strictEqual(value, 1);
    assert.match(text, /refusing to pass vacuously/);
  }));

test("the build type-checks every test, since the suites do not", () => {
  const root = path.join(__dirname, "..", "..");
  const tsconfig = JSON.parse(fs.readFileSync(path.join(root, "tsconfig.json"), "utf8"));
  const check = JSON.parse(fs.readFileSync(path.join(root, "tsconfig.check.json"), "utf8"));
  assert.deepStrictEqual(check.include, ["src"]);
  assert.strictEqual(check.exclude, undefined);
  assert.strictEqual(check.extends, "./tsconfig.json");
  assert.strictEqual(check.compilerOptions, undefined);
  assert.strictEqual(tsconfig.compilerOptions.strict, true);
  assert.ok(tsconfig.include.includes("src/index.ts"));
  assert.ok(tsconfig.include.includes("src/**/*.d.ts"));
  assert.ok(tsconfig.include.every((entry) => entry === "src/**/*.d.ts" || !entry.includes("*")));
  assert.strictEqual(tsconfig.exclude, undefined);
  assert.strictEqual(tsconfig.extends, undefined);
  const { build } = require(path.join(root, "package.json")).scripts;
  assert.strictEqual(build, "tsc --noEmit -p tsconfig.check.json && tsc -p tsconfig.json");
  const ts = require("typescript");
  const entries = (config) => ts.parseJsonConfigFileContent(config, ts.sys, root).fileNames;
  const tests = ts.sys.readDirectory(path.join(root, "src"), [".ts"], [], ["**/*.test.ts"]);
  const checked = new Set(entries(check));
  const shipped = new Set(entries(tsconfig));
  // Admin scripts also use a few shared libraries. A previous local build
  // can hide missing output files, so compare against the compiler graph.
  const runtime = ts.getParsedCommandLineOfConfigFile(path.join(root, "tsconfig.json"), {}, ts.sys);
  const files = ts.createProgram(runtime.fileNames, runtime.options).getSourceFiles();
  const modules = new Set(files.map((file) => path.resolve(file.fileName)));
  const scripts = path.join(root, "scripts");
  for (const script of fs.readdirSync(scripts).filter((name) => name.endsWith(".js"))) {
    const source = fs.readFileSync(path.join(scripts, script), "utf8");
    for (const [, name] of source.matchAll(/require\(["']\.\.\/lib\/([\w/-]+)["']\)/g)) {
      assert.ok(modules.has(path.join(root, "src", name + ".ts")), script + " needs " + name);
    }
  }
  assert.ok(tests.length > 0);
  for (const testFile of tests) {
    assert.ok(checked.has(testFile), testFile);
    assert.ok(!shipped.has(testFile), testFile);
    assert.ok(!modules.has(path.resolve(testFile)), testFile);
  }
});

test("a hung suite is stopped with its children and fails by name", () =>
  withPackage(
    {
      hung: `
        console.log("BEFORE HANG");
        setInterval(() => require("fs").appendFileSync("beats", "."), 50);
      `,
    },
    async (cwd) => {
      const { value, text } = await captured(() => main(cwd, { timeoutMs: 3000 }));
      assert.strictEqual(value, 1);
      assert.match(text, /- test:hung \(timed out after 3s\)/);
      assert.match(text, /BEFORE HANG/);
      // The suite is npm's child: it must be stopped too, not only npm.
      const beats = () => fs.statSync(path.join(cwd, "beats")).size;
      const atReturn = beats();
      assert.ok(atReturn > 0, "the suite never started");
      await new Promise((r) => setTimeout(r, 500));
      assert.strictEqual(beats(), atReturn);
    },
  ));

(async () => {
  let failures = 0;
  for (const { name, fn } of checks) {
    try {
      await fn();
      console.log(`  ok  ${name}`);
    } catch (err) {
      failures++;
      console.error(`  FAIL  ${name}`);
      console.error(`        ${err && err.message}`);
    }
  }
  console.log(`\n${checks.length - failures}/${checks.length} checks passed.`);
  if (failures > 0) process.exit(1);
})();
