/**
 * `onRecipeDeleted` (BUT-907) and the shared path guard — unit tests with a
 * fake db and bucket, no emulator.
 *
 * The recipe's photos stay only while a FRESH trash copy holds them; an open
 * report sends recipe, copy and photos away together; everything else deletes
 * as before. The guard cases pin that a URL the user wrote can only reach
 * their own `users/{uid}/recipes/` files. The recipe's stored page text
 * (källtext) goes where the photos go and stays where they stay. A photo
 * another of the owner's records shows is kept (BUT-2635).
 *
 * Run: npx ts-node src/__tests__/cleanup-recipe-storage.test.ts
 */

import { getApps, initializeApp } from "firebase-admin/app";
import { logger } from "firebase-functions/logger";
if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-cleanup-recipe-storage" });
}

// eslint-disable-next-line @typescript-eslint/no-require-imports
const {
  handleRecipeDeleted,
  onRecipeDeletedEvent,
  FRESH_COPY_WINDOW_MS,
} = require("../cleanup/cleanup-recipe-storage");
// eslint-disable-next-line @typescript-eslint/no-require-imports
const {
  recipePhotoPath,
  recipeThumbnailPaths,
  deleteRecipePhotos,
} = require("../cleanup/storage-path-guard");

const UID = "owner-uid";
const OTHER = "other-uid";
const RECIPE = "recipe-1";
const NOW = Date.UTC(2026, 9, 9, 12, 0, 0);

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

interface Report {
  contentType: string;
  contentId: string;
  status: string;
}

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
  queries = 0;
  docs = new Map<string, Record<string, unknown>>();
  reports: Report[] = [];
  doc(path: string) {
    return {
      get: async () => {
        const data = this.docs.get(path);
        return {
          exists: data !== undefined,
          get: (field: string) => data?.[field],
        };
      },
      delete: async () => {
        this.docs.delete(path);
      },
    };
  }
  collection(name: string) {
    const filters: [string, string, unknown][] = [];
    const reports = this.reports;
    const records = () => {
      this.queries++;
      return photoRecords(this.docs, name, filters[0]);
    };
    const query = {
      where(field: string, op: string, value: unknown) {
        filters.push([field, op, value]);
        return query;
      },
      limit() {
        return query;
      },
      async get() {
        if (name !== "reports") {
          const docs = records();
          return { empty: docs.length === 0, docs };
        }
        const hit = reports.filter((r) =>
          filters.every(([f, op, v]) => {
            const actual = (r as unknown as Record<string, unknown>)[f];
            return op === "in" ? (v as unknown[]).includes(actual) : actual === v;
          }),
        );
        return { empty: hit.length === 0, docs: [] };
      },
    };
    return { where: query.where };
  }
}

// The owner restores while the report query is in flight: the recipe comes
// back and its copy goes, as restoreRecipe's transaction does.
class RestoreDuringReportQuery extends FakeDb {
  constructor(private readonly uid: string, private readonly id: string,
    private readonly recipe: Record<string, unknown>) {
    super();
  }
  collection(name: string) {
    const inner = super.collection(name);
    const restore = () => {
      this.docs.set(`users/${this.uid}/recipes/${this.id}`, this.recipe);
      this.docs.delete(`users/${this.uid}/trash/${this.id}`);
    };
    const wrap = (q: ReturnType<FakeDb["collection"]>["where"]) =>
      (field: string, op: string, value: unknown) => {
        const next = q(field, op, value);
        const get = async () => {
          restore();
          return next.get();
        };
        return { ...next, where: wrap(next.where), limit: () => ({ ...next, get }), get };
      };
    return { where: wrap(inner.where) };
  }
}

// The owner restores inside the handler's own get or delete of the copy, the
// last read before its re-read of the recipe.
class RestoreInsideCopyCall extends FakeDb {
  constructor(private readonly uid: string, private readonly id: string,
    private readonly recipe: Record<string, unknown>,
    private readonly verb: "get" | "delete") {
    super();
  }
  doc(path: string) {
    const inner = super.doc(path);
    if (path !== `users/${this.uid}/trash/${this.id}`) return inner;
    const call = inner[this.verb];
    return {
      ...inner,
      [this.verb]: async () => {
        this.docs.set(`users/${this.uid}/recipes/${this.id}`, this.recipe);
        this.docs.delete(path);
        return call();
      },
    };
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

const PHOTO = `users/${UID}/recipes/recipe_1_abc.jpg`;
const THUMB = `users/${UID}/recipes/thumbnails/recipe_1_abc_thumb.jpg`;
const recipeData = {
  core: { title: "Gryta", imageUrls: [url(PHOTO)], createdBy: UID },
  type: 0,
};
const ts = (ms: number) => ({ toMillis: () => ms });
const TEXT = `users/${UID}/recipe_source_texts/${RECIPE}`;

// The page text's delete throws; every other call behaves.
class TextDeleteFails extends FakeDb {
  doc(path: string) {
    const inner = super.doc(path);
    if (path !== TEXT) return inner;
    return {
      ...inner,
      delete: async () => {
        throw new Error("unavailable");
      },
    };
  }
}

function world(copyDeletedAtMs?: number) {
  const db = new FakeDb();
  if (copyDeletedAtMs !== undefined) {
    db.docs.set(`users/${UID}/trash/${RECIPE}`, {
      kind: "recipe",
      sourceId: RECIPE,
      deletedAt: ts(copyDeletedAtMs),
    });
  }
  const bucket = new FakeBucket([PHOTO, THUMB]);
  return { db, bucket };
}

async function main(): Promise<void> {
  console.log("onRecipeDeleted + storage-path-guard (BUT-907)\n");

  {
    const { db, bucket } = world(NOW - 2000);
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, recipeData, NOW);
    check("a fresh trash copy keeps the photos", out === "kept-for-trash" && bucket.deleted.length === 0,
      `outcome=${out} deleted=${bucket.deleted}`);
  }
  {
    const { db, bucket } = world(NOW - FRESH_COPY_WINDOW_MS - 1000);
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, recipeData, NOW);
    check("a stale trash copy does not save the photos", out === "deleted" &&
      bucket.deleted.includes(PHOTO) && bucket.deleted.includes(THUMB),
      `outcome=${out} deleted=${bucket.deleted}`);
  }
  {
    const { db, bucket } = world(NOW + FRESH_COPY_WINDOW_MS + 1000);
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, recipeData, NOW);
    check("a copy dated far in the future does not save the photos", out === "deleted",
      `outcome=${out}`);
  }
  {
    const { db, bucket } = world();
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, recipeData, NOW);
    check("no copy deletes photo and thumbnail", out === "deleted" &&
      bucket.deleted.includes(PHOTO) && bucket.deleted.includes(THUMB),
      `outcome=${out} deleted=${bucket.deleted}`);
  }
  {
    const { db, bucket } = world(NOW - 1000);
    db.reports.push({ contentType: "recipe", contentId: RECIPE, status: "in_review" });
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, recipeData, NOW);
    check("an open report deletes the fresh copy and the photos", out === "reported" &&
      !db.docs.has(`users/${UID}/trash/${RECIPE}`) && bucket.deleted.includes(PHOTO),
      `outcome=${out} deleted=${bucket.deleted}`);
  }
  {
    const { db, bucket } = world(NOW - 1000);
    db.reports.push({ contentType: "recipe", contentId: RECIPE, status: "actioned" });
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, recipeData, NOW);
    check("an actioned report is still open", out === "reported", `outcome=${out}`);
  }
  {
    const { db, bucket } = world(NOW - 1000);
    db.reports.push({ contentType: "recipe", contentId: RECIPE, status: "closed" });
    db.reports.push({ contentType: "comment", contentId: RECIPE, status: "new" });
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, recipeData, NOW);
    check("a closed report, or one on another content type, keeps the trash path",
      out === "kept-for-trash" && db.docs.has(`users/${UID}/trash/${RECIPE}`),
      `outcome=${out}`);
  }
  for (const offset of [-59 * 60_000, 59 * 60_000]) {
    // The trash rule lets the phone's clock sit up to an hour off the server's.
    const { db, bucket } = world(NOW + offset);
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, recipeData, NOW);
    check(`a copy ${offset / 60_000} min off the deletion keeps the photos`,
      out === "kept-for-trash" && bucket.deleted.length === 0, `outcome=${out}`);
  }
  {
    const { db, bucket } = world(NOW - 1000);
    db.reports.push({ contentType: "recipe", contentId: "recipe-2", status: "new" });
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, recipeData, NOW);
    check("an open report on another recipe keeps the trash path",
      out === "kept-for-trash" && db.docs.has(`users/${UID}/trash/${RECIPE}`),
      `outcome=${out}`);
  }
  {
    // A restore (or a redelivery after one) put the recipe back before this ran.
    const { db, bucket } = world();
    db.docs.set(`users/${UID}/recipes/${RECIPE}`, recipeData);
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, recipeData, NOW);
    check("a recipe that is live again keeps its photos",
      out === "restored" && bucket.deleted.length === 0,
      `outcome=${out} deleted=${bucket.deleted}`);
  }
  {
    const { db, bucket } = world();
    db.reports.push({ contentType: "recipe", contentId: RECIPE, status: "new" });
    db.docs.set(`users/${UID}/recipes/${RECIPE}`, recipeData);
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, recipeData, NOW);
    check("a reported recipe that is live again keeps its photos",
      out === "restored" && bucket.deleted.length === 0,
      `outcome=${out} deleted=${bucket.deleted}`);
  }
  {
    const db = new RestoreDuringReportQuery(UID, RECIPE, recipeData);
    db.docs.set(`users/${UID}/trash/${RECIPE}`, {
      kind: "recipe", sourceId: RECIPE, deletedAt: ts(NOW - 1000),
    });
    db.reports.push({ contentType: "recipe", contentId: RECIPE, status: "new" });
    const bucket = new FakeBucket([PHOTO, THUMB]);
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, recipeData, NOW);
    check("a restore during the report check keeps the photos",
      out === "restored" && bucket.deleted.length === 0,
      `outcome=${out} deleted=${bucket.deleted}`);
  }
  {
    const db = new RestoreDuringReportQuery(UID, RECIPE, recipeData);
    db.docs.set(`users/${UID}/trash/${RECIPE}`, {
      kind: "recipe", sourceId: RECIPE, deletedAt: ts(NOW - 1000),
    });
    db.docs.set(TEXT, { text: "Sidtext" });
    db.reports.push({ contentType: "recipe", contentId: RECIPE, status: "new" });
    const out = await handleRecipeDeleted({ db, bucket: new FakeBucket([PHOTO, THUMB]), feed: NO_FEED }, UID, RECIPE, recipeData, NOW);
    check("reported, restored during the check: the page text stays",
      out === "restored" && db.docs.has(TEXT), `outcome=${out}`);
  }
  {
    // The same race with no report: the restore takes the copy with it.
    const db = new RestoreDuringReportQuery(UID, RECIPE, recipeData);
    db.docs.set(`users/${UID}/trash/${RECIPE}`, {
      kind: "recipe", sourceId: RECIPE, deletedAt: ts(NOW - 1000),
    });
    const bucket = new FakeBucket([PHOTO, THUMB]);
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, recipeData, NOW);
    check("a restore during the checks, with no report, keeps the photos",
      out === "restored" && bucket.deleted.length === 0,
      `outcome=${out} deleted=${bucket.deleted}`);
  }
  for (const reported of [true, false]) {
    const db = new RestoreInsideCopyCall(UID, RECIPE, recipeData, reported ? "delete" : "get");
    db.docs.set(`users/${UID}/trash/${RECIPE}`, {
      kind: "recipe", sourceId: RECIPE, deletedAt: ts(NOW - 1000),
    });
    if (reported) db.reports.push({ contentType: "recipe", contentId: RECIPE, status: "new" });
    const bucket = new FakeBucket([PHOTO, THUMB]);
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, recipeData, NOW);
    check(`a restore inside the copy's ${reported ? "delete" : "get"} keeps the photos`,
      out === "restored" && bucket.deleted.length === 0,
      `outcome=${out} deleted=${bucket.deleted}`);
  }
  {
    const { db, bucket } = world(NOW - FRESH_COPY_WINDOW_MS);
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, recipeData, NOW);
    check("a copy exactly at the window's edge keeps the photos",
      out === "kept-for-trash", `outcome=${out}`);
  }
  {
    const { db, bucket } = world();
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, undefined, NOW);
    check("a delete event without data does nothing", out === "no-data" &&
      bucket.deleted.length === 0, `outcome=${out}`);
  }
  {
    const { db } = world();
    const bucket = new FakeBucket([`users/${UID}/recipes/a.jpg`]);
    const flat = { imageUrls: [url(`users/${UID}/recipes/a.jpg`)] };
    await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, flat, NOW);
    check("a legacy flat recipe's imageUrls are read too",
      bucket.deleted.includes(`users/${UID}/recipes/a.jpg`), `deleted=${bucket.deleted}`);
  }
  {
    const scan = `users/${UID}/recipes/${RECIPE}/heirloom/0123abcd.jpg`;
    const { db } = world();
    const bucket = new FakeBucket([PHOTO, THUMB, scan]);
    const withScan = {
      core: { ...recipeData.core, heirloom: { sourceImageUrl: url(scan), writerName: "Mormor" } },
      type: 0,
    };
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, withScan, NOW);
    check("a recipe's heirloom scan is deleted with its photos (BUT-2286)",
      out === "deleted" && bucket.deleted.includes(scan) && bucket.deleted.includes(PHOTO),
      `outcome=${out} deleted=${bucket.deleted}`);
  }
  {
    const scan = `users/${UID}/recipes/${RECIPE}/heirloom/0123abcd.jpg`;
    const { db, bucket } = world(NOW - 2000);
    bucket.files.add(scan);
    const withScan = {
      core: { ...recipeData.core, heirloom: { sourceImageUrl: url(scan) } },
      type: 0,
    };
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, withScan, NOW);
    check("a fresh trash copy keeps the heirloom scan too",
      out === "kept-for-trash" && bucket.deleted.length === 0,
      `outcome=${out} deleted=${bucket.deleted}`);
  }

  // ── a photo another of the owner's records shows (BUT-2635) ──
  const otherToken = (p: string) => url(p).replace("token=t", "token=t2");
  const withPort = (p: string) => url(p).replace(".com/", ".com:443/");
  const run = async (
    seed: Record<string, Record<string, unknown>>,
    data: Record<string, unknown> = recipeData,
    files = [PHOTO, THUMB],
  ) => {
    const db = new FakeDb();
    for (const [path, row] of Object.entries(seed)) db.docs.set(path, row);
    const bucket = new FakeBucket(files);
    bucket.tokens = "t,t2";
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, data, NOW);
    return { out, db, bucket, detail: `outcome=${out} deleted=${bucket.deleted}` };
  };
  const holders: [string, string, Record<string, unknown>][] = [
    ["a recipe's photo", "recipes/b", { core: { imageUrls: ["https://x/1.jpg", url(PHOTO)] } }],
    ["a legacy flat recipe's photo", "recipes/b", { imageUrls: [url(PHOTO)] }],
    ["a recipe's thumbnail field", "recipes/b", { core: { thumbnailUrl: url(PHOTO) } }],
    ["a legacy flat thumbnail field", "recipes/b", { thumbnailUrl: url(PHOTO) }],
    ["a recipe's heirloom scan", "recipes/b", { core: { heirloom: { sourceImageUrl: url(PHOTO) } } }],
    ["a recipe with both shapes", "recipes/b", { core: { imageUrls: [] }, imageUrls: [url(PHOTO)] }],
    ["a trash copy's photo", "trash/b", { payload: { core: { imageUrls: [url(PHOTO)] } } }],
    ["a trash copy's flat payload", "trash/b", { payload: { imageUrls: [url(PHOTO)] } }],
    ["a trash copy's own thumbnail", "trash/b", { thumbnailUrl: url(PHOTO) }],
    ["the recipe's own old trash copy", `trash/${RECIPE}`,
      { payload: { core: { imageUrls: [url(PHOTO)] } }, deletedAt: ts(NOW - 5 * 86_400_000) }],
    ["a parked scan", "settings/shared_recipe_b", { core: { heirloom: { sourceImageUrl: url(PHOTO) } } }],
    ["a link with another token", "recipes/b", { core: { imageUrls: ["https://x/1.jpg", otherToken(PHOTO)] } }],
    ["a link with the port written out", "recipes/b", { core: { imageUrls: [withPort(PHOTO)] } }],
  ];
  for (const [name, path, row] of holders) {
    const r = await run({ [`users/${UID}/${path}`]: row });
    check(`kept with its thumbnail: ${name}`,
      r.out === "deleted" && r.bucket.deleted.length === 0, r.detail);
  }
  {
    const r = await run({ [`users/${UID}/recipes/b`]: { core: { thumbnailUrl: url(THUMB) } } });
    check("a thumbnail alone is kept, and the photo nobody shows goes",
      r.bucket.deleted.length === 1 && r.bucket.deleted[0] === PHOTO, r.detail);
  }
  {
    const own = `users/${UID}/recipes/own.jpg`;
    const r = await run(
      { [`users/${UID}/recipes/b`]: { core: { imageUrls: [url(PHOTO)] } } },
      { core: { imageUrls: [url(PHOTO), url(own)] } },
      [PHOTO, THUMB, own],
    );
    check("only the shared photo is kept", r.bucket.deleted.length === 1 &&
      r.bucket.deleted[0] === own, r.detail);
  }
  {
    const r = await run({
      [`users/${OTHER}/recipes/b`]: { core: { imageUrls: [url(PHOTO)] } },
      [`users/${UID}/recipes/c`]: { core: { imageUrls: [url(`users/${UID}/recipes/c.jpg`)] } },
    });
    check("another user's record, or one with another photo, keeps nothing",
      r.bucket.deleted.includes(PHOTO) && r.bucket.deleted.includes(THUMB), r.detail);
  }
  {
    const seed = { [`users/${UID}/recipes/b`]: { core: { imageUrls: [url(PHOTO)] } } };
    const { db, bucket } = await run(seed);
    db.docs.clear();
    await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, "b", seed[`users/${UID}/recipes/b`], NOW);
    check("the last recipe showing the photo takes it along",
      bucket.deleted.includes(PHOTO) && bucket.deleted.includes(THUMB), `deleted=${bucket.deleted}`);
  }
  {
    const db = new FakeDb();
    db.docs.set(`users/${UID}/recipes/b`, { core: { imageUrls: [url(PHOTO)] } });
    db.reports.push({ contentType: "recipe", contentId: RECIPE, status: "actioned" });
    const bucket = new FakeBucket([PHOTO, THUMB]);
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, recipeData, NOW);
    check("an open report deletes the photo although another recipe shows it",
      out === "reported" && bucket.deleted.includes(PHOTO) && bucket.deleted.includes(THUMB),
      `outcome=${out} deleted=${bucket.deleted}`);
  }
  {
    const many = Object.fromEntries(Array.from({ length: 50 }, (_, i) =>
      [`users/${UID}/recipes/m${i}`, { core: { imageUrls: [url(`users/${UID}/recipes/x.jpg`)] } }]));
    const x = `users/${UID}/recipes/x.jpg`;
    const r = await run(many, { core: { imageUrls: [url(PHOTO), url(x)] } }, [PHOTO, THUMB, x]);
    check("more records than one page can hold: every file is kept",
      r.bucket.deleted.length === 0, r.detail);
  }
  {
    // 6 photos with 2 thumbnails, 2 tokens and 2 host forms each is over 30 links.
    const paths = Array.from({ length: 6 }, (_, i) => `users/${UID}/recipes/p${i}.png`);
    const last = otherToken(paths[5]);
    const r = await run(
      { [`users/${UID}/recipes/b`]: { core: { imageUrls: [last] } } },
      { core: { imageUrls: paths.map(url) } },
      paths.flatMap((p) => [p, ...(recipeThumbnailPaths(p) as string[])]),
    );
    check("more links than one query takes: the shared one is found",
      !r.bucket.deleted.includes(paths[5]) &&
        paths.slice(0, 5).every((p) => r.bucket.deleted.includes(p)), r.detail);
  }
  {
    const r = await run({}, recipeData, []);
    check("files already gone cost no reads (a redelivery)",
      r.out === "deleted" && r.db.queries === 0, `queries=${r.db.queries}`);
  }
  {
    const r = await run({}, { core: { imageUrls: ["https://example.com/a.jpg"] } });
    check("a recipe without own photos costs no reads", r.db.queries === 0, `queries=${r.db.queries}`);
  }
  for (const broken of ["Storage", "Firestore"]) {
    const db = new FakeDb();
    db.docs.set(TEXT, { text: "Sidtext" });
    const bucket = new FakeBucket([PHOTO, THUMB]);
    if (broken === "Firestore") {
      const collection = db.collection.bind(db);
      db.collection = (name: string) => {
        if (name !== "reports") throw new Error("unavailable");
        return collection(name);
      };
    } else {
      const file = bucket.file.bind(bucket);
      bucket.file = (path: string) => ({
        ...file(path),
        getMetadata: async () => {
          throw Object.assign(new Error("boom"), { code: 503 });
        },
      });
    }
    let out = "threw";
    try {
      out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, recipeData, NOW);
    } catch {
      // `out` stays "threw".
    }
    check(`${broken} fails during the check: every file is kept, the rest goes on`,
      out === "deleted" && bucket.deleted.length === 0 && !db.docs.has(TEXT),
      `outcome=${out} deleted=${bucket.deleted}`);
  }

  // ── the stored page text (källtext) ──
  const withText = (copyDeletedAtMs?: number) => {
    const w = world(copyDeletedAtMs);
    w.db.docs.set(TEXT, { text: "Sidtext", updatedAt: ts(NOW) });
    return w;
  };
  {
    const { db, bucket } = withText();
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, recipeData, NOW);
    check("deleted: the page text goes with the photos",
      out === "deleted" && !db.docs.has(TEXT) && bucket.deleted.includes(PHOTO),
      `outcome=${out} text=${db.docs.has(TEXT)}`);
  }
  {
    const { db, bucket } = withText(NOW - 1000);
    db.reports.push({ contentType: "recipe", contentId: RECIPE, status: "new" });
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, recipeData, NOW);
    check("reported: the page text goes with the photos",
      out === "reported" && !db.docs.has(TEXT), `outcome=${out} text=${db.docs.has(TEXT)}`);
  }
  {
    const { db, bucket } = withText(NOW - 2000);
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, recipeData, NOW);
    check("kept-for-trash: the page text stays",
      out === "kept-for-trash" && db.docs.has(TEXT), `outcome=${out} text=${db.docs.has(TEXT)}`);
  }
  {
    const { db, bucket } = withText();
    db.docs.set(`users/${UID}/recipes/${RECIPE}`, recipeData);
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, recipeData, NOW);
    check("restored: the page text stays",
      out === "restored" && db.docs.has(TEXT), `outcome=${out} text=${db.docs.has(TEXT)}`);
  }
  {
    const { db, bucket } = withText(NOW - FRESH_COPY_WINDOW_MS - 1000);
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, recipeData, NOW);
    check("a copy older than the window: the text goes although that copy stays (known gap)",
      out === "deleted" && !db.docs.has(TEXT) && db.docs.has(`users/${UID}/trash/${RECIPE}`),
      `outcome=${out} text=${db.docs.has(TEXT)}`);
  }
  {
    const { db, bucket } = withText();
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, undefined, NOW);
    check("no-data: the page text stays", out === "no-data" && db.docs.has(TEXT),
      `outcome=${out}`);
  }
  {
    const { db, bucket } = world();
    const out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, recipeData, NOW);
    check("no page text: nothing fails (a redelivery deletes nothing twice)",
      out === "deleted" && bucket.deleted.includes(PHOTO), `outcome=${out}`);
  }
  {
    const db = new TextDeleteFails();
    db.docs.set(TEXT, { text: "Sidtext" });
    const bucket = new FakeBucket([PHOTO, THUMB]);
    let threw = false;
    let out = "";
    try {
      out = await handleRecipeDeleted({ db, bucket, feed: NO_FEED }, UID, RECIPE, recipeData, NOW);
    } catch {
      threw = true;
    }
    check("a failed page-text delete is logged, not thrown, and the photos still go",
      !threw && out === "deleted" && bucket.deleted.includes(PHOTO) && db.docs.has(TEXT),
      `threw=${threw} outcome=${out} deleted=${bucket.deleted}`);
  }

  // ── household grant (Hushållet del 3a) ──
  // Reference cleanup is not under test here: a refs db that cannot read
  // makes that step fail and log, and the grant step still runs after it.
  const noRefs = {
    doc: () => ({ get: async () => { throw new Error("no refs in this test"); } }),
  };
  const grantRun = async (db: FakeDb, bucket: FakeBucket, drop: (u: string, r: string) => Promise<void>) => {
    await onRecipeDeletedEvent(
      { db, bucket, feed: NO_FEED, refs: noRefs, dropHouseholdGrant: drop },
      UID, RECIPE, recipeData, NOW, NOW);
  };
  {
    const { db, bucket } = world();
    const calls: string[] = [];
    await grantRun(db, bucket, async (u, r) => { calls.push(`${u}/${r}`); });
    check("a real delete drops the recipe's household grant",
      calls.length === 1 && calls[0] === `${UID}/${RECIPE}`, `calls=${calls}`);
  }
  {
    const { db, bucket } = world(NOW - 2000);
    const calls: string[] = [];
    await grantRun(db, bucket, async (u, r) => { calls.push(`${u}/${r}`); });
    check("a recipe kept for the trash keeps its household grant",
      calls.length === 0, `calls=${calls}`);
  }
  {
    const { db, bucket } = world();
    db.docs.set(`users/${UID}/recipes/${RECIPE}`, recipeData);
    const calls: string[] = [];
    await grantRun(db, bucket, async (u, r) => { calls.push(`${u}/${r}`); });
    check("a restored recipe keeps its household grant",
      calls.length === 0, `calls=${calls}`);
  }
  {
    const { db, bucket } = world();
    const errors: string[] = [];
    const originalError = logger.error;
    (logger as unknown as { error: (m: unknown) => void }).error = (m: unknown) => {
      errors.push(String(m));
    };
    let threw = false;
    try {
      await grantRun(db, bucket, async () => { throw new Error("grant write failed"); });
    } catch {
      threw = true;
    } finally {
      (logger as unknown as { error: typeof originalError }).error = originalError;
    }
    check("a failing grant drop is swallowed and logged",
      !threw && errors.some((m) => m.includes("household grant cleanup failed")),
      `threw=${threw} errors=${errors}`);
  }
  {
    // BUT-2800: when handleRecipeDeleted throws (outcome === undefined),
    // parked fields and household grant must NOT be dropped prematurely; the
    // error is returned so the trigger retries.
    const failingDb = {
      doc: () => { throw new Error("transient firestore error"); },
      collection: () => ({ where: () => ({ where: () => ({ where: () => ({ limit: () => ({ get: async () => { throw new Error("transient report query"); } }) }) }) }) }),
    };
    const { bucket } = world();
    let droppedParked = false;
    let droppedGrant = false;
    const err = await onRecipeDeletedEvent(
      {
        db: failingDb,
        bucket,
        feed: NO_FEED,
        refs: noRefs,
        dropParkedFields: async () => { droppedParked = true; },
        dropHouseholdGrant: async () => { droppedGrant = true; },
      },
      UID, RECIPE, recipeData, NOW, NOW,
    );
    check(
      "BUT-2800: failed handleRecipeDeleted skips dropping parked fields/grant and returns error for retry",
      !droppedParked && !droppedGrant && err instanceof Error,
      `droppedParked=${droppedParked} droppedGrant=${droppedGrant} err=${String(err)}`,
    );
  }

  // ── guard ──
  check("own recipe photo passes", recipePhotoPath(url(PHOTO), UID) === PHOTO);
  check("own photo by gs:// passes",
    recipePhotoPath(`gs://bucket/${PHOTO}`, UID) === PHOTO);
  const refused: [string, string][] = [
    ["encoded ../ traversal", url(`users/${UID}/recipes/../avatars/me.jpg`)],
    ["traversal via %2e%2e", `https://x/v0/b/b/o/users%2F${UID}%2Frecipes%2F%2e%2e%2F%2e%2e%2F${OTHER}%2Frecipes%2Fa.jpg?alt=media`],
    ["double slash", url(`users/${UID}/recipes//a.jpg`)],
    ["double-encoded", `https://x/v0/b/b/o/users%2F${UID}%2Frecipes%2F%252e%252e%252Fa.jpg?alt=media`],
    ["another user's recipe photo", url(`users/${OTHER}/recipes/a.jpg`)],
    ["own avatar", url(`users/${UID}/avatars/a.jpg`)],
    ["own export", url(`users/${UID}/exports/bundle.zip`)],
    ["own comment image", url(`users/${UID}/comment_images/a.jpg`)],
    ["uid prefix of another uid", url(`users/${UID}x/recipes/a.jpg`)],
    ["the recipes folder itself", url(`users/${UID}/recipes/`)],
    ["not a storage URL", "https://example.com/a.jpg"],
  ];
  for (const [name, u] of refused) {
    check(`refused: ${name}`, recipePhotoPath(u, UID) === null, `got ${recipePhotoPath(u, UID)}`);
  }
  {
    const bucket = new FakeBucket([`users/${OTHER}/recipes/a.jpg`, `users/${UID}/avatars/a.jpg`]);
    const r = await deleteRecipePhotos(bucket, UID, [
      url(`users/${OTHER}/recipes/a.jpg`),
      url(`users/${UID}/avatars/a.jpg`),
      url(`users/${UID}/recipes/../avatars/a.jpg`),
    ], "test");
    check("refused paths are never deleted", bucket.deleted.length === 0 && r.failed === 3,
      `deleted=${bucket.deleted} failed=${r.failed}`);
  }

  // ── thumbnails ──
  const thumbs = (p: string) => recipeThumbnailPaths(p) as string[];
  check(".jpg thumbnail is <name>_thumb.jpg",
    thumbs(`users/${UID}/recipes/r.jpg`).includes(`users/${UID}/recipes/thumbnails/r_thumb.jpg`));
  for (const ext of [".png", ".jpeg", ".webp", ".gif"]) {
    const t = thumbs(`users/${UID}/recipes/r${ext}`);
    check(`${ext} thumbnail covers the writer's name and <name>_thumb${ext}`,
      t.includes(`users/${UID}/recipes/thumbnails/r${ext}`) &&
      t.includes(`users/${UID}/recipes/thumbnails/r_thumb${ext}`), `got ${t}`);
  }
  check("a thumbnail has no thumbnail",
    thumbs(`users/${UID}/recipes/thumbnails/r_thumb.jpg`).length === 0);

  console.log(`\n${passed}/${passed + failed} passed`);
  if (failed > 0) process.exit(1);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
