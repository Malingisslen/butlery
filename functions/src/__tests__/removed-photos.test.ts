/**
 * BUT-2640: the photos a user took off a recipe — unit tests with a fake db
 * and bucket, no emulator.
 *
 * Only a link the app names in `removedPhotoUrls` leads to a delete, and never
 * one of a photo another of the owner's records, or the recipe itself, shows.
 *
 * Run: npx ts-node src/__tests__/removed-photos.test.ts
 */

import { getApps, initializeApp } from "firebase-admin/app";
import { FieldValue } from "firebase-admin/firestore";
if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-removed-photos" });
}

import { deleteRemovedPhotos, MAX_REMOVED_PHOTOS } from "../cleanup/removed-photos";

const UID = "owner-uid";
const RECIPE = "recipe-1";
const PATH = `users/${UID}/recipes/${RECIPE}`;
const PHOTO = `users/${UID}/recipes/recipe_1_abc.jpg`;
const THUMB = `users/${UID}/recipes/thumbnails/recipe_1_abc_thumb.jpg`;
const OTHERS_PHOTO = "users/other-uid/recipes/theirs.jpg";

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

type Row = Record<string, unknown>;

class FakeDb {
  docs = new Map<string, Row>();
  queries = 0;
  updates: { path: string; data: Row }[] = [];
  /** How many of the next queries throw. */
  failQueries = 0;
  updateError: unknown = null;

  doc(path: string) {
    return {
      update: async (data: Row) => {
        if (this.updateError) throw this.updateError;
        if (!this.docs.has(path)) {
          throw Object.assign(new Error("no document"), { code: 5 });
        }
        this.updates.push({ path, data });
      },
    };
  }

  collection(name: string) {
    return {
      where: (field: string, op: string, value: unknown) => ({
        limit: () => ({
          get: async () => {
            this.queries++;
            if (this.failQueries > 0) {
              this.failQueries--;
              throw new Error("unavailable");
            }
            const wanted = value as unknown[];
            const at = (row: Row) => field.split(".")
              .reduce<unknown>((v, k) => (v as Row | undefined)?.[k], row);
            return {
              docs: [...this.docs]
                .filter(([p]) => p.startsWith(`${name}/`))
                .filter(([, row]) => {
                  const actual = at(row);
                  return op === "array-contains-any"
                    ? Array.isArray(actual) && actual.some((v) => wanted.includes(v))
                    : wanted.includes(actual);
                })
                .map(([, row]) => ({ data: () => row })),
            };
          },
        }),
      }),
    };
  }
}

class FakeBucket {
  deleted: string[] = [];
  failDeletes = false;
  constructor(readonly files: Set<string>) {}
  file(path: string) {
    const gone = () => Object.assign(new Error("not found"), { code: 404 });
    return {
      getMetadata: async () => {
        if (!this.files.has(path)) throw gone();
        return [{ metadata: { firebaseStorageDownloadTokens: "t" } }];
      },
      delete: async () => {
        if (this.failDeletes) throw Object.assign(new Error("down"), { code: 503 });
        if (!this.files.delete(path)) throw gone();
        this.deleted.push(path);
      },
    };
  }
}

/** The recipe after the write: [shows] on it, [removed] named as taken off. */
const recipe = (shows: string[], removed?: unknown): Row => ({
  core: { title: "Gryta", imageUrls: shows },
  ...(removed === undefined ? {} : { removedPhotoUrls: removed }),
});

async function run(
  written: Row | null,
  others: Record<string, Row> = {},
  setup: (db: FakeDb, bucket: FakeBucket) => void = () => undefined,
  live: Row | null = written,
) {
  const db = new FakeDb();
  if (live) db.docs.set(PATH, live);
  for (const [path, row] of Object.entries(others)) {
    db.docs.set(`users/${UID}/${path}`, row);
  }
  const bucket = new FakeBucket(new Set([PHOTO, THUMB, OTHERS_PHOTO]));
  setup(db, bucket);
  const outcome = await deleteRemovedPhotos({ db, bucket }, UID, RECIPE, written);
  return { db, bucket, outcome };
}

const cleared = (db: FakeDb, links: string[]) =>
  db.updates.length === 1 &&
  db.updates[0].path === PATH &&
  (db.updates[0].data.removedPhotoUrls as FieldValue)
    .isEqual(FieldValue.arrayRemove(...links));

async function main(): Promise<void> {
  console.log("removed recipe photos (BUT-2640)\n");

  {
    const r = await run(recipe([], [url(PHOTO)]));
    check("a removed photo nobody shows goes with its thumbnail, and the link leaves the field",
      r.outcome === "handled" && r.bucket.deleted.includes(PHOTO) &&
        r.bucket.deleted.includes(THUMB) && cleared(r.db, [url(PHOTO)]),
      JSON.stringify({ o: r.outcome, d: r.bucket.deleted, u: r.db.updates }));
  }

  const holders: [string, string, Row][] = [
    ["another recipe", "recipes/b", recipe([url(PHOTO)])],
    ["a trash copy", "trash/b", { payload: recipe([url(PHOTO)]) }],
    ["a parked heirloom scan", "settings/shared_recipe_b",
      { core: { heirloom: { sourceImageUrl: url(PHOTO) } } }],
  ];
  for (const [name, path, row] of holders) {
    const r = await run(recipe([], [url(PHOTO)]), { [path]: row });
    check(`${name} showing the photo keeps it, and the link still leaves the field`,
      r.outcome === "handled" && r.bucket.deleted.length === 0 && cleared(r.db, [url(PHOTO)]),
      JSON.stringify(r.bucket.deleted));
  }

  {
    const r = await run(
      recipe([], [url(PHOTO)]), {}, () => undefined, recipe([url(PHOTO)]),
    );
    check("a photo that is back on the recipe itself stays",
      r.outcome === "handled" && r.bucket.deleted.length === 0, JSON.stringify(r.bucket.deleted));
  }

  for (const [name, written] of [
    ["a write that only lacks the photo", recipe([])],
    ["an emptied field", recipe([], [])],
    ["a field that is no list", recipe([], url(PHOTO))],
    ["a deleted recipe", null],
  ] as [string, Row | null][]) {
    const r = await run(written);
    check(`${name} deletes nothing, reads nothing and writes nothing`,
      r.outcome === "none" && r.bucket.deleted.length === 0 &&
        r.db.queries === 0 && r.db.updates.length === 0);
  }

  {
    const r = await run(recipe([], [url(OTHERS_PHOTO)]));
    check("another user's file is never deleted",
      r.bucket.deleted.length === 0 && r.bucket.files.has(OTHERS_PHOTO) &&
        cleared(r.db, [url(OTHERS_PHOTO)]));
  }

  {
    const r = await run(recipe([], [url(PHOTO)]), {}, (db) => { db.failQueries = 1; });
    check("a check that fails once is made again",
      r.outcome === "handled" && r.bucket.deleted.includes(PHOTO), r.outcome);
  }
  {
    const r = await run(recipe([], [url(PHOTO)]), {}, (db) => { db.failQueries = 1000; });
    check("a check that keeps failing deletes nothing and leaves the link for the next write",
      r.outcome === "kept-for-retry" && r.bucket.deleted.length === 0 &&
        r.db.updates.length === 0, r.outcome);
  }
  {
    const r = await run(recipe([], [url(PHOTO)]), {}, (_, b) => { b.failDeletes = true; });
    check("a failed delete leaves the link for the next write",
      r.outcome === "kept-for-retry" && r.db.updates.length === 0, r.outcome);
  }

  {
    const r = await run(recipe([], [url(PHOTO)]), {}, () => undefined, null);
    check("a recipe deleted meanwhile is not brought back",
      r.outcome === "handled" && !r.db.docs.has(PATH), r.outcome);
  }
  {
    const r = await run(recipe([], [url(PHOTO)]), {}, (db, b) => {
      db.updateError = new Error("unavailable");
      b.files.delete(PHOTO);
      b.files.delete(THUMB);
    });
    check("a redelivery after the files went reads no records",
      r.db.queries === 0 && r.outcome === "kept-for-retry", `queries=${r.db.queries}`);
  }

  {
    const many = Array.from({ length: MAX_REMOVED_PHOTOS + 5 }, (_, i) =>
      url(`users/${UID}/recipes/p${i}.jpg`));
    const r = await run(recipe([], many));
    check("a long list is handled a bounded part at a time",
      cleared(r.db, many.slice(0, MAX_REMOVED_PHOTOS)));
  }

  console.log(`\n${passed} passed, ${failed} failed`);
  if (failed > 0) process.exit(1);
}

main().catch((err) => {
  console.error("crashed", err);
  process.exit(1);
});
