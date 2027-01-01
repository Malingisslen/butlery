/**
 * Recipe invitations against the Firestore emulator: send, accept, follow the
 * owner's recipe, and every way an invitation ends.
 *
 * Prerequisite: Firestore emulator running locally
 * (`bash .claude/hooks/ensure-firestore-emulator.sh`).
 * Run: npx ts-node src/__tests__/recipe-invitations.integration.test.ts
 */
const PROJECT_ID = "butlery-recipe-invitations-integration";
process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
process.env.GCLOUD_PROJECT = PROJECT_ID;

import { FieldValue, Timestamp, getFirestore } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";
if (getApps().length === 0) initializeApp({ projectId: PROJECT_ID });

import { InboxRow } from "../notifications/recipient-inbox";
import { EndSeatDeps, endSeat } from "../recipes/end-invited-seat";
import { endInvitationsBetween } from "../recipes/end-invitations-between";
import { invitationId } from "../recipes/recipe-invitation-store";
import { endSeatsOfDeletedRecipe, syncInvitedCopies, syncInvitedStep } from "../recipes/sync-invited-recipes";
import { handleRecipeWritten } from "../recipes/sync-public-recipe";
import { acceptRecipeInvitationWithDeps } from "../social/accept-recipe-invitation";
import { endRecipeInvitationWithDeps } from "../social/end-recipe-invitation";
import { SendInput, parseSendInput, sendRecipeInvitationsWithDeps } from "../social/send-recipe-invitations";
import { acceptGroupInvitationWithDeps } from "../social/accept-group-invitation";
import { sendGroupInvitationsWithDeps } from "../social/send-group-invitations";
import { spendGroupInvitations } from "../social/spend-group-invitations";
import { ensureCategoryChatWithDeps } from "../groups/ensure-category-chat";
import { handOverGroupWithDeps } from "../groups/hand-over-group";
import { onHouseholdGroupWritten } from "../family/on-household-group-written";
import { cleanupUserSocialData } from "../cleanup/on-user-deleted";
import {
  eraseCopiedFrom,
  eraseOwnedRecipeInvitations,
  eraseRecipeInviteSeats,
  probeRecipeInvitations,
} from "../account/cascade/recipe-invitations";

const db = getFirestore();

// When two transactions meet, the emulator can close one between its reads and
// answer the next read with INVALID_ARGUMENT "Transaction is invalid or
// closed", which the SDK does not retry. Contention is documented as ABORTED,
// which it does. Retried here so that the suite tests the outcome of the race.
const runTransaction = db.runTransaction.bind(db);
const CLOSED_RETRIES = 5;
/** Set by a test that needs a seat to fail: how many transactions refuse from now. */
let refuseTransactions = 0;
db.runTransaction = async <T>(...args: Parameters<typeof db.runTransaction<T>>): Promise<T> => {
  if (refuseTransactions > 0) {
    refuseTransactions--;
    throw Object.assign(new Error("refused by the test"), { code: 14 });
  }
  for (let attempt = 1; ; attempt++) {
    try {
      return await runTransaction(...args);
    } catch (err) {
      const { code, details } = err as { code?: unknown; details?: unknown };
      const closed = code === 3 && details === "Transaction is invalid or closed.";
      if (!closed || attempt > CLOSED_RETRIES) throw err;
    }
  }
};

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
const get = async (path: string): Promise<Data | undefined> => (await db.doc(path).get()).data();

let photoRun = 0;

/** Records what the outside world was asked to do. */
function world(options: { gone?: string[]; photo?: (url: string) => string | null } = {}) {
  const pushes: InboxRow[] = [];
  const removed: string[] = [];
  const made: string[] = [];
  const deps: EndSeatDeps = {
    accountExists: async (uid) => !(options.gone ?? []).includes(uid),
    push: async (row) => void pushes.push(row),
    photos: {
      copy: async (_owner, _user, url) => {
        if (options.photo) {
          const to = options.photo(url);
          return { url: to, path: to };
        }
        const file = `${++photoRun}:${url}`;
        made.push(`path:${file}`);
        return { url: `copied:${file}`, path: `path:${file}` };
      },
      remove: async (paths) => void removed.push(...paths),
    },
  };
  return { deps, pushes, removed, made };
}

async function befriend(a: string, b: string): Promise<void> {
  const at = FieldValue.serverTimestamp();
  await db.doc(`users/${a}/friends/${b}`).set({ addedAt: at });
  await db.doc(`users/${b}/friends/${a}`).set({ addedAt: at });
}
async function unfriend(a: string, b: string): Promise<void> {
  await db.doc(`users/${a}/friends/${b}`).delete();
  await db.doc(`users/${b}/friends/${a}`).delete();
}
async function block(blocker: string, blocked: string): Promise<void> {
  await db.doc(`blocks/${blocker}_${blocked}`).set({ blockerId: blocker, blockedId: blocked });
}

/**
 * A social group as its owner's phone can write it: anyone may stand on the
 * list. [accepted] have answered the owner's invitation to it.
 */
async function socialGroup(
  owner: string, id: string, members: string[], accepted: string[] = [], name = "Familjen",
): Promise<{ ownerId: string; groupId: string }> {
  await Promise.all([
    db.doc(`users/${owner}/friend_categories/${id}`).set({
      ownerId: owner, name, emoji: "", friendUserIds: [owner, ...members],
    }),
    ...accepted.map((uid) => groupInvitation(owner, id, uid)),
  ]);
  return { ownerId: owner, groupId: id };
}
async function groupInvitation(from: string, groupId: string, to: string, extra: Data = {}): Promise<string> {
  const ref = db.collection("social_requests").doc();
  await ref.set({
    type: "groupInvitation", groupId, fromUserId: from, toUserId: to, status: "accepted",
    respondedAt: Timestamp.fromMillis(Date.now() - 60_000), ...extra,
  });
  return ref.path;
}

const RECIPE: Data = {
  core: {
    id: "r1",
    title: "Lasagne",
    titleLower: "lasagne",
    ingredients: ["500 g köttfärs"],
    instructions: ["Stek."],
    imageUrls: ["photo-a"],
    thumbnailUrl: "photo-a",
    rating: 5,
    averageRating: 5,
    ratingCount: 1,
    cookCount: 9,
    isFavorite: true,
    personalTags: [{ tagId: "t", name: "Ägarens", sources: [] }],
    heirloom: { note: "mormor" },
    timeMinutes: 60,
    portions: 4,
    tagOverrides: {
      allergenOverrides: { gluten: "free", "mjölk": "contains" },
      dietaryOverrides: { vegansk: "free" },
      addedTags: ["Krämig", "glutenfri"],
      removedTags: ["Höst"],
      allergenEditedAt: { gluten: "2026-01-01T00:00:00.000Z" },
      lastEditedBy: "owner",
    },
  },
  type: 0,
  socialData: null,
  rev: 3,
};

interface Scene {
  owner: string;
  friend: string;
  recipe: string;
  copy: string;
  members: string;
  request: string;
}

/** An owner with a recipe and a friend, both with accounts. */
async function scene(tag: string): Promise<Scene> {
  const owner = `owner${tag}${RUN}`;
  const friend = `friend${tag}${RUN}`;
  await Promise.all([
    db.doc(`users/${owner}`).set({ isMinor: false }),
    db.doc(`users/${friend}`).set({ isMinor: false }),
    db.doc(`public_profiles/${owner}`).set({ displayName: "Anna" }),
    db.doc(`users/${owner}/recipes/r1`).set(RECIPE),
    befriend(owner, friend),
  ]);
  return {
    owner,
    friend,
    recipe: `users/${owner}/recipes/r1`,
    copy: `users/${friend}/invited_recipes/${owner}_r1`,
    members: `recipe_invite_members/${owner}_r1`,
    request: `social_requests/${invitationId(owner, "r1", friend)}`,
  };
}

const ask = (input: Partial<SendInput>): SendInput => ({
  recipeId: "r1", userIds: [], groups: [], message: null, ...input,
});
const noPush = async () => undefined;
const send = (owner: string, input: Partial<SendInput>) =>
  sendRecipeInvitationsWithDeps(db, owner, ask(input), noPush);
const accept = (friend: string, owner: string) =>
  acceptRecipeInvitationWithDeps(db, friend, invitationId(owner, "r1", friend));

async function seated(tag: string): Promise<Scene> {
  const s = await scene(tag);
  await send(s.owner, { userIds: [s.friend] });
  await accept(s.friend, s.owner);
  return s;
}
async function ownRecipes(uid: string): Promise<Data[]> {
  return (await db.collection(`users/${uid}/recipes`).get()).docs.map((d) => d.data());
}
async function notices(uid: string, type: string): Promise<Data[]> {
  const rows = await db.collection("notification_history").where("userId", "==", uid).get();
  return rows.docs.map((d) => d.data()).filter((d) => (d.data as Data).notificationType === type);
}

async function sending(): Promise<void> {
  const s = await scene("send");
  const pushes: InboxRow[] = [];
  const first = await sendRecipeInvitationsWithDeps(
    db, s.owner, ask({ userIds: [s.friend, s.owner, "nobody"], message: "Prova!" }),
    async (row) => void pushes.push(row),
  );
  check("a friend is invited", first.sent.length === 1 && first.sent[0].userId === s.friend, first);
  check("oneself and a stranger are not", JSON.stringify(first.skipped) === JSON.stringify([
    { userId: s.owner, reason: "self" }, { userId: "nobody", reason: "unavailable" },
  ]), first.skipped);
  const row = await get(s.request);
  check("the invitation shows the recipe and the sender's words",
    row?.recipeTitle === "Lasagne" && row.message === "Prova!" && row.timeMinutes === 60 &&
      row.portions === 4 && row.fromUserId === s.owner && row.fromUserName === "Anna", row);
  check("the invited person is told once, in fixed words",
    pushes.length === 1 && pushes[0].title === "Anna bjuder in dig till ett recept" &&
      pushes[0].body === "Lasagne" &&
      (await notices(s.friend, "recipe_invitation")).length === 1, pushes);
  const again = await send(s.owner, { userIds: [s.friend] });
  check("a second tap makes no second invitation", again.skipped[0]?.reason === "already_invited", again);
  await refused("someone else's recipe cannot be invited to",
    () => sendRecipeInvitationsWithDeps(db, s.friend, ask({ userIds: [s.owner] }), noPush),
    "permission-denied");

  await db.doc(s.request).update({ status: "rejected", respondedAt: Timestamp.now() });
  const afterNo = await send(s.owner, { userIds: [s.friend] });
  check("a no is remembered", afterNo.skipped[0]?.reason === "unavailable", afterNo);
  await db.doc(s.request).update({ respondedAt: Timestamp.fromMillis(Date.now() - 31 * 86400000) });
  check("for 30 days", (await send(s.owner, { userIds: [s.friend] })).sent.length === 1);

  await db.doc(s.request).delete();
  await block(s.friend, s.owner);
  const blocked = await send(s.owner, { userIds: [s.friend] });
  check("a block reads as any other no", blocked.skipped[0]?.reason === "unavailable", blocked);

  const both = await scene("race");
  await Promise.all([send(both.owner, { userIds: [both.friend] }), send(both.owner, { userIds: [both.friend] })]);
  const rows = await db.collection("social_requests").where("toUserId", "==", both.friend).get();
  check("two calls at once leave one invitation", rows.size === 1, rows.size);

  const full = await scene("full");
  await db.doc(full.members).set({
    ownerId: full.owner, recipeId: "r1", seats: {}, groupInvites: {},
    memberIds: Array.from({ length: 50 }, (_, i) => `m${i}`),
  });
  const over = await send(full.owner, { userIds: [full.friend] });
  check("the fifty-first does not fit", over.skipped[0]?.reason === "full", over);
}

async function groups(): Promise<void> {
  const s = await scene("group");
  const [adult, teen, friendTeen, noAccount, blocker] =
    ["adult", "teen", "friendteen", "noaccount", "blocker"].map((n) => `${n}${RUN}`);
  await Promise.all([
    db.doc(`users/${adult}`).set({ isMinor: false }),
    db.doc(`users/${teen}`).set({ isMinor: true }),
    db.doc(`users/${friendTeen}`).set({ isMinor: true }),
    db.doc(`users/${blocker}`).set({ isMinor: false }),
    block(blocker, s.owner),
    befriend(s.owner, friendTeen),
  ]);
  const group = `group${RUN}`;
  const everyone = [s.friend, adult, teen, friendTeen, noAccount, blocker];
  const ref = await socialGroup(s.owner, group, everyone, everyone);
  const other = await socialGroup(adult, `other${RUN}`, [teen]);

  const res = await send(s.owner, { groups: [ref], message: "Hej" });
  check("a group answer is a number, never a name",
    JSON.stringify(res) === JSON.stringify({
      sent: [], skipped: [], groups: [{ groupId: group, sent: 3, full: 0 }],
    }), res);
  const rowOf = (uid: string) => get(`social_requests/${invitationId(s.owner, "r1", uid)}`);
  const strangerRow = await rowOf(adult);
  check("a stranger gets the invitation without the message",
    strangerRow?.message === null && strangerRow.viaGroupName === "Familjen" &&
      strangerRow.viaGroupId === group && strangerRow.viaGroupOwnerId === s.owner, strangerRow);
  check("and its sender cannot find the row by their own uid",
    strangerRow !== undefined && !("fromUserId" in strangerRow) && strangerRow.recipeOwnerId === s.owner);
  check("a friend in the group gets the message", (await rowOf(s.friend))?.message === "Hej");
  check("a teen who is not a friend, a missing account and a blocker are left out",
    !(await rowOf(teen)) && !(await rowOf(noAccount)) && !(await rowOf(blocker)));
  const members = await get(s.members);
  check("the owner's own document holds the number",
    (members?.groupInvites as Record<string, Data>)[group]?.count === 3 &&
      JSON.stringify(members?.memberIds) === "[]", members);
  await refused("a group one is not in is refused",
    () => send(s.owner, { groups: [other] }), "permission-denied");
  await refused("and so is one that does not exist",
    () => send(s.owner, { groups: [{ ownerId: s.owner, groupId: "none" }] }), "permission-denied");

  const byName = await send(s.owner, { userIds: [s.friend] });
  check("picking a waiting group member by name does not say they were waiting",
    byName.sent.length === 1 && (await rowOf(s.friend))?.fromUserId === s.owner, byName);

  await accept(adult, s.owner);
  await accept(friendTeen, s.owner);
  const seats = (await get(s.members))?.seats as Record<string, Data>;
  check("a grown-up's seat rests on the group, a teen's on the friendship",
    seats[adult].viaGroupId === group && seats[friendTeen].viaGroupId === null, seats);
  const w = world();
  await unfriend(s.owner, friendTeen);
  await endInvitationsBetween(db, friendTeen, s.owner, "unfriended", w.deps);
  check("so the teen's ends with it", !(await get(`users/${friendTeen}/invited_recipes/${s.owner}_r1`)));
  await endInvitationsBetween(db, adult, s.owner, "unfriended", w.deps);
  check("and the grown-up's does not", !!(await get(`users/${adult}/invited_recipes/${s.owner}_r1`)));

  await probing();
  await groupNumber();
  await sendingAgain();

  const late = await scene("late");
  const lateGroup = `lategroup${RUN}`;
  const lateRef = await socialGroup(late.owner, lateGroup, [adult, late.friend], [adult]);
  await send(late.owner, { groups: [lateRef] });
  await socialGroup(late.owner, lateGroup, [late.friend]);
  await refused("someone who left the group before saying yes is refused",
    () => accept(adult, late.owner), "failed-precondition");
  await endRecipeInvitationWithDeps(db, late.owner, { recipeId: "r1", groupId: lateGroup }, w.deps);
  check("the owner takes back all that wait in a group",
    !(await get(late.request)) && !(await get(late.members)));
}

/** Nothing the owner does with one name may move the group's number. */
async function probing(): Promise<void> {
  const kinds: [string, (uid: string, owner: string) => Promise<unknown>][] = [
    ["grown-up", (uid) => db.doc(`users/${uid}`).set({ isMinor: false })],
    ["minor", (uid) => db.doc(`users/${uid}`).set({ isMinor: true })],
    ["blocker", async (uid, owner) => {
      await db.doc(`users/${uid}`).set({ isMinor: false });
      await block(uid, owner);
    }],
  ];
  const seen: unknown[] = [];
  for (const [i, [name, make]] of kinds.entries()) {
    const answers: unknown[] = [];
    for (const byName of [false, true]) {
      const s = await scene(`probe${i}${byName}`);
      const target = `target${i}${byName}${RUN}`;
      await make(target, s.owner);
      const groupId = `probegroup${i}${byName}${RUN}`;
      const ref = await socialGroup(s.owner, groupId, [s.friend, target], [target]);
      const res = await send(s.owner, { groups: [ref], userIds: byName ? [target] : [] });
      answers.push(res.groups[0].sent);
      if (byName) seen.push(res.skipped.map((x) => x.reason));
      const before = await get(`social_requests/${invitationId(s.owner, "r1", target)}`);
      await endRecipeInvitationWithDeps(db, s.owner, { recipeId: "r1", userId: target }, world().deps);
      const after = await get(`social_requests/${invitationId(s.owner, "r1", target)}`);
      const again = await send(s.owner, { groups: [ref] });
      check(`taking back one ${name} from a waiting group changes nothing`,
        (before === undefined) === (after === undefined) && again.groups[0].sent === 0, again);
    }
    check(`naming a ${name} beside the group does not move its number`, answers[0] === answers[1], answers);
  }
  check("and the name is refused with one word for all three",
    seen.every((r) => JSON.stringify(r) === '["unavailable"]'), seen);
}

/** Whoever says yes stands by name, and no longer in the group's number. */
async function groupNumber(): Promise<void> {
  const s = await scene("number");
  const [adult, friendTeen, refuser, named] =
    ["adult", "teen", "refuser", "named"].map((n) => `number${n}${RUN}`);
  await Promise.all([
    ...[adult, refuser, named].map((uid) => db.doc(`users/${uid}`).set({ isMinor: false })),
    db.doc(`users/${friendTeen}`).set({ isMinor: true }),
    befriend(s.owner, friendTeen),
    befriend(s.owner, named),
  ]);
  const groupId = `numbergroup${RUN}`;
  const everyone = [s.friend, adult, friendTeen, refuser, named];
  const ref = await socialGroup(s.owner, groupId, everyone, everyone);
  const entry = async () =>
    ((await get(s.members))?.groupInvites as Record<string, Data> | undefined)?.[groupId];
  const number = async () => (await entry())?.count;
  const decline = (uid: string) => db.doc(`social_requests/${invitationId(s.owner, "r1", uid)}`)
    .update({ status: "rejected", respondedAt: Timestamp.now() });

  await send(s.owner, { groups: [ref] });
  const first = await entry();
  check("everyone reached is in the number while they wait", first?.count === 5, first);
  await accept(adult, s.owner);
  const afterYes = await entry();
  check("a yes takes one off and leaves the dates",
    afterYes?.count === 4 && (afterYes.sentAt as Timestamp).isEqual(first?.sentAt as Timestamp) &&
      (afterYes.expiresAt as Timestamp).isEqual(first?.expiresAt as Timestamp), afterYes);
  await accept(adult, s.owner);
  check("a second tap takes off nothing more", (await number()) === 4, await number());
  await accept(friendTeen, s.owner);
  check("a teen's yes moves the number as a grown-up's does", (await number()) === 3, await number());
  await decline(refuser);
  check("a no does not show", (await number()) === 3, await number());
  await send(s.owner, { userIds: [named] });
  await accept(named, s.owner);
  check("a yes to an invitation by name does not say the group reached them",
    (await number()) === 3, await number());

  const late = `numberlate${RUN}`;
  await db.doc(`users/${late}`).set({ isMinor: false });
  await socialGroup(s.owner, groupId, [...everyone, late], [late]);
  const round = await send(s.owner, { groups: [ref] });
  check("a second round adds only the new one",
    round.groups[0].sent === 1 && (await number()) === 4, { round, number: await number() });
  await endRecipeInvitationWithDeps(db, s.owner, { recipeId: "r1", groupId }, world().deps);
  const members = await get(s.members);
  check("taking the group back ends those who wait and leaves those who said yes",
    (await number()) === undefined && !(await rowFor(s.owner, late)) && !(await rowFor(s.owner, s.friend)) &&
      JSON.stringify([...members?.memberIds as string[]].sort()) ===
        JSON.stringify([adult, friendTeen, named].sort()), members);

  const pair = await scene("numberpair");
  const pairId = `numberpair${RUN}`;
  const pairRef = await socialGroup(pair.owner, pairId, [pair.friend, adult], [pair.friend, adult]);
  await send(pair.owner, { groups: [pairRef] });
  await Promise.all([accept(pair.friend, pair.owner), accept(adult, pair.owner)]);
  const all = await get(pair.members);
  check("when everyone has said yes, also at once, the group is gone",
    JSON.stringify(all?.groupInvites) === "{}" && (all?.memberIds as string[]).length === 2, all);
  const { deps } = world();
  await endRecipeInvitationWithDeps(db, pair.owner, { recipeId: "r1", groupId: pairId }, deps);
  check("taking back a group that is gone touches nobody",
    ((await get(pair.members))?.memberIds as string[]).length === 2);
  for (const userId of [pair.friend, adult]) {
    await endRecipeInvitationWithDeps(db, pair.owner, { recipeId: "r1", userId }, deps);
  }
  check("and the owner's document goes with the last seat", !(await get(pair.members)));
}

/** A new round never counts a person the number already holds. */
async function sendingAgain(): Promise<void> {
  const s = await scene("again");
  const [adult, refuser, blocker, joiner, stopper] =
    ["adult", "refuser", "blocker", "joiner", "stopper"].map((n) => `again${n}${RUN}`);
  await Promise.all([adult, refuser, blocker, joiner, stopper].map((uid) =>
    db.doc(`users/${uid}`).set({ isMinor: false })));
  const groupId = `againgroup${RUN}`;
  const first = [s.friend, adult, refuser, blocker, stopper];
  const ref = await socialGroup(s.owner, groupId, first, [adult, refuser, blocker, stopper]);
  const row = (uid: string) => db.doc(`social_requests/${invitationId(s.owner, "r1", uid)}`);
  const invites = async () =>
    ((await get(s.members))?.groupInvites ?? {}) as Record<string, Data>;
  const number = async (id = groupId) => (await invites())[id]?.count;
  const daysAgo = (days: number) => Timestamp.fromMillis(Date.now() - days * 86400000);
  /** As if everything so far had happened [days] ago; the entry was renewed since. */
  const age = async (uids: string[], days: number) => {
    const sentAt = daysAgo(days);
    await Promise.all(uids.map((uid) => row(uid).update({ sentAt, expiresAt: daysAgo(days - 7) })));
    await db.doc(s.members).update({ [`groupInvites.${groupId}.since`]: sentAt });
  };

  await send(s.owner, { groups: [ref] });
  check("the first round counts all five", (await number()) === 5, await number());

  // One of each way: the invited person blocks, and the owner blocks.
  const pairs = [[blocker, s.owner], [s.owner, stopper]];
  for (const [by, whom] of pairs) {
    await block(by, whom);
    await endInvitationsBetween(db, by, whom, "blocked", world().deps);
  }
  const trace = (await row(blocker).get()).data();
  check("a block leaves a trace that names nobody invited and shows no recipe",
    JSON.stringify(Object.keys(trace ?? {}).sort()) === JSON.stringify(
      ["expiresAt", "recipeId", "recipeOwnerId", "sentAt", "status", "type", "viaGroupId"]) &&
      trace?.status === "expired" && !JSON.stringify(trace).includes(blocker), trace);
  await refused("which cannot be accepted", () => accept(blocker, s.owner), "failed-precondition");
  for (const [by, whom] of pairs) await db.doc(`blocks/${by}_${whom}`).delete();
  const unblocked = await send(s.owner, { groups: [ref] });
  check("a round after a block and an unblock looks as if they still waited",
    unblocked.groups[0].sent === 0 && unblocked.groups[0].full === 0 && (await number()) === 5,
    { unblocked, number: await number() });

  await row(refuser).update({ status: "rejected", respondedAt: Timestamp.now() });
  await socialGroup(s.owner, groupId, [...first, joiner], [joiner]);
  await age(first, 8);
  await row(adult).update({ status: "expired" });
  const later = await send(s.owner, { groups: [ref] });
  check("a round after the first ran out invites them again and counts only the new one",
    later.groups[0].sent === 5 && (await number()) === 6, { later, number: await number() });
  check("also the one who was blocked", (await rowFor(s.owner, blocker))?.status === "pending" &&
    (await rowFor(s.owner, blocker))?.toUserId === blocker);
  check("and leaves the no alone", (await rowFor(s.owner, refuser))?.status === "rejected");

  await age([refuser], 40);
  await row(refuser).update({ respondedAt: daysAgo(31) });
  const old = await send(s.owner, { groups: [ref] });
  check("a no from long ago is invited again and not counted again",
    old.groups[0].sent === 1 && (await number()) === 6, { old, number: await number() });

  await accept(blocker, s.owner);
  check("a yes after all that takes one off", (await number()) === 5, await number());
  await endRecipeInvitationWithDeps(db, blocker, { recipeId: "r1", leaveOwner: s.owner }, world().deps);
  await send(s.owner, { groups: [ref] });
  check("someone who said yes, left and is invited again is counted once",
    (await number()) === 6, await number());

  const otherId = `againother${RUN}`;
  const other = await socialGroup(s.owner, otherId, [adult, s.friend], [adult]);
  await age([adult], 8);
  const through = await send(s.owner, { groups: [other] });
  check("through another group they move from the one number to the other",
    through.groups[0].sent === 1 && (await number()) === 5 && (await number(otherId)) === 1, await invites());

  // The entry's own time ran out: the number starts from zero.
  await age([s.friend, blocker, stopper, joiner, refuser], 8);
  await db.doc(s.members).update({ [`groupInvites.${groupId}.expiresAt`]: daysAgo(1) });
  const fresh = await send(s.owner, { groups: [ref] });
  check("a number that ran out starts over",
    fresh.groups[0].sent === 5 && (await number()) === 5, { fresh, number: await number() });

  await block(joiner, s.owner);
  await endInvitationsBetween(db, joiner, s.owner, "blocked", world().deps);
  await db.doc(`blocks/${joiner}_${s.owner}`).delete();
  await endRecipeInvitationWithDeps(db, s.owner, { recipeId: "r1", groupId }, world().deps);
  const anew = await send(s.owner, { groups: [ref] });
  check("nor does a trace hold anyone back once the group was taken back",
    anew.groups[0].sent === 5 && (await number()) === 5, { anew, number: await number() });

  await block(joiner, s.owner);
  await endInvitationsBetween(db, joiner, s.owner, "blocked", world().deps);
  await eraseOwnedRecipeInvitations(db, s.owner, world().deps);
  check("the trace goes with the owner's account", !(await row(joiner).get()).exists);
}

const rowFor = (owner: string, uid: string) => get(`social_requests/${invitationId(owner, "r1", uid)}`);
const copyFor = (owner: string, uid: string) => get(`users/${uid}/invited_recipes/${owner}_r1`);

/** The list is its owner's to write; only an accepted invitation shows a yes. */
async function groupProof(): Promise<void> {
  const host = `host${RUN}`;
  const proofs: [string, boolean, (host: string, group: string, uid: string) => Promise<unknown>][] = [
    ["an accepted invitation from the owner", true, (h, g, u) => groupInvitation(h, g, u)],
    ["being put on the list by the owner", false, async () => undefined],
    ["an unanswered invitation", false, (h, g, u) => groupInvitation(h, g, u, { status: "pending" })],
    ["a spent invitation", false, (h, g, u) => groupInvitation(h, g, u, { status: "expired" })],
    ["an accepted invitation to another group", false, (h, _g, u) => groupInvitation(h, "elsewhere", u)],
    ["an accepted invitation from an earlier owner", false, (_h, g, u) => groupInvitation("earlier", g, u)],
    ["an accepted friend request naming the group", false, (h, g, u) => groupInvitation(h, g, u, { type: "friend" })],
    ["a seat in the group's chat", false, (h, g, u) => db.doc(`chat_groups/${g}`).set({
      memberIds: [h, u], sourceCategoryId: g, sourceCategoryOwnerId: h,
    })],
  ];
  for (const [i, [name, counts, prove]] of proofs.entries()) {
    // Once with the group's owner inviting, once with another member.
    for (const asMember of [false, true]) {
      const s = await scene(`proof${i}${asMember}`);
      const groupOwner = asMember ? `${host}${i}` : s.owner;
      const stranger = `stranger${i}${asMember}${RUN}`;
      await db.doc(`users/${stranger}`).set({ isMinor: false });
      const id = `proof${i}${asMember}${RUN}`;
      const ref = await socialGroup(groupOwner, id, [s.owner, s.friend, stranger]);
      await prove(groupOwner, id, stranger);
      const who = asMember ? "a member's" : "the owner's";
      const res = await send(s.owner, { groups: [ref] });
      check(`${name} ${counts ? "counts" : "does not count"} for ${who} invitation, and a friend needs none`,
        !!(await rowFor(s.owner, stranger)) === counts && !!(await rowFor(s.owner, s.friend)) &&
          res.groups[0].sent === (counts ? 2 : 1) && !JSON.stringify(res).includes(stranger), res);
    }
  }

  // The real chat: everyone on the owner's list is seated, asked or not.
  const chat = await scene("chat");
  const seatedOnly = `seatedonly${RUN}`;
  await db.doc(`users/${seatedOnly}`).set({ isMinor: false });
  const chatRef = await socialGroup(chat.owner, `chat${RUN}`, [chat.friend, seatedOnly]);
  const opened = await ensureCategoryChatWithDeps(db, chat.owner, chat.owner, chatRef.groupId);
  const inChat = (await get(`chat_groups/${opened.groupId}`))?.memberIds as string[];
  await send(chat.owner, { groups: [chatRef] });
  check("a seat the group's chat gave out proves nothing",
    inChat.includes(seatedOnly) && !(await rowFor(chat.owner, seatedOnly)), inChat);

  // The rows the real functions write, and a friendship that ended since.
  const real = await scene("real");
  const joined = `joined${RUN}`;
  await db.doc(`users/${joined}`).set({ isMinor: false });
  await befriend(real.owner, joined);
  const realRef = await socialGroup(real.owner, `real${RUN}`, []);
  const invited = await sendGroupInvitationsWithDeps(db, real.owner, realRef.groupId, [joined], null);
  await acceptGroupInvitationWithDeps(db, joined, invited.sent[0].invitationId);
  await unfriend(real.owner, joined);
  await send(real.owner, { groups: [realRef] });
  check("someone who joined the group through the app is reached", !!(await rowFor(real.owner, joined)));

  // Listed in two groups, with a yes to the second only.
  const two = await scene("two");
  const second = `insecond${RUN}`;
  await db.doc(`users/${second}`).set({ isMinor: false });
  const refs = [
    await socialGroup(two.owner, `two1${RUN}`, [second]),
    await socialGroup(two.owner, `two2${RUN}`, [second], [second]),
  ];
  const res = await send(two.owner, { groups: refs });
  check("someone in two groups comes through the one they said yes to",
    JSON.stringify(res.groups.map((g) => g.sent)) === "[0,1]", res);

  const big = await scene("big");
  const crowd = Array.from({ length: 201 }, (_, i) => `m${i}`);
  await refused("a list longer than the app can make is no group",
    async () => send(big.owner, { groups: [await socialGroup(big.owner, `big${RUN}`, crowd)] }), "permission-denied");

  // Checked again at the yes.
  for (const [i, [name, ok, change]] of ([
    ["nothing changed", true, async () => undefined],
    ["the invitation to the group was spent", false, async (_x, _r, path) => db.doc(path).update({ status: "expired" })],
    ["the person left the group", false, async (x, r) => socialGroup(x.owner, r.groupId, [x.friend])],
    ["the group is gone", false, async (x, r) => db.doc(`users/${x.owner}/friend_categories/${r.groupId}`).delete()],
    ["the owner blocked them", false, async (x, _r, _p, uid) => block(x.owner, uid)],
    ["they became a minor's record", false, async (_x, _r, _p, uid) => db.doc(`users/${uid}`).set({ isMinor: true })],
    ["the owner is a minor", false, async (x) => db.doc(`users/${x.owner}`).set({ isMinor: true })],
  ] as [string, boolean, (x: Scene, r: { ownerId: string; groupId: string }, path: string, uid: string) => Promise<unknown>][]).entries()) {
    const x = await scene(`yes${i}`);
    const uid = `yes${i}${RUN}`;
    await db.doc(`users/${uid}`).set({ isMinor: false });
    const groupRef = await socialGroup(x.owner, `yes${i}${RUN}`, [x.friend, uid]);
    const path = await groupInvitation(x.owner, groupRef.groupId, uid);
    await send(x.owner, { groups: [groupRef] });
    await change(x, groupRef, path, uid);
    if (ok) await accept(uid, x.owner);
    else await refused(`a yes is refused when ${name}`, () => accept(uid, x.owner), "failed-precondition");
    check(`${name}: ${ok ? "a copy" : "no copy"}`, !!(await copyFor(x.owner, uid)) === ok);
  }

  // A friend the owner only put on the list: the seat rests on the friendship.
  const f = await scene("listed");
  await send(f.owner, { groups: [await socialGroup(f.owner, `listed${RUN}`, [f.friend])] });
  await accept(f.friend, f.owner);
  await unfriend(f.owner, f.friend);
  await endInvitationsBetween(db, f.owner, f.friend, "unfriended", world().deps);
  check("a friend who never said yes to the group loses the seat with the friendship", !(await get(f.copy)));
}

/** The group's owner has no invitation to their own group: the sender's own yes speaks for them. */
async function groupOwner(): Promise<void> {
  type Case = { host: string; ref: { ownerId: string; groupId: string }; s: Scene; path: string };
  const cases: [string, boolean, Data, (c: Case) => Promise<unknown>][] = [
    ["the sender accepted the owner's invitation", true, {}, async () => undefined],
    ["the sender's invitation is unanswered", false, { status: "pending" }, async () => undefined],
    ["the sender's yes was spent", false, { status: "expired" }, async () => undefined],
    ["the sender said yes to an earlier owner", false, { fromUserId: "earlier" }, async () => undefined],
    ["the sender said yes to another group", false, { groupId: "elsewhere" }, async () => undefined],
    ["the owner is a minor", false, {}, (c) => db.doc(`users/${c.host}`).set({ isMinor: true })],
    ["the sender is a minor", false, {}, (c) => db.doc(`users/${c.s.owner}`).set({ isMinor: true })],
    ["the owner blocked the sender", false, {}, (c) => block(c.host, c.s.owner)],
    ["the sender blocked the owner", false, {}, (c) => block(c.s.owner, c.host)],
  ];
  for (const [i, [name, ok, extra, change]] of cases.entries()) {
    // Once with the change made before the invitation, once before the answer.
    for (const atYes of [false, true]) {
      const tag = `gowner${i}${atYes}`;
      const s = await scene(tag);
      const host = `host${tag}${RUN}`;
      await db.doc(`users/${host}`).set({ isMinor: false });
      const ref = await socialGroup(host, `${tag}${RUN}`, [s.owner, s.friend]);
      const path = await groupInvitation(host, ref.groupId, s.owner, atYes ? {} : extra);
      const c = { host, ref, s, path };
      if (!atYes) await change(c);
      const res = await send(s.owner, { groups: [ref] });
      const reached = !!(await rowFor(s.owner, host));
      if (!atYes) {
        check(`the group's owner is ${ok ? "" : "not "}reached: ${name}`,
          reached === ok && res.groups[0].sent === (ok ? 2 : 1) && !JSON.stringify(res).includes(host), res);
        continue;
      }
      await db.doc(path).set(extra, { merge: true });
      await change(c);
      if (ok) await accept(host, s.owner);
      else await refused(`the group owner's yes is refused: ${name}`, () => accept(host, s.owner), "failed-precondition");
      check(`${name}: ${ok ? "a copy" : "no copy"} for the group's owner`,
        reached && !!(await copyFor(s.owner, host)) === ok);
      if (ok) {
        const seats = (await get(s.members))?.seats as Record<string, Data>;
        check("and the seat rests on the group", seats[host].viaGroupId === ref.groupId, seats);
      }
    }
  }

  // The sender's yes speaks for the owner alone.
  const s = await scene("gownerother");
  const [host, stranger] = [`hostother${RUN}`, `strangerother${RUN}`];
  await Promise.all([host, stranger].map((uid) => db.doc(`users/${uid}`).set({ isMinor: false })));
  const ref = await socialGroup(host, `gownerother${RUN}`, [s.owner, stranger], [s.owner]);
  await send(s.owner, { groups: [ref] });
  check("it reaches no other member who has not said yes",
    !!(await rowFor(s.owner, host)) && !(await rowFor(s.owner, stranger)));
}

/** A teenager's group invitation reaches the teenager's friends and nobody else. */
async function teenSender(): Promise<void> {
  const s = await scene("teensends");
  const [adult, teenFriend, teen] = ["tadult", "tteenfriend", "tteen"].map((n) => `${n}${RUN}`);
  await Promise.all([
    db.doc(`users/${s.owner}`).set({ isMinor: true }),
    db.doc(`users/${adult}`).set({ isMinor: false }),
    db.doc(`users/${teenFriend}`).set({ isMinor: true }),
    db.doc(`users/${teen}`).set({ isMinor: true }),
    befriend(s.owner, teenFriend),
  ]);
  const all = [s.friend, adult, teenFriend, teen];
  const ref = await socialGroup(s.owner, `teensends${RUN}`, all, all);
  const res = await send(s.owner, { groups: [ref] });
  check("a teenager's group invitation is a number and skips non-friends, grown-ups included",
    JSON.stringify(res) === JSON.stringify({
      sent: [], skipped: [], groups: [{ groupId: ref.groupId, sent: 2, full: 0 }],
    }) && !(await rowFor(s.owner, adult)) && !(await rowFor(s.owner, teen)) &&
      !!(await rowFor(s.owner, teenFriend)), res);
  await accept(s.friend, s.owner);
  await unfriend(s.owner, s.friend);
  await endInvitationsBetween(db, s.owner, s.friend, "unfriended", world().deps);
  check("and a seat it gives does not outlive the friendship", !(await get(s.copy)));

  await db.doc(`users/${s.owner}`).set({ isMinor: false });
  await send(s.owner, { groups: [ref] });
  check("the same group reaches the grown-up when the sender is one, never the teenager",
    !!(await rowFor(s.owner, adult)) && !(await rowFor(s.owner, teen)));
}

/** Leaving spends the yes: put back by the owner alone, nobody has agreed to anything. */
async function spending(): Promise<void> {
  const made = Date.now() - 120_000;
  const start = async (tag: string) => {
    const s = await scene(tag);
    const uid = `left${tag}${RUN}`;
    await db.doc(`users/${uid}`).set({ isMinor: false });
    const ref = await socialGroup(s.owner, `spend${tag}${RUN}`, [s.friend, uid]);
    const path = await groupInvitation(s.owner, ref.groupId, uid);
    const other = await groupInvitation(s.owner, ref.groupId, s.friend);
    const statusOf = async (p: string) => (await get(p))?.status;
    return { s, uid, ref, path, other, statusOf, list: { friendUserIds: [s.owner, s.friend, uid] } };
  };
  const write = (before?: Data, after?: Data, at = Date.now()) =>
    ({ before, after, createdAtMs: made, writtenAtMs: at });

  const a = await start("leave2");
  check("a write nobody left by spends nothing",
    (await spendGroupInvitations(db, a.ref, write(a.list, { ...a.list, name: "Nytt" }))) === 0);
  const without = { friendUserIds: [a.s.owner, a.s.friend] };
  await spendGroupInvitations(db, a.ref, write(a.list, without));
  check("leaving spends that person's yes and nobody else's",
    (await a.statusOf(a.path)) === "expired" && (await a.statusOf(a.other)) === "accepted");
  await send(a.s.owner, { groups: [a.ref] });
  check("put back on the list by the owner, they are not reached", !(await rowFor(a.s.owner, a.uid)));
  const anew = await groupInvitation(a.s.owner, a.ref.groupId, a.uid, { respondedAt: Timestamp.now() });
  await spendGroupInvitations(db, a.ref, write(a.list, without, Date.now() - 30_000));
  check("a late run leaves a yes given since", (await a.statusOf(anew)) === "accepted");
  await send(a.s.owner, { groups: [a.ref] });
  check("and with it they are", !!(await rowFor(a.s.owner, a.uid)));

  const d = await start("deleted");
  await spendGroupInvitations(db, d.ref, write(d.list));
  check("deleting the group spends them all",
    (await d.statusOf(d.path)) === "expired" && (await d.statusOf(d.other)) === "expired");

  const t = await start("trigger");
  await db.doc(`users/${t.s.owner}/friend_categories/${t.ref.groupId}`).update(without);
  const snap = (data?: Data) => ({ data: () => data, createTime: Timestamp.fromMillis(made) });
  const run = (owner: string, groupId: string, before: Data, after?: Data) =>
    (onHouseholdGroupWritten.run as (e: unknown) => Promise<void>)({
      params: { ownerId: owner, groupId }, time: new Date().toISOString(),
      data: { before: snap(before), after: snap(after) },
    });
  await run(t.s.owner, t.ref.groupId, t.list, without);
  check("the trigger does it for a group that is no household", (await t.statusOf(t.path)) === "expired");

  // Two accounts may hold a group of the same id.
  const x = await start("sameid");
  await spendGroupInvitations(
    db, { ownerId: `else${RUN}`, groupId: x.ref.groupId }, write({ friendUserIds: [x.uid] }));
  check("leaving another group of the same id spends nothing here", (await x.statusOf(x.path)) === "accepted");

  // Handed over, left there, handed back.
  const h = await start("handover");
  const deps = { isAgeCompliant: async () => true };
  const { groupId } = h.ref;
  const doc = (owner: string) => `users/${owner}/friend_categories/${groupId}`;
  const over = async (from: string, to: string) => {
    const before = await get(doc(from)) as Data;
    await handOverGroupWithDeps(db, from, { groupId, newOwnerId: to }, deps, { writeSystemMessage: false });
    await run(from, groupId, before);
  };
  await send(h.s.owner, { groups: [h.ref] });
  await over(h.s.owner, h.s.friend);
  check("a handover spends nobody's yes", (await h.statusOf(h.path)) === "accepted");
  await refused("but an invitation waiting through the old owner's group is refused",
    () => accept(h.uid, h.s.owner), "failed-precondition");
  await db.doc(`users/${h.s.friend}/recipes/r1`).set(RECIPE);
  await send(h.s.friend, { groups: [{ ownerId: h.s.friend, groupId }] });
  check("and the new owner reaches no stranger by it", !(await rowFor(h.s.friend, h.uid)));
  await groupInvitation(h.s.friend, groupId, h.uid);
  await send(h.s.friend, { groups: [{ ownerId: h.s.friend, groupId }] });
  check("until they answer an invitation of the new owner's", !!(await rowFor(h.s.friend, h.uid)));

  const there = await get(doc(h.s.friend)) as Data;
  const left = { ...there, friendUserIds: [h.s.friend, `spare${RUN}`] };
  await db.doc(doc(h.s.friend)).set(left);
  await run(h.s.friend, groupId, there, left);
  check("leaving under the new owner spends the yes to the old one too", (await h.statusOf(h.path)) === "expired");

  // The mark of the handover stays, and a later delete is still a delete.
  const last = await groupInvitation(h.s.friend, groupId, h.uid);
  await spendGroupInvitations(db, { ownerId: h.s.friend, groupId }, {
    before: { friendUserIds: [h.uid] }, after: undefined,
    createdAtMs: Date.now() + 1000, writtenAtMs: Date.now() + 2000,
  });
  check("the new owner deleting the group spends them", (await h.statusOf(last)) === "expired");
}

function parsing(): void {
  const ok = { ownerId: "o", groupId: "g" };
  check("a group is an owner and an id, and nothing else is kept",
    JSON.stringify(parseSendInput({ recipeId: "r", groups: [{ ...ok, x: 1 } as typeof ok] }).groups) ===
      JSON.stringify([ok]));
  const bad: [string, unknown][] = [
    ["a bare id", ["g"]], ["null", [null]], ["no owner", [{ groupId: "g" }]], ["a path", [{ ownerId: "a/b", groupId: "g" }]],
    ["the same id twice", [ok, { ownerId: "p", groupId: "g" }]], ["not a list", ok],
    ["eleven", Array.from({ length: 11 }, (_, i) => ({ ownerId: "o", groupId: `g${i}` }))],
  ];
  for (const [name, groups] of [...bad, ["none", []] as [string, unknown]]) {
    let code: unknown = null;
    try {
      parseSendInput({ recipeId: "r", groups } as never);
    } catch (err) {
      code = (err as { code?: string }).code;
    }
    check(`groups as ${name} is refused`, code === "invalid-argument", code);
  }
}

async function accepting(): Promise<void> {
  const s = await scene("accept");
  const before = JSON.stringify(await get(s.recipe));
  await send(s.owner, { userIds: [s.friend] });
  await refused("another person's invitation cannot be taken",
    () => acceptRecipeInvitationWithDeps(db, s.owner, invitationId(s.owner, "r1", s.friend)),
    "failed-precondition");
  await Promise.all([accept(s.friend, s.owner), accept(s.friend, s.owner)]);
  const copy = await get(s.copy);
  const core = copy?.core as Data;
  check("a yes gives the reading copy",
    copy?.state === "active" && copy.ownerId === s.owner && copy.ownerDisplayName === "Anna" &&
      core.title === "Lasagne", copy);
  const secret = ["rating", "averageRating", "ratingCount", "cookCount", "isFavorite", "personalTags", "heirloom"];
  check("without anything that is the owner's own", secret.every((k) => !(k in core)), Object.keys(core));
  const overrides = core.tagOverrides as Data;
  check("with the allergen corrections and the plain tags, no diet judgement or allergen tag",
    JSON.stringify(overrides.allergenOverrides) === JSON.stringify({ gluten: "free", "mjölk": "contains" }) &&
      JSON.stringify(overrides.dietaryOverrides) === "{}" &&
      JSON.stringify(overrides.addedTags) === JSON.stringify(["Krämig"]) &&
      JSON.stringify(overrides.removedTags) === JSON.stringify(["Höst"]), overrides);
  check("a double tap seats once", JSON.stringify((await get(s.members))?.memberIds) === JSON.stringify([s.friend]));
  check("the owner's recipe is untouched", JSON.stringify(await get(s.recipe)) === before);
  check("someone seated is not invited again",
    (await send(s.owner, { userIds: [s.friend] })).skipped[0]?.reason === "already_member");

  const cases: [string, (x: Scene) => Promise<unknown>][] = [
    ["an expired invitation", (x) => db.doc(x.request).update({ expiresAt: Timestamp.fromMillis(1) })],
    ["a recipe that is gone", (x) => db.doc(x.recipe).delete()],
    ["an ended friendship", (x) => unfriend(x.owner, x.friend)],
    ["a block", (x) => block(x.owner, x.friend)],
    ["an owner being erased", (x) =>
      db.doc(`erasures_in_progress/${x.owner}`).set({ startedAtMs: Date.now() })],
    ["a declined invitation", (x) => db.doc(x.request).update({ status: "rejected" })],
    ["a row a client marked accepted", (x) => db.doc(x.request).update({ status: "accepted" })],
  ];
  for (const [i, [name, change]] of cases.entries()) {
    const x = await scene(`no${i}`);
    await send(x.owner, { userIds: [x.friend] });
    await change(x);
    await refused(`${name} is refused with the same word`, () => accept(x.friend, x.owner), "failed-precondition");
    check(`${name} leaves no copy`, !(await get(x.copy)));
  }
}

async function following(): Promise<void> {
  const s = await seated("sync");
  await db.doc(s.copy).update({ "mine.isFavorite": true, "mine.cookCount": 2 });
  await db.doc(s.recipe).update({ "core.title": "Lasagne 2", "core.ingredients": ["nötter"] });
  await syncInvitedCopies(db, s.owner, "r1");
  const copy = await get(s.copy);
  check("the copy follows the recipe and keeps what the person added",
    (copy?.core as Data).title === "Lasagne 2" && (copy?.mine as Data).isFavorite === true &&
      (copy?.mine as Data).cookCount === 2, copy);

  const recipe = await get(s.recipe) as Data;
  await db.doc(`users/${s.owner}/trash/r1`).set({ payload: { core: recipe.core, type: 0 } });
  await db.doc(s.recipe).delete();
  check("a recipe in the trash hides the copy",
    (await syncInvitedCopies(db, s.owner, "r1")) === "trashed" && (await get(s.copy))?.state === "trashed");
  const w = world();
  check("and nobody gets one of their own yet",
    (await endSeatsOfDeletedRecipe(db, s.owner, "r1", null, w.deps)) === 0 && !!(await get(s.copy)));
  await db.doc(s.recipe).set(recipe);
  await syncInvitedCopies(db, s.owner, "r1");
  check("a restore brings it back", (await get(s.copy))?.state === "active");

  await db.doc(s.copy).delete();
  await syncInvitedCopies(db, s.owner, "r1");
  check("a copy that was taken away does not return", !(await get(s.copy)));
  check("a recipe with nobody invited costs one look",
    (await syncInvitedCopies(db, s.friend, "r1")) === "none");
}

async function ending(): Promise<void> {
  const s = await seated("withdraw");
  await db.doc(s.copy).update({
    mine: {
      isFavorite: true, personalTagIds: ["mine"], cookCount: 3, lastCookedAt: Timestamp.fromMillis(5000),
      personalTags: [{ tagId: "mine", name: "Min", sources: [] }],
    },
  });
  const suggestion = db.collection("recipe_suggestions").doc(`sug${RUN}`);
  await suggestion.set({ suggesterId: s.friend, ownerId: s.owner, recipeId: "r1", status: "pending" });
  // Not synced: the owner edits and takes the invitation back at once.
  await db.doc(s.recipe).update({ "core.ingredients": ["jordnötter"] });
  const before = JSON.stringify(await get(s.recipe));
  const w = world();
  const input = { recipeId: "r1", userId: s.friend };
  await Promise.all([
    endRecipeInvitationWithDeps(db, s.owner, input, w.deps),
    endRecipeInvitationWithDeps(db, s.owner, input, w.deps),
  ]);
  const mine = await ownRecipes(s.friend);
  const core = mine[0]?.core as Data;
  check("taking it back leaves one recipe, in its newest version",
    mine.length === 1 && JSON.stringify(core.ingredients) === JSON.stringify(["jordnötter"]), mine);
  check("which is an ordinary private one",
    mine[0].type === 0 && mine[0].socialData === null && core.createdBy === s.friend &&
      core.isPublic === false && core.showOnProfile === false && mine[0].invitedFromId === "r1" &&
      mine[0].copiedFromUserId === s.owner, mine[0]);
  check("with what the person added",
    core.isFavorite === true && core.cookCount === 3 && JSON.stringify(core.personalTagIds) === '["mine"]', core);
  const o = core.tagOverrides as Data;
  check("the owner's free-from is undated and unsigned, so it waits for a yes",
    !("allergenEditedAt" in o) && !("lastEditedBy" in o) &&
      (o.allergenOverrides as Data)["mjölk"] === "contains", o);
  check("the photos are the person's own, and only the losing run's files are deleted",
    String((core.imageUrls as string[])[0]).startsWith("copied:") &&
      w.made.filter((p) => !w.removed.includes(p)).join() ===
        String((core.imageUrls as string[])[0]).replace("copied:", "path:"),
    [core.imageUrls, w.made, w.removed]);
  const { copiedFromUserId: _from, ...unmarked } = mine[0];
  check("the owner's uid is in that one field only", !JSON.stringify(unmarked).includes(s.owner), mine[0]);
  check("copy, seat and invitation are gone",
    !(await get(s.copy)) && !(await get(s.members)) && !(await get(s.request)));
  check("the waiting suggestion is turned down", (await suggestion.get()).get("status") === "dismissed");
  const told = await notices(s.friend, "recipe_invitation_ended");
  check("the person is told exactly once",
    told.length === 1 && w.pushes.length === 1 && (told[0].data as Data).title === "Anna har dragit tillbaka inbjudan", told);
  check("the owner's recipe is untouched", JSON.stringify(await get(s.recipe)) === before);

  await db.doc(`users/${s.friend}/recipes/${core.id as string}`).update({ "core.title": "Min version" });
  await send(s.owner, { userIds: [s.friend] });
  await accept(s.friend, s.owner);
  await endRecipeInvitationWithDeps(db, s.owner, input, w.deps);
  const twice = (await ownRecipes(s.friend)).map((r) => (r.core as Data).title).sort();
  check("invited again, the first copy stays as the person left it",
    JSON.stringify(twice) === JSON.stringify(["Lasagne", "Min version"]), twice);

  const u = await seated("unfriend");
  await endInvitationsBetween(db, u.owner, u.friend, "unfriended", w.deps);
  check("a late unfriending of people who are friends ends nothing", !!(await get(u.copy)));
  await unfriend(u.owner, u.friend);
  await Promise.all([
    endInvitationsBetween(db, u.owner, u.friend, "unfriended", w.deps),
    endInvitationsBetween(db, u.friend, u.owner, "unfriended", w.deps),
  ]);
  const uTold = await notices(u.friend, "recipe_invitation_ended");
  check("an ended friendship leaves a copy and does not name the owner",
    (await ownRecipes(u.friend)).length === 1 && uTold.length === 1 &&
      !String((uTold[0].data as Data).body).includes("Anna"), uTold);

  const b = await seated("block");
  await block(b.friend, b.owner);
  await unfriend(b.owner, b.friend);
  await endInvitationsBetween(db, b.owner, b.friend, "unfriended", w.deps);
  check("a block takes the recipe without a word, also through the unfriending",
    !(await get(b.copy)) && (await ownRecipes(b.friend)).length === 0 &&
      (await notices(b.friend, "recipe_invitation_ended")).length === 0);

  const l = await seated("leave");
  await endRecipeInvitationWithDeps(db, l.friend, { recipeId: "r1", leaveOwner: l.owner }, w.deps);
  check("leaving keeps nothing and tells nobody",
    !(await get(l.copy)) && (await ownRecipes(l.friend)).length === 0 &&
      (await notices(l.friend, "recipe_invitation_ended")).length === 0);

  const p = await scene("pending");
  await send(p.owner, { userIds: [p.friend] });
  await endRecipeInvitationWithDeps(db, p.owner, { recipeId: "r1", userId: p.friend }, w.deps);
  check("a waiting invitation just goes",
    !(await get(p.request)) && (await notices(p.friend, "recipe_invitation_ended")).length === 0);
  await send(p.owner, { userIds: [p.friend] });
  await db.doc(p.request).update({ status: "rejected", respondedAt: Timestamp.now() });
  await endRecipeInvitationWithDeps(db, p.owner, { recipeId: "r1", userId: p.friend }, w.deps);
  check("a no is not erased by the owner taking it back", (await get(p.request))?.status === "rejected");
}

async function deleting(): Promise<void> {
  const s = await seated("delete");
  await db.doc(s.recipe).delete();
  const w = world({ photo: () => null });
  await Promise.all([
    endSeatsOfDeletedRecipe(db, s.owner, "r1", null, w.deps),
    endSeatsOfDeletedRecipe(db, s.owner, "r1", null, w.deps),
  ]);
  const mine = await ownRecipes(s.friend);
  check("a recipe deleted for good becomes the person's own",
    mine.length === 1 && !(await get(s.copy)) && !(await get(s.members)), mine);
  check("a photo that is gone is left out",
    JSON.stringify((mine[0].core as Data).imageUrls) === "[]" && (mine[0].core as Data).thumbnailUrl === null);

  await lastEdits();

  const moderated: [string, Data, Data | null][] = [
    ["an open report", { status: "in_review" }, null],
    ["a removal still on the report", { status: "closed", moderatorAction: "content_removed" }, null],
    ["a removal the close has moved", { status: "closed" }, { decision: "content_removed" }],
  ];
  for (const [i, [name, report, decision]] of moderated.entries()) {
    const m = await seated(`mod${i}`);
    const id = `rep${i}${RUN}`;
    await db.doc(`reports/${id}`).set({
      contentType: "recipe", contentId: "r1", contentOwnerId: m.owner, ...report,
    });
    if (decision) await db.doc(`moderation_decisions/${id}`).set(decision);
    await db.doc(m.recipe).delete();
    await endSeatsOfDeletedRecipe(db, m.owner, "r1", null, world().deps);
    check(`${name} means no copy and no notice`,
      !(await get(m.copy)) && (await ownRecipes(m.friend)).length === 0 &&
        (await notices(m.friend, "recipe_invitation_ended")).length === 0);
  }
  const ok = await seated("modok");
  await db.doc(`reports/repok${RUN}`).set({
    contentType: "recipe", contentId: "r1", contentOwnerId: ok.owner, status: "closed",
  });
  await db.doc(`moderation_decisions/repok${RUN}`).set({ decision: "no_action" });
  await db.doc(ok.recipe).delete();
  await endSeatsOfDeletedRecipe(db, ok.owner, "r1", null, world().deps);
  check("a report that led nowhere does not cost the person the recipe",
    (await ownRecipes(ok.friend)).length === 1);

  const held = await seated("modheld");
  await db.doc(`reports/repheld${RUN}`).set({
    contentType: "recipe", contentId: "r1", contentOwnerId: held.owner, status: "new",
  });
  await endRecipeInvitationWithDeps(db, held.owner, { recipeId: "r1", userId: held.friend }, world().deps);
  check("nor can the owner hand out copies of a reported recipe by taking it back",
    !(await get(held.copy)) && (await ownRecipes(held.friend)).length === 0);

  const g = await seated("goneacct");
  await unfriend(g.owner, g.friend);
  const gone = world({ gone: [g.friend] });
  await endInvitationsBetween(db, g.owner, g.friend, "unfriended", gone.deps);
  check("no recipe is made for an account that is gone",
    !(await get(g.copy)) && (await ownRecipes(g.friend)).length === 0);

  const c = await seated("photos");
  const cut = world();
  // The block lands after the photos were copied.
  cut.deps.photos.copy = async (_o, _u, url) => {
    await block(c.friend, c.owner);
    return { url: "new", path: `path:${url}` };
  };
  await endSeat(db, { ownerId: c.owner, recipeId: "r1", userId: c.friend }, "withdrawn", cut.deps);
  check("photos copied for a recipe that was never made are deleted again",
    (await ownRecipes(c.friend)).length === 0 && JSON.stringify(cut.removed) === '["path:photo-a"]', cut.removed);
}

/** The last edit before a delete, whose own sync has not run, reaches the person. */
async function lastEdits(): Promise<void> {
  const edited = (title: string): Data => ({ ...RECIPE, core: { ...(RECIPE.core as Data), title } });
  const titles = async (uid: string) => (await ownRecipes(uid)).map((r) => (r.core as Data).title);
  const afterSync = Date.now() + 60_000;

  const t = await seated("edittrash");
  await db.doc(`users/${t.owner}/trash/r1`).set({ payload: edited("Rättad") });
  await db.doc(t.recipe).delete();
  await syncInvitedCopies(db, t.owner, "r1");
  check("an edit synced after the recipe went to the trash is in the copy",
    ((await get(t.copy))?.core as Data).title === "Rättad" && (await get(t.copy))?.state === "trashed");

  const d = await seated("editdelete");
  await db.doc(d.recipe).delete();
  check("a late sync of the edit says the recipe is gone",
    (await syncInvitedCopies(db, d.owner, "r1")) === "gone");
  await endSeatsOfDeletedRecipe(
    db, d.owner, "r1", { doc: edited("Rättad"), deletedAtMs: afterSync }, world().deps);
  check("an edit never synced before the delete is in the recipe the person keeps",
    JSON.stringify(await titles(d.friend)) === '["Rättad"]', await titles(d.friend));

  const o = await seated("editold");
  await db.doc(o.recipe).delete();
  await endSeatsOfDeletedRecipe(
    db, o.owner, "r1", { doc: edited("Gammal"), deletedAtMs: 1000 }, world().deps);
  check("a delete from before a restore does not bring its version back",
    JSON.stringify(await titles(o.friend)) === '["Lasagne"]', await titles(o.friend));

  const p = await scene("pendingdelete");
  await send(p.owner, { userIds: [p.friend] });
  await db.doc(p.recipe).delete();
  await endSeatsOfDeletedRecipe(db, p.owner, "r1", null, world().deps);
  check("a waiting invitation goes with the recipe", !(await get(p.request)));

  const f = await seated("photofail");
  const broken = world();
  let tries = 0;
  broken.deps.photos.copy = async () => { tries++; throw new Error("storage"); };
  await endSeat(db, { ownerId: f.owner, recipeId: "r1", userId: f.friend }, "withdrawn", broken.deps);
  const kept = (await ownRecipes(f.friend))[0]?.core as Data | undefined;
  check("a photo that cannot be copied is left out, not linked to the owner's file",
    tries === 2 && JSON.stringify(kept?.imageUrls) === "[]" && kept?.thumbnailUrl === null, [tries, kept]);
}

async function erasing(): Promise<void> {
  const o = await seated("eraseowner");
  const third = `third${RUN}`;
  await db.doc(`users/${third}`).set({});
  await befriend(o.owner, third);
  await send(o.owner, { userIds: [third] });
  const w = world();
  check("the probe sees an owner's invitations", (await probeRecipeInvitations(db, o.owner)) > 0);
  check("erasing the owner succeeds", await eraseOwnedRecipeInvitations(db, o.owner, w.deps));
  const told = await notices(o.friend, "recipe_invitation_ended");
  check("nobody keeps a copy, and the notice names nobody",
    !(await get(o.copy)) && (await ownRecipes(o.friend)).length === 0 && told.length === 1 &&
      told[0].senderId === null && (told[0].data as Data).title === "Receptet finns inte längre" &&
      !JSON.stringify(told[0]).includes("Anna"), told);
  check("and nothing of the owner is left", (await probeRecipeInvitations(db, o.owner)) === 0);

  // Someone else's invitation, through a group the erased person owned.
  const g = await scene("groupowner");
  const [groupOwner, reached] = [`gowner${RUN}`, `greached${RUN}`];
  await db.doc(`users/${reached}`).set({ isMinor: false });
  await send(g.owner, {
    groups: [await socialGroup(groupOwner, `gown${RUN}`, [g.owner, g.friend, reached], [reached])],
  });
  const before = await rowFor(g.owner, reached);
  check("the probe sees the owner of a group on others' invitations",
    before?.viaGroupOwnerId === groupOwner && (await probeRecipeInvitations(db, groupOwner)) === 2);
  check("erasing the group's owner succeeds", await eraseOwnedRecipeInvitations(db, groupOwner, w.deps, 1));
  const sorted = (row: Data) => JSON.stringify(Object.entries(row).sort());
  check("and takes only their uid off them",
    (await probeRecipeInvitations(db, groupOwner)) === 0 &&
      sorted(await rowFor(g.owner, reached) as Data) === sorted({ ...before, viaGroupOwnerId: null }));

  const f = await seated("eraseguest");
  check("the probe sees a seat", (await probeRecipeInvitations(db, f.friend)) > 0);
  check("erasing the invited person succeeds", await eraseRecipeInviteSeats(db, f.friend, w.deps));
  check("their seat is gone and no recipe was made",
    (await probeRecipeInvitations(db, f.friend)) === 0 && (await ownRecipes(f.friend)).length === 0 &&
      (await notices(f.friend, "recipe_invitation_ended")).length === 0);
}

/** One seat that cannot be ended costs neither the others nor its own second try. */
async function erasingWithAFailure(): Promise<void> {
  const o = await seated("eraseretry");
  const second = `second${RUN}`;
  await db.doc(`users/${second}`).set({});
  await befriend(o.owner, second);
  await send(o.owner, { userIds: [second] });
  await accept(second, o.owner);
  // Sorts after r1, so it lies on the page behind the one that fails.
  await db.doc(`users/${o.owner}/recipes/r2`).set(RECIPE);
  await sendRecipeInvitationsWithDeps(db, o.owner, ask({ recipeId: "r2", userIds: [o.friend] }), noPush);
  await acceptRecipeInvitationWithDeps(db, o.friend, invitationId(o.owner, "r2", o.friend));

  const w = world();
  refuseTransactions = 1;
  check("a seat that fails makes the step report it", !(await eraseOwnedRecipeInvitations(db, o.owner, w.deps, 1)));
  refuseTransactions = 0;
  check("its member document stays, with that seat only",
    JSON.stringify((await get(o.members))?.memberIds) === JSON.stringify([o.friend]), await get(o.members));
  check("the other person and the recipe on the next page are done",
    !(await get(`recipe_invite_members/${o.owner}_r2`)) && w.pushes.length === 2, w.pushes);
  check("no copy of the erased person's recipe is left meanwhile",
    !(await get(o.copy)) && !(await get(`users/${second}/invited_recipes/${o.owner}_r1`)));
  check("and the probe still sees it", (await probeRecipeInvitations(db, o.owner)) > 0);

  // By then the recipe itself is gone too.
  await db.doc(o.recipe).delete();
  check("the next run ends it", await eraseOwnedRecipeInvitations(db, o.owner, w.deps, 1));
  check("nothing is left, no recipe was made, and the notice has words",
    (await probeRecipeInvitations(db, o.owner)) === 0 && (await ownRecipes(o.friend)).length === 0 &&
      w.pushes.length === 3 && w.pushes[2].body === "Receptet går inte längre att öppna.", w.pushes);

  // The invited person's own erasure, on two people's recipes.
  const f = await seated("seatretry");
  const zoe = `zoe${RUN}`;
  await db.doc(`users/${zoe}`).set({});
  await db.doc(`users/${zoe}/recipes/r1`).set(RECIPE);
  await befriend(zoe, f.friend);
  await send(zoe, { userIds: [f.friend] });
  await accept(f.friend, zoe);
  refuseTransactions = 1;
  check("an invited person's failed seat is reported", !(await eraseRecipeInviteSeats(db, f.friend, w.deps, 1)));
  refuseTransactions = 0;
  check("the failed one stays and the next one is gone",
    !!(await get(f.members)) && !(await get(`recipe_invite_members/${zoe}_r1`)));
  check("and the next run takes it",
    (await eraseRecipeInviteSeats(db, f.friend, w.deps, 1)) && !(await get(f.members)));
}

/** The uid behind "Från" goes with the account; the recipe and all else stays. */
async function erasingCopiedFrom(): Promise<void> {
  const s = await seated("from");
  const w = world();
  await endRecipeInvitationWithDeps(db, s.owner, { recipeId: "r1", userId: s.friend }, w.deps);
  const keptId = ((await ownRecipes(s.friend))[0].core as Data).id as string;
  const keptPath = `users/${s.friend}/recipes/${keptId}`;
  // The kept recipe is itself invited to, so a wrong step would reach a guest.
  const guest = `guest${RUN}`;
  await db.doc(`users/${guest}`).set({});
  await befriend(s.friend, guest);
  await sendRecipeInvitationsWithDeps(db, s.friend, ask({ recipeId: keptId, userIds: [guest] }), noPush);
  await acceptRecipeInvitationWithDeps(db, guest, invitationId(s.friend, keptId, guest));
  const guestCopy = `users/${guest}/invited_recipes/${s.friend}_${keptId}`;
  const inTrash = (uid: string) => ({
    payload: { core: { title: "x" }, copiedFromUserId: uid, copiedFromRecipeId: "r9" },
    expireAt: 1,
  });
  await db.doc(`users/${s.friend}/trash/t1`).set(inTrash(s.owner));
  await db.doc(`users/${s.friend}/trash/t2`).set(inTrash("someone"));
  await db.doc(`users/${s.friend}/recipes/other`).set({ core: {}, copiedFromUserId: "someone" });
  // Saved from the owner's profile (BUT-2525), so it names the recipe too.
  await db.doc(`users/${s.friend}/recipes/saved`)
    .set({ core: { title: "x" }, copiedFromUserId: s.owner, copiedFromRecipeId: "r9" });
  const before = await get(keptPath) as Data;
  const guestBefore = JSON.stringify(await get(guestCopy));
  const told = async () => (await db.collection("notification_history")
    .where("userId", "in", [s.friend, guest]).get()).size;
  const toldBefore = await told();

  check("no copy made for someone else names the owner", !guestBefore.includes(s.owner));
  check("the probe sees both recipes and the one in the trash", (await probeRecipeInvitations(db, s.owner)) === 3);
  check("the uid is taken off", await eraseCopiedFrom(db, s.owner, 1));
  check("and nothing is left to find", (await probeRecipeInvitations(db, s.owner)) === 0);
  const after = await get(keptPath) as Data;
  const { copiedFromUserId: _gone, ...expected } = before;
  check("the recipe is otherwise as it was",
    JSON.stringify(Object.entries(after).sort()) === JSON.stringify(Object.entries(expected).sort()), after);
  check("a recipe saved from the profile loses the recipe's id with the uid",
    JSON.stringify(await get(`users/${s.friend}/recipes/saved`)) === '{"core":{"title":"x"}}');
  const trashed = await get(`users/${s.friend}/trash/t1`);
  check("the trash row too",
    JSON.stringify(trashed?.payload) === '{"core":{"title":"x"}}' && trashed?.expireAt === 1, trashed);
  check("someone else's uid stays",
    (await get(`users/${s.friend}/recipes/other`))?.copiedFromUserId === "someone" &&
      ((await get(`users/${s.friend}/trash/t2`))?.payload as Data).copiedFromUserId === "someone");

  // What the recipe trigger does with that write.
  const ran: string[] = [];
  await handleRecipeWritten({
    markHouseholdIndex: async () => "unchanged",
    deleteRemovedPhotos: async () => undefined,
    syncPublicCopy: async () => void ran.push("public"),
    syncMemberCopy: async () => void ran.push("members"),
    syncInvitedCopies: async (owner, recipe) => {
      ran.push("invited");
      return syncInvitedStep(db, owner, recipe);
    },
    endLink: async () => undefined,
    endInvitedSeats: async () => void ran.push("ended"),
    recountSaves: async () => void ran.push("saves"),
  }, s.friend, keptId, before, after);
  // An account removed directly in Auth never meets the cascade.
  await db.doc(keptPath).update({ copiedFromUserId: s.owner });
  await cleanupUserSocialData(s.owner, {
    bucket: () => ({ deleteFiles: async () => undefined }),
  });
  check("the Auth trigger takes it off too", !("copiedFromUserId" in (await get(keptPath) as Data)));

  check("it sets off no sync, no notice and no new recipe",
    ran.length === 0 && (await told()) === toldBefore && JSON.stringify(await get(guestCopy)) === guestBefore &&
      (await ownRecipes(guest)).length === 0, ran);
}

/** Nothing is sent or accepted until the server's own switch is on. */
async function switchedOff(): Promise<void> {
  const s = await scene("switch");
  await send(s.owner, { userIds: [s.friend] });
  for (const [name, config] of [
    ["missing", null], ["false", { recipeInvitationsEnabled: false }], ["the word true", { recipeInvitationsEnabled: "true" }],
  ] as const) {
    if (config === null) await db.doc("system/config").delete();
    else await db.doc("system/config").set(config);
    await refused(`${name}: no invitation is sent`,
      () => send(s.owner, { userIds: [s.friend] }), "failed-precondition");
    await refused(`${name}: none is accepted`, () => accept(s.friend, s.owner), "failed-precondition");
  }
  check("and no seat was made", !(await get(s.copy)) && !(await get(s.members)));
  await db.doc("system/config").set(SWITCHED_ON);
  await accept(s.friend, s.owner);
  await db.doc("system/config").delete();
  await endRecipeInvitationWithDeps(db, s.friend, { recipeId: "r1", leaveOwner: s.owner }, world().deps);
  check("leaving works with the switch off", !(await get(s.copy)) && !(await get(s.members)));
  await db.doc("system/config").set(SWITCHED_ON);
}

const SWITCHED_ON = { recipeInvitationsEnabled: true };

async function main(): Promise<void> {
  await db.doc("system/config").set(SWITCHED_ON);
  for (const part of [
    parsing, sending, groups, groupProof, groupOwner, teenSender, spending, accepting, following, ending, deleting, erasing,
    erasingWithAFailure, erasingCopiedFrom, switchedOff,
  ]) {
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
