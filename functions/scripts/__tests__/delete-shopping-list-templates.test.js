/**
 * Tests for the shopping_list_templates cleanup script.
 *
 * Plain Node + node:assert, run by `npm run test:script-shopping-templates-delete`,
 * which run-ci-unit-tests.js discovers. The CLI cases need `npm run build`
 * (the script loads lib/admin/require-project). The emulator case runs only
 * when FIRESTORE_EMULATOR_HOST is set and GCLOUD_PROJECT is a `demo-` project,
 * e.g.:
 *   npx firebase emulators:exec --only firestore --project demo-shopping-templates \
 *     "node scripts/__tests__/delete-shopping-list-templates.test.js"
 */

const assert = require("assert");
const path = require("path");
const { spawnSync } = require("child_process");
const {
  COLLECTION,
  PAGE_SIZE,
  checkTarget,
  deleteAllTemplates,
  run,
} = require("../delete-shopping-list-templates.js");

const SCRIPT = path.join(__dirname, "..", "delete-shopping-list-templates.js");

const results = [];
async function test(name, fn) {
  try {
    await fn();
    results.push({ name, ok: true });
  } catch (err) {
    results.push({ name, ok: false, err });
  }
}

/**
 * In-memory stand-in for the slice of the Firestore API the script uses.
 * `stuck` makes deletes no-ops; `onEmptyPage` runs once when a page read
 * first comes back empty, to model a write landing after the last page.
 */
function fakeDb(docs, { stuck = false, onEmptyPage = null } = {}) {
  const store = new Map(docs.map((d) => [d.id, d.data]));
  const writes = [];
  const reads = [];
  let pageReads = 0;
  const doc = (id) => ({ id, ref: { path: `${COLLECTION}/${id}` } });
  const query = (name, filter, limit) => ({
    where: (field, op, value) => {
      assert.strictEqual(op, "==");
      return query(name, { field, value }, limit);
    },
    select: (...fields) => {
      reads.push({ select: fields });
      return query(name, filter, limit);
    },
    limit: (n) => query(name, filter, n),
    count: () => ({
      get: async () => {
        const n = name !== COLLECTION
          ? 0
          : [...store.values()].filter((d) => !filter || d[filter.field] === filter.value).length;
        return { data: () => ({ count: n }) };
      },
    }),
    get: async () => {
      assert.strictEqual(name, COLLECTION);
      // A loop that never stops should fail this suite, not hang CI.
      pageReads++;
      if (pageReads > 50) throw new Error("more than 50 page reads; the delete loop did not stop");
      const ids = [...store.keys()].slice(0, limit ?? Infinity);
      if (ids.length === 0 && onEmptyPage) {
        const hook = onEmptyPage;
        onEmptyPage = null;
        hook(store);
      }
      return { empty: ids.length === 0, size: ids.length, docs: ids.map(doc) };
    },
  });
  return {
    store,
    writes,
    reads,
    collection: (name) => query(name, null, undefined),
    batch: () => {
      const pending = [];
      return {
        delete: (ref) => pending.push(ref.path),
        commit: async () => {
          for (const p of pending) {
            writes.push({ delete: p });
            if (!stuck) store.delete(p.slice(COLLECTION.length + 1));
          }
        },
      };
    },
  };
}

function seed(n, { publicEvery = 2 } = {}) {
  return Array.from({ length: n }, (_, i) => ({
    id: `secret-template-${i}`,
    data: { ownerId: `secret-uid-${i}`, name: "Mormors lista", isPublic: i % publicEvery === 0 },
  }));
}

function capture() {
  const lines = [];
  return { lines, log: (line) => lines.push(line) };
}

function cli(args, extraEnv = {}) {
  const env = { ...process.env };
  for (const name of [
    "FIRESTORE_EMULATOR_HOST",
    "GOOGLE_APPLICATION_CREDENTIALS",
    "GOOGLE_CLOUD_PROJECT",
    "GCLOUD_PROJECT",
  ]) {
    delete env[name];
  }
  return spawnSync(process.execPath, [SCRIPT, ...args], {
    env: { ...env, ...extraEnv },
    encoding: "utf8",
    timeout: 20000,
  });
}

async function unitTests() {
  const { requireProject } = require("../../lib/admin/require-project");

  await test("target: no --project is refused", () => {
    assert.throws(
      () => checkTarget({ argv: [], env: {}, requireProject }),
      /^Error: REFUSED: pass the target explicitly/,
    );
    assert.throws(
      () => checkTarget({ argv: ["--delete"], env: {}, requireProject }),
      /REFUSED/,
    );
  });

  await test("target: a project outside the admin allowlist is refused", () => {
    assert.throws(
      () => checkTarget({ argv: ["--project", "demo-x", "--delete"], env: {}, requireProject }),
      /REFUSED/,
    );
  });

  await test("target: an emulator host is refused even with a valid project", () => {
    assert.throws(
      () =>
        checkTarget({
          argv: ["--project", "butlery-app-staging"],
          env: { FIRESTORE_EMULATOR_HOST: "localhost:8080" },
          requireProject,
        }),
      /REFUSED: FIRESTORE_EMULATOR_HOST/,
    );
  });

  await test("target: an unknown flag (e.g. a misspelt --delete) is refused", () => {
    for (const argv of [
      ["--project", "butlery-app-staging", "--delet"],
      ["--project", "butlery-app-staging", "--apply"],
    ]) {
      assert.throws(() => checkTarget({ argv, env: {}, requireProject }), /unknown argument/);
    }
  });

  await test("target: both --project spellings pass and return the id", () => {
    for (const argv of [
      ["--project", "butlery-app-staging"],
      ["--project=butlery-app-staging", "--delete"],
      ["--delete", "--project", "butlery-prod"],
    ]) {
      const expected = argv.join(" ").includes("butlery-prod") ? "butlery-prod" : "butlery-app-staging";
      assert.strictEqual(checkTarget({ argv, env: {}, requireProject }), expected);
    }
  });

  await test("CLI: no --project exits non-zero before initializing anything", () => {
    const r = cli(["--delete"]);
    assert.strictEqual(r.status, 1, r.stderr);
    assert.match(r.stderr, /REFUSED: pass the target explicitly/);
    assert.strictEqual(r.stdout, "");
  });

  await test("CLI: an emulator host exits non-zero before initializing anything", () => {
    // A demo- id, so that if this check broke, requireProject would still
    // refuse and nothing would connect anywhere.
    const r = cli(["--project", "demo-refused"], { FIRESTORE_EMULATOR_HOST: "127.0.0.1:1" });
    assert.strictEqual(r.status, 1, r.stderr);
    assert.match(r.stderr, /REFUSED: FIRESTORE_EMULATOR_HOST/);
    assert.strictEqual(r.stdout, "");
  });

  await test("dry run counts the collection and its public documents and writes nothing", async () => {
    const db = fakeDb(seed(7));
    const out = capture();
    const code = await run(db, { doDelete: false, log: out.log });
    assert.strictEqual(code, 0);
    assert.deepStrictEqual(db.writes, []);
    assert.strictEqual(db.store.size, 7);
    assert.deepStrictEqual(out.lines, [
      "mode=dry-run",
      `${COLLECTION}=7`,
      `${COLLECTION}_public=4`,
    ]);
  });

  await test("--delete pages through more than one page and ends at 0", async () => {
    const db = fakeDb(seed(PAGE_SIZE * 2 + 3));
    const out = capture();
    const code = await run(db, { doDelete: true, log: out.log });
    assert.strictEqual(code, 0);
    assert.strictEqual(db.store.size, 0);
    assert.strictEqual(db.writes.length, PAGE_SIZE * 2 + 3);
    assert.ok(out.lines.includes("pages=3"), out.lines.join("\n"));
    assert.ok(out.lines.includes(`deleted=${PAGE_SIZE * 2 + 3}`));
    assert.ok(out.lines.includes(`${COLLECTION}_after=0`));
  });

  await test("page reads fetch references only, never document data", async () => {
    const db = fakeDb(seed(3));
    await deleteAllTemplates(db);
    assert.ok(db.reads.length > 0);
    for (const r of db.reads) assert.deepStrictEqual(r.select, []);
  });

  await test("a page that did not shrink stops with an error and no recount", async () => {
    const db = fakeDb(seed(5), { stuck: true });
    const out = capture();
    await assert.rejects(
      run(db, { doDelete: true, log: out.log, pageSize: 2 }),
      (err) => err.code === "PAGE_DID_NOT_SHRINK",
    );
    assert.strictEqual(db.writes.length, 2, "only the first page was sent");
    assert.ok(!out.lines.some((l) => l.includes("_after=")), out.lines.join("\n"));
  });

  await test("a document left after the delete makes the exit code non-zero", async () => {
    const db = fakeDb(seed(3), {
      onEmptyPage: (store) => store.set("late", { isPublic: false }),
    });
    const out = capture();
    const code = await run(db, { doDelete: true, log: out.log });
    assert.strictEqual(code, 1);
    assert.ok(out.lines.includes(`${COLLECTION}_after=1`), out.lines.join("\n"));
  });

  await test("output names no document id, uid or content", async () => {
    const db = fakeDb(seed(4));
    const out = capture();
    await run(db, { doDelete: true, log: out.log });
    const text = out.lines.join("\n");
    assert.ok(!/secret|Mormor/.test(text), text);
  });
}

async function emulatorTests() {
  const host = process.env.FIRESTORE_EMULATOR_HOST;
  const projectId = process.env.GCLOUD_PROJECT || "";
  if (!host || !projectId.startsWith("demo-")) {
    console.log(
      "  SKIP  emulator case (needs FIRESTORE_EMULATOR_HOST and a demo- GCLOUD_PROJECT)",
    );
    return;
  }
  const { initializeApp } = require("firebase-admin/app");
  const { getFirestore } = require("firebase-admin/firestore");
  const db = getFirestore(initializeApp({ projectId }, "delete-templates-test"));
  const total = PAGE_SIZE * 2 + 7;

  async function seedEmulator() {
    for (let start = 0; start < total; start += PAGE_SIZE) {
      const batch = db.batch();
      for (let i = start; i < Math.min(start + PAGE_SIZE, total); i++) {
        batch.set(db.collection(COLLECTION).doc(`t${i}`), {
          ownerId: `u${i % 13}`,
          isPublic: i % 3 === 0,
          name: "Lista",
        });
      }
      await batch.commit();
    }
    await db.collection("menu_templates").doc("keep").set({ ownerId: "u1" });
  }

  await test("emulator: seeded collection, dry run then --delete empties it", async () => {
    await seedEmulator();
    const publicCount = Math.ceil(total / 3);

    const dry = capture();
    assert.strictEqual(await run(db, { doDelete: false, log: dry.log }), 0);
    assert.deepStrictEqual(dry.lines, [
      "mode=dry-run",
      `${COLLECTION}=${total}`,
      `${COLLECTION}_public=${publicCount}`,
    ]);
    assert.strictEqual((await db.collection(COLLECTION).count().get()).data().count, total);

    const del = capture();
    assert.strictEqual(await run(db, { doDelete: true, log: del.log }), 0);
    assert.deepStrictEqual(del.lines, [
      "mode=delete",
      `${COLLECTION}=${total}`,
      `${COLLECTION}_public=${publicCount}`,
      `deleted=${total}`,
      "pages=3",
      `${COLLECTION}_after=0`,
      `${COLLECTION}_public_after=0`,
    ]);
    assert.strictEqual((await db.collection(COLLECTION).get()).size, 0);
    assert.ok((await db.collection("menu_templates").doc("keep").get()).exists);
  });
}

async function main() {
  await unitTests();
  await emulatorTests();

  let failed = 0;
  for (const r of results) {
    if (r.ok) console.log(`  PASS  ${r.name}`);
    else {
      failed++;
      console.log(`  FAIL  ${r.name}\n        ${r.err && r.err.message}`);
    }
  }
  console.log(`\n${results.length - failed}/${results.length} passed`);
  if (failed > 0) process.exit(1);
}

main();
