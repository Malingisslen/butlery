/**
 * BUT-681: who gets the page behind an open recipe link, and what each visit
 * reads. Emulator-backed.
 *
 * Prerequisite: Firestore emulator running (127.0.0.1:8080).
 * Run: npx ts-node src/__tests__/recipe-page.integration.test.ts
 */

const PROJECT_ID = "butlery-recipe-page-integration";
process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
process.env.GCLOUD_PROJECT = PROJECT_ID;

import { initializeApp } from "firebase-admin/app";
import { DocumentData, Firestore, getFirestore, Timestamp } from "firebase-admin/firestore";
import { answerRecipePage, PageAnswer, PageDeps } from "../recipes/recipe-page";
import { closeOwnRecipeLink, newLinkCode, openRecipeLink } from "../recipes/recipe-link-store";

initializeApp({ projectId: PROJECT_ID });
const db = getFirestore();
const RUN = Date.now();
const BUCKET = "b.appspot.com";

let run = 0;
let failed = 0;
function check(name: string, ok: boolean, detail?: unknown): void {
  run++;
  if (!ok) failed++;
  console.log(`  ${ok ? "PASS" : "FAIL"}  ${name}${ok ? "" : ` ${JSON.stringify(detail)}`}`);
}

let reads = 0;
// A single `get()` goes through `getAll` too.
const getAll = Firestore.prototype.getAll;
Firestore.prototype.getAll = function (this: Firestore, ...refs: never[]) {
  reads += refs.length;
  return getAll.apply(this, refs) as never;
};

const deps: PageDeps = { db, bucket: BUCKET, linksOn: async () => true, loadPhoto: async () => Buffer.from("jpeg") };
async function visit(url: string, over: Partial<PageDeps> = {}): Promise<{ answer: PageAnswer; reads: number }> {
  reads = 0;
  const answer = await answerRecipePage(url, { ...deps, ...over });
  return { answer, reads };
}

let seq = 0;
async function shared(core: DocumentData = {}): Promise<{ uid: string; code: string }> {
  const uid = `rp${RUN}u${seq++}`;
  await db.doc(`users/${uid}`).set({ createdAt: Timestamp.now() });
  await db.doc(`public_profiles/${uid}`).set({ displayName: "Anna" });
  const imageUrls = [`https://firebasestorage.googleapis.com/v0/b/${BUCKET}/o/${encodeURIComponent(`users/${uid}/recipes/a.jpg`)}?alt=media&token=t`];
  await db.doc(`users/${uid}/recipes/r`).set({
    type: 0,
    core: { title: "Kanelbullar", ingredients: ["5 dl vetemjöl"], instructions: ["Grädda"], imageUrls, ...core },
    socialData: null,
  });
  const { code, refusal } = await openRecipeLink(db, uid, "r", null);
  if (!code) throw new Error(`refused: ${refusal}`);
  return { uid, code };
}

async function works(): Promise<void> {
  console.log("\nA link that works");
  const { code } = await shared();
  const page = await visit(`/r/${code}`);
  check("shows the recipe", page.answer.status === 200 && String(page.answer.body).includes("Kanelbullar"));
  check("reads five documents", page.reads === 5, page.reads);
  check("may be cached five minutes", page.answer.headers["Cache-Control"] === "public, max-age=300, s-maxage=300");
  const photo = await visit(`/r/${code}/bild`);
  check("shows the photo", photo.answer.status === 200 && photo.answer.headers["Content-Type"] === "image/jpeg");
  check("the photo reads five too", photo.reads === 5, photo.reads);
  const tracked = await visit(`/r/${code}?fbclid=abc`);
  check("a query is sent on to the clean address, unread",
    tracked.answer.status === 302 && tracked.answer.headers.Location === `/r/${code}` && tracked.reads === 0);
}

async function stopped(): Promise<void> {
  console.log("\nEvery link that shows nothing answers alike");
  const plain = JSON.stringify((await visit("/r/x")).answer);
  const same = async (name: string, url: string, over: Partial<PageDeps> = {}, most = 5) => {
    const seen = await visit(url, over);
    check(name, JSON.stringify(seen.answer) === plain && seen.answer.status === 404 && seen.reads <= most,
      { status: seen.answer.status, reads: seen.reads });
  };
  for (const url of ["/", "/r/", "/r/x", "/r/x?a=1", "//evil.se/x", "/r/..%2f..%2fx", `/r/${"a".repeat(23)}`, `/r/${"a".repeat(22)}/annat`]) {
    await same(`wrong form ${url}`, url, {}, 0);
  }
  await same("a made-up code", `/r/${newLinkCode()}`, {}, 1);

  const after = async (name: string, change: (uid: string, code: string) => Promise<unknown>) => {
    const { uid, code } = await shared();
    check(`${name}: worked before`, (await visit(`/r/${code}`)).answer.status === 200);
    await change(uid, code);
    await same(name, `/r/${code}`);
    await same(`${name}, the photo`, `/r/${code}/bild`);
  };
  await after("closed by the owner", (uid) => closeOwnRecipeLink(db, uid, "r"));
  await after("stopped by a moderator", (_, code) => db.doc(`recipe_links/${code}`).update({ blockedBy: ["moderator"] }));
  // The rest without their triggers: the page must notice on its own.
  await after("recipe deleted", (uid) => db.doc(`users/${uid}/recipes/r`).delete());
  await after("recipe got members", (uid) =>
    db.doc(`users/${uid}/recipes/r`).update({ socialData: { memberPermissions: { other: "viewer" } } }));
  await after("coarse word added", (uid) => db.doc(`users/${uid}/recipes/r`).update({ "core.title": "Fuck pasta" }));
  await after("profile hidden", (uid) => db.doc(`public_profiles/${uid}`).update({ isHidden: true }));
  await after("profile gone", (uid) => db.doc(`public_profiles/${uid}`).delete());
  await after("deletion asked for", (uid) => db.doc(`account_deletion_requests/${uid}`).set({ at: Timestamp.now() }));
  await after("erasure under way", (uid) => db.doc(`erasures_in_progress/${uid}`).set({ startedAtMs: Date.now() }));

  const { code } = await shared();
  await same("the switch is off", `/r/${code}`, { linksOn: async () => false });
  await same("the photo cannot be read", `/r/${code}/bild`, { loadPhoto: async () => null });
  const noPhoto = await shared({ imageUrls: ["https://www.ica.se/a.jpg"] });
  await same("another site's photo", `/r/${noPhoto.code}/bild`);
}

async function main(): Promise<void> {
  await works();
  await stopped();
  console.log(`\n${run - failed}/${run} passed`);
  if (failed > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
