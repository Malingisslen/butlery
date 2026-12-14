/**
 * Phase 2A of retiring `shopping_list_templates`: count, and on request
 * delete, every document left in the collection, so the code that reads it
 * can be removed once production holds none.
 *
 * Dry run unless `--delete`. Prints counts only, never a document id, uid,
 * name or item. Refuses when FIRESTORE_EMULATOR_HOST is set: an emulator
 * answering in place of the named project would print a 0 that says nothing
 * about it.
 *
 * Usage (from functions/, after `npm run build`):
 *   GOOGLE_APPLICATION_CREDENTIALS=<service-account.json> \
 *     node scripts/delete-shopping-list-templates.js --project <id> [--delete]
 */

const COLLECTION = "shopping_list_templates";
// Same page size as TEMPLATE_SWEEP_PAGE in the erasure cascade.
const PAGE_SIZE = 500;

function refuse(reason) {
  throw new Error(`REFUSED: ${reason} Nothing has been initialized.`);
}

/**
 * Returns the project id the operator named, or throws before firebase-admin
 * is initialized.
 */
function checkTarget({ argv, env, requireProject }) {
  if (env.FIRESTORE_EMULATOR_HOST) {
    refuse(
      "FIRESTORE_EMULATOR_HOST is set, so the counts and deletes would reach " +
        "an emulator, not the named project. Unset it.",
    );
  }
  const projectId = requireProject({ argv, env });
  const unknown = argv.filter(
    (arg, i) =>
      arg !== "--delete" &&
      arg !== "--project" &&
      !arg.startsWith("--project=") &&
      argv[i - 1] !== "--project",
  );
  if (unknown.length > 0) {
    refuse(`unknown argument(s): ${unknown.join(" ")}. Only --project and --delete are read.`);
  }
  return projectId;
}

async function countTemplates(db) {
  const all = await db.collection(COLLECTION).count().get();
  const pub = await db
    .collection(COLLECTION)
    .where("isPublic", "==", true)
    .count()
    .get();
  return { total: all.data().count, public: pub.data().count };
}

/**
 * Deletes the collection a page at a time, re-reading from the start after
 * each page. Throws if a page holds only documents the previous page already
 * deleted, the guard `deleteShoppingListTemplates` uses in the erasure cascade.
 */
async function deleteAllTemplates(db, { pageSize = PAGE_SIZE } = {}) {
  let deleted = 0;
  let pages = 0;
  let previous = null;
  for (;;) {
    // select() with no fields reads references only, never a document's data.
    const snap = await db.collection(COLLECTION).select().limit(pageSize).get();
    if (snap.empty) return { deleted, pages };
    const paths = new Set(snap.docs.map((doc) => doc.ref.path));
    const prior = previous;
    if (prior !== null && [...paths].every((p) => prior.has(p))) {
      throw Object.assign(
        new Error(`page did not shrink after ${pages} page(s); stopping`),
        { code: "PAGE_DID_NOT_SHRINK" },
      );
    }
    previous = paths;
    const batch = db.batch();
    for (const doc of snap.docs) batch.delete(doc.ref);
    await batch.commit();
    deleted += snap.size;
    pages++;
  }
}

/** Runs the count, and the delete when asked; returns the process exit code. */
async function run(db, { doDelete, log = console.log, pageSize = PAGE_SIZE }) {
  log(`mode=${doDelete ? "delete" : "dry-run"}`);
  const before = await countTemplates(db);
  log(`${COLLECTION}=${before.total}`);
  log(`${COLLECTION}_public=${before.public}`);
  if (!doDelete) return 0;

  const { deleted, pages } = await deleteAllTemplates(db, { pageSize });
  log(`deleted=${deleted}`);
  log(`pages=${pages}`);
  const after = await countTemplates(db);
  log(`${COLLECTION}_after=${after.total}`);
  log(`${COLLECTION}_public_after=${after.public}`);
  return after.total === 0 ? 0 : 1;
}

async function main() {
  const { requireProject } = require("../lib/admin/require-project");
  const argv = process.argv.slice(2);
  const projectId = checkTarget({ argv, env: process.env, requireProject });
  const { initializeApp } = require("firebase-admin/app");
  const { getFirestore } = require("firebase-admin/firestore");
  initializeApp({ projectId: projectId });
  console.log(`project=${projectId}`);
  process.exitCode = await run(getFirestore(), {
    doDelete: argv.includes("--delete"),
  });
}

if (require.main === module) {
  main().catch((err) => {
    const message = String(err && err.message);
    // Only our own messages are printed whole; a Firestore error's message
    // can carry a document path.
    console.error(
      message.startsWith("REFUSED:") || (err && err.code === "PAGE_DID_NOT_SHRINK")
        ? message
        : `delete-shopping-list-templates failed: ${(err && (err.code || err.name)) || "unknown"}`,
    );
    process.exit(1);
  });
}

module.exports = {
  COLLECTION,
  PAGE_SIZE,
  checkTarget,
  countTemplates,
  deleteAllTemplates,
  run,
};
