/**
 * "Dela en kopia" against the Firestore emulator: who gets a copy, what the
 * sender learns, and that the copy follows a block and an erasure.
 *
 * Prerequisite: Firestore emulator running locally
 * (`bash .claude/hooks/ensure-firestore-emulator.sh`).
 * Run: npx ts-node src/__tests__/share-recipe-copies.integration.test.ts
 */
const PROJECT_ID = "butlery-share-recipe-copies-integration";
process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
process.env.GCLOUD_PROJECT = PROJECT_ID;

import { FieldValue, Timestamp, getFirestore } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";
if (getApps().length === 0) initializeApp({ projectId: PROJECT_ID });

import { InboxRow, MAX_ROWS_PER_PAIR_PER_DAY } from "../notifications/recipient-inbox";
import { handleBlockEvent } from "../social/hold-shares-on-block";
import { shareRecipeCopiesWithDeps } from "../social/share-recipe-copies";
import { SendInput } from "../social/recipe-recipients";
import { removeFromSharedContent } from "../account/cascade/shared-content";
import { scrubBlockHeldShares } from "../account/cascade/blocks";
import { probeOwnerKeyedDocs } from "../account/cascade/residual-probe-owner-keyed";
import { cleanupRecipeReferences, ReferenceCleanupDb } from "../cleanup/recipe-reference-cleanup";

const db = getFirestore();
const RUN = Date.now().toString(36);
let passed = 0;
let failed = 0;

function check(name: string, ok: boolean, detail?: unknown): void {
  if (ok) {
    passed++;
    console.log(`  PASS  ${name}`);
  } else {
    failed++;
    console.log(`  FAIL  ${name}`);
    if (detail !== undefined) console.log(`        ${JSON.stringify(detail)}`);
  }
}

async function refused(name: string, fn: () => Promise<unknown>, code: string): Promise<void> {
  try {
    await fn();
    check(name, false, "resolved");
  } catch (err) {
    check(name, (err as { code?: string }).code === code, String(err));
  }
}

type Data = Record<string, unknown>;

const CORE: Data = {
  title: "Lasagne",
  description: "Mormors",
  ingredients: ["500 g köttfärs"],
  instructions: ["Stek."],
  imageUrls: ["photo-a"],
  timeMinutes: 60,
  portions: 4,
  rating: 5,
  heirloom: { note: "mormor" },
  personalTags: [{ tagId: "t", name: "Ägarens", sources: [] }],
};

async function person(name: string, isMinor = false): Promise<string> {
  const uid = `${name}${RUN}`;
  await db.doc(`users/${uid}`).set({ isMinor });
  return uid;
}
async function befriend(a: string, b: string): Promise<void> {
  const at = FieldValue.serverTimestamp();
  await db.doc(`users/${a}/friends/${b}`).set({ addedAt: at });
  await db.doc(`users/${b}/friends/${a}`).set({ addedAt: at });
}

async function scene(tag: string): Promise<{ owner: string; friend: string; recipe: string }> {
  const [owner, friend] = [await person(`owner${tag}`), await person(`friend${tag}`)];
  const recipe = `r${tag}${RUN}`;
  await Promise.all([
    db.doc(`public_profiles/${owner}`).set({ displayName: "Anna" }),
    db.doc(`users/${owner}/recipes/${recipe}`).set({ core: { id: recipe, ...CORE }, type: 0, rev: 3 }),
    befriend(owner, friend),
  ]);
  return { owner, friend, recipe };
}

const share = (
  s: { owner: string; recipe: string }, input: Partial<SendInput>, pushes: InboxRow[] = [],
) => shareRecipeCopiesWithDeps(
  db, s.owner,
  { recipeId: s.recipe, userIds: [], groups: [], message: null, ...input },
  async (row) => void pushes.push(row),
);

async function copiesTo(uid: string): Promise<{ id: string; data: Data }[]> {
  const rows = await db.collection("shared_content").where("sharedToUserIds", "array-contains", uid).get();
  return rows.docs.map((d) => ({ id: d.id, data: d.data() }));
}
async function noticesTo(uid: string): Promise<Data[]> {
  const rows = await db.collection("notification_history").where("userId", "==", uid).get();
  return rows.docs.map((d) => d.data());
}

async function sending(): Promise<void> {
  const s = await scene("send");
  const pushes: InboxRow[] = [];
  const res = await share(s, { userIds: [s.friend, s.owner, "nobody"], message: "Prova!" }, pushes);
  check("the answer is a number, with no name and no reason",
    JSON.stringify(res) === JSON.stringify({ people: 1, groups: [] }), res);
  const [copy, ...more] = await copiesTo(s.friend);
  const core = copy?.data.recipeCopy as Data;
  check("the friend has one copy, whole and frozen",
    more.length === 0 && core.title === "Lasagne" && core.createdBy === s.owner &&
      JSON.stringify(core.ingredients) === JSON.stringify(["500 g köttfärs"]) &&
      copy.data.shareMessage === "Prova!" && copy.data.originalRecipeId === s.recipe, copy);
  check("without what is the owner's own",
    !["rating", "heirloom", "personalTags"].some((k) => k in core), core);
  check("it names the sender where the sender cannot look it up",
    copy.data.copySenderId === s.owner && !("sharedByUserId" in copy.data) &&
      JSON.stringify(copy.data.sharedToUserIds) === JSON.stringify([s.friend]), copy.data);
  check("the friend's member row makes it show in their list",
    (await db.doc(`shared_content/${copy.id}/members/${s.friend}`).get()).get("userId") === s.friend);
  const told = await noticesTo(s.friend);
  check("they are told once, in fixed words, and the notice opens the copy",
    pushes.length === 1 && told.length === 1 && told[0].category === "recipes" &&
      JSON.stringify(told[0].data) === JSON.stringify({
        title: "Anna har delat ett recept med dig", body: "Lasagne", route: "/recipe",
        targetId: copy.id, notificationType: "recipe_shared",
      }), told);
  check("the owner's recipe is as it was", !((await db.doc(`users/${s.owner}/recipes/${s.recipe}`).get())
    .data() as Data).socialData);

  const [again, twice] = await Promise.all([
    share(s, { userIds: [s.friend], message: "Prova!" }, pushes),
    share(s, { userIds: [s.friend], message: "Prova!" }, pushes),
  ]);
  check("a repeat answers the same and tells nobody again",
    again.people === 1 && twice.people === 1 && pushes.length === 1 &&
      (await copiesTo(s.friend)).length === 1 && (await noticesTo(s.friend)).length === 1);

  await db.doc(`users/${s.owner}/recipes/${s.recipe}`).update({ "core.updatedAt": Timestamp.now() });
  await share(s, { userIds: [s.friend], message: "Prova!" }, pushes);
  check("a cook mark on the recipe is not a new version", (await copiesTo(s.friend)).length === 1);
  await db.doc(`users/${s.owner}/recipes/${s.recipe}`).update({ "core.title": "Lasagne 2" });
  const [old] = await copiesTo(s.friend);
  check("a later change does not reach the copy", (old.data.recipeCopy as Data).title === "Lasagne");
  await share(s, { userIds: [s.friend] }, pushes);
  check("a changed recipe, sent again, is a new copy with its own notice",
    (await copiesTo(s.friend)).length === 2 && pushes.length === 2);

  await refused("someone else's recipe cannot be sent",
    () => share({ owner: s.friend, recipe: s.recipe }, { userIds: [s.owner] }), "permission-denied");
}

async function groups(): Promise<void> {
  const s = await scene("group");
  const [adult, teen, friendTeen, listedOnly, blocker] = [
    await person("adult"), await person("teen", true), await person("friendteen", true),
    await person("listed"), await person("blocker"),
  ];
  await befriend(s.owner, friendTeen);
  await db.doc(`blocks/${blocker}_${s.owner}`).set({ blockerId: blocker, blockedId: s.owner });
  const groupId = `g${RUN}`;
  await db.doc(`users/${s.owner}/friend_categories/${groupId}`).set({
    ownerId: s.owner, name: "Familjen",
    friendUserIds: [s.owner, s.friend, adult, teen, friendTeen, listedOnly, blocker],
  });
  await Promise.all([s.friend, adult, teen, friendTeen, blocker].map((uid) =>
    db.collection("social_requests").add({
      type: "groupInvitation", groupId, fromUserId: s.owner, toUserId: uid, status: "accepted",
      respondedAt: Timestamp.now(),
    })));
  const pushes: InboxRow[] = [];
  const res = await share(
    s, { userIds: [s.friend], groups: [{ ownerId: s.owner, groupId }], message: "Hej" }, pushes);
  check("a group answers with a number, and nobody is counted twice",
    JSON.stringify(res) === JSON.stringify({ people: 1, groups: [{ groupId, reached: 2 }] }), res);
  check("one person picked by name and through a group is told once",
    pushes.filter((p) => p.userId === s.friend).length === 1 && (await copiesTo(s.friend)).length === 1);
  const [stranger] = await copiesTo(adult);
  check("someone who is not a friend gets the copy without the message",
    stranger?.data.shareMessage === null &&
      JSON.stringify(stranger.data.groupIds) === JSON.stringify([groupId]), stranger?.data);
  check("a teen friend is reached, with the message",
    (await copiesTo(friendTeen))[0]?.data.shareMessage === "Hej");
  check("a teen who is not a friend, a blocker and someone who never joined get nothing",
    (await Promise.all([teen, blocker, listedOnly].map(copiesTo))).every((c) => c.length === 0) &&
      (await Promise.all([teen, blocker, listedOnly].map(noticesTo))).every((n) => n.length === 0));

  await db.doc(`users/${s.owner}`).update({ isMinor: true });
  await db.doc(`users/${s.owner}/recipes/${s.recipe}`).update({ "core.title": "Ny" });
  const fromTeen = await share(s, { groups: [{ ownerId: s.owner, groupId }] });
  check("a teen's group copy reaches friends only", fromTeen.groups[0].reached === 2, fromTeen);
  await refused("a group one is not in is refused",
    () => share(s, { groups: [{ ownerId: adult, groupId }] }), "permission-denied");
}

async function limits(): Promise<void> {
  const s = await scene("cap");
  for (let i = 0; i < MAX_ROWS_PER_PAIR_PER_DAY; i++) {
    await db.collection("notification_history").add({
      userId: s.friend, senderId: s.owner, sentAt: Timestamp.now(),
    });
  }
  const pushes: InboxRow[] = [];
  await share(s, { userIds: [s.friend] }, pushes);
  check("past the day's notices the copy still arrives, silently",
    pushes.length === 0 && (await copiesTo(s.friend)).length === 1);

  await db.doc(`erasures_in_progress/${s.owner}`).set({ startedAtMs: Date.now() });
  await db.doc(`users/${s.owner}/recipes/${s.recipe}`).update({ "core.title": "Ny" });
  const erasing = await share(s, { userIds: [s.friend] });
  check("nothing is written while an account is being erased",
    erasing.people === 0 && (await copiesTo(s.friend)).length === 1);

  const gone = await scene("deletedmidcall");
  const transaction = db.runTransaction.bind(db);
  db.runTransaction = (async (...args: Parameters<typeof transaction>) => {
    await db.doc(`users/${gone.owner}/recipes/${gone.recipe}`).delete();
    return transaction(...args);
  }) as typeof db.runTransaction;
  const late = await share(gone, { userIds: [gone.friend] });
  db.runTransaction = transaction;
  check("a recipe deleted while the call runs is not copied",
    late.people === 0 && (await copiesTo(gone.friend)).length === 0 &&
      (await noticesTo(gone.friend)).length === 0);

  for (const config of [null, { recipeInvitationsEnabled: false }, { recipeInvitationsEnabled: "true" }]) {
    if (config === null) await db.doc("system/config").delete();
    else await db.doc("system/config").set(config);
    await refused(`switch ${JSON.stringify(config)}: nothing is sent`,
      () => share(s, { userIds: [s.friend] }), "failed-precondition");
  }
  await db.doc("system/config").set(SWITCHED_ON);
}

async function blocking(): Promise<void> {
  const s = await scene("block");
  await share(s, { userIds: [s.friend] });
  const block = { blockerId: s.friend, blockedId: s.owner };
  await db.doc(`blocks/${s.friend}_${s.owner}`).set(block);
  const noInvitations = async () => 0;
  await handleBlockEvent(db, undefined, block, async () => true, noInvitations);
  check("a block hides the copy", (await copiesTo(s.friend)).length === 0);
  await db.doc(`blocks/${s.friend}_${s.owner}`).delete();
  await handleBlockEvent(db, block, undefined, async () => true, noInvitations);
  const [back] = await copiesTo(s.friend);
  check("an unblock brings it back, with its member row",
    back !== undefined && (await db.doc(`shared_content/${back.id}/members/${s.friend}`).get()).exists);

  await db.doc(`blocks/${s.friend}_${s.owner}`).set(block);
  await handleBlockEvent(db, undefined, block, async () => true, noInvitations);
  await scrubBlockHeldShares(db, s.friend);
  check("the recipient's erasure takes a held copy whole",
    (await db.collection("shared_content").where("copySenderId", "==", s.owner).get()).empty);
}

async function erasing(): Promise<void> {
  const sender = await scene("erasesender");
  await share(sender, { userIds: [sender.friend] });
  check("the probe sees a copy the sender left",
    (await probeOwnerKeyedDocs(db, sender.owner, false)) >= 1);
  check("the sender's erasure is complete", await removeFromSharedContent(db, sender.owner));
  check("it takes the copies nobody saved, and the probe agrees",
    (await copiesTo(sender.friend)).length === 0 &&
      (await probeOwnerKeyedDocs(db, sender.owner, false)) === 0);

  const recipient = await scene("eraserecipient");
  await share(recipient, { userIds: [recipient.friend] });
  check("the recipient's erasure is complete", await removeFromSharedContent(db, recipient.friend));
  check("it takes the copy made for them",
    (await db.collection("shared_content").where("copySenderId", "==", recipient.owner).get()).empty);

  const deleted = await scene("deleted");
  await share(deleted, { userIds: [deleted.friend] });
  const clean = (owner: string) => cleanupRecipeReferences(
    db as unknown as ReferenceCleanupDb, owner, deleted.recipe, Date.now());
  await db.doc(`users/${deleted.owner}/recipes/${deleted.recipe}`).delete();
  await clean("somebody-else");
  check("deleting a recipe with a borrowed id leaves the copy", (await copiesTo(deleted.friend)).length === 1);
  await clean(deleted.owner);
  check("deleting the recipe takes the copies nobody saved", (await copiesTo(deleted.friend)).length === 0);
}

const SWITCHED_ON = { recipeInvitationsEnabled: true };

async function main(): Promise<void> {
  await db.doc("system/config").set(SWITCHED_ON);
  for (const part of [sending, groups, limits, blocking, erasing]) {
    console.log(`\n${part.name}`);
    await part();
  }
  console.log(`\n${passed} passed, ${failed} failed`);
  process.exit(failed === 0 ? 0 : 1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
