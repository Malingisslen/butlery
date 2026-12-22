/**
 * `onTrashItemDeleted` (BUT-907) — unit tests with a fake db and bucket, no
 * emulator.
 *
 * A deleted trash copy takes its photos with it only when the recipe was not
 * restored and no copy with the same id stands now. The ordering
 * case (delete, restore, delete, then the first trigger arrives late) is the
 * one a recipe-exists check alone gets wrong. The recipe's stored page text
 * (källtext) goes only where the photos go. A photo another of the owner's
 * records shows is kept, unless the recipe has an open report (BUT-2635).
 *
 * Run: npx ts-node src/__tests__/cleanup-trash-storage.test.ts
 */

import { getApps, initializeApp } from "firebase-admin/app";
if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-cleanup-trash-storage" });
}

// eslint-disable-next-line @typescript-eslint/no-require-imports
const { handleTrashItemDeleted } = require("../cleanup/cleanup-trash-storage");
// eslint-disable-next-line @typescript-eslint/no-require-imports
const { deleteRecipePhotos } = require("../cleanup/storage-path-guard");

const UID = "owner-uid";
const OTHER = "other-uid";
const ID = "recipe-1";
const T1 = Date.UTC(2026, 9, 9, 12, 0, 0);
const T2 = T1 + 60_000;

// The share-event step is under test in clear-shared-event-images.test.ts;
// here it reads no events and writes nothing.
const NO_FEED = {
  collection: () => {
    const q = {
      where: () => q,
      limit: () => q,
      get: async () => ({ docs: [] }),
    };
    return q;
  },
  batch: () => ({ update: () => undefined, commit: async () => undefined }),
};

let failed = 0;
let passed = 0;
function check(name: string, ok: boolean, detail = ""): void {
  if (ok) {
    passed++;
    console.log(`  PASS  ${name}`);
  } else {
    failed++;
    console.log(`  FAIL  ${name}${detail ? `\n        ${detail}` : ""}`);
  }
}

const url = (p: string): string =>
  `https://firebasestorage.googleapis.com/v0/b/bucket/o/${encodeURIComponent(p)}?alt=media&token=t`;
const ts = (ms: number) => ({ toMillis: () => ms });

/** The records in [docs] directly under [name] that match one photo-link query. */
function photoRecords(
  docs: Map<string, Record<string, unknown>>,
  name: string,
  [field, op, value]: [string, string, unknown],
) {
  const at = (row: unknown) =>
    field.split(".").reduce<unknown>((v, k) => (v as Record<string, unknown> | undefined)?.[k], row);
  const wanted = value as unknown[];
  return [...docs]
    .filter(([path]) => path.startsWith(`${name}/`) && !path.slice(name.length + 1).includes("/"))
    .filter(([, row]) => {
      const actual = at(row);
      return op === "array-contains-any"
        ? Array.isArray(actual) && actual.some((v) => wanted.includes(v))
        : wanted.includes(actual);
    })
    .map(([, row]) => ({ data: () => row }));
}

class FakeDb {
  openReport = false;
  docs = new Map<string, Record<string, unknown>>();
  doc(path: string) {
    return {
      get: async () => {
        const data = this.docs.get(path);
        return { exists: data !== undefined, get: (f: string) => data?.[f] };
      },
      delete: async () => {
        this.docs.delete(path);
      },
    };
  }
  collection(name: string) {
    const filters: [string, string, unknown][] = [];
    const q = {
      where: (field: string, op: string, value: unknown) => {
        filters.push([field, op, value]);
        return q;
      },
      limit: () => q,
      get: async () => {
        if (name === "reports") return { empty: !this.openReport, docs: [] };
        const docs = photoRecords(this.docs, name, filters[0]);
        return { empty: docs.length === 0, docs };
      },
    };
    return { where: q.where };
  }
}

class FakeBucket {
  files: Set<string>;
  deleted: string[] = [];
  tokens = "t";
  constructor(files: string[]) {
    this.files = new Set(files);
  }
  file(path: string) {
    return {
      getMetadata: async () => {
        if (!this.files.has(path)) {
          throw Object.assign(new Error("not found"), { code: 404 });
        }
        return [{ metadata: { firebaseStorageDownloadTokens: this.tokens } }];
      },
      delete: async () => {
        if (!this.files.has(path)) {
          const e = new Error("not found") as Error & { code: number };
          e.code = 404;
          throw e;
        }
        this.files.delete(path);
        this.deleted.push(path);
      },
    };
  }
}

const PHOTO = `users/${UID}/recipes/recipe_1.png`;
const THUMB = `users/${UID}/recipes/thumbnails/recipe_1.png`;
const copy = (deletedAtMs: number, imageUrls: string[] = [url(PHOTO)]) => ({
  kind: "recipe",
  ownerId: UID,
  sourceId: ID,
  title: "Gryta",
  thumbnailUrl: url(THUMB),
  payload: { core: { title: "Gryta", imageUrls, createdBy: UID }, type: 0 },
  deletedAt: ts(deletedAtMs),
  expireAt: ts(deletedAtMs + 30 * 86_400_000),
});

async function main(): Promise<void> {
  console.log("onTrashItemDeleted (BUT-907)\n");

  {
    const db = new FakeDb();
    db.docs.set(`users/${UID}/recipes/${ID}`, { core: {} });
    const bucket = new FakeBucket([PHOTO, THUMB]);
    const out = await handleTrashItemDeleted({ db, bucket, feed: NO_FEED }, UID, ID, copy(T1));
    check("a restored recipe keeps its photos", out === "restored" && bucket.deleted.length === 0,
      `outcome=${out} deleted=${bucket.deleted}`);
  }
  {
    const db = new FakeDb();
    const bucket = new FakeBucket([PHOTO, THUMB]);
    const out = await handleTrashItemDeleted({ db, bucket, feed: NO_FEED }, UID, ID, copy(T1));
    check("no recipe and no copy: photo and thumbnail deleted", out === "deleted" &&
      bucket.deleted.includes(PHOTO) && bucket.deleted.includes(THUMB),
      `outcome=${out} deleted=${bucket.deleted}`);
  }
  {
    // delete (T1) -> restore -> delete (T2); the T1 copy's trigger arrives now.
    const db = new FakeDb();
    db.docs.set(`users/${UID}/trash/${ID}`, copy(T2));
    const bucket = new FakeBucket([PHOTO, THUMB]);
    const out = await handleTrashItemDeleted({ db, bucket, feed: NO_FEED }, UID, ID, copy(T1));
    check("delete, restore, delete, then a late first trigger deletes nothing",
      out === "superseded" && bucket.deleted.length === 0,
      `outcome=${out} deleted=${bucket.deleted}`);
  }
  {
    // A thumbnail URL that cannot be derived from any photo in the payload.
    const ownThumb = `users/${UID}/recipes/thumbnails/other_thumb.jpg`;
    const db = new FakeDb();
    const bucket = new FakeBucket([ownThumb]);
    const data = copy(T1, []);
    data.thumbnailUrl = url(ownThumb);
    await handleTrashItemDeleted({ db, bucket, feed: NO_FEED }, UID, ID, data);
    check("the copy's own thumbnailUrl is deleted", bucket.deleted.includes(ownThumb),
      `deleted=${bucket.deleted}`);
  }
  {
    const gone = await deleteRecipePhotos(new FakeBucket([]), UID, [url(PHOTO)], "t");
    check("a file already gone (404) is done, not failed",
      gone.failed === 0 && gone.deleted === 0, JSON.stringify(gone));
    const broken = {
      file: () => ({
        delete: async () => {
          const e = new Error("boom") as Error & { code: number };
          e.code = 500;
          throw e;
        },
      }),
    };
    const failedRun = await deleteRecipePhotos(broken, UID, [url(PHOTO)], "t");
    check("a file that fails to delete counts as failed", failedRun.failed === 1,
      JSON.stringify(failedRun));
  }
  {
    const db = new FakeDb();
    const foreign = [
      `users/${OTHER}/recipes/a.jpg`,
      `users/${UID}/avatars/me.jpg`,
      `users/${UID}/exports/bundle.zip`,
    ];
    const bucket = new FakeBucket(foreign);
    const data = copy(T1, [
      url(`users/${OTHER}/recipes/a.jpg`),
      url(`users/${UID}/avatars/me.jpg`),
      url(`users/${UID}/exports/bundle.zip`),
      url(`users/${UID}/recipes/../../${OTHER}/recipes/a.jpg`),
    ]);
    data.thumbnailUrl = url(`users/${UID}/avatars/me.jpg`);
    await handleTrashItemDeleted({ db, bucket, feed: NO_FEED }, UID, ID, data);
    check("traversal, other-uid, avatar and export paths are refused",
      bucket.deleted.length === 0, `deleted=${bucket.deleted}`);
  }

  // ── a photo another of the owner's records shows (BUT-2635) ──
  const sharing = () => {
    const db = new FakeDb();
    db.docs.set(`users/${UID}/recipes/recipe-2`, { core: { imageUrls: [url(PHOTO)] } });
    return { db, bucket: new FakeBucket([PHOTO, THUMB]) };
  };
  {
    const { db, bucket } = sharing();
    const out = await handleTrashItemDeleted({ db, bucket, feed: NO_FEED }, UID, ID, copy(T1));
    check("a photo another recipe shows is kept with its thumbnail",
      out === "deleted" && bucket.deleted.length === 0, `outcome=${out} deleted=${bucket.deleted}`);
    db.docs.delete(`users/${UID}/recipes/recipe-2`);
    await handleTrashItemDeleted({ db, bucket, feed: NO_FEED }, UID, "recipe-2",
      { ...copy(T1), sourceId: "recipe-2" });
    check("the last copy showing it takes it along",
      bucket.deleted.includes(PHOTO) && bucket.deleted.includes(THUMB), `deleted=${bucket.deleted}`);
  }
  {
    // A moderator's takedown of a recipe the owner had already deleted.
    const { db, bucket } = sharing();
    db.openReport = true;
    await handleTrashItemDeleted({ db, bucket, feed: NO_FEED }, UID, ID, copy(T1));
    check("an open report deletes the photo although another recipe shows it",
      bucket.deleted.includes(PHOTO) && bucket.deleted.includes(THUMB), `deleted=${bucket.deleted}`);
  }
  for (const openReport of [true, false]) {
    // The copy names only the photo; the other recipe shows only its thumbnail.
    const db = new FakeDb();
    db.openReport = openReport;
    db.docs.set(`users/${UID}/recipes/recipe-2`, { core: { thumbnailUrl: url(THUMB) } });
    const bucket = new FakeBucket([PHOTO, THUMB]);
    await handleTrashItemDeleted({ db, bucket, feed: NO_FEED }, UID, ID,
      { ...copy(T1), thumbnailUrl: null });
    check(`a thumbnail only another recipe shows ${openReport ? "goes with an open report" : "is kept without a report"}`,
      bucket.deleted.includes(PHOTO) && bucket.deleted.includes(THUMB) === openReport,
      `deleted=${bucket.deleted}`);
  }
  {
    const { db, bucket } = sharing();
    db.openReport = true;
    const collection = db.collection.bind(db);
    let lookups = 0;
    db.collection = (name: string) => {
      if (name === "reports" && ++lookups === 1) throw new Error("unavailable");
      return collection(name);
    };
    await handleTrashItemDeleted({ db, bucket, feed: NO_FEED }, UID, ID, copy(T1));
    check("a report lookup that fails once is tried again, and the photo goes",
      lookups === 2 && bucket.deleted.includes(PHOTO) && bucket.deleted.includes(THUMB),
      `lookups=${lookups} deleted=${bucket.deleted}`);
  }
  {
    const { db, bucket } = sharing();
    const collection = db.collection.bind(db);
    let lookups = 0;
    db.collection = (name: string) => {
      if (name === "reports") {
        lookups++;
        throw new Error("unavailable");
      }
      return collection(name);
    };
    const out = await handleTrashItemDeleted({ db, bucket, feed: NO_FEED }, UID, ID, copy(T1));
    check("a report lookup that fails twice keeps the shared photo and throws nothing",
      out === "deleted" && lookups === 2 && bucket.deleted.length === 0,
      `outcome=${out} lookups=${lookups} deleted=${bucket.deleted}`);
  }

  // ── the stored page text (källtext) ──
  const TEXT = `users/${UID}/recipe_source_texts/${ID}`;
  {
    const db = new FakeDb();
    db.docs.set(TEXT, { text: "Sidtext" });
    const out = await handleTrashItemDeleted({ db, bucket: new FakeBucket([PHOTO]), feed: NO_FEED }, UID, ID, copy(T1));
    check("deleted: the page text goes", out === "deleted" && !db.docs.has(TEXT),
      `outcome=${out} text=${db.docs.has(TEXT)}`);
  }
  {
    const db = new FakeDb();
    db.docs.set(TEXT, { text: "Sidtext" });
    const data = { ...copy(T1), sourceId: "recipe-9" };
    db.docs.set(`users/${UID}/recipe_source_texts/recipe-9`, { text: "Annan" });
    const out = await handleTrashItemDeleted({ db, bucket: new FakeBucket([]), feed: NO_FEED }, UID, ID, data);
    check("deleted: the text of the copy's sourceId goes, not the item id's",
      out === "deleted" && !db.docs.has(`users/${UID}/recipe_source_texts/recipe-9`) &&
        db.docs.has(TEXT), `outcome=${out}`);
  }
  {
    const db = new FakeDb();
    db.docs.set(TEXT, { text: "Sidtext" });
    db.docs.set(`users/${UID}/recipes/${ID}`, { core: {} });
    const out = await handleTrashItemDeleted({ db, bucket: new FakeBucket([PHOTO]), feed: NO_FEED }, UID, ID, copy(T1));
    check("restored: the page text stays", out === "restored" && db.docs.has(TEXT),
      `outcome=${out}`);
  }
  {
    const db = new FakeDb();
    db.docs.set(TEXT, { text: "Sidtext" });
    db.docs.set(`users/${UID}/trash/${ID}`, copy(T2));
    const out = await handleTrashItemDeleted({ db, bucket: new FakeBucket([PHOTO]), feed: NO_FEED }, UID, ID, copy(T1));
    check("superseded: the page text stays", out === "superseded" && db.docs.has(TEXT),
      `outcome=${out}`);
  }
  {
    class TextDeleteFails extends FakeDb {
      doc(path: string) {
        const inner = super.doc(path);
        if (path !== TEXT) return inner;
        return { ...inner, delete: async () => { throw new Error("unavailable"); } };
      }
    }
    const db = new TextDeleteFails();
    db.docs.set(TEXT, { text: "Sidtext" });
    const bucket = new FakeBucket([PHOTO, THUMB]);
    let threw = false;
    let out = "";
    try {
      out = await handleTrashItemDeleted({ db, bucket, feed: NO_FEED }, UID, ID, copy(T1));
    } catch {
      threw = true;
    }
    check("a failed page-text delete is logged, not thrown, and the photos still go",
      !threw && out === "deleted" && bucket.deleted.includes(PHOTO),
      `threw=${threw} outcome=${out}`);
  }

  console.log(`\n${passed}/${passed + failed} passed`);
  if (failed > 0) process.exit(1);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
