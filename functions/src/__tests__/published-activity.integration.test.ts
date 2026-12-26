/**
 * BUT-2525: the feed row for recipes put on the profile, and how many people
 * have saved each of them. Needs the Firestore emulator:
 *   npm run test:integration:published-activity
 */
process.env.FIRESTORE_EMULATOR_HOST = process.env.FIRESTORE_EMULATOR_HOST || "127.0.0.1:8080";

import { deleteApp, initializeApp } from "firebase-admin/app";
import { DocumentData, FieldValue, Timestamp, getFirestore } from "firebase-admin/firestore";
import {
  OwnerStanding,
  RecipeWriteSteps,
  handleRecipeWritten,
  reconcilePublicRecipe,
} from "../recipes/sync-public-recipe";
import { PublicImageStore } from "../recipes/public-recipe-images";
import { recountSaves } from "../recipes/public-recipe-saves";
import { deleteActivityEvents } from "../account/cascade/own-content";

type Data = DocumentData;

const app = initializeApp({ projectId: "demo-test" }, "published-activity");
const db = getFirestore(app);

// The emulator can close one of two transactions that meet, which the SDK does
// not retry: see `recipe-invitations.integration.test.ts`.
const runTransaction = db.runTransaction.bind(db);
const CLOSED_RETRIES = 5;
db.runTransaction = async <T>(...args: Parameters<typeof db.runTransaction<T>>): Promise<T> => {
  for (let attempt = 1; ; attempt++) {
    try {
      return await runTransaction(...args);
    } catch (err) {
      const { code, details } = err as { code?: unknown; details?: unknown };
      const closed = code === 3 && details === "Transaction is invalid or closed.";
      if (!closed || attempt > CLOSED_RETRIES) throw err;
      console.log("  (the emulator closed a transaction, tried again)");
    }
  }
};

const RUN = Date.now().toString(36);
let seq = 0;
const nextUid = () => `pa${RUN}u${seq++}`;

let run = 0;
let failed = 0;
function check(name: string, ok: boolean, detail?: unknown): void {
  run++;
  if (!ok) failed++;
  console.log(`  ${ok ? "PASS" : "FAIL"}  ${name}${ok || detail === undefined ? "" : ` — ${JSON.stringify(detail)}`}`);
}

const images: PublicImageStore = {
  ensure: async (uid, recipeId, url) => `https://public.example/${uid}/${recipeId}/${url.length}`,
  prune: async () => 0,
};
const ADULT: OwnerStanding = { ageCompliant: true, guest: false, emailVerified: true };

// 23:30 and, an hour later, 00:30 the next day in Stockholm; both the 24th in UTC.
const EVENING = Date.parse("2026-12-24T22:30:00Z");
const HOUR = 60 * 60 * 1000;
const MINUTE = 60 * 1000;

const sync = (uid: string, id: string, at = EVENING, standing: OwnerStanding | null = ADULT) =>
  reconcilePublicRecipe(db, uid, id, standing, images, at);

const photo = (uid: string, name: string) =>
  `https://firebasestorage.googleapis.com/v0/b/b/o/${encodeURIComponent(`users/${uid}/recipes/${name}`)}?alt=media`;
const recipe = (title: string, core: Data = {}, top: Data = {}): Data =>
  ({ type: 0, core: { title, showOnProfile: true, ...core }, ...top });
const recipeRef = (uid: string, id: string) => db.doc(`users/${uid}/recipes/${id}`);
const copyRef = (uid: string, id: string) => db.doc(`users/${uid}/public_recipes/${id}`);
const rowRef = (uid: string, day = "20261224") => db.doc(`activity_events/published_${uid}_${day}`);
const row = async (uid: string, day?: string) => (await rowRef(uid, day).get()).data();
const titles = (r: Data | undefined) => (r?.extraData.recipes as Data[] | undefined)?.map((e) => e.title).join();
const saves = async (uid: string) => (await db.doc(`users/${uid}/public_recipe_stats/saves`).get()).data();

async function owner(profile: Data = {}, user: Data = {}): Promise<string> {
  const uid = nextUid();
  await db.doc(`users/${uid}`).set(user);
  await db.doc(`public_profiles/${uid}`).set({ displayName: "Anna", publicRecipeCount: 0, ...profile });
  return uid;
}

async function publish(uid: string, id: string, title: string, at = EVENING, core: Data = {}): Promise<void> {
  await recipeRef(uid, id).set(recipe(title, core));
  await sync(uid, id, at);
}

async function hide(uid: string, id: string): Promise<void> {
  await recipeRef(uid, id).update({ "core.showOnProfile": false });
  await sync(uid, id, EVENING + 10 * HOUR);
}

async function theRow(): Promise<void> {
  const uid = await owner();
  await publish(uid, "a", "Bullar", EVENING, { imageUrls: [photo(uid, "a.jpg")] });
  const first = await row(uid);
  check("publishing writes the day's row, named and dated by the recipe",
    first?.actorId === uid && first.actorDisplayName === "Anna" && first.type === "published" &&
      first.recipeId === "a" && first.recipeTitle === "Bullar" &&
      (first.createdAt as Timestamp).toMillis() === EVENING, first);
  const copyImage = ((await copyRef(uid, "a").get()).get("imageUrls") as string[])[0];
  check("the row shows the public photo, never the owner's own file",
    first?.extraData.recipes[0].imageUrl === copyImage && copyImage.startsWith("https://public.example/"), first);
  check("the copy carries the same time",
    ((await copyRef(uid, "a").get()).get("publishedAt") as Timestamp).toMillis() === EVENING);

  await sync(uid, "a", EVENING + HOUR);
  check("the same event again changes nothing",
    JSON.stringify(await row(uid)) === JSON.stringify(first) && !(await rowRef(uid, "20261225").get()).exists);

  await publish(uid, "b", "Soppa", EVENING + MINUTE);
  const two = await row(uid);
  check("a second recipe the same day joins the row and names it",
    titles(two) === "Bullar,Soppa" && two?.recipeId === "b" &&
      (two.createdAt as Timestamp).toMillis() === EVENING + MINUTE, two);

  await publish(uid, "c", "Paj", EVENING + HOUR);
  check("after midnight in Stockholm it is a new row",
    titles(await row(uid, "20261225")) === "Paj" && titles(await row(uid)) === "Bullar,Soppa");

  await recipeRef(uid, "a").update({ "core.title": "Kanelbullar" });
  await sync(uid, "a", EVENING + 5 * HOUR);
  const renamed = await row(uid);
  check("a new title reaches the row without moving it",
    titles(renamed) === "Kanelbullar,Soppa" && renamed?.recipeId === "b" &&
      (renamed.createdAt as Timestamp).toMillis() === EVENING + MINUTE, renamed);
  check("and the copy keeps when it was published",
    ((await copyRef(uid, "a").get()).get("publishedAt") as Timestamp).toMillis() === EVENING);

  await hide(uid, "b");
  const left = await row(uid);
  check("taking the newest off the profile names and dates the row by the one left",
    titles(left) === "Kanelbullar" && left?.recipeId === "a" && left.recipeTitle === "Kanelbullar" &&
      (left.createdAt as Timestamp).toMillis() === EVENING, left);
  await recipeRef(uid, "a").delete();
  await sync(uid, "a");
  check("deleting the last recipe deletes the row", (await row(uid)) === undefined);

  await publish(uid, "b", "Soppa", EVENING + 2 * MINUTE);
  check("shown again it is there once", titles(await row(uid)) === "Soppa");
  await recipeRef(uid, "b").update({ socialData: { memberPermissions: { friend: "view" } } });
  await sync(uid, "b");
  check("sharing the recipe takes it out of the feed", (await row(uid)) === undefined);

  const pair = await owner();
  await Promise.all([recipeRef(pair, "x").set(recipe("X")), recipeRef(pair, "y").set(recipe("Y"))]);
  await Promise.all([sync(pair, "x"), sync(pair, "y", EVENING + 1)]);
  check("two at the same time are both in the row", titles(await row(pair)) === "X,Y", await row(pair));
}

const setFeed = (config: Data) => db.doc("system/config").set(config);

async function feedSwitch(): Promise<void> {
  for (const [name, config] of [["missing", {}], ["false", { publishedFeedEnabled: false }],
    ["not a true", { publishedFeedEnabled: "true" }]] as [string, Data][]) {
    await setFeed(config);
    const uid = await owner();
    await publish(uid, "a", "Bullar");
    check(`with the switch ${name} the recipe is on the profile and no row is written`,
      (await copyRef(uid, "a").get()).exists && (await row(uid)) === undefined);
  }
  await setFeed({ publishedFeedEnabled: true });
  const uid = await owner();
  await publish(uid, "a", "Bullar");
  await publish(uid, "b", "Soppa", EVENING + MINUTE);
  await setFeed({ publishedFeedEnabled: false });
  await recipeRef(uid, "a").update({ "core.title": "Kanelbullar" });
  await sync(uid, "a");
  check("switched off, a row already written still follows its recipe",
    titles(await row(uid)) === "Kanelbullar,Soppa", await row(uid));
  await hide(uid, "a");
  await hide(uid, "b");
  check("and goes when its recipes do", (await row(uid)) === undefined);
  await setFeed({ publishedFeedEnabled: true });
}

async function noRow(): Promise<void> {
  const cases: [string, Data, Data, Data, OwnerStanding][] = [
    ["a minor", {}, { isMinor: true }, {}, ADULT],
    ["a guest", {}, {}, {}, { ...ADULT, guest: true }],
    ["an unverified age", {}, {}, {}, { ...ADULT, ageCompliant: false }],
    ["a shared recipe", {}, {}, { socialData: { memberPermissions: { f: "view" } } }, ADULT],
    ["the activity choice off", { shareActivityToFeed: false }, {}, {}, ADULT],
    ["the published choice off", { activityFeedEventTypes: { published: false } }, {}, {}, ADULT],
    ["a profile a moderator hid", { isHidden: true }, {}, {}, ADULT],
  ];
  for (const [name, profile, user, top, standing] of cases) {
    const uid = await owner(profile, user);
    await recipeRef(uid, "a").set(recipe("Bullar", {}, top));
    await sync(uid, "a", EVENING, standing);
    check(`no row for ${name}`, (await row(uid)) === undefined);
  }

  const off = await owner({ activityFeedEventTypes: { cooked: false } });
  await publish(off, "a", "Bullar");
  check("another choice turned off does not matter", titles(await row(off)) === "Bullar");

  const quiet = await owner({ shareActivityToFeed: false });
  await publish(quiet, "a", "Bullar");
  await db.doc(`public_profiles/${quiet}`).update({ shareActivityToFeed: true });
  await publish(quiet, "b", "Soppa");
  await recipeRef(quiet, "a").update({ "core.title": "Kanelbullar" });
  await sync(quiet, "a");
  check("a recipe shown while the choice was off does not come in by an edit",
    titles(await row(quiet)) === "Soppa");

  const old = await owner();
  await publish(old, "a", "Bullar");
  await copyRef(old, "a").update({ publishedAt: FieldValue.delete() });
  await rowRef(old).delete();
  await recipeRef(old, "a").update({ "core.title": "Kanelbullar" });
  await sync(old, "a");
  check("a copy from before the feed gets no row and no made-up time",
    (await row(old)) === undefined && !("publishedAt" in ((await copyRef(old, "a").get()).data() as Data)));
  await hide(old, "a");
  check("and can still be taken off the profile", !(await copyRef(old, "a").get()).exists);

  const forged = await owner();
  await rowRef(forged).set({ actorId: "someone", type: "cooked", extraData: { recipes: [{ id: "z", title: "Z" }] } });
  await publish(forged, "a", "Bullar");
  const mine = await row(forged);
  check("a row that is not the server's is replaced whole",
    titles(mine) === "Bullar" && mine?.actorId === forged && mine.type === "published", mine);
}

const STEPS: RecipeWriteSteps = {
  markHouseholdIndex: async () => "unchanged",
  deleteRemovedPhotos: async () => undefined,
  syncPublicCopy: async () => undefined,
  syncMemberCopy: async () => undefined,
  syncInvitedCopies: async () => "none",
  endLink: async () => undefined,
  endInvitedSeats: async () => undefined,
  recountSaves: (from) => recountSaves(db, from),
};

/** Writes [after] over the holder's recipe and runs the trigger's body for it. */
async function write(holder: string, id: string, after: Data | null): Promise<void> {
  const ref = recipeRef(holder, id);
  const before = (await ref.get()).data() ?? null;
  await (after ? ref.set(after) : ref.delete());
  await handleRecipeWritten(STEPS, holder, id, before, after);
}

const savedCopy = (from: string, id = "a", core: Data = {}): Data => ({
  core: { title: "Bullar", ...core },
  copiedFromUserId: from,
  copiedFromRecipeId: id,
});

async function theCount(): Promise<void> {
  const uid = await owner();
  await publish(uid, "a", "Bullar");
  check("a recipe nobody saved has no number", (await saves(uid)) === undefined);

  const [bo, cia] = [nextUid(), nextUid()];
  await write(bo, "c1", savedCopy(uid));
  check("a saved copy counts", (await saves(uid))?.a === 1, await saves(uid));
  await write(bo, "c2", savedCopy(uid));
  check("the same person twice counts once", (await saves(uid))?.a === 1);
  await write(uid, "own", savedCopy(uid));
  check("the owner does not count", (await saves(uid))?.a === 1);
  await write(cia, "other", { core: { title: "Bullar" }, copiedFromUserId: uid });
  check("a copy that came another way does not count", (await saves(uid))?.a === 1);
  await write(cia, "c1", savedCopy(uid));
  check("two people are two", (await saves(uid))?.a === 2);
  check("the owner's document holds numbers and no names",
    JSON.stringify(await saves(uid)) === '{"a":2}', await saves(uid));

  await write(bo, "c1", null);
  check("one of two copies thrown away changes nothing", (await saves(uid))?.a === 2);
  await write(bo, "c2", null);
  check("the last one does", (await saves(uid))?.a === 1);

  await publish(uid, "b", "Soppa");
  await write(bo, "s1", savedCopy(uid, "b"));
  await hide(uid, "a");
  check("a recipe taken off the profile loses its number, the others keep theirs",
    JSON.stringify(await saves(uid)) === '{"b":1}', await saves(uid));
  await write(bo, "c3", savedCopy(uid));
  check("a save that arrives after that is not counted", (await saves(uid))?.a === undefined);
  await recipeRef(uid, "a").update({ "core.showOnProfile": true });
  await sync(uid, "a", EVENING + HOUR);
  check("shown again it is counted again", (await saves(uid))?.a === 2, await saves(uid));

  const busy = await owner();
  await publish(busy, "a", "Bullar");
  const five = Array.from({ length: 5 }, nextUid);
  await Promise.all(five.map((holder) => write(holder, "c", savedCopy(busy))));
  check("five saving at once are five", (await saves(busy))?.a === 5, await saves(busy));

  let counted = 0;
  const counting = { ...STEPS, recountSaves: async () => void counted++ };
  const stored = savedCopy(uid);
  await handleRecipeWritten(counting, bo, "c3", stored, { ...stored, core: { title: "Ny" } });
  await handleRecipeWritten(counting, bo, "x", null, { core: { title: "Egen" } });
  check("an ordinary save counts nothing", counted === 0, counted);
  for (const bad of ["a/b", "", ".", 5, null, { x: 1 }]) {
    await handleRecipeWritten(counting, bo, "x", null, { ...stored, copiedFromUserId: bad });
    await handleRecipeWritten(counting, bo, "x", null, { ...stored, copiedFromRecipeId: bad });
  }
  check("an id that is no document id is ignored, not retried", counted === 0, counted);
}

async function erasure(): Promise<void> {
  const uid = await owner();
  const saver = nextUid();
  await publish(uid, "a", "Bullar");
  await write(saver, "c", savedCopy(uid));
  await db.doc(`erasures_in_progress/${uid}`).set({ startedAtMs: Date.now() });
  await deleteActivityEvents(db, uid);
  await db.doc(`users/${uid}/public_recipe_stats/saves`).delete();

  await write(nextUid(), "c", savedCopy(uid));
  check("a save during the owner's erasure writes nothing", (await saves(uid)) === undefined);
  await reconcilePublicRecipe(db, uid, "a", ADULT, images, Date.now());
  check("a late event takes the copy away and brings neither row nor number back",
    !(await copyRef(uid, "a").get()).exists && (await row(uid)) === undefined && (await saves(uid)) === undefined);

  await recipeRef(uid, "a").delete();
  await db.doc(`public_profiles/${uid}`).delete();
  await db.doc(`users/${uid}`).delete();
  await db.doc(`erasures_in_progress/${uid}`).delete();
  await write(saver, "c", null);
  check("nor does a copy that goes when the marker is long gone", (await saves(uid)) === undefined);
}

async function main(): Promise<void> {
  await setFeed({ publishedFeedEnabled: true });
  await theRow();
  await feedSwitch();
  await noRow();
  await theCount();
  await erasure();
  await db.doc("system/config").delete();
  console.log(`\n${run - failed}/${run} passed`);
  await deleteApp(app);
  if (failed > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
