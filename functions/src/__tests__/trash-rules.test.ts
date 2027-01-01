/**
 * Firestore rules tests for BUT-907: users/{uid}/trash.
 *
 * An own recipe the user deleted, kept 30 days behind "Återställ". Rules
 * contract under test:
 *   - Only the owner reads and creates; nobody updates; the owner or an admin
 *     deletes, and an admin still cannot read.
 *   - A create carries exactly the contract's fields, names the owner, uses
 *     the recipe's id as both document id and `sourceId`, and expires exactly
 *     30 days after a `deletedAt` taken from the client's clock, at most one
 *     hour off the server's clock.
 *   - `payload` carries no sharing state (`socialData`, `grants`,
 *     `blockHeldUserIds`, `blockHeld`).
 *   - The app's two batches: trash + recipe delete, and restore + trash delete.
 *
 * BUT-2619: the server's half, run with the Admin SDK against the same
 * emulator. The owner's fields parked while a recipe was shared
 * (`users/{uid}/settings/shared_recipe_{id}`) go only when neither the recipe
 * nor a trash copy exists. BUT-2635: a photo another of the owner's records
 * shows survives the cleanup, with the real queries.
 *
 * Prerequisite: Firestore emulator running locally
 *   (`firebase emulators:start --only firestore`).
 *
 * Run with: npx ts-node src/__tests__/trash-rules.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import {
  initializeTestEnvironment,
  RulesTestEnvironment,
  assertFails,
  assertSucceeds,
} from "@firebase/rules-unit-testing";
import { Timestamp } from "firebase/firestore";
import { getApps, initializeApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";

const PROJECT_ID = "butlery-rules-trash";
process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
if (!getApps().length) {
  initializeApp({ projectId: PROJECT_ID, storageBucket: `${PROJECT_ID}.appspot.com` });
}
const admin = getFirestore();

// eslint-disable-next-line @typescript-eslint/no-require-imports
const { deleteParkedOwnerFields } = require("../cleanup/parked-owner-fields");
// eslint-disable-next-line @typescript-eslint/no-require-imports
const { handleRecipeDeleted } = require("../cleanup/cleanup-recipe-storage");
// eslint-disable-next-line @typescript-eslint/no-require-imports
const { syncPublicRecipe } = require("../recipes/sync-public-recipe");
// eslint-disable-next-line @typescript-eslint/no-require-imports
const { handleTrashItemDeleted, onTrashItemDeleted } = require("../cleanup/cleanup-trash-storage");
const RULES_PATH = path.resolve(__dirname, "../../../firestore.rules");

const OWNER = "user-owner";
const OTHER = "user-other";
const ADMIN = "user-admin";
const DAY_MS = 24 * 60 * 60 * 1000;
const HOUR_MS = 60 * 60 * 1000;
const trashDoc = (uid: string, id: string): string => `users/${uid}/trash/${id}`;
const recipeDoc = (uid: string, id: string): string => `users/${uid}/recipes/${id}`;

let env: RulesTestEnvironment;
let seq = 0;
/** A fresh id per create, so a create is never evaluated as an update. */
const RUN = Date.now().toString(36);
const freshId = (): string => `r-${RUN}-${seq++}`;

async function setup(): Promise<void> {
  const rules = fs.readFileSync(RULES_PATH, "utf8");
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules, host: "127.0.0.1", port: 8080 },
  });
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(`admins/${ADMIN}`).set({ role: "admin" });
  });
}

async function teardown(): Promise<void> {
  if (env) await env.cleanup();
}

type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
function test(name: string, fn: TestFn): void {
  tests.push({ name, fn });
}

/** The recipe map the app stores (`RecipeSerialization.toFirestore`), trimmed. */
function recipeMap(ownerId: string): Record<string, unknown> {
  return {
    core: {
      id: "ignored",
      title: "Kycklinggryta",
      createdBy: ownerId,
      imageUrls: [],
      tagResult: {
        tags: [],
        allergenStatus: { gluten: "free" },
        dietaryStatus: { vegan: "contains" },
        coverage: 1.0,
        unknownIngredients: [],
        generatedAt: Timestamp.fromDate(new Date()),
        generatorVersion: "test",
        isPartial: false,
        schemaVersion: 1,
      },
    },
    type: 0,
  };
}

/** The row TrashItem.toFirestore writes, Timestamps from the client's clock. */
function item(
  ownerId: string,
  id: string,
  overrides: Record<string, unknown> = {},
): Record<string, unknown> {
  const deletedAt = new Date();
  return {
    kind: "recipe",
    ownerId,
    sourceId: id,
    title: "Kycklinggryta",
    thumbnailUrl: null,
    payload: { ...recipeMap(ownerId), rev: 3 },
    deletedAt: Timestamp.fromDate(deletedAt),
    expireAt: Timestamp.fromDate(new Date(deletedAt.getTime() + 30 * DAY_MS)),
    ...overrides,
  };
}

async function seedTrash(uid: string, id: string): Promise<void> {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(trashDoc(uid, id)).set(item(uid, id));
  });
}

async function seedRecipe(uid: string, id: string): Promise<void> {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(recipeDoc(uid, id)).set(recipeMap(uid));
  });
}

async function createAs(uid: string, ownerPath: string, id: string, row: Record<string, unknown>) {
  return env.authenticatedContext(uid).firestore().doc(trashDoc(ownerPath, id)).set(row);
}

// ── create ──

test("the owner trashes their own recipe (the client's write shape)", async () => {
  const id = freshId();
  await assertSucceeds(createAs(OWNER, OWNER, id, item(OWNER, id)));
});

test("a thumbnail URL is accepted, and a legacy recipe without createdBy too", async () => {
  const id = freshId();
  await assertSucceeds(
    createAs(OWNER, OWNER, id, item(OWNER, id, { thumbnailUrl: "https://x/t.jpg" })),
  );
  const id2 = freshId();
  const legacy = recipeMap(OWNER);
  delete (legacy.core as Record<string, unknown>).createdBy;
  await assertSucceeds(createAs(OWNER, OWNER, id2, item(OWNER, id2, { payload: legacy })));
});

test("a legacy recipe with an empty createdBy is accepted", async () => {
  const id = freshId();
  const legacy = recipeMap(OWNER);
  (legacy.core as Record<string, unknown>).createdBy = "";
  await assertSucceeds(createAs(OWNER, OWNER, id, item(OWNER, id, { payload: legacy })));
});

test("a title that is not a string is refused", async () => {
  const id = freshId();
  await assertFails(createAs(OWNER, OWNER, id, item(OWNER, id, { title: ["a"] })));
});

test("another user cannot put anything in the owner's trash", async () => {
  const id = freshId();
  await assertFails(createAs(OTHER, OWNER, id, item(OWNER, id)));
  await assertFails(createAs(OTHER, OWNER, id, item(OTHER, id)));
});

test("an unknown field is refused", async () => {
  const id = freshId();
  await assertFails(createAs(OWNER, OWNER, id, item(OWNER, id, { note: "x" })));
});

test("ownerId other than the uid is refused", async () => {
  const id = freshId();
  await assertFails(createAs(OWNER, OWNER, id, item(OWNER, id, { ownerId: OTHER })));
});

test("sourceId other than the document id is refused", async () => {
  const id = freshId();
  await assertFails(createAs(OWNER, OWNER, id, item(OWNER, id, { sourceId: "other-recipe" })));
});

test("a 31-day expiry is refused", async () => {
  const id = freshId();
  const deletedAt = new Date();
  await assertFails(
    createAs(OWNER, OWNER, id, item(OWNER, id, {
      deletedAt: Timestamp.fromDate(deletedAt),
      expireAt: Timestamp.fromDate(new Date(deletedAt.getTime() + 31 * DAY_MS)),
    })),
  );
});

test("a 29-day expiry is refused", async () => {
  const id = freshId();
  const deletedAt = new Date();
  await assertFails(
    createAs(OWNER, OWNER, id, item(OWNER, id, {
      deletedAt: Timestamp.fromDate(deletedAt),
      expireAt: Timestamp.fromDate(new Date(deletedAt.getTime() + 29 * DAY_MS)),
    })),
  );
});

test("a deletedAt two hours in the past is refused", async () => {
  const id = freshId();
  const deletedAt = new Date(Date.now() - 2 * HOUR_MS);
  await assertFails(
    createAs(OWNER, OWNER, id, item(OWNER, id, {
      deletedAt: Timestamp.fromDate(deletedAt),
      expireAt: Timestamp.fromDate(new Date(deletedAt.getTime() + 30 * DAY_MS)),
    })),
  );
});

test("a deletedAt two hours ahead is refused (expiry past 721 h)", async () => {
  const id = freshId();
  const deletedAt = new Date(Date.now() + 2 * HOUR_MS);
  await assertFails(
    createAs(OWNER, OWNER, id, item(OWNER, id, {
      deletedAt: Timestamp.fromDate(deletedAt),
      expireAt: Timestamp.fromDate(new Date(deletedAt.getTime() + 30 * DAY_MS)),
    })),
  );
});

for (const minutes of [50, -50]) {
  test(`a phone clock ${minutes} min off the server's is accepted`, async () => {
    const id = freshId();
    const deletedAt = new Date(Date.now() + minutes * 60_000);
    await assertSucceeds(
      createAs(OWNER, OWNER, id, item(OWNER, id, {
        deletedAt: Timestamp.fromDate(deletedAt),
        expireAt: Timestamp.fromDate(new Date(deletedAt.getTime() + 30 * DAY_MS)),
      })),
    );
  });
}

test("an expiry one hour past deletedAt + 30 days is refused", async () => {
  // Inside the 721 h bound, so only the equality can refuse it.
  const id = freshId();
  const deletedAt = new Date(Date.now() - 30 * 60_000);
  await assertFails(
    createAs(OWNER, OWNER, id, item(OWNER, id, {
      deletedAt: Timestamp.fromDate(deletedAt),
      expireAt: Timestamp.fromDate(new Date(deletedAt.getTime() + 30 * DAY_MS + HOUR_MS)),
    })),
  );
});

test("a signed-out client can neither create, read nor delete a copy", async () => {
  const id = freshId();
  const anon = env.unauthenticatedContext().firestore();
  await assertFails(anon.doc(trashDoc(OWNER, id)).set(item(OWNER, id)));
  await seedTrash(OWNER, id);
  await assertFails(anon.doc(trashDoc(OWNER, id)).get());
  await assertFails(anon.doc(trashDoc(OWNER, id)).delete());
});

test("timestamps sent as strings are refused", async () => {
  const id = freshId();
  const deletedAt = new Date();
  await assertFails(
    createAs(OWNER, OWNER, id, item(OWNER, id, {
      deletedAt: deletedAt.toISOString(),
      expireAt: new Date(deletedAt.getTime() + 30 * DAY_MS).toISOString(),
    })),
  );
});

for (const banned of ["socialData", "grants", "blockHeldUserIds", "blockHeld"]) {
  test(`a payload carrying ${banned} is refused`, async () => {
    const id = freshId();
    const payload = { ...recipeMap(OWNER), [banned]: { [OTHER]: "read" } };
    await assertFails(createAs(OWNER, OWNER, id, item(OWNER, id, { payload })));
  });
}

test("a payload naming another owner in core.createdBy is refused", async () => {
  const id = freshId();
  await assertFails(
    createAs(OWNER, OWNER, id, item(OWNER, id, { payload: recipeMap(OTHER) })),
  );
});

test("a payload that is not a map is refused", async () => {
  const id = freshId();
  await assertFails(createAs(OWNER, OWNER, id, item(OWNER, id, { payload: "x" })));
});

test("a kind outside the list is refused", async () => {
  const id = freshId();
  await assertFails(createAs(OWNER, OWNER, id, item(OWNER, id, { kind: "shoppingList" })));
});

test("a title over 200 characters is refused; exactly 200 passes", async () => {
  const id = freshId();
  await assertFails(createAs(OWNER, OWNER, id, item(OWNER, id, { title: "a".repeat(201) })));
  const id2 = freshId();
  await assertSucceeds(createAs(OWNER, OWNER, id2, item(OWNER, id2, { title: "a".repeat(200) })));
});

test("a title the app caps at 200 UTF-16 units passes, in Swedish or emoji", async () => {
  // TrashItem.capTitle counts UTF-16 code units; the rule must not count bytes.
  const id = freshId();
  await assertSucceeds(createAs(OWNER, OWNER, id, item(OWNER, id, { title: "å".repeat(200) })));
  const id2 = freshId();
  await assertSucceeds(createAs(OWNER, OWNER, id2, item(OWNER, id2, { title: "🍲".repeat(100) })));
});

test("a thumbnailUrl that is not a string is refused", async () => {
  const id = freshId();
  await assertFails(createAs(OWNER, OWNER, id, item(OWNER, id, { thumbnailUrl: 7 })));
});

// ── read ──

test("the owner reads and lists their trash", async () => {
  const id = freshId();
  await seedTrash(OWNER, id);
  const db = env.authenticatedContext(OWNER).firestore();
  await assertSucceeds(db.doc(trashDoc(OWNER, id)).get());
  await assertSucceeds(db.collection(`users/${OWNER}/trash`).get());
});

test("another user can neither read nor list it", async () => {
  const id = freshId();
  await seedTrash(OWNER, id);
  const db = env.authenticatedContext(OTHER).firestore();
  await assertFails(db.doc(trashDoc(OWNER, id)).get());
  await assertFails(db.collection(`users/${OWNER}/trash`).get());
});

test("an admin cannot read it", async () => {
  const id = freshId();
  await seedTrash(OWNER, id);
  const db = env.authenticatedContext(ADMIN).firestore();
  await assertFails(db.doc(trashDoc(OWNER, id)).get());
});

// ── update / delete ──

test("nobody can change a copy, not even the owner", async () => {
  const id = freshId();
  await seedTrash(OWNER, id);
  const db = env.authenticatedContext(OWNER).firestore();
  await assertFails(db.doc(trashDoc(OWNER, id)).update({ title: "Ny" }));
});

test("the owner deletes a copy; another user cannot", async () => {
  const id = freshId();
  await seedTrash(OWNER, id);
  await assertFails(env.authenticatedContext(OTHER).firestore().doc(trashDoc(OWNER, id)).delete());
  await assertSucceeds(env.authenticatedContext(OWNER).firestore().doc(trashDoc(OWNER, id)).delete());
});

test("an admin deletes a copy", async () => {
  const id = freshId();
  await seedTrash(OWNER, id);
  await assertSucceeds(env.authenticatedContext(ADMIN).firestore().doc(trashDoc(OWNER, id)).delete());
});

// ── the app's batches ──

test("the owner's batch set(trash) + delete(recipe) passes", async () => {
  const id = freshId();
  await seedRecipe(OWNER, id);
  const db = env.authenticatedContext(OWNER).firestore();
  const batch = db.batch();
  batch.set(db.doc(trashDoc(OWNER, id)), item(OWNER, id));
  batch.delete(db.doc(recipeDoc(OWNER, id)));
  await assertSucceeds(batch.commit());
});

test("the same batch by another user is refused", async () => {
  const id = freshId();
  await seedRecipe(OWNER, id);
  const db = env.authenticatedContext(OTHER).firestore();
  const batch = db.batch();
  batch.set(db.doc(trashDoc(OWNER, id)), item(OWNER, id));
  batch.delete(db.doc(recipeDoc(OWNER, id)));
  await assertFails(batch.commit());
});

test("a restore batch set(recipe from the stored payload) + delete(trash) passes", async () => {
  const id = freshId();
  await seedTrash(OWNER, id);
  const db = env.authenticatedContext(OWNER).firestore();
  let stored: Record<string, unknown> | undefined;
  await env.withSecurityRulesDisabled(async (ctx) => {
    const snap = await ctx.firestore().doc(trashDoc(OWNER, id)).get();
    stored = snap.data()?.payload as Record<string, unknown> | undefined;
  });
  if (!(stored && (stored.core as Record<string, unknown>).tagResult)) {
    throw new Error("premise: the stored payload carries core.tagResult");
  }
  const batch = db.batch();
  batch.set(db.doc(recipeDoc(OWNER, id)), stored);
  batch.delete(db.doc(trashDoc(OWNER, id)));
  await assertSucceeds(batch.commit());
});

// ── the owner's parked fields (BUT-2619) ──

const parkedDoc = (uid: string, id: string): string =>
  `users/${uid}/settings/shared_recipe_${id}`;
const scanPath = (id: string): string =>
  `users/${OWNER}/recipes/${id}/heirloom/0123abcd.jpg`;
const scanUrl = (id: string): string =>
  `https://firebasestorage.googleapis.com/v0/b/b/o/${encodeURIComponent(scanPath(id))}?alt=media&token=t`;

function expect(ok: boolean, message: string): void {
  if (!ok) throw new Error(message);
}

/** A recipe id with parked fields, a heirloom scan among them. */
async function parked(uid: string = OWNER, id: string = freshId()): Promise<string> {
  await admin.doc(parkedDoc(uid, id)).set({
    recipeId: id,
    core: {
      rating: 5,
      sourceArtefact: { type: "photoOcr", payload: "Farmors lapp" },
      heirloom: { sourceImageUrl: scanUrl(id), writerName: "Farmor" },
    },
  });
  return id;
}

/** No scan, so a deployed trigger asks nothing of the real bucket. */
async function parkedWithoutScan(): Promise<string> {
  const id = freshId();
  await admin.doc(parkedDoc(OWNER, id)).set({ recipeId: id, core: { rating: 5 } });
  return id;
}

const isParked = async (uid: string, id: string): Promise<boolean> =>
  (await admin.doc(parkedDoc(uid, id)).get()).exists;

function bucketSpy() {
  const deleted: string[] = [];
  return {
    deleted,
    file: (p: string) => ({
      delete: async () => { deleted.push(p); },
      getMetadata: async () => [
        { metadata: { firebaseStorageDownloadTokens: "t,t2" } },
      ],
    }),
  };
}

const drop = (
  bucket: ReturnType<typeof bucketSpy>,
  id: string,
  db: unknown = admin,
): Promise<string> => deleteParkedOwnerFields(db, bucket, OWNER, id, "test");

/** Runs the deployed trigger, so its own wiring is under test. */
async function fire(
  trigger: { run(event: unknown): Promise<unknown> },
  params: Record<string, string>,
  data: Record<string, unknown>,
): Promise<void> {
  await trigger.run({
    params,
    time: new Date().toISOString(),
    data: { data: () => data },
  });
}
const recipeDeleted = (id: string): Promise<void> =>
  syncPublicRecipe.run({
    params: { uid: OWNER, recipeId: id },
    time: new Date().toISOString(),
    data: {
      before: { exists: true, data: () => recipeMap(OWNER) },
      after: { exists: false },
    },
  });
const copyDeleted = (id: string): Promise<void> =>
  fire(onTrashItemDeleted, { userId: OWNER, itemId: id }, item(OWNER, id));

test("no recipe and no copy: the parked fields and their scan go, nobody else's", async () => {
  const id = await parked();
  const other = await parked();
  await parked(OTHER, id);
  const bucket = bucketSpy();
  expect((await drop(bucket, id)) === "deleted", "outcome");
  expect(!(await isParked(OWNER, id)), "the parked fields are gone");
  expect(bucket.deleted.includes(scanPath(id)), `scan deleted: ${bucket.deleted}`);
  expect(!bucket.deleted.includes(scanPath(other)), "another recipe's scan stays");
  expect(await isParked(OWNER, other), "another recipe's parked fields stay");
  expect(await isParked(OTHER, id), "another user's parked fields stay");
  expect((await drop(bucket, id)) === "none", "a redelivery finds nothing");
});

test("a live recipe and a trash copy each keep the parked fields and the scan", async () => {
  const live = await parked();
  await seedRecipe(OWNER, live);
  const trashed = await parked();
  await seedTrash(OWNER, trashed);
  const bucket = bucketSpy();
  expect((await drop(bucket, live)) === "kept", "live outcome");
  expect((await drop(bucket, trashed)) === "kept", "trashed outcome");
  expect(await isParked(OWNER, live), "live: parked fields stay");
  expect(await isParked(OWNER, trashed), "trashed: parked fields stay");
  expect(bucket.deleted.length === 0, `nothing deleted: ${bucket.deleted}`);
});

test("a scan another recipe, trash copy or parked document shows is kept", async () => {
  const heirloom = (id: string) => ({ heirloom: { sourceImageUrl: scanUrl(id) } });
  const holders: ((id: string, by: string) => [string, Record<string, unknown>])[] = [
    (id, by) => [recipeDoc(OWNER, by), { core: heirloom(id) }],
    (id, by) => [trashDoc(OWNER, by), { payload: { core: heirloom(id) } }],
    (id, by) => [parkedDoc(OWNER, by), { core: heirloom(id) }],
  ];
  for (const holder of holders) {
    const id = await parked();
    const [docPath, data] = holder(id, freshId());
    await admin.doc(docPath).set(data);
    const bucket = bucketSpy();
    expect((await drop(bucket, id)) === "deleted", `${docPath}: outcome`);
    expect(!(await isParked(OWNER, id)), `${docPath}: parked fields gone`);
    expect(bucket.deleted.length === 0, `${docPath}: scan kept`);
  }
});

test("a scan is kept when the check for other holders fails", async () => {
  const id = await parked();
  const owner = admin.collection("users").doc(OWNER);
  const noQueries = {
    runTransaction: admin.runTransaction.bind(admin),
    collection: () => ({
      doc: () => ({
        collection: (name: string) => ({
          doc: (docId: string) => owner.collection(name).doc(docId),
        }),
      }),
      where: () => {
        throw new Error("query refused");
      },
    }),
  };
  const bucket = bucketSpy();
  expect((await drop(bucket, id, noQueries)) === "deleted", "outcome");
  expect(!(await isParked(OWNER, id)), "the parked fields are gone");
  expect(bucket.deleted.length === 0, "the scan is kept");
});

test("a restore at the same time as the cleanup never loses the parked fields", async () => {
  const db = env.authenticatedContext(OWNER).firestore();
  for (let round = 0; round < 15; round++) {
    const id = await parked();
    await seedTrash(OWNER, id);
    const batch = db.batch();
    batch.set(db.doc(recipeDoc(OWNER, id)), recipeMap(OWNER));
    batch.delete(db.doc(trashDoc(OWNER, id)));
    const [, outcome] = await Promise.all([batch.commit(), drop(bucketSpy(), id)]);
    expect(outcome === "kept", `round ${round}: ${outcome}`);
    expect(await isParked(OWNER, id), `round ${round}: parked fields stay`);
  }
});

test("syncPublicRecipe deletes the parked fields when there is no copy", async () => {
  const id = await parkedWithoutScan();
  await recipeDeleted(id);
  expect(!(await isParked(OWNER, id)), "the parked fields are gone");
});

test("an older app's trash copy keeps the parked fields until the copy goes", async () => {
  const id = await parkedWithoutScan();
  await seedTrash(OWNER, id);
  await recipeDeleted(id);
  expect(await isParked(OWNER, id), "kept while the copy is in the trash");
  await admin.doc(trashDoc(OWNER, id)).delete();
  await copyDeleted(id);
  expect(!(await isParked(OWNER, id)), "gone with the copy");
});

test("a trash copy from an earlier delete keeps the parked fields too", async () => {
  const id = await parkedWithoutScan();
  await admin.doc(trashDoc(OWNER, id)).set({
    kind: "recipe",
    ownerId: OWNER,
    sourceId: id,
    payload: { core: {} },
    deletedAt: new Date(Date.now() - 5 * DAY_MS),
  });
  await recipeDeleted(id);
  expect(await isParked(OWNER, id), "kept");
});

test("a restored recipe keeps its parked fields once both triggers have run", async () => {
  const id = await parkedWithoutScan();
  await seedRecipe(OWNER, id);
  await copyDeleted(id);
  await recipeDeleted(id);
  expect(await isParked(OWNER, id), "kept");
});

test("an open report: the copy goes and the parked fields with it", async () => {
  const id = await parkedWithoutScan();
  await seedTrash(OWNER, id);
  await admin.collection("reports").add({
    contentType: "recipe",
    contentId: id,
    status: "new",
  });
  await recipeDeleted(id);
  expect(!(await admin.doc(trashDoc(OWNER, id)).get()).exists, "the copy is gone");
  expect(!(await isParked(OWNER, id)), "the parked fields are gone");
});

// ── photos another of the owner's records shows (BUT-2635) ──

const photoPath = (id: string): string => `users/${OWNER}/recipes/${id}.jpg`;
const photoUrl = (id: string, token = "t"): string =>
  `https://firebasestorage.googleapis.com/v0/b/b/o/${encodeURIComponent(photoPath(id))}?alt=media&token=${token}`;
const photoRecipe = (id: string): Record<string, unknown> => ({
  core: { title: "Gryta", imageUrls: [photoUrl(id)], createdBy: OWNER },
});
/** The handlers with the real Firestore and a bucket that only records. */
async function cleanUp(kind: "recipe" | "copy", id: string): Promise<string[]> {
  const bucket = bucketSpy();
  const deps = { db: admin, bucket, feed: admin };
  if (kind === "recipe") {
    await handleRecipeDeleted(deps, OWNER, id, photoRecipe(id), Date.now());
  } else {
    await handleTrashItemDeleted(deps, OWNER, id, item(OWNER, id, { payload: photoRecipe(id) }));
  }
  return bucket.deleted;
}

test("both triggers keep a photo any record shows, in every stored shape", async () => {
  const links = (id: string) => ["https://x/1.jpg", photoUrl(id, "t2")];
  const holders: ((id: string, by: string) => [string, Record<string, unknown>])[] = [
    (id, by) => [recipeDoc(OWNER, by), { core: { imageUrls: links(id) } }],
    (id, by) => [recipeDoc(OWNER, by), { imageUrls: links(id) }],
    (id, by) => [recipeDoc(OWNER, by), { core: { thumbnailUrl: photoUrl(id, "t2") } }],
    (id, by) => [recipeDoc(OWNER, by), { thumbnailUrl: photoUrl(id) }],
    (id, by) => [recipeDoc(OWNER, by), { core: { heirloom: { sourceImageUrl: photoUrl(id) } } }],
    (id, by) => [recipeDoc(OWNER, by), { heirloom: { sourceImageUrl: photoUrl(id) } }],
    (id, by) => [trashDoc(OWNER, by), { payload: { core: { imageUrls: links(id) } } }],
    (id, by) => [trashDoc(OWNER, by), { payload: { core: { thumbnailUrl: photoUrl(id) } } }],
    (id, by) => [trashDoc(OWNER, by), { payload: { imageUrls: links(id) } }],
    (id, by) => [trashDoc(OWNER, by), { payload: { thumbnailUrl: photoUrl(id) } }],
    (id, by) => [trashDoc(OWNER, by), { payload: { heirloom: { sourceImageUrl: photoUrl(id) } } }],
    (id, by) => [trashDoc(OWNER, by), { thumbnailUrl: photoUrl(id) }],
    (id, by) => [parkedDoc(OWNER, by), { core: { heirloom: { sourceImageUrl: photoUrl(id) } } }],
  ];
  for (const holder of holders) {
    for (const kind of ["recipe", "copy"] as const) {
      const id = freshId();
      const [docPath, data] = holder(id, freshId());
      await admin.doc(docPath).set(data);
      const kept = await cleanUp(kind, id);
      expect(kept.length === 0, `${kind}, ${docPath} ${JSON.stringify(data)}: ${kept}`);
      await admin.doc(docPath).delete();
      const gone = await cleanUp(kind, id);
      expect(gone.includes(photoPath(id)), `${kind}, ${docPath}: goes with the last record`);
    }
  }
});

test("another user's record with the same link does not keep the photo", async () => {
  const id = freshId();
  await admin.doc(recipeDoc(OTHER, freshId())).set(photoRecipe(id));
  expect((await cleanUp("recipe", id)).includes(photoPath(id)), "recipe: deleted");
  expect((await cleanUp("copy", id)).includes(photoPath(id)), "copy: deleted");
});

test("a scan both on the recipe and parked for it goes once nothing shows it", async () => {
  const id = await parked();
  const bucket = bucketSpy();
  const data = { core: { heirloom: { sourceImageUrl: scanUrl(id) } } };
  const deps = { db: admin, bucket, feed: admin };
  await handleRecipeDeleted(deps, OWNER, id, data, Date.now());
  expect(bucket.deleted.length === 0, "the parked document still shows it");
  await drop(bucket, id);
  expect(bucket.deleted.includes(scanPath(id)), `deleted: ${bucket.deleted}`);
});

async function run(): Promise<void> {
  console.log("Trash rules tests (BUT-907)\n");
  console.log("===========================\n");
  await setup();
  let failed = 0;
  for (const t of tests) {
    try {
      await t.fn();
      console.log(`  PASS  ${t.name}`);
    } catch (err) {
      failed++;
      console.log(`  FAIL  ${t.name}`);
      console.log(err);
    }
  }
  await teardown();
  console.log(
    `\n${tests.length - failed}/${tests.length} passed` +
      (failed ? `, ${failed} failed` : ""),
  );
  if (failed > 0) process.exit(1);
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
