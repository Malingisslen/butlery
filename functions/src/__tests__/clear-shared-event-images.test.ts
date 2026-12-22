/**
 * A deleted recipe's picture leaves its owner's `shared` feed events — unit
 * tests with a fake Firestore and bucket, no emulator.
 *
 * The picture is cleared where the photos are deleted (`onRecipeDeleted`'s
 * reported and deleted outcomes, `onTrashItemDeleted`'s deleted outcome) and
 * not where they are kept for the trash, so a restored recipe keeps its feed
 * picture. Another account's event, another URL and another event type stay.
 * A failed clear is logged and the photo cleanup goes on.
 *
 * Run: npx ts-node src/__tests__/clear-shared-event-images.test.ts
 */

import { getApps, initializeApp } from "firebase-admin/app";
import { FieldValue } from "firebase-admin/firestore";
if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-clear-shared-event-images" });
}

const {
  clearSharedEventImages,
  MAX_SHARED_EVENTS_PER_RECIPE,
  IN_FILTER_CHUNK,
  // eslint-disable-next-line @typescript-eslint/no-require-imports
} = require("../cleanup/clear-shared-event-images");
// eslint-disable-next-line @typescript-eslint/no-require-imports
const { handleRecipeDeleted } = require("../cleanup/cleanup-recipe-storage");
// eslint-disable-next-line @typescript-eslint/no-require-imports
const { handleTrashItemDeleted } = require("../cleanup/cleanup-trash-storage");

const UID = "owner-uid";
const OTHER = "other-uid";
const ID = "recipe-1";
const NOW = Date.UTC(2026, 11, 21, 12, 0, 0);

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

type Row = Record<string, unknown>;

function fieldAt(row: Row, path: string): unknown {
  return path.split(".").reduce<unknown>(
    (v, key) => (v && typeof v === "object" ? (v as Row)[key] : undefined),
    row,
  );
}

// Applies the filters by dot-path, so a query missing a filter matches more.
// `ignoreTypeFilter` drops the query's `type` filter, so the events it returns
// reach the helper's in-memory type check.
class FakeFeedDb {
  events = new Map<string, Row>();
  queries: unknown[][] = [];
  filters: [string, string, unknown][][] = [];
  returned: string[] = [];
  failQuery = false;
  failCommit = false;
  ignoreTypeFilter = false;
  collection(name: string) {
    const filters: [string, string, unknown][] = [];
    let cap = Infinity;
    const query = {
      where: (field: string, op: string, value: unknown) => {
        filters.push([field, op, value]);
        return query;
      },
      limit: (n: number) => {
        cap = n;
        return query;
      },
      get: async () => {
        const inList = filters.find(([, op]) => op === "in");
        this.queries.push((inList?.[2] as unknown[]) ?? []);
        this.filters.push([...filters]);
        if (this.failQuery) throw new Error("firestore unavailable");
        if (name !== "activity_events") return { docs: [] };
        const applied = this.ignoreTypeFilter
          ? filters.filter(([f]) => f !== "type")
          : filters;
        const docs = [...this.events.entries()]
          .filter(([, row]) =>
            applied.every(([f, op, v]) => {
              const actual = fieldAt(row, f);
              return op === "in" ? (v as unknown[]).includes(actual) : actual === v;
            }),
          )
          .slice(0, cap)
          .map(([id, row]) => ({ ref: id, data: () => row }));
        this.returned.push(...docs.map((d) => d.ref));
        return { docs };
      },
    };
    return query;
  }
  batch() {
    const ops: [string, Row][] = [];
    return {
      update: (ref: unknown, data: Row) => ops.push([ref as string, data]),
      commit: async () => {
        if (this.failCommit) throw new Error("commit failed");
        for (const [ref, data] of ops) {
          const row = this.events.get(ref);
          if (row === undefined) throw new Error(`no document ${ref}`);
          for (const [path, value] of Object.entries(data)) {
            const keys = path.split(".");
            const last = keys.pop() as string;
            const parent = keys.reduce<Row>((r, k) => r[k] as Row, row);
            if ((value as { isEqual?: (o: unknown) => boolean }).isEqual?.(
              FieldValue.delete(),
            )) {
              delete parent[last];
            } else {
              parent[last] = value;
            }
          }
        }
      },
    };
  }
}

class FakeDb {
  docs = new Map<string, Row>();
  openReport = false;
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
    const q = {
      where: () => q,
      limit: () => q,
      get: async () => ({
        empty: !(name === "reports" && this.openReport),
        docs: [],
      }),
    };
    return { where: q.where };
  }
}

class FakeBucket {
  deleted: string[] = [];
  file(path: string) {
    return {
      getMetadata: async () => [{ metadata: { firebaseStorageDownloadTokens: "t" } }],
      delete: async () => {
        this.deleted.push(path);
      },
    };
  }
}

const PHOTO = url(`users/${UID}/recipes/recipe_1.jpg`);
const SECOND = url(`users/${UID}/recipes/recipe_1b.jpg`);
const UNRELATED = url(`users/${UID}/recipes/other_recipe.jpg`);

function shared(actorId: string, recipeImageUrl: string, type = "shared"): Row {
  return {
    actorId,
    type,
    recipeId: ID,
    extraData: { memberCount: 2, recipeImageUrl },
  };
}

const recipe = (imageUrls: string[] = [PHOTO]): Row => ({
  core: { title: "Gryta", imageUrls, createdBy: UID },
});

const trashCopy = (deletedAtMs: number, imageUrls: string[] = [PHOTO]): Row => ({
  kind: "recipe",
  ownerId: UID,
  sourceId: ID,
  title: "Gryta",
  payload: recipe(imageUrls),
  deletedAt: ts(deletedAtMs),
  expireAt: ts(deletedAtMs + 30 * 86_400_000),
});

const hasPicture = (feed: FakeFeedDb, id: string): boolean =>
  Object.prototype.hasOwnProperty.call(
    feed.events.get(id)?.extraData ?? {},
    "recipeImageUrl",
  );

function seedFeed(): FakeFeedDb {
  const feed = new FakeFeedDb();
  feed.events.set("mine", shared(UID, PHOTO));
  feed.events.set("mine-second", shared(UID, SECOND));
  feed.events.set("theirs", shared(OTHER, PHOTO));
  feed.events.set("mine-unrelated", shared(UID, UNRELATED));
  feed.events.set("mine-cooked", shared(UID, PHOTO, "cooked"));
  return feed;
}

async function helperClearsTheOwnersMatchingShareEvents(): Promise<void> {
  const feed = seedFeed();
  const cleared = await clearSharedEventImages(feed, UID, [PHOTO, SECOND], "t");
  check("the owner's share event with the photo loses its picture",
    !hasPicture(feed, "mine") && !hasPicture(feed, "mine-second"),
    JSON.stringify(feed.events.get("mine")));
  check("…the rest of the event is kept",
    feed.events.get("mine")?.recipeId === ID &&
      fieldAt(feed.events.get("mine") as Row, "extraData.memberCount") === 2);
  check("another account's event with the same URL is untouched",
    fieldAt(feed.events.get("theirs") as Row, "extraData.recipeImageUrl") === PHOTO);
  check("an event with another URL is untouched",
    fieldAt(feed.events.get("mine-unrelated") as Row, "extraData.recipeImageUrl") ===
      UNRELATED);
  check("an event of another type with the same URL is untouched",
    fieldAt(feed.events.get("mine-cooked") as Row, "extraData.recipeImageUrl") === PHOTO);
  check("…and the count says two", cleared === 2, `cleared=${cleared}`);
  check("the query asks for the owner's `shared` events only",
    feed.filters.length === 1 &&
      feed.filters[0].some(([f, op, v]) => f === "actorId" && op === "==" && v === UID) &&
      feed.filters[0].some(([f, op, v]) => f === "type" && op === "==" && v === "shared"),
    JSON.stringify(feed.filters));
}

async function helperSkipsAnotherTypeTheQueryReturns(): Promise<void> {
  const feed = seedFeed();
  feed.ignoreTypeFilter = true;
  const cleared = await clearSharedEventImages(feed, UID, [PHOTO], "t");
  check("premise: without the type filter the cooked event is among the results",
    feed.returned.includes("mine-cooked"), JSON.stringify(feed.returned));
  check("an event of another type the query returns is still untouched",
    cleared === 1 &&
      fieldAt(feed.events.get("mine-cooked") as Row, "extraData.recipeImageUrl") === PHOTO &&
      !hasPicture(feed, "mine"),
    `cleared=${cleared} ${JSON.stringify(feed.events.get("mine-cooked"))}`);
}

async function helperCapCountsSharedEventsOnly(): Promise<void> {
  const feed = new FakeFeedDb();
  // Written first, so a query that returned them would fill the cap with them.
  for (let i = 0; i < MAX_SHARED_EVENTS_PER_RECIPE; i++) {
    feed.events.set(`cooked${i}`, shared(UID, PHOTO, "cooked"));
  }
  feed.events.set("mine", shared(UID, PHOTO));
  const cleared = await clearSharedEventImages(feed, UID, [PHOTO], "t");
  check("the owner's other event types with the URL do not use up the cap",
    cleared === 1 && !hasPicture(feed, "mine"), `cleared=${cleared}`);
}

async function helperRefusesUrlsOutsideTheOwnersRecipeFolder(): Promise<void> {
  const foreign = url(`users/${OTHER}/recipes/a.jpg`);
  const avatar = url(`users/${UID}/avatars/me.jpg`);
  const feed = new FakeFeedDb();
  feed.events.set("mine-foreign", shared(UID, foreign));
  feed.events.set("mine-avatar", shared(UID, avatar));
  const cleared = await clearSharedEventImages(feed, UID, [foreign, avatar], "t");
  check("a URL outside the owner's recipe folder is not cleared",
    cleared === 0 && hasPicture(feed, "mine-foreign") && hasPicture(feed, "mine-avatar"));
  check("…and no query is made for it", feed.queries.length === 0,
    `queries=${feed.queries.length}`);
}

async function helperChunksTheInList(): Promise<void> {
  const urls = Array.from({ length: IN_FILTER_CHUNK + 1 }, (_, i) =>
    url(`users/${UID}/recipes/p${i}.jpg`));
  const feed = new FakeFeedDb();
  feed.events.set("last", shared(UID, urls[IN_FILTER_CHUNK]));
  const cleared = await clearSharedEventImages(feed, UID, urls, "t");
  check("31 URLs go out as two `in` lists of at most 30",
    feed.queries.length === 2 &&
      feed.queries.every((q) => q.length <= IN_FILTER_CHUNK),
    JSON.stringify(feed.queries.map((q) => q.length)));
  check("…and an event matching the 31st URL is cleared",
    cleared === 1 && !hasPicture(feed, "last"));
}

async function helperStopsAtTheCap(): Promise<void> {
  const feed = new FakeFeedDb();
  for (let i = 0; i < MAX_SHARED_EVENTS_PER_RECIPE + 2; i++) {
    feed.events.set(`e${i}`, shared(UID, PHOTO));
  }
  const cleared = await clearSharedEventImages(feed, UID, [PHOTO], "t");
  check("at most the cap is cleared in one run",
    cleared === MAX_SHARED_EVENTS_PER_RECIPE, `cleared=${cleared}`);
}

async function helperFailureIsSwallowed(): Promise<void> {
  for (const where of ["query", "commit"] as const) {
    const feed = seedFeed();
    if (where === "query") feed.failQuery = true;
    else feed.failCommit = true;
    let threw = false;
    let cleared = -1;
    try {
      cleared = await clearSharedEventImages(feed, UID, [PHOTO], "t");
    } catch {
      threw = true;
    }
    check(`a failed ${where} is logged, not thrown`, !threw && cleared === 0,
      `threw=${threw} cleared=${cleared}`);
  }
}

async function recipeDeletedClearsThePicture(): Promise<void> {
  const db = new FakeDb();
  const feed = seedFeed();
  const bucket = new FakeBucket();
  const out = await handleRecipeDeleted({ db, bucket, feed }, UID, ID, recipe(), NOW);
  check("onRecipeDeleted 'deleted': the share event loses its picture",
    out === "deleted" && !hasPicture(feed, "mine") && hasPicture(feed, "theirs"),
    `outcome=${out}`);
}

async function reportedRecipeClearsThePicture(): Promise<void> {
  const db = new FakeDb();
  db.openReport = true;
  db.docs.set(`users/${UID}/trash/${ID}`, trashCopy(NOW));
  const feed = seedFeed();
  const out = await handleRecipeDeleted(
    { db, bucket: new FakeBucket(), feed }, UID, ID, recipe(), NOW);
  check("onRecipeDeleted 'reported': the share event loses its picture",
    out === "reported" && !hasPicture(feed, "mine"), `outcome=${out}`);
}

async function keptForTrashWritesNothing(): Promise<void> {
  const db = new FakeDb();
  db.docs.set(`users/${UID}/trash/${ID}`, trashCopy(NOW));
  const feed = seedFeed();
  const out = await handleRecipeDeleted(
    { db, bucket: new FakeBucket(), feed }, UID, ID, recipe(), NOW);
  check("onRecipeDeleted 'kept-for-trash': no feed query and the picture stays",
    out === "kept-for-trash" && feed.queries.length === 0 && hasPicture(feed, "mine"),
    `outcome=${out} queries=${feed.queries.length}`);
}

async function restoredWritesNothing(): Promise<void> {
  const db = new FakeDb();
  db.docs.set(`users/${UID}/recipes/${ID}`, recipe());
  const feed = seedFeed();
  const out = await handleRecipeDeleted(
    { db, bucket: new FakeBucket(), feed }, UID, ID, recipe(), NOW);
  check("onRecipeDeleted 'restored': the picture stays",
    out === "restored" && feed.queries.length === 0 && hasPicture(feed, "mine"),
    `outcome=${out}`);
}

async function recipeCleanupSurvivesAFeedFailure(): Promise<void> {
  const db = new FakeDb();
  const feed = seedFeed();
  feed.failQuery = true;
  const bucket = new FakeBucket();
  let threw = false;
  let out = "";
  try {
    out = await handleRecipeDeleted({ db, bucket, feed }, UID, ID, recipe(), NOW);
  } catch {
    threw = true;
  }
  check("onRecipeDeleted: a failed feed clear leaves the photo delete standing",
    !threw && out === "deleted" &&
      bucket.deleted.includes(`users/${UID}/recipes/recipe_1.jpg`),
    `threw=${threw} outcome=${out} deleted=${bucket.deleted}`);
}

async function trashDeletedClearsThePicture(): Promise<void> {
  const db = new FakeDb();
  const feed = seedFeed();
  const out = await handleTrashItemDeleted(
    { db, bucket: new FakeBucket(), feed }, UID, ID, trashCopy(NOW));
  check("onTrashItemDeleted 'deleted': the share event loses its picture",
    out === "deleted" && !hasPicture(feed, "mine") && hasPicture(feed, "theirs"),
    `outcome=${out}`);
}

async function trashRestoredWritesNothing(): Promise<void> {
  const db = new FakeDb();
  db.docs.set(`users/${UID}/recipes/${ID}`, recipe());
  const feed = seedFeed();
  const out = await handleTrashItemDeleted(
    { db, bucket: new FakeBucket(), feed }, UID, ID, trashCopy(NOW));
  check("onTrashItemDeleted 'restored': the picture stays",
    out === "restored" && feed.queries.length === 0 && hasPicture(feed, "mine"),
    `outcome=${out}`);
}

async function trashCleanupSurvivesAFeedFailure(): Promise<void> {
  const db = new FakeDb();
  const feed = seedFeed();
  feed.failCommit = true;
  const bucket = new FakeBucket();
  let threw = false;
  let out = "";
  try {
    out = await handleTrashItemDeleted({ db, bucket, feed }, UID, ID, trashCopy(NOW));
  } catch {
    threw = true;
  }
  check("onTrashItemDeleted: a failed feed clear leaves the photo delete standing",
    !threw && out === "deleted" &&
      bucket.deleted.includes(`users/${UID}/recipes/recipe_1.jpg`),
    `threw=${threw} outcome=${out} deleted=${bucket.deleted}`);
}

async function main(): Promise<void> {
  console.log("clearSharedEventImages\n");
  await helperClearsTheOwnersMatchingShareEvents();
  await helperSkipsAnotherTypeTheQueryReturns();
  await helperCapCountsSharedEventsOnly();
  await helperRefusesUrlsOutsideTheOwnersRecipeFolder();
  await helperChunksTheInList();
  await helperStopsAtTheCap();
  await helperFailureIsSwallowed();
  await recipeDeletedClearsThePicture();
  await reportedRecipeClearsThePicture();
  await keptForTrashWritesNothing();
  await restoredWritesNothing();
  await recipeCleanupSurvivesAFeedFailure();
  await trashDeletedClearsThePicture();
  await trashRestoredWritesNothing();
  await trashCleanupSurvivesAFeedFailure();
  console.log(`\n${passed}/${passed + failed} passed`);
  if (failed > 0) process.exit(1);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
