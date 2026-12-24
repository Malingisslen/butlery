/**
 * Read-only: where the database still names an account that no longer exists.
 *
 * Reads the documents of every collection that is in the database or on one of
 * the erasure lists, and looks for account ids (28 letters and digits) in
 * document ids, field names and values. An id that Firebase Auth does not know
 * is counted per collection and top-level field, and the stored files whose
 * path or metadata names such an id per folder.
 *
 * Prints counts, collection names and the top-level field names that the rules
 * or the server code mention, never an id or a value. Writes nothing. A subcollection that no list names is not read.
 *
 * Usage (from functions/, after `npm run build`):
 *   GOOGLE_APPLICATION_CREDENTIALS=<service-account.json> \
 *     node scripts/measure-erased-accounts.js --project <id>
 */

const fs = require("fs");
const path = require("path");
const { initializeApp } = require("firebase-admin/app");
const { getAuth } = require("firebase-admin/auth");
const { FieldPath, getFirestore } = require("firebase-admin/firestore");
const { getStorage } = require("firebase-admin/storage");
const { requireProject } = require("../lib/admin/require-project");
const {
  COLLECTIONS_TO_DELETE,
  KNOWN_SUBCOLLECTION_NAMES,
} = require("../lib/admin/reset-collection-lists");
const {
  USER_SUBCOLLECTIONS,
  TRIGGER_OWNED_SUBCOLLECTIONS,
} = require("../lib/account/account-deletion-cascade");

const PROJECT = requireProject();
initializeApp({ projectId: PROJECT });
const db = getFirestore();

const PAGE = 500;
/** A larger collection is reported as skipped, to bound the cost of a run. */
const MAX_DOCS_PER_COLLECTION = 30000;
const MAX_FILES = 100000;
const ACCOUNT_ID = /(?<![A-Za-z0-9])[A-Za-z0-9]{28}(?![A-Za-z0-9])/g;

function codeWords() {
  const root = path.join(__dirname, "..");
  const files = fs
    .readdirSync(path.join(root, "src"), { recursive: true })
    .filter((f) => f.endsWith(".ts"))
    .map((f) => path.join(root, "src", f));
  files.push(path.join(root, "..", "firestore.rules"));
  return new Set(
    files.flatMap((f) => fs.readFileSync(f, "utf8").match(/\w+/g) ?? []),
  );
}

async function liveAccounts() {
  const uids = new Set();
  let token;
  do {
    const page = await getAuth().listUsers(1000, token);
    for (const user of page.users) uids.add(user.uid);
    token = page.pageToken;
  } while (token);
  return uids;
}

/** Calls `found(id, kind)` for each account id in `value`, at any depth. */
function walk(value, found) {
  if (typeof value === "string") {
    for (const id of value.match(ACCOUNT_ID) ?? []) found(id, "value");
  } else if (Array.isArray(value)) {
    for (const item of value) walk(item, found);
  } else if (value && typeof value.path === "string" && value.firestore) {
    walk(value.path, found);
  } else if (value && Object.getPrototypeOf(value) === Object.prototype) {
    for (const [key, item] of Object.entries(value)) {
      for (const id of key.match(ACCOUNT_ID) ?? []) found(id, "key");
      walk(item, found);
    }
  }
}

function collectionPattern(ref) {
  return ref.path
    .split("/")
    .map((part, i) => (i % 2 === 0 ? part : "*"))
    .join("/");
}

/** Counts files only: nothing is downloaded, and no file name is printed. */
async function countFiles(live, known) {
  const bucket = getStorage().bucket(`${PROJECT}.firebasestorage.app`);
  const places = new Map();
  let files = 0;
  let pageToken;
  do {
    const [page, next] = await bucket.getFiles({
      autoPaginate: false,
      maxResults: 1000,
      pageToken,
    });
    for (const file of page) {
      files++;
      const folder = file.name
        .split("/")
        .slice(0, -1)
        .map((part) => (known.has(part) ? part : "*"))
        .join("/");
      const note = (where) => (id) => {
        if (live.has(id) || known.has(id)) return;
        const place = `${folder} (${where})`;
        const entry = places.get(place) ?? { files: new Set(), ids: new Set() };
        entry.files.add(file.name);
        entry.ids.add(id);
        places.set(place, entry);
      };
      walk(file.name, note("path"));
      walk(file.metadata.metadata, note("metadata"));
    }
    pageToken = next?.pageToken;
  } while (pageToken && files < MAX_FILES);

  console.log(`files=${files}${pageToken ? " (stopped at the limit)" : ""}`);
  for (const [place, entry] of [...places].sort()) {
    console.log(`file ${place} files=${entry.files.size} ids=${entry.ids.size}`);
  }
}

async function main() {
  const live = await liveAccounts();
  const known = codeWords();
  const names = new Set([
    ...(await db.listCollections()).map((c) => c.id),
    ...COLLECTIONS_TO_DELETE.flatMap((t) => [t.name, ...(t.subcollections ?? [])]),
    ...KNOWN_SUBCOLLECTION_NAMES,
    ...USER_SUBCOLLECTIONS,
    ...TRIGGER_OWNED_SUBCOLLECTIONS,
  ]);

  const places = new Map();
  const gone = new Set();
  // The cascade writes one audit row per change to another person's data.
  const erased = new Set();
  let read = 0;

  for (const name of [...names].sort()) {
    const group = db.collectionGroup(name);
    const size = (await group.count().get()).data().count;
    if (size > MAX_DOCS_PER_COLLECTION) {
      console.log(`skipped ${name} docs=${size}`);
      continue;
    }
    let last;
    for (;;) {
      let query = group.orderBy(FieldPath.documentId()).limit(PAGE);
      if (last) query = query.startAfter(last);
      const page = await query.get();
      for (const doc of page.docs) {
        read++;
        const data = doc.data();
        if (
          name === "audit_logs" &&
          String(data.operation).startsWith("cascade_") &&
          !live.has(data.userId)
        ) {
          erased.add(data.userId);
        }
        const collection = collectionPattern(doc.ref);
        const note = (where) => (id, kind) => {
          if (live.has(id) || known.has(id)) return;
          gone.add(id);
          const place = `${collection} ${where} (${kind})`;
          const entry = places.get(place) ?? { docs: new Set(), ids: new Set() };
          entry.docs.add(doc.ref.path);
          entry.ids.add(id);
          places.set(place, entry);
        };
        walk(doc.ref.path, note("document path"));
        for (const [field, value] of Object.entries(data)) {
          for (const id of field.match(ACCOUNT_ID) ?? []) {
            note("top-level field name")(id, "key");
          }
          walk(value, note(known.has(field) ? field : "(other field)"));
        }
      }
      if (page.size < PAGE) break;
      last = page.docs[page.size - 1];
    }
  }

  console.log(`live_accounts=${live.size}`);
  console.log(`collections=${names.size} documents_read=${read}`);
  console.log(`unknown_account_ids=${gone.size}`);
  console.log(`of_which_logged_as_erased=${[...gone].filter((id) => erased.has(id)).length}`);
  for (const [place, { docs, ids }] of [...places].sort()) {
    const logged = [...ids].filter((id) => erased.has(id)).length;
    console.log(`${place} docs=${docs.size} ids=${ids.size} logged_as_erased=${logged}`);
  }
  await countFiles(live, known);
}

main().catch((err) => {
  console.error(`measure-erased-accounts failed: ${err.code || err.name}`);
  process.exit(1);
});
