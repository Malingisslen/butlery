/**
 * Rules test for recipe invitations: the invited person's reading copy, the
 * owner's list of who holds one, the invitation row, and suggesting a change.
 *
 * Prerequisite: Firestore emulator (127.0.0.1:8080).
 * Run: npx ts-node src/__tests__/recipe-invitations-rules.test.ts
 */
import * as assert from "assert";
import * as fs from "fs";
import * as path from "path";
import {
  initializeTestEnvironment,
  RulesTestEnvironment,
  assertFails,
  assertSucceeds,
} from "@firebase/rules-unit-testing";
import { increment, serverTimestamp } from "firebase/firestore";
import { emptyMine } from "../recipes/invited-recipe-copy";
import { invitationId } from "../recipes/recipe-invitation-store";

const PROJECT_ID = "butlery-recipe-invitations-rules-test";
const RULES_PATH = path.resolve(__dirname, "../../../firestore.rules");
const OWNER = "owner-uid";
const GUEST = "invited-uid";
const STRANGER = "stranger-uid";
const DAY_MS = 86400000;
const RECIPE = `users/${OWNER}/recipes/r1`;
const COPY = `users/${GUEST}/invited_recipes/${OWNER}_r1`;
const MEMBERS = `recipe_invite_members/${OWNER}_r1`;
const MINE = {
  isFavorite: false, personalTagIds: [], personalTags: [], cookCount: 0, lastCookedAt: null,
};

let env: RulesTestEnvironment;
const as = (uid: string) =>
  env.authenticatedContext(uid, { email_verified: true }).firestore();

async function put(docs: Record<string, Record<string, unknown>>): Promise<void> {
  await env.withSecurityRulesDisabled(async (ctx) => {
    for (const [at, data] of Object.entries(docs)) await ctx.firestore().doc(at).set(data);
  });
}
async function seed(more: Record<string, Record<string, unknown>> = {}): Promise<void> {
  await env.clearFirestore();
  await put({
    [`users/${OWNER}`]: { birthYear: 1980 },
    [`users/${GUEST}`]: { birthYear: 1980 },
    [RECIPE]: { core: { id: "r1", title: "Lasagne" }, type: 0, socialData: null },
    [COPY]: { ownerId: OWNER, recipeId: "r1", state: "active", core: { title: "Lasagne" }, mine: MINE },
    [MEMBERS]: { ownerId: OWNER, recipeId: "r1", memberIds: [GUEST], seats: {} },
    ...more,
  });
}
const request = (extra: Record<string, unknown> = {}) => ({
  type: "recipeInvitation", recipeOwnerId: OWNER, recipeId: "r1", toUserId: GUEST,
  status: "pending", sentAt: new Date(), ...extra,
});

function expectSame(actual: unknown, expected: unknown): void {
  assert.deepStrictEqual(actual, expected);
}

type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
const test = (name: string, fn: TestFn) => void tests.push({ name, fn });

test("the holder alone reads the copy; the owner and a stranger do not", async () => {
  await seed();
  await assertSucceeds(as(GUEST).doc(COPY).get());
  await assertFails(as(OWNER).doc(COPY).get());
  await assertFails(as(STRANGER).doc(COPY).get());
  await assertFails(env.unauthenticatedContext().firestore().doc(COPY).get());
});
test("the invited person cannot read the owner's recipe itself", async () => {
  await seed();
  await assertFails(as(GUEST).doc(RECIPE).get());
  await assertSucceeds(as(OWNER).doc(RECIPE).get());
});
test("the holder writes what they add for themselves", async () => {
  await seed();
  await assertSucceeds(as(GUEST).doc(COPY).update({ "mine.isFavorite": true }));
  await assertSucceeds(as(GUEST).doc(COPY).update({
    mine: {
      isFavorite: true, personalTagIds: ["t"], cookCount: 1, lastCookedAt: serverTimestamp(),
      personalTags: [{ tagId: "t", name: "Min", sources: [] }],
    },
  }));
});
test("and nothing else on the copy", async () => {
  await seed();
  for (const change of [
    { "core.title": "x" }, { ownerId: GUEST }, { state: "trashed" }, { extra: 1 },
    { "mine.isFavorite": true, "core.title": "x" },
  ]) await assertFails(as(GUEST).doc(COPY).update(change));
  await assertFails(as(OWNER).doc(COPY).update({ "mine.isFavorite": true }));
});
test("their part keeps its keys, types and size", async () => {
  await seed();
  for (const bad of [
    { ...MINE, note: "x" }, { ...MINE, isFavorite: "yes" }, { ...MINE, cookCount: -1 },
    { ...MINE, cookCount: "1" }, { ...MINE, cookCount: 1.5 }, { ...MINE, cookCount: 100001 },
    { ...MINE, personalTagIds: Array.from({ length: 101 }, () => "t") },
    { ...MINE, personalTagIds: "t" }, { ...MINE, lastCookedAt: "igår" },
    { ...MINE, personalTags: Array.from({ length: 101 }, () => "t") }, { isFavorite: true }, null,
  ]) await assertFails(as(GUEST).doc(COPY).update({ mine: bad }));
});
// The app's own updates, `InvitedMineWrite` in
// lib/repositories/firebase/invited_mine_write.dart. They name single fields,
// so the five keys the rule wants come from the copy as the server made it.
const cooked = () => ({ "mine.cookCount": increment(1), "mine.lastCookedAt": new Date() });
const uncooked = { "mine.cookCount": increment(-1), "mine.lastCookedAt": null };
const freshCopy = { ownerId: OWNER, recipeId: "r1", state: "active", core: {}, mine: emptyMine() };
const mineNow = async (): Promise<Record<string, unknown> | undefined> => {
  let data: Record<string, unknown> | undefined;
  await env.withSecurityRulesDisabled(async (ctx) => {
    data = (await ctx.firestore().doc(COPY).get()).data()?.mine;
  });
  return data;
};
test("each update the app makes is let in on a copy as the server made it", async () => {
  for (const update of [
    { "mine.isFavorite": true },
    { "mine.personalTagIds": ["t"], "mine.personalTags": [{ tagId: "t", name: "Min", sources: ["manual"] }] },
    cooked(), { "mine.cookCount": increment(1) },
  ]) {
    await seed({ [COPY]: freshCopy });
    await assertSucceeds(as(GUEST).doc(COPY).update(update));
  }
  await assertSucceeds(as(GUEST).doc(COPY).update(uncooked));
  expectSame(await mineNow(), emptyMine());
});
test("an undo too many is refused, and a copy missing one of the keys takes no update", async () => {
  await seed({ [COPY]: freshCopy });
  await assertFails(as(GUEST).doc(COPY).update(uncooked));
  const { lastCookedAt: _gone, ...four } = emptyMine();
  await seed({ [COPY]: { ...freshCopy, mine: four } });
  await assertFails(as(GUEST).doc(COPY).update({ "mine.isFavorite": true }));
});
test("two phones offline keep each other's changes", async () => {
  await seed({ [COPY]: freshCopy });
  const phone = as(GUEST);
  const tablet = as(GUEST);
  for (const db of [phone, tablet]) await db.doc(COPY).get();
  await Promise.all([phone.disableNetwork(), tablet.disableNetwork()]);
  const queued = [
    phone.doc(COPY).update(cooked()),
    phone.doc(COPY).update({ "mine.isFavorite": true }),
    tablet.doc(COPY).update(cooked()),
  ];
  const seen = (await phone.doc(COPY).get({ source: "cache" })).data();
  expectSame([seen?.mine.cookCount, seen?.mine.isFavorite], [1, true]);
  await phone.enableNetwork();
  await tablet.enableNetwork();
  await assertSucceeds(Promise.all(queued));
  const mine = await mineNow();
  expectSame([mine?.cookCount, mine?.isFavorite], [2, true]);
});
test("a count queued offline on a copy that is then gone is refused and brings nothing back", async () => {
  await seed({ [COPY]: freshCopy });
  const phone = as(GUEST);
  await phone.doc(COPY).get();
  await phone.disableNetwork();
  const queued = phone.doc(COPY).update(cooked());
  // Awaited below; this keeps the refusal from counting as unhandled.
  queued.catch(() => undefined);
  await env.withSecurityRulesDisabled((ctx) => ctx.firestore().doc(COPY).delete());
  await phone.enableNetwork();
  const code = await queued.then(() => "written", (e: { code?: string }) => e.code);
  // The two codes the repository reads as "no longer there".
  if (code !== "permission-denied" && code !== "not-found") throw new Error(`got ${code}`);
  expectSame(await mineNow(), undefined);
});
test("the list of active copies is the holder's to ask for", async () => {
  await seed({ [`users/${GUEST}/invited_recipes/${OWNER}_r2`]: { ...freshCopy, state: "trashed" } });
  const active = (uid: string) => as(uid).collection(`users/${GUEST}/invited_recipes`)
    .where("state", "==", "active").limit(100).get();
  const mine = await assertSucceeds(active(GUEST));
  expectSame(mine.docs.map((d: { id: string }) => d.id), [`${OWNER}_r1`]);
  await assertFails(active(OWNER));
});
test("nobody makes or removes a copy from a client", async () => {
  await seed();
  await assertFails(as(GUEST).doc(COPY).delete());
  await assertFails(as(GUEST).doc(`users/${GUEST}/invited_recipes/${STRANGER}_r9`).set({
    ownerId: STRANGER, state: "active", core: {}, mine: MINE,
  }));
});
test("only the owner sees who holds a copy", async () => {
  await seed();
  await assertSucceeds(as(OWNER).doc(MEMBERS).get());
  await assertSucceeds(as(OWNER).doc(`recipe_invite_members/${OWNER}_none`).get());
  await assertFails(as(GUEST).doc(MEMBERS).get());
  await assertFails(as(GUEST).collection("recipe_invite_members")
    .where("memberIds", "array-contains", GUEST).get());
  await assertFails(as(OWNER).doc(MEMBERS).update({ memberIds: [] }));
  await assertFails(as(OWNER).doc(MEMBERS).delete());
  await assertFails(as(OWNER).doc(`recipe_invite_members/${OWNER}_r2`).set({ ownerId: OWNER }));
});
test("a person whose uid begins another's is told nothing by the id", async () => {
  await seed({ "recipe_invite_members/ab_c_r1": { ownerId: "ab_c", memberIds: [] } });
  await assertFails(as("ab").doc("recipe_invite_members/ab_c_r1").get());
});
/** A create that passes every other check: age claim and rate-limit stamp included. */
async function sendAs(uid: string, id: string, data: Record<string, unknown>): Promise<void> {
  const db = env.authenticatedContext(uid, { email_verified: true, ageCompliant: true }).firestore();
  const batch = db.batch();
  batch.set(db.doc(`social_requests/${id}`), data);
  batch.set(db.doc(`users/${uid}/rate_limits/social_requests`), {
    lastWrite: serverTimestamp(), lastDocId: id, expireAt: new Date(Date.now() + DAY_MS),
  });
  await batch.commit();
}
test("no client writes an invitation", async () => {
  await seed();
  await assertFails(sendAs(OWNER, "x", request({ fromUserId: OWNER })));
  await assertSucceeds(sendAs(OWNER, "x", request({ fromUserId: OWNER, type: "friend" })));
});
test("trying an invitation's id says nothing about whether it exists", async () => {
  const id = invitationId(OWNER, "r1", GUEST);
  const friend = request({ fromUserId: OWNER, toUserId: STRANGER, type: "friend" });
  for (const row of [{ [`social_requests/${id}`]: request() }, {}]) {
    await seed({ [`users/${STRANGER}`]: { birthYear: 1980 }, ...row });
    await assertFails(sendAs(OWNER, id, friend));
    await assertFails(as(OWNER).doc(`social_requests/${id}`).get());
    await assertFails(as(OWNER).doc(`social_requests/${id}`).delete());
  }
  await assertSucceeds(sendAs(OWNER, "ordinary", friend));
});
test("a group's invitation is read by the invited person, not its sender", async () => {
  await seed({ "social_requests/g": request(), "social_requests/f": request({ fromUserId: OWNER }) });
  await assertSucceeds(as(GUEST).doc("social_requests/g").get());
  await assertFails(as(OWNER).doc("social_requests/g").get());
  await assertFails(as(OWNER).collection("social_requests").where("recipeOwnerId", "==", OWNER).get());
  await assertSucceeds(as(OWNER).doc("social_requests/f").get());
});
test("list invitations allow only one server-timed decline by the recipient", async () => {
  const key = "social_requests/list";
  await seed({ [key]: request({ type: "listInvitation", listId: "l1", fromUserId: OWNER }) });
  const row = as(GUEST).doc(key);
  const decline = { status: "rejected", respondedAt: serverTimestamp() };
  await assertFails(as(STRANGER).doc(key).update(decline));
  await assertFails(row.update({ ...decline, status: "accepted" }));
  await assertFails(row.update({ ...decline, status: "expired" }));
  await assertFails(row.update({ ...decline, respondedAt: new Date(0) }));
  await assertFails(row.update({ ...decline, expiredAt: serverTimestamp() }));
  await assertSucceeds(row.update(decline));
  await assertFails(row.update(decline));
});
test("the invited person says no, in the server's time, once", async () => {
  await seed({ "social_requests/g": request() });
  const row = as(GUEST).doc("social_requests/g");
  await assertFails(row.update({ status: "accepted", respondedAt: serverTimestamp() }));
  await assertFails(row.update({ status: "expired", respondedAt: serverTimestamp() }));
  await assertFails(row.update({ status: "rejected", respondedAt: new Date(0) }));
  await assertFails(row.update({ status: "rejected" }));
  for (const extra of [{ expiredAt: serverTimestamp() }, { type: "friend" }, { fromUserId: OWNER }]) {
    await assertFails(row.update({ status: "rejected", respondedAt: serverTimestamp(), ...extra }));
  }
  await assertSucceeds(row.update({ status: "rejected", respondedAt: serverTimestamp() }));
  await assertFails(row.update({ status: "rejected", respondedAt: serverTimestamp() }));
});
test("the sender takes back a waiting one, never a no", async () => {
  await seed({
    "social_requests/w": request({ fromUserId: OWNER }),
    "social_requests/n": request({ fromUserId: OWNER, status: "rejected" }),
  });
  await assertSucceeds(as(OWNER).doc("social_requests/w").delete());
  await assertFails(as(OWNER).doc("social_requests/n").delete());
});

const suggestion = (uid: string, extra: Record<string, unknown> = {}) => {
  const createdAt = new Date();
  return {
    recipeId: "r1", ownerId: OWNER, suggesterId: uid,
    suggestion: { title: "Lasagne", instructions: ["Stek längre."], tagOverrides: {}, manualNutrition: {} },
    status: "pending", createdAt, expiresAt: new Date(createdAt.getTime() + 7 * DAY_MS), ...extra,
  };
};
test("the invited person suggests a change, and replaces it", async () => {
  await seed();
  const row = as(GUEST).doc("recipe_suggestions/s1");
  await assertSucceeds(row.set(suggestion(GUEST)));
  const replacedAt = new Date();
  await assertSucceeds(row.update({
    suggestion: { title: "Ny" }, replacedAt, expiresAt: new Date(replacedAt.getTime() + 7 * DAY_MS),
  }));
});
test("someone without a copy cannot, nor someone whose copy is hidden", async () => {
  await seed();
  await assertFails(as(STRANGER).doc("recipe_suggestions/s2").set(suggestion(STRANGER)));
  await put({ [COPY]: { ownerId: OWNER, recipeId: "r1", state: "trashed", core: {}, mine: MINE } });
  await assertFails(as(GUEST).doc("recipe_suggestions/s3").set(suggestion(GUEST)));
});
test("nor to a recipe that is gone, or another of the owner's", async () => {
  await seed({ [`users/${OWNER}/recipes/r2`]: { core: { id: "r2" } } });
  await assertFails(as(GUEST).doc("recipe_suggestions/s4").set(suggestion(GUEST, { recipeId: "r2" })));
  await env.withSecurityRulesDisabled((ctx) => ctx.firestore().doc(RECIPE).delete());
  await assertFails(as(GUEST).doc("recipe_suggestions/s5").set(suggestion(GUEST)));
});
test("nor replace one after the copy is taken away", async () => {
  await seed({ "recipe_suggestions/s6": suggestion(GUEST) });
  await env.withSecurityRulesDisabled((ctx) => ctx.firestore().doc(COPY).delete());
  const replacedAt = new Date();
  await assertFails(as(GUEST).doc("recipe_suggestions/s6").update({
    suggestion: { title: "Ny" }, replacedAt, expiresAt: new Date(replacedAt.getTime() + 7 * DAY_MS),
  }));
});

(async () => {
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules: fs.readFileSync(RULES_PATH, "utf8"), host: "127.0.0.1", port: 8080 },
  });
  let failed = 0;
  for (const t of tests) {
    try {
      await t.fn();
      console.log(`✓ ${t.name}`);
    } catch (e) {
      failed++;
      console.error(`✗ ${t.name}\n  ${e}`);
    }
  }
  await env.cleanup();
  process.exit(failed === 0 ? 0 : 1);
})();
