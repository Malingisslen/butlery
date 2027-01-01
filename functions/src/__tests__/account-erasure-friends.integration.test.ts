/**
 * BUT-2661, BUT-2605: an erased account leaves its friends' lists and the
 * `memberAddedBy` of the chats it seated people in, a child a friend added
 * stays in the chat, and what one run fails on the next one finishes.
 *
 * Emulator-backed: the child check, the seat rewrite and the friendships meet
 * in transactions, which the fakes do not model.
 *
 * Run: npx ts-node src/__tests__/account-erasure-friends.integration.test.ts
 */

import { requireEmulatorsOrSkip } from "./integration-gate";

const PROJECT_ID = "butlery-account-erasure-friends";
const EMULATOR_HOST = "127.0.0.1:8080";
process.env.FIRESTORE_EMULATOR_HOST = EMULATOR_HOST;
process.env.GCLOUD_PROJECT = PROJECT_ID;

import { Auth } from "firebase-admin/auth";
import { getApps, initializeApp } from "firebase-admin/app";
import { Timestamp, getFirestore } from "firebase-admin/firestore";
import { Storage } from "firebase-admin/storage";

if (!getApps().length) initializeApp({ projectId: PROJECT_ID });
const db = getFirestore();

/* eslint-disable @typescript-eslint/no-require-imports */
const { runAccountDeletionWithDeps } =
  require("../account/request-account-deletion") as typeof import("../account/request-account-deletion");
const { cleanupUserSocialData } =
  require("../cleanup/on-user-deleted") as typeof import("../cleanup/on-user-deleted");
const { enforceGroupMinorMembershipCore } =
  require("../messaging/enforce-group-minor-membership") as typeof import("../messaging/enforce-group-minor-membership");
const { collectFriendIds, eraseFriendships } =
  require("../account/cascade/friendships") as typeof import("../account/cascade/friendships");
const { eraseSeatedBy, MAX_SEATED_GROUPS_PER_USER } =
  require("../account/cascade/chat-group-seats") as typeof import("../account/cascade/chat-group-seats");
const { probeFriendRows } =
  require("../account/cascade/residual-probe-friends") as typeof import("../account/cascade/residual-probe-friends");
/* eslint-enable @typescript-eslint/no-require-imports */

const RUN = Date.now().toString(36);
let total = 0;
let failed = 0;
function check(name: string, ok: boolean, detail: unknown = ""): void {
  total++;
  if (!ok) failed++;
  console.log(`  ${ok ? "PASS" : "FAIL"}  ${name}${ok ? "" : ` ${JSON.stringify(detail)}`}`);
}

const auth = {
  async deleteUser() {},
  async getUser(uid: string) {
    return { uid, disabled: false, customClaims: { ageCompliant: true } };
  },
} as unknown as Auth;
const storage = {
  bucket: () => ({ async deleteFiles() {} }),
} as unknown as Storage;

const read = async (path: string) => (await db.doc(path).get()).data();
const exists = async (path: string) => (await db.doc(path).get()).exists;

interface Fixture {
  victim: string;
  friend: string;
  oneSided: string;
  child: string;
  strangerChild: string;
  group: string;
  week: string;
}

/**
 * The victim added a child who is their friend, a child who is not, and an
 * adult friend to a chat. `oneSided` has the victim in their list, while the
 * victim's list does not have them.
 */
async function seed(tag: string): Promise<Fixture> {
  const id = (name: string) => `${name}-${tag}-${RUN}`;
  const f: Fixture = {
    victim: id("victim"),
    friend: id("friend"),
    oneSided: id("onesided"),
    child: id("child"),
    strangerChild: id("stranger"),
    group: id("group"),
    week: `${id("convo")}_2026-W52`,
  };
  const { victim, friend, oneSided, child, strangerChild } = f;
  const convo = id("convo");
  const now = Timestamp.now();
  const row = { addedAt: now, displayNameLower: "x" };
  const members = [victim, friend, child, strangerChild];
  const batch = db.batch();
  for (const uid of [victim, friend, oneSided]) {
    batch.set(db.doc(`users/${uid}`), { isMinor: false });
  }
  for (const uid of [child, strangerChild]) {
    batch.set(db.doc(`users/${uid}`), { isMinor: true });
  }
  for (const uid of [friend, child]) {
    batch.set(db.doc(`users/${victim}/friends/${uid}`), row);
  }
  for (const uid of [friend, child, oneSided]) {
    batch.set(db.doc(`users/${uid}/friends/${victim}`), row);
    batch.set(db.doc(`public_profiles/${uid}`), { friendsCount: 3 });
  }
  batch.set(db.doc(`users/${friend}/friends/${oneSided}`), row);
  batch.set(db.doc(`social_requests/${id("req")}`), {
    fromUserId: oneSided, toUserId: victim, type: "friend", status: "accepted",
  });
  const map = <T>(value: T) => Object.fromEntries(members.map((m) => [m, value]));
  batch.set(db.doc(`chat_groups/${f.group}`), {
    name: "g",
    memberIds: members,
    adminIds: [friend],
    memberAddedBy: { ...map(victim), [friend]: friend },
    seatedByUserIds: [victim, friend],
    memberDisplayNames: map("n"),
    memberAvatarUrls: map(null),
    conversationId: convo,
    createdBy: friend,
    createdAt: now,
    updatedAt: now,
  });
  batch.set(db.doc(`conversations/${convo}`), {
    participantIds: members,
    participantDisplayNames: map("n"),
    memberSince: map(now),
    groupId: f.group,
    isGroup: true,
    updatedAt: now,
  });
  batch.set(db.doc(`group_weekly_menu_plans/${f.week}`), {
    conversationId: convo,
    participantUserIds: members,
    memberPermissions: map("edit"),
    entries: [],
  });
  await batch.commit();
  return f;
}

const runDeletion = (uid: string) =>
  runAccountDeletionWithDeps({ db, auth, storage }, uid, "", "test");

/** What the backstop trigger does with the group as it stands now. */
async function backstop(f: Fixture): Promise<Record<string, unknown>> {
  await enforceGroupMinorMembershipCore({
    db, before: undefined, after: await read(`chat_groups/${f.group}`), groupId: f.group,
  });
  return (await read(`chat_groups/${f.group}`)) ?? {};
}

async function wholeErasure(): Promise<void> {
  const f = await seed("whole");
  const result = await runDeletion(f.victim);
  for (const step of ["chat_group_seats", "friendships"]) {
    check(`whole: ${step} done`, result.deletedCollections.includes(step), result.failedCollections);
  }
  check("whole: nothing reported left", !result.failedCollections.includes("residual_data_detected"), result.failedCollections);
  for (const uid of [f.friend, f.child, f.oneSided]) {
    check("whole: out of a friend's list", !(await exists(`users/${uid}/friends/${f.victim}`)), uid);
    check("whole: that friend's count is lowered once", (await read(`public_profiles/${uid}`))?.friendsCount === 2, uid);
  }
  check("whole: another friendship is left", await exists(`users/${f.friend}/friends/${f.oneSided}`));
  check("whole: the user's own list is gone", (await db.collection(`users/${f.victim}/friends`).get()).empty);

  const group = (await read(`chat_groups/${f.group}`)) ?? {};
  check("whole: the group no longer names the user", !JSON.stringify(group).includes(f.victim), group);
  check("whole: a friend's seat says deleted", group.memberAddedBy[f.child] === "deleted", group);
  check("whole: the other seat names nobody", !(f.strangerChild in group.memberAddedBy), group);

  const after = await backstop(f);
  const members = after.memberIds as string[];
  check("whole: the child a friend added stays", members.includes(f.child), members);
  check("whole: a child nobody vouches for is removed", !members.includes(f.strangerChild), members);

  await cleanupUserSocialData(f.victim, { bucket: () => storage.bucket() });
  check("whole: onUserDeleted lowers no count again", (await read(`public_profiles/${f.friend}`))?.friendsCount === 2);
}

async function seatsFailThenFinish(): Promise<void> {
  const f = await seed("seats");
  const real = db.runTransaction.bind(db);
  // Only the seat rewrite reads the friend rows as `friendRows`.
  let refused = 0;
  (db as { runTransaction: unknown }).runTransaction = (fn: () => unknown, ...rest: unknown[]) => {
    if (String(fn).includes("friendRows")) {
      refused++;
      return Promise.reject(Object.assign(new Error("unavailable"), { code: 14 }));
    }
    return (real as (...a: unknown[]) => unknown)(fn, ...rest);
  };
  let result;
  try {
    result = await runDeletion(f.victim);
  } finally {
    (db as { runTransaction: unknown }).runTransaction = real;
  }
  check("seats fail: premise, the rewrite was refused", refused > 0);
  for (const step of ["chat_group_seats", "friendships", "residual_data_detected"]) {
    check(`seats fail: ${step} reported`, result.failedCollections.includes(step), result.failedCollections);
  }
  check("seats fail: both sides of the friendship stand",
    await exists(`users/${f.child}/friends/${f.victim}`) && await exists(`users/${f.victim}/friends/${f.child}`));
  check("seats fail: the child is still in the chat",
    ((await backstop(f)).memberIds as string[]).includes(f.child));

  await cleanupUserSocialData(f.victim, { bucket: () => storage.bucket() });
  const group = await backstop(f);
  check("seats fail: onUserDeleted finishes the group", !JSON.stringify(group).includes(f.victim), group);
  check("seats fail: and the friends' lists", !(await exists(`users/${f.child}/friends/${f.victim}`)) &&
    (await read(`public_profiles/${f.child}`))?.friendsCount === 2);
  check("seats fail: the child stays through it all", (group.memberIds as string[]).includes(f.child), group);
}

async function twoRunsAtOnce(): Promise<void> {
  const f = await seed("twice");
  const ids = await collectFriendIds(db, f.victim);
  const runs = await Promise.all([1, 2].map(() => eraseFriendships(db, f.victim, ids)));
  // The emulator can close one of two clashing transactions; a rerun is what
  // production does then.
  if (runs.some((r) => !r.complete)) await eraseFriendships(db, f.victim, ids);
  check("twice: the count is lowered once", (await read(`public_profiles/${f.friend}`))?.friendsCount === 2);
  check("twice: the probe finds nothing", (await probeFriendRows(db, f.victim, ids)) === 0);
}

/** Above the cap the step fails instead of clipping; at the cap it finishes. */
async function tooManySeatsDeclines(): Promise<void> {
  const uid = `many-${RUN}`;
  const added = `added-${RUN}`;
  const ids = Array.from(
    { length: MAX_SEATED_GROUPS_PER_USER + 1 }, (_, i) => `many-${RUN}-${i}`);
  const batch = db.batch();
  for (const id of ids) {
    batch.set(db.doc(`chat_groups/${id}`), {
      memberIds: [added], memberAddedBy: { [added]: uid }, seatedByUserIds: [uid],
    });
  }
  await batch.commit();
  const named = async () => (await db.collection("chat_groups")
    .where("seatedByUserIds", "array-contains", uid).count().get()).data().count;

  check("cap: one group too many is reported as not done",
    (await eraseSeatedBy(db, uid)) === false);
  check("cap: and nothing was rewritten", (await named()) === ids.length, await named());

  await db.doc(`chat_groups/${ids[0]}`).delete();
  check("cap: exactly at the cap the step finishes", await eraseSeatedBy(db, uid));
  check("cap: and nobody names the user", (await named()) === 0, await named());
}

/** The backstop judges an event from before the seats were rewritten. */
async function lateEvent(): Promise<void> {
  const f = await seed("late");
  const stale = await read(`chat_groups/${f.group}`);
  await runDeletion(f.victim);
  await enforceGroupMinorMembershipCore({ db, before: undefined, after: stale, groupId: f.group });
  const group = (await read(`chat_groups/${f.group}`)) ?? {};
  check("late event: the child stays", group.memberIds.includes(f.child), group.memberIds);
  const week = (await read(`group_weekly_menu_plans/${f.week}`)) ?? {};
  check("late event: and keeps the group's week", (week.participantUserIds ?? []).includes(f.child), week);
}

async function probes(): Promise<void> {
  const f = await seed("probe");
  check("probe: a friend row left is counted", (await probeFriendRows(db, f.victim, [f.friend, f.group])) === 1);
  check("probe: an unknown friend list is counted", (await probeFriendRows(db, f.victim, null)) === 1);
}

(async () => {
  await requireEmulatorsOrSkip(
    [{ name: "Firestore", hostPort: EMULATOR_HOST }],
    "bash .claude/hooks/ensure-firestore-emulator.sh",
  );
  await wholeErasure();
  await seatsFailThenFinish();
  await tooManySeatsDeclines();
  await twoRunsAtOnce();
  await lateEvent();
  await probes();
  console.log(`\n${total - failed}/${total} passed${failed ? `, ${failed} failed` : ""}`);
  process.exit(failed ? 1 : 0);
})().catch((err) => {
  console.error("crashed", err);
  process.exit(1);
});
