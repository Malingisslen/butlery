/**
 * BUT-681: emulator-backed tests for the open recipe link: opening, closing
 * and everything that stops it.
 *
 * Prerequisite: Firestore emulator running (127.0.0.1:8080).
 * Run: npx ts-node src/__tests__/recipe-links.integration.test.ts
 */

const PROJECT_ID = "butlery-recipe-links-integration";
process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
process.env.GCLOUD_PROJECT = PROJECT_ID;

import { getApps, initializeApp } from "firebase-admin/app";
import { DocumentData, Timestamp, getFirestore } from "firebase-admin/firestore";
import type { CallableRequest } from "firebase-functions/v2/https";
if (!getApps().length) initializeApp({ projectId: PROJECT_ID });
const db = getFirestore();

import { probeResidualData } from "../account/account-deletion-cascade";
import { handleTrashItemDeleted } from "../cleanup/cleanup-trash-storage";
import { cleanupUserSocialData } from "../cleanup/on-user-deleted";
import { onAccountClosingStopLinks, onProfileHiddenStopLinks } from "../recipes/on-owner-standing-changed";
import {
  closeOwnRecipeLink,
  deleteRecipeLinks,
  endsRecipeLink,
  isLinkCode,
  linkWorks,
  newLinkCode,
  openRecipeLink,
  removeEndedLink,
  syncLinksWithOwner,
} from "../recipes/recipe-link-store";
import { RecipeLinkFailedError, RecipeWriteSteps, handleRecipeWritten, syncPublicRecipe } from "../recipes/sync-public-recipe";
import { closeRecipeLink, createRecipeLink } from "../social/recipe-link";

const RUN = Date.now().toString(36);
let seq = 0;
const nextUid = () => `rl${RUN}u${seq++}`;

let run = 0;
let failed = 0;
function check(name: string, ok: boolean, detail?: unknown): void {
  run++;
  if (!ok) failed++;
  console.log(`  ${ok ? "PASS" : "FAIL"}  ${name}${!ok && detail !== undefined ? ` — ${JSON.stringify(detail)}` : ""}`);
}

function recipe(uid: string, core: DocumentData = {}, top: DocumentData = {}): DocumentData {
  return {
    type: 0,
    core: { title: "Kanelbullar", createdBy: uid, ingredients: ["5 dl vetemjöl"], instructions: ["Grädda"], ...core },
    socialData: null,
    ...top,
  };
}
const recipeRef = (uid: string, id = "r") => db.doc(`users/${uid}/recipes/${id}`);
const rowRef = (uid: string, id = "r") => db.doc(`users/${uid}/recipe_links/${id}`);
const linkOf = async (code: string) => (await db.doc(`recipe_links/${code}`).get()).data();

async function owner(core: DocumentData = {}): Promise<string> {
  const uid = nextUid();
  await db.doc(`users/${uid}`).set({ createdAt: Timestamp.fromMillis(Date.now() - 48 * 3_600_000) });
  await db.doc(`public_profiles/${uid}`).set({ displayName: "Anna" });
  await recipeRef(uid).set(recipe(uid, core));
  return uid;
}
async function open(uid: string, reopen: string | null = null, id = "r"): Promise<string> {
  const { code, refusal } = await openRecipeLink(db, uid, id, reopen);
  if (!code) throw new Error(`refused: ${refusal}`);
  return code;
}
const refusal = async (uid: string, reopen: string | null = null, id = "r") =>
  (await openRecipeLink(db, uid, id, reopen)).refusal ?? "opened";

/** Blocks a link as a moderator does: both documents, one reason. */
async function moderate(uid: string, code: string): Promise<void> {
  await rowRef(uid).update({ blockedBy: ["moderator"] });
  await db.doc(`recipe_links/${code}`).update({ blockedBy: ["moderator"] });
}

async function opening(): Promise<void> {
  console.log("\nOpening and closing");
  const codes = Array.from({ length: 200 }, newLinkCode);
  check("codes have the right shape and differ", codes.every(isLinkCode) && new Set(codes).size === 200);
  check("a short or odd code is no code", !isLinkCode("abc") && !isLinkCode(`${codes[0]}/`) && !isLinkCode(1));

  const uid = await owner();
  const code = await open(uid);
  const link = await linkOf(code);
  check("the link works and names the recipe", linkWorks(link) && link?.ownerId === uid && link?.recipeId === "r");
  check("the link holds no recipe text", Object.keys(link ?? {}).sort().join() ===
    "blockedBy,createdAt,open,openedAt,ownerId,recipeId", link);
  check("the owner's row has the code", (await rowRef(uid).get()).get("code") === code);

  check("a second ask gives the same link", (await open(uid)) === code);
  check("and keeps when it was made", (await linkOf(code))?.createdAt.isEqual(link?.createdAt) === true);

  check("closing says so", await closeOwnRecipeLink(db, uid, "r"));
  check("a closed link does not work", !linkWorks(await linkOf(code)));
  check("closing again changes nothing", !(await closeOwnRecipeLink(db, uid, "r")));
  check("Ångra opens the same link", (await open(uid, code)) === code && linkWorks(await linkOf(code)));

  await closeOwnRecipeLink(db, uid, "r");
  const next = await open(uid);
  check("opening after a close gives a new link", next !== code && linkWorks(await linkOf(next)));
  check("the old link is gone", (await linkOf(code)) === undefined);
  await closeOwnRecipeLink(db, uid, "r");
  check("Ångra with an old code gives a new link", ![code, next].includes(await open(uid, code)));

  const both = await owner();
  // The emulator may refuse the losing transaction outright, so the outcome is
  // read afterwards instead of asking both calls to succeed.
  const pair = await Promise.allSettled([open(both), open(both)]);
  const kept = await open(both);
  const count = await db.collection("recipe_links").where("ownerId", "==", both).get();
  check("two asks at once give one link", count.size === 1 && linkWorks(await linkOf(kept)) &&
    pair.every((p) => p.status === "rejected" || p.value === kept), pair);

  check("nothing to close is not an error", !(await closeOwnRecipeLink(db, await owner(), "r")));
}

async function refusals(): Promise<void> {
  console.log("\nRefusals");
  const uid = await owner();
  const other = await owner();
  check("a recipe that is not there", (await refusal(uid, null, "none")) === "recipe-gone");
  await recipeRef(other, "theirs").set(recipe(other));
  check("someone else's recipe", (await refusal(uid, null, "theirs")) === "recipe-gone");

  await recipeRef(uid, "s").set(recipe(uid, {}, {
    socialData: { ownerId: uid, memberPermissions: { [other]: "write" } },
  }));
  check("a recipe with members", (await refusal(uid, null, "s")) === "recipe-shared");

  check("coarse title", (await refusal(await owner({ title: "Fuck pasta" }))) === "coarse-words");
  check("coarse step", (await refusal(await owner({ instructions: ["Rör din fitta"] }))) === "coarse-words");
  check("coarse named ingredient", (await refusal(await owner({
    structuredIngredients: [{ name: "hora", raw: "1 hora" }],
  }))) === "coarse-words");
  check("a mild word passes", (await refusal(await owner({ instructions: ["Fan oven, till slut"] }))) === "opened");

  const hidden = await owner();
  await db.doc(`public_profiles/${hidden}`).update({ isHidden: true });
  check("a hidden profile", (await refusal(hidden)) === "link-blocked");

  const noProfile = await owner();
  await db.doc(`public_profiles/${noProfile}`).delete();
  check("no profile", (await refusal(noProfile)) === "account-gone");

  const leaving = await owner();
  await db.doc(`account_deletion_requests/${leaving}`).set({ requestedAt: Timestamp.now() });
  check("an account being deleted", (await refusal(leaving)) === "account-gone");
}

async function stops(): Promise<void> {
  console.log("\nStops");
  const uid = await owner();
  const code = await open(uid);
  const profile = db.doc(`public_profiles/${uid}`);
  const request = db.doc(`account_deletion_requests/${uid}`);

  await profile.update({ isHidden: true });
  check("hiding the profile changes one link", (await syncLinksWithOwner(db, uid)) === 1);
  check("a hidden profile's link does not work", !linkWorks(await linkOf(code)));
  check("a second run changes nothing", (await syncLinksWithOwner(db, uid)) === 0);
  await request.set({ requestedAt: Timestamp.now() });
  await syncLinksWithOwner(db, uid);
  await profile.update({ isHidden: false });
  await syncLinksWithOwner(db, uid);
  check("one of two stops lifted: still closed", !linkWorks(await linkOf(code)));
  await request.delete();
  await syncLinksWithOwner(db, uid);
  check("both lifted: the link works again", linkWorks(await linkOf(code)));

  await profile.update({ isHidden: true });
  await syncLinksWithOwner(db, uid);
  check("a stopped link can still be closed", await closeOwnRecipeLink(db, uid, "r"));
  await profile.update({ isHidden: false });
  await syncLinksWithOwner(db, uid);
  check("lifting a stop never opens what the owner closed", !linkWorks(await linkOf(code)));

  const mod = await owner();
  const stopped = await open(mod);
  await moderate(mod, stopped);
  check("a moderator's stop refuses a new link", (await refusal(mod)) === "link-blocked");
  await closeOwnRecipeLink(db, mod, "r");
  check("closing first does not get round it", (await refusal(mod)) === "link-blocked" &&
    (await refusal(mod, stopped)) === "link-blocked");
  await syncLinksWithOwner(db, mod);
  check("an account sync keeps the moderator's stop",
    (await rowRef(mod).get()).get("blockedBy").join() === "moderator");
}

/** Runs a deployed document trigger on a write from [before] to [after]. */
async function fire(
  trigger: unknown,
  path: string,
  params: DocumentData,
  before: DocumentData | null,
  after: DocumentData | null,
  time = new Date(Date.now() + 1000),
): Promise<void> {
  const ref = db.doc(path);
  const snap = (data: DocumentData | null) => ({
    exists: data !== null, ref, id: ref.id, data: () => data ?? undefined, get: (field: string) => data?.[field],
  });
  await (trigger as { run: (event: unknown) => Promise<unknown> }).run({
    params, time: time.toISOString(), data: { before: snap(before), after: snap(after) },
  });
}

async function triggers(): Promise<void> {
  console.log("\nThe triggers");
  const uid = await owner();
  const code = await open(uid);
  const profile = db.doc(`public_profiles/${uid}`);
  const request = db.doc(`account_deletion_requests/${uid}`);
  const params = { uid };

  await profile.update({ isHidden: true });
  await fire(onProfileHiddenStopLinks, profile.path, params, { isHidden: true, bio: "a" }, { isHidden: true, bio: "b" });
  check("another edit of the profile does nothing", linkWorks(await linkOf(code)));
  await fire(onProfileHiddenStopLinks, profile.path, params, {}, { isHidden: true });
  check("hiding the profile stops the link", !linkWorks(await linkOf(code)));
  await profile.update({ isHidden: false });
  await fire(onProfileHiddenStopLinks, profile.path, params, { isHidden: true }, { isHidden: false });
  check("showing it again releases the link", linkWorks(await linkOf(code)));

  await request.set({ status: "a" });
  await fire(onAccountClosingStopLinks, request.path, params, { status: "a" }, { status: "b" });
  check("a change of a waiting deletion does nothing", linkWorks(await linkOf(code)));
  await fire(onAccountClosingStopLinks, request.path, params, null, { status: "a" });
  check("asking for a deletion stops the link", !linkWorks(await linkOf(code)));
  await request.delete();
  await fire(onAccountClosingStopLinks, request.path, params, { status: "a" }, null);
  check("taking it back releases the link", linkWorks(await linkOf(code)));

  await rowRef(uid).update({ blockedBy: ["account_closing"] });
  await db.doc(`recipe_links/${code}`).update({ blockedBy: ["account_closing"] });
  check("a stop left behind goes when the owner asks for the link",
    (await open(uid)) === code && linkWorks(await linkOf(code)));

  const recipeParams = { userId: uid, uid, recipeId: "r" };
  const body = recipe(uid);
  await recipeRef(uid).delete();
  const early = new Date(Date.now() - 60_000);
  await fire(syncPublicRecipe, recipeRef(uid).path, recipeParams, body, null, early).catch(() => undefined);
  check("a late delete event leaves a newer link", linkWorks(await linkOf(code)));
  await fire(syncPublicRecipe, recipeRef(uid).path, recipeParams, body, null).catch(() => undefined);
  check("the delete event itself removes it", (await linkOf(code)) === undefined);

  const gone = await owner();
  const left = await open(gone);
  await cleanupUserSocialData(gone, {
    bucket: () => ({ deleteFiles: async () => undefined }),
  });
  check("an account removed directly in Auth leaves no link", (await linkOf(left)) === undefined);
}

async function recipeEnds(): Promise<void> {
  console.log("\nThe recipe ends");
  const alone = recipe("u");
  const shared = recipe("u", {}, { socialData: { ownerId: "u", memberPermissions: { v: "read" } } });
  check("which writes end a link",
    endsRecipeLink(alone, null) && endsRecipeLink(alone, shared) && !endsRecipeLink(null, alone) &&
    !endsRecipeLink(alone, recipe("u", { title: "Ny" })) && !endsRecipeLink(shared, shared));

  const uid = await owner();
  const code = await open(uid);
  check("an event older than the link leaves it",
    !(await removeEndedLink(db, uid, "r", Date.now() - 60_000)) && linkWorks(await linkOf(code)));
  await recipeRef(uid).delete();
  await removeEndedLink(db, uid, "r", Date.now() + 1000);
  check("a deleted recipe's link is gone from both places",
    (await linkOf(code)) === undefined && !(await rowRef(uid).get()).exists);
  check("a second delivery does nothing", !(await removeEndedLink(db, uid, "r", Date.now() + 1000)));

  const mod = await owner();
  const stopped = await open(mod);
  await moderate(mod, stopped);
  await db.doc(`users/${mod}/trash/r`).set({ payload: recipe(mod) });
  await recipeRef(mod).delete();
  await removeEndedLink(db, mod, "r", Date.now() + 1000);
  await recipeRef(mod).set(recipe(mod));
  check("delete and restore does not get round a stop", (await refusal(mod)) === "link-blocked");
  await recipeRef(mod).delete();
  await db.doc(`users/${mod}/trash/r`).delete();
  await removeEndedLink(db, mod, "r", Date.now() + 1000);
  check("nothing is left once the recipe is gone for good",
    (await linkOf(stopped)) === undefined && !(await rowRef(mod).get()).exists);

  const ended: string[] = [];
  const steps: RecipeWriteSteps = {
    markHouseholdIndex: async () => "unchanged",
    deleteRemovedPhotos: async () => undefined,
    syncPublicCopy: async () => undefined,
    syncMemberCopy: async () => undefined,
    syncInvitedCopies: async () => "none",
    endInvitedSeats: async () => undefined,
    recountSaves: async () => undefined,
    endLink: async (o, r) => void ended.push(`${o}/${r}`),
  };
  await handleRecipeWritten(steps, "u", "r", alone, recipe("u", { title: "Ny" }));
  await handleRecipeWritten(steps, "u", "r", alone, shared);
  check("the recipe trigger ends the link when others join, not on an edit", ended.join() === "u/r", ended);
  const retried = await handleRecipeWritten(
    { ...steps, endLink: async () => { throw new Error("down"); } }, "u", "r", alone, null,
  ).then(() => false, (err) => err instanceof RecipeLinkFailedError);
  check("a failed removal makes the trigger run again", retried);
}

async function erasure(): Promise<void> {
  console.log("\nErasure");
  const uid = await owner();
  const other = await owner();
  await open(uid);
  const theirs = await open(other);
  const probe = async () => {
    const result = { deletedCollections: [], failedCollections: [] as string[], errors: [], retained: [] };
    await probeResidualData(db, uid, result as never);
    return JSON.stringify(result);
  };
  for (const { ref } of (await db.collection(`users/${uid}/recipe_links`).get()).docs) await ref.delete();
  await recipeRef(uid).delete();
  await db.doc(`users/${uid}`).delete();
  await db.doc(`public_profiles/${uid}`).delete();
  check("the check after an erasure sees a link left behind", (await probe()).includes("residual_data_detected"));
  check("erasure deletes the account's links", await deleteRecipeLinks(db, uid));
  check("nobody else's", linkWorks(await linkOf(theirs)));
  const after = await probe();
  check("and the check is clean", !after.includes("residual_data_detected"), after);
}

type Run = { run: (req: CallableRequest<never>) => Promise<{ code: string; url: string; closed: boolean }> };
async function call(fn: unknown, uid: string | null, data: unknown, token: DocumentData = {}): Promise<string> {
  const auth = uid && { uid, token: { ageCompliant: true, firebase: { sign_in_provider: "password" }, ...token } };
  try {
    const out = await (fn as Run).run({ auth, data, rawRequest: {}, acceptsStreaming: false } as never);
    return out.url ?? `closed:${out.closed}`;
  } catch (err) {
    const { code, message } = err as { code?: string; message: string };
    return `${code}:${message}`;
  }
}

async function callables(): Promise<void> {
  console.log("\nThe calls");
  const config = db.doc("system/config");
  await config.set({ recipeLinksEnabled: false });
  const uid = await owner();
  const ask = { recipeId: "r" };
  check("switched off", (await call(createRecipeLink, uid, ask)) === "failed-precondition:recipe-links-off");
  await config.delete();
  check("no switch at all is off", (await call(createRecipeLink, uid, ask)).endsWith("recipe-links-off"));
  await config.set({ recipeLinksEnabled: true });

  check("signed out", (await call(createRecipeLink, null, ask)).startsWith("unauthenticated"));
  for (const bad of [{}, { recipeId: 1 }, { recipeId: "a/b" }, { ...ask, reopenCode: "x" }, { ...ask, reopenCode: 1 }]) {
    check(`refuses ${JSON.stringify(bad)}`, (await call(createRecipeLink, uid, bad)).startsWith("invalid-argument"));
  }
  check("no age given", (await call(createRecipeLink, uid, ask, { ageCompliant: false })).startsWith("permission-denied"));
  check("a guest account without an age", (await call(createRecipeLink, uid, ask, {
    ageCompliant: undefined, firebase: { sign_in_provider: "anonymous" },
  })).startsWith("permission-denied"));
  const fresh = await owner();
  await db.doc(`users/${fresh}`).set({ createdAt: Timestamp.now() });
  const early = await call(createRecipeLink, fresh, ask);
  check("an account in its first hour", !early.startsWith("https"), early);

  const url = await call(createRecipeLink, uid, ask);
  check("the answer is a full address", /^https:\/\/butlery\.se\/r\/[A-Za-z0-9]{22}$/.test(url), url);
  check("a teenager may", (await call(createRecipeLink, await owner(), ask, { minor: true })).startsWith("https"));

  await config.set({ recipeLinksEnabled: false });
  check("closing works while the switch is off and the age is missing",
    (await call(closeRecipeLink, uid, ask, { ageCompliant: undefined })) === "closed:true");
  check("closing needs a sign-in", (await call(closeRecipeLink, null, ask)).startsWith("unauthenticated"));
  const stranger = await owner();
  const mine = await open(uid);
  check("a stranger closes nothing of mine",
    (await call(closeRecipeLink, stranger, ask)) === "closed:false" && linkWorks(await linkOf(mine)));
}

async function trash(): Promise<void> {
  console.log("\nThe trash");
  const calls: string[] = [];
  await handleTrashItemDeleted(
    {
      bucket: { file: () => ({ delete: async () => undefined }) },
      db,
      endLink: async (o: string, r: string) => void calls.push(`${o}/${r}`),
    } as never,
    "nobody", "r9",
    { itemType: "recipe", sourceId: "r9", payload: recipe("nobody") } as never,
  );
  check("a recipe that leaves the trash ends its link", calls.join() === "nobody/r9", calls);
}

async function main(): Promise<void> {
  await opening();
  await refusals();
  await stops();
  await triggers();
  await recipeEnds();
  await erasure();
  await callables();
  await trash();
  console.log(`\n${run - failed}/${run} passed`);
  if (failed > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
