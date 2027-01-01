/**
 * Emulator-backed integration test for BUT-2267: `joinGroupHouseholdWithDeps`
 * (the callable's core) and `reconcileGroupHousehold` (the trigger's core).
 *
 * The Admin SDK bypasses rules, so seeding is plain writes. The trigger's core
 * is called directly after each group write, which is what the deployed
 * trigger does on that event.
 *
 * Prerequisite: Firestore emulator running locally
 * (`bash .claude/hooks/ensure-firestore-emulator.sh`).
 *
 * Run: npx ts-node src/__tests__/group-household.integration.test.ts
 */

const PROJECT_ID = "butlery-group-household-integration";
const EMULATOR_HOST = "127.0.0.1:8080";

process.env.FIRESTORE_EMULATOR_HOST = EMULATOR_HOST;
process.env.GCLOUD_PROJECT = PROJECT_ID;

import { Timestamp, getFirestore } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";
if (!getApps().length) {
  initializeApp({ projectId: PROJECT_ID });
}
const db = getFirestore();

// eslint-disable-next-line @typescript-eslint/no-require-imports
const { joinGroupHouseholdWithDeps } = require("../family/join-group-household");
// eslint-disable-next-line @typescript-eslint/no-require-imports
const {
  reconcileGroupHousehold,
  reconcileLinked,
  onHouseholdGroupWritten,
} = require("../family/on-household-group-written");
// eslint-disable-next-line @typescript-eslint/no-require-imports
const {
  deleteFamilyData,
  deleteChatGroupMemberships,
} = require("../account/account-deletion-cascade");
// eslint-disable-next-line @typescript-eslint/no-require-imports
const {
  runAccountDeletionWithDeps,
} = require("../account/request-account-deletion");
// eslint-disable-next-line @typescript-eslint/no-require-imports
const {
  handOverErasedOwnersHouseholdGroups,
  removeErasedFromGroupChats,
} = require("../account/cascade/group-handover");
// eslint-disable-next-line @typescript-eslint/no-require-imports
const { chooseNewOwner } = require("../account/cascade/group-handover-candidates");
// eslint-disable-next-line @typescript-eslint/no-require-imports
const { scrubErasedUidFromHousehold } = require("../account/cascade/family");
// eslint-disable-next-line @typescript-eslint/no-require-imports
const { linkGroupHouseholdChat } = require("../family/household-chat-link");
const {
  MAX_HOUSEHOLD_MEMBERS,
  householdIdForGroup,
} = require("../family/group-household");

const RUN = Date.now().toString(36);

let run = 0;
let failed = 0;
function check(name: string, ok: boolean, detail?: string): void {
  run++;
  if (ok) {
    console.log(`  PASS  ${name}`);
  } else {
    failed++;
    console.log(`  FAIL  ${name}`);
    if (detail) console.log(`        ${detail}`);
  }
}

async function expectThrows(
  name: string,
  fn: () => Promise<unknown>,
  codeIncludes: string,
): Promise<void> {
  try {
    await fn();
    check(name, false, "expected a throw, but it resolved");
  } catch (err) {
    const code = (err as { code?: string }).code ?? "";
    check(name, code.includes(codeIncludes), `code=${code}`);
  }
}

const ts = () => Timestamp.now();

/** An owner with a household-marked group holding [memberCount] members. */
async function seed(
  tag: string,
  memberCount: number,
  opts: { isHousehold?: boolean; soloHousehold?: boolean } = {},
) {
  const owner = `owner${tag}${RUN}`;
  const groupId = `group${tag}${RUN}`;
  const members = Array.from(
    { length: memberCount },
    (_, i) => `m${i}${tag}${RUN}`,
  );
  await groupRef(owner, groupId).set({
    name: "Fredagsmiddag",
    ownerId: owner,
    friendUserIds: [owner, ...members],
    isHousehold: opts.isHousehold ?? true,
  });
  let soloId: string | null = null;
  if (opts.soloHousehold) {
    soloId = `solo${tag}${RUN}`;
    await db.doc(`households/${soloId}`).set({
      name: "Vårt hushåll",
      members: [{ userId: owner, permission: "admin", addedAt: ts() }],
      memberUserIds: [owner],
      memberPermissions: { [owner]: "admin" },
      createdBy: owner,
      createdAt: ts(),
      updatedAt: ts(),
      schemaVersion: 1,
    });
  }
  return { owner, groupId, members, soloId, ref: { ownerId: owner, groupId } };
}

function groupRef(owner: string, groupId: string) {
  return db.doc(`users/${owner}/friend_categories/${groupId}`);
}

async function household(id: string) {
  return (await db.doc(`households/${id}`).get()).data() ?? {};
}

async function share(householdId: string, uid: string) {
  const ref = db.doc(`household_allergen_shares/${householdId}_${uid}`);
  await ref.set({
    householdId, userId: uid, trackedAllergens: ["jordnötter"],
    trackedDietary: [], includeUnknownInMenu: false, consentGranted: true,
    consentVersion: "v1", consentGrantedAt: ts(),
  });
  return ref;
}

const YEAR = new Date().getUTCFullYear();

/** Auth double: every listed uid carries the age claim. */
function claimed(uids: string[]) {
  return {
    getUser: async (uid: string) => {
      if (!uids.includes(uid)) {
        throw Object.assign(new Error("no user"), { code: "auth/user-not-found" });
      }
      return { uid, disabled: false, customClaims: { ageCompliant: true } };
    },
  };
}

/**
 * Hushållet (villkor 13): the owner of a household group with a linked chat
 * is about to erase their account. [kinds] is each member's age, in the order
 * they joined the household.
 */
async function erasureFixture(tag: string, kinds: Array<"adult" | "teen">) {
  const s = await seed(tag, kinds.length, { soloHousehold: true });
  for (const m of s.members) await joinGroupHouseholdWithDeps(db, m, s.ref);
  const hid = s.soloId!;
  // Distinct join times, in member order, so tenure decides deterministically.
  const h = await household(hid);
  await db.doc(`households/${hid}`).update({
    members: (h.members as Array<{ userId: string }>).map((m) => ({
      ...m,
      addedAt: Timestamp.fromMillis(1_700_000_000_000 +
        (m.userId === s.owner ? 0 : 1 + s.members.indexOf(m.userId)) * 60_000),
    })),
  });
  for (const [i, m] of s.members.entries()) {
    await db.doc(`users/${m}`).set(kinds[i] === "adult" ?
      { birthYear: YEAR - 40, isMinor: false } :
      { birthYear: YEAR - 16, isMinor: true });
  }
  const all = [s.owner, ...s.members];
  const chatId = `chat${tag}${RUN}`;
  const conv = `conv${tag}${RUN}`;
  await db.doc(`chat_groups/${chatId}`).set({
    name: "Fredagsmiddag", memberIds: all, adminIds: [s.owner],
    createdBy: s.owner, conversationId: conv,
    sourceCategoryId: s.groupId, sourceCategoryOwnerId: s.owner,
    memberAddedBy: Object.fromEntries(all.map((m) => [m, s.owner])),
    memberDisplayNames: Object.fromEntries(all.map((m) => [m, m])),
  });
  await db.doc(`conversations/${conv}`).set({
    participantIds: all, groupId: chatId, isGroup: true,
    memberSince: Object.fromEntries(all.map((m) => [m, ts()])),
  });
  await linkGroupHouseholdChat(db, s.ref);
  const shares = await Promise.all(all.map((m) => share(hid, m)));
  await db.doc(`diner_profiles/diner${tag}${RUN}`).set({
    householdId: hid, name: "Ella", createdBy: s.owner,
  });
  const rating = (id: string, memberId: string, enteredByUid: string) =>
    db.doc(`family_ratings/${id}${tag}${RUN}`).set({
      householdId: hid, recipeId: "r1", memberId, enteredByUid, stars: 4,
    });
  await rating("mine", s.owner, s.owner);
  await rating("proxy", `diner${tag}${RUN}`, s.owner);
  await rating("theirs", s.members[0], s.members[0]);
  await db.doc(`households/${hid}/weeks/2026-W50`).set({
    entries: [{ id: "e1", day: "mon", slot: "middag", proposedBy: s.owner }],
    contributorUserIds: [s.owner, s.members[0]],
  });
  return {
    ...s, hid, chatId, conv, all, shares,
    auth: claimed(all),
    diner: `diner_profiles/diner${tag}${RUN}`,
    mine: `family_ratings/mine${tag}${RUN}`,
    proxy: `family_ratings/proxy${tag}${RUN}`,
    theirs: `family_ratings/theirs${tag}${RUN}`,
  };
}

async function snapshotOf(f: Awaited<ReturnType<typeof erasureFixture>>) {
  const read = async (path: string) =>
    (await db.doc(path).get()).data() ?? null;
  return JSON.stringify([
    await read(`households/${f.hid}`), await read(f.diner),
    await read(f.proxy), await read(f.theirs), await read(`chat_groups/${f.chatId}`),
    await read(`conversations/${f.conv}`),
  ]);
}

async function ownerErasureScenarios(): Promise<void> {
  {
    // The handover, then every handler in its worst order.
    const f = await erasureFixture("hoA", ["teen", "adult", "adult"]);
    const [teen, anna] = f.members;
    const ok = await handOverErasedOwnersHouseholdGroups(db, f.owner, { auth: f.auth });
    check("owner erased: the step succeeds", ok === true);

    // (a) the trigger on the new path, right after the handover.
    const onNew = await reconcileGroupHousehold(db, { ownerId: anna, groupId: f.groupId });
    // (b) the chat link re-synced right after the handover.
    await linkGroupHouseholdChat(db, { ownerId: anna, groupId: f.groupId });
    // The trigger on the old path (its delete), then tier 1 and tier 2.
    const onOld = await reconcileGroupHousehold(db, f.ref);
    await deleteFamilyData(db, f.owner, f.auth);
    await deleteChatGroupMemberships(db, f.owner);
    const tier2 = await reconcileGroupHousehold(db, f.ref);

    const h = await household(f.hid);
    check("owner erased: the new-path trigger removes nobody",
      JSON.stringify(onNew.householdIds) === JSON.stringify([f.hid]) &&
        onNew.removed.length === 0 && onNew.unlinked === false,
      JSON.stringify(onNew));
    check("owner erased: the old-path and tier-2 triggers find nothing",
      onOld.householdIds.length === 0 && tier2.householdIds.length === 0);
    check("owner erased: the teen with the claim is skipped; the longest adult owns it",
      h.createdBy === anna && h.sourceGroupOwnerId === anna &&
        h.memberPermissions[anna] === "admin" &&
        (await groupRef(anna, f.groupId).get()).exists,
      JSON.stringify(h));
    check("owner erased: chat link kept on both sides",
      h.conversationId === f.conv &&
        (await db.doc(`conversations/${f.conv}`).get()).get("householdId") === f.hid,
      JSON.stringify(h));
    check("owner erased: the erased uid is out of the household and its share gone",
      !h.memberUserIds.includes(f.owner) && !(f.owner in h.memberPermissions) &&
        !(h.members as Array<{ userId: string }>).some((m) => m.userId === f.owner) &&
        !(await f.shares[0].get()).exists && (await f.shares[1].get()).exists,
      JSON.stringify(h));
    check("owner erased: everyone else stays",
      JSON.stringify([...h.memberUserIds].sort()) ===
        JSON.stringify([...f.members].sort()));
    check("owner erased: diner profile follows the new owner; own rating gone; " +
      "proxy scrubbed; others' rating kept",
      (await db.doc(f.diner).get()).get("createdBy") === h.createdBy &&
        !(await db.doc(f.mine).get()).exists &&
        (await db.doc(f.proxy).get()).get("enteredByUid") === "deleted" &&
        (await db.doc(f.theirs).get()).exists);
    const week = (await db.doc(`households/${f.hid}/weeks/2026-W50`).get()).data();
    check("owner erased: the week no longer names the erased uid",
      !JSON.stringify(week).includes(f.owner), JSON.stringify(week));
    const chat = (await db.doc(`chat_groups/${f.chatId}`).get()).data() ?? {};
    check("owner erased: the chat names the erased uid nowhere it is checked",
      !chat.memberIds.includes(f.owner) && !chat.adminIds.includes(f.owner) &&
        chat.createdBy === anna && !(chat.departedUserIds ?? []).includes(f.owner) &&
        chat.adminIds.includes(anna),
      JSON.stringify(chat));
    check("owner erased: the teen's seat is not handed to a non-friend",
      chat.memberAddedBy?.[teen] === f.owner, JSON.stringify(chat.memberAddedBy));
    const rows = await db.collection("messages")
      .where("conversationId", "==", f.conv).get();
    check("owner erased: no chat line about the erased owner", rows.empty);

    // (d) a retry changes nothing.
    const before = await snapshotOf(f);
    const again = await handOverErasedOwnersHouseholdGroups(db, f.owner, { auth: f.auth });
    await deleteFamilyData(db, f.owner, f.auth);
    check("owner erased: a retry is a no-op", again === true &&
      before === await snapshotOf(f));
  }

  {
    // The first adult already owns a group with the same id.
    const f = await erasureFixture("hoB", ["adult", "adult"]);
    const [anna, bo] = f.members;
    await groupRef(anna, f.groupId).set({ name: "Annas", ownerId: anna, friendUserIds: [anna] });
    await handOverErasedOwnersHouseholdGroups(db, f.owner, { auth: f.auth });
    const h = await household(f.hid);
    check("id taken: the next adult takes over",
      h.createdBy === bo && h.sourceGroupOwnerId === bo, JSON.stringify(h));
    check("id taken: the diner profile names the household's createdBy",
      (await db.doc(f.diner).get()).get("createdBy") === h.createdBy);
  }

  {
    // Killed after the cleanup, before the handover: the next run finishes.
    const f = await erasureFixture("hoC", ["adult", "adult"]);
    const choice = await chooseNewOwner(db, f.auth, f.owner, await household(f.hid));
    await removeErasedFromGroupChats(db, f.owner, choice.newOwner, choice.chats);
    await scrubErasedUidFromHousehold(db, f.hid, f.owner, async () => choice.newOwner);
    const half = await household(f.hid);
    check("killed mid-step: still linked to the erased owner, uid still a member",
      half.sourceGroupOwnerId === f.owner && half.memberUserIds.includes(f.owner));
    // The tier-2 trigger cannot run in between: a timeout ends the run first.
    const ok = await handOverErasedOwnersHouseholdGroups(db, f.owner, { auth: f.auth });
    const h = await household(f.hid);
    check("killed mid-step: the next run hands over to the same adult",
      ok === true && h.createdBy === choice.newOwner &&
        !h.memberUserIds.includes(f.owner) && h.conversationId === f.conv,
      JSON.stringify(h));
  }

  {
    // Only children remain: kept without its group, nobody owns it.
    const f = await erasureFixture("hoD", ["teen", "teen"]);
    const ok = await handOverErasedOwnersHouseholdGroups(db, f.owner, { auth: f.auth });
    let h = await household(f.hid);
    check("children only: unlinked on both sides, createdBy \"deleted\", no admin",
      ok === true && !("sourceGroupId" in h) && !("conversationId" in h) &&
        h.createdBy === "deleted" &&
        Object.entries(h.memberPermissions)
          .every(([id, p]) => id === f.owner || p !== "admin") &&
        !("householdId" in ((await db.doc(`conversations/${f.conv}`).get()).data() ?? {})),
      JSON.stringify(h));
    // (c) tier 2 deletes the group and its trigger runs before tier 1.
    await groupRef(f.owner, f.groupId).delete();
    const tier2 = await reconcileGroupHousehold(db, f.ref);
    check("children only: the tier-2 trigger removes no other member",
      tier2.removed.length === 0 && tier2.householdIds.length === 0);
    await deleteFamilyData(db, f.owner, f.auth);
    h = await household(f.hid);
    check("children only: tier 1 removes the erased uid and keeps both children",
      JSON.stringify([...h.memberUserIds].sort()) ===
        JSON.stringify([...f.members].sort()) && h.createdBy === "deleted" &&
        (await db.doc(f.diner).get()).get("createdBy") === "deleted",
      JSON.stringify(h));
    const before = await snapshotOf(f);
    await handOverErasedOwnersHouseholdGroups(db, f.owner, { auth: f.auth });
    await deleteFamilyData(db, f.owner, f.auth);
    check("children only: a retry is a no-op", before === await snapshotOf(f));
  }

  {
    // The handover core refuses after the erased owner already left the
    // chat, which they alone administered.
    const f = await erasureFixture("hoF", ["teen", "adult"]);
    const anna = f.members[1];
    const ok = await handOverErasedOwnersHouseholdGroups(db, f.owner, {
      auth: f.auth,
      handOver: async () => {
        throw Object.assign(new Error("refused"), { code: "failed-precondition" });
      },
    });
    await deleteFamilyData(db, f.owner, f.auth);
    await deleteChatGroupMemberships(db, f.owner);
    const chat = (await db.doc(`chat_groups/${f.chatId}`).get()).data() ?? {};
    const h = await household(f.hid);
    check("failed handover: the household is unlinked to the chosen adult",
      ok === true && h.createdBy === anna && !("sourceGroupId" in h),
      JSON.stringify(h));
    // The seats nobody took over are `eraseSeatedBy`'s, not run here.
    check("failed handover: the chat has an admin; the erased uid is out of " +
      "memberIds, adminIds, createdBy and departedUserIds",
      JSON.stringify(chat.adminIds) === JSON.stringify([anna]) &&
        chat.createdBy === anna && !chat.memberIds.includes(f.owner) &&
        !(chat.departedUserIds ?? []).includes(f.owner) &&
        !(f.owner in (chat.memberDisplayNames ?? {})),
      JSON.stringify(chat));
  }

  {
    // The owner had already left the chat, leaving a tombstone.
    const f = await erasureFixture("hoG", ["teen", "adult"]);
    const anna = f.members[1];
    await db.doc(`chat_groups/${f.chatId}`).update({
      memberIds: f.members, adminIds: [anna], departedUserIds: [f.owner],
    });
    const ok = await handOverErasedOwnersHouseholdGroups(db, f.owner, { auth: f.auth });
    const chat = (await db.doc(`chat_groups/${f.chatId}`).get()).data() ?? {};
    check("left the chat before: the handover clears the tombstone before tier 1",
      ok === true && !(chat.departedUserIds ?? []).includes(f.owner) &&
        (await household(f.hid)).sourceGroupOwnerId === anna,
      JSON.stringify(chat));
  }

  {
    // An open report on the group: no handover, kept without its group.
    const f = await erasureFixture("hoE", ["teen", "adult"]);
    const anna = f.members[1];
    await db.collection("reports").doc().set({
      contentType: "group", contentId: f.groupId, contentOwnerId: f.owner,
      status: "new",
    });
    await handOverErasedOwnersHouseholdGroups(db, f.owner, { auth: f.auth });
    await groupRef(f.owner, f.groupId).delete();
    const tier2 = await reconcileGroupHousehold(db, f.ref);
    await deleteFamilyData(db, f.owner, f.auth);
    const h = await household(f.hid);
    check("open report: kept unlinked, the adult owns it as admin, nobody removed",
      tier2.removed.length === 0 && !("sourceGroupId" in h) &&
        h.createdBy === anna && h.memberPermissions[anna] === "admin" &&
        JSON.stringify([...h.memberUserIds].sort()) ===
          JSON.stringify([...f.members].sort()),
      JSON.stringify(h));
  }
}

/** [db] where no transaction may write a household, as in a long outage. */
function householdWritesRefused(): typeof db {
  return new Proxy(db, {
    get(target, key) {
      if (key === "runTransaction") {
        return (fn: (tx: unknown) => Promise<unknown>) =>
          target.runTransaction((tx) => fn(new Proxy(tx, {
            get(inner, txKey) {
              const value = Reflect.get(inner, txKey);
              if (typeof value !== "function") return value;
              return (...args: unknown[]) => {
                const path = (args[0] as { path?: string })?.path ?? "";
                if (txKey === "update" && /^households\/[^/]+$/.test(path)) {
                  throw Object.assign(new Error("household refused"),
                    { code: "failed-precondition" });
                }
                return value.apply(inner, args);
              };
            },
          })));
      }
      const value = Reflect.get(target, key);
      return typeof value === "function" ? value.bind(target) : value;
    },
  });
}

/** The group is gone with its owner while the household is still linked. */
async function vanishedGroupScenarios(): Promise<void> {
  const groupOf = async (f: { owner: string; groupId: string }) =>
    (await groupRef(f.owner, f.groupId).get()).data();
  const mark = (uid: string, startedAtMs = Date.now()) =>
    db.doc(`erasures_in_progress/${uid}`).set({ startedAtMs });
  const without = (f: { all: string[]; owner: string }) =>
    f.all.filter((m) => m !== f.owner).sort().join();
  const membersIn = async (hid: string) =>
    [...((await household(hid)).memberUserIds ?? [])].sort().join();

  {
    // The whole erasure, every household write refused, then the trigger.
    const f = await erasureFixture("vgA", ["adult", "teen"]);
    const before = await groupOf(f);
    const outcome = await runAccountDeletionWithDeps({
      db: householdWritesRefused(),
      auth: { ...f.auth, deleteUser: async () => undefined },
      storage: { bucket: () => ({
        deleteFiles: async () => undefined, getFiles: async () => [[]],
      }) },
    }, f.owner, "a@example.com", "test");
    const h = await household(f.hid);
    check("vanished: the erasure reports the household as not done",
      outcome.success === false, JSON.stringify(outcome));
    check("vanished: precondition, group gone and household still linked",
      (await groupOf(f)) === undefined && h.sourceGroupId === f.groupId,
      JSON.stringify(h));

    await reconcileLinked(db, f.auth, f.ref, before, undefined);

    const after = await household(f.hid);
    check("vanished: everybody but the erased owner is still a member",
      await membersIn(f.hid) === without(f), JSON.stringify(after));
    check("vanished: their allergen shares are untouched",
      (await f.shares[1].get()).exists && (await f.shares[2].get()).exists);
    check("vanished: the household has no group and an adult owner",
      after.sourceGroupId === undefined &&
        after.sourceGroupOwnerId === undefined &&
        after.createdBy === f.members[0] &&
        after.memberPermissions[f.members[0]] === "admin",
      JSON.stringify(after));
    check("vanished: the erased uid is nowhere in the household",
      !JSON.stringify(after).includes(f.owner), JSON.stringify(after));

    await reconcileLinked(db, f.auth, f.ref, before, undefined);
    check("vanished: a second delivery changes nothing",
      JSON.stringify(await household(f.hid)) === JSON.stringify(after));
  }

  {
    // Somebody already off the group's list, whose own event came late.
    const f = await erasureFixture("vgB", ["adult", "adult"]);
    const before = { ...(await groupOf(f)),
      friendUserIds: [f.owner, f.members[0]] };
    await groupRef(f.owner, f.groupId).delete();
    await mark(f.owner);
    await reconcileLinked(db, f.auth, f.ref, before, undefined);
    check("vanished: who had left the group goes out, with their share",
      await membersIn(f.hid) === f.members[0] &&
        !(await f.shares[2].get()).exists && (await f.shares[1].get()).exists,
      JSON.stringify(await household(f.hid)));
  }

  {
    // Auth fails on the first try; the retry finishes the owner's removal.
    const f = await erasureFixture("vgC", ["adult"]);
    const before = await groupOf(f);
    await groupRef(f.owner, f.groupId).delete();
    await mark(f.owner);
    const down = { getUser: async () => {
      throw Object.assign(new Error("down"), { code: "auth/internal-error" });
    } };
    let threw = false;
    try {
      await reconcileLinked(db, down, f.ref, before, undefined);
    } catch {
      threw = true;
    }
    check("vanished: Auth down throws, so the event is retried", threw);
    check("vanished: and the other member is still in",
      (await household(f.hid)).memberUserIds.includes(f.members[0]));
    await reconcileLinked(db, f.auth, f.ref, before, undefined);
    const h = await household(f.hid);
    check("vanished: the retry takes the erased owner out",
      await membersIn(f.hid) === without(f) && h.createdBy === f.members[0],
      JSON.stringify(h));
  }

  {
    // No marker, but the account no longer exists.
    const f = await erasureFixture("vgD", ["adult"]);
    const before = await groupOf(f);
    await groupRef(f.owner, f.groupId).delete();
    await reconcileLinked(db, claimed(f.members), f.ref, before, undefined);
    check("vanished: an owner without an account counts as erased",
      await membersIn(f.hid) === without(f),
      JSON.stringify(await household(f.hid)));
  }

  {
    // No marker and Auth down: nobody is taken out on a guess.
    const f = await erasureFixture("vgE", ["adult"]);
    const before = await groupOf(f);
    await groupRef(f.owner, f.groupId).delete();
    const kept = JSON.stringify(await household(f.hid));
    await expectThrows("vanished: an unknown owner is not judged", () =>
      reconcileLinked(db, { getUser: async () => {
        throw Object.assign(new Error("down"), { code: "auth/internal-error" });
      } }, f.ref, before, undefined), "auth/internal-error");
    check("vanished: and nothing was written",
      JSON.stringify(await household(f.hid)) === kept);

    // The same group deleted by an owner who keeps the account.
    await reconcileLinked(db, f.auth, f.ref, before, undefined);
    check("vanished: an owner who deletes the group ends the household",
      await membersIn(f.hid) === f.owner && !(await f.shares[1].get()).exists,
      JSON.stringify(await household(f.hid)));
  }

  {
    // A handover moved the group: the owner's other household is not touched.
    const f = await erasureFixture("vgF", ["adult"]);
    const before = await groupOf(f);
    await db.doc(`households/${f.hid}`).update({
      sourceGroupOwnerId: f.members[0], createdBy: f.members[0],
    });
    await groupRef(f.owner, f.groupId).delete();
    await db.doc(`group_moves/${f.groupId}`).set({ movedAt: ts() });
    await mark(f.owner);
    const kept = JSON.stringify(await household(f.hid));
    await reconcileLinked(db, f.auth, f.ref, before, undefined);
    check("vanished: a moved group is left to the erasure itself",
      JSON.stringify(await household(f.hid)) === kept);
  }
}

async function run_(): Promise<void> {
  console.log("group household integration tests (BUT-2267)\n");

  {
    const s = await seed("join", 2, { soloHousehold: true });
    const res = await joinGroupHouseholdWithDeps(db, s.members[0], s.ref);
    check("join: reuses the owner's unlinked household",
      res.householdId === s.soloId && res.alreadyMember === false,
      JSON.stringify(res));
    const h = await household(s.soloId!);
    check("join: member added as view, owner kept as admin",
      JSON.stringify(h.memberUserIds) ===
        JSON.stringify([s.owner, s.members[0]]) &&
        h.memberPermissions[s.members[0]] === "view" &&
        h.memberPermissions[s.owner] === "admin" &&
        h.members.length === 2 && h.members[1].userId === s.members[0] &&
        h.members[1].permission === "view",
      JSON.stringify(h));
    check("join: household linked to the group",
      h.sourceGroupId === s.groupId && h.sourceGroupOwnerId === s.owner &&
        h.createdBy === s.owner);

    const again = await joinGroupHouseholdWithDeps(db, s.members[0], s.ref);
    check("join again: same household, alreadyMember",
      again.householdId === s.soloId && again.alreadyMember === true);
    check("join again: no duplicate member",
      (await household(s.soloId!)).memberUserIds.length === 2);

    const second = await joinGroupHouseholdWithDeps(db, s.members[1], s.ref);
    check("second member joins the same linked household",
      second.householdId === s.soloId &&
        (await household(s.soloId!)).memberUserIds.length === 3);
  }

  {
    const s = await seed("fresh", 1);
    const res = await joinGroupHouseholdWithDeps(db, s.members[0], s.ref);
    const h = await household(res.householdId);
    check("join with no owner household: creates one owned by the owner",
      h.createdBy === s.owner && h.memberPermissions?.[s.owner] === "admin" &&
        h.memberPermissions?.[s.members[0]] === "view" &&
        h.sourceGroupId === s.groupId && !res.householdId.includes("_"),
      JSON.stringify(h));
  }

  {
    const s = await seed("refuse", 1, { soloHousehold: true });
    const stranger = `stranger${RUN}`;
    await expectThrows("non-member refused",
      () => joinGroupHouseholdWithDeps(db, stranger, s.ref),
      "permission-denied");
    await expectThrows("missing group refused with the same answer",
      () => joinGroupHouseholdWithDeps(db, s.members[0],
        { ownerId: s.owner, groupId: `ghost${RUN}` }),
      "permission-denied");
    await expectThrows("owner cannot join their own group",
      () => joinGroupHouseholdWithDeps(db, s.owner, s.ref),
      "invalid-argument");
    // A group doc under the owner's path naming someone else as owner.
    await groupRef(s.owner, `borrowed${RUN}`).set({
      ownerId: stranger, friendUserIds: [s.members[0]], isHousehold: true,
    });
    await expectThrows("group whose ownerId is not the path owner refused",
      () => joinGroupHouseholdWithDeps(db, s.members[0],
        { ownerId: s.owner, groupId: `borrowed${RUN}` }),
      "permission-denied");
    check("refused joins wrote nothing",
      (await household(s.soloId!)).memberUserIds.length === 1);
  }

  {
    const s = await seed("unmarked", 1, {
      isHousehold: false, soloHousehold: true,
    });
    await expectThrows("unmarked group refused",
      () => joinGroupHouseholdWithDeps(db, s.members[0], s.ref),
      "failed-precondition");
    check("unmarked refusal wrote nothing",
      (await household(s.soloId!)).memberUserIds.length === 1);
  }

  {
    // Which of the owner's households a first join may take over: only one
    // the owner created, administers and has not linked to another group.
    const s = await seed("pick", 1);
    const base = {
      name: "x", createdAt: ts(), updatedAt: ts(), schemaVersion: 1,
    };
    const otherAdmin = `otheradmin${RUN}`;
    await db.doc(`households/pickA${RUN}`).set({
      ...base, createdBy: otherAdmin,
      members: [], memberUserIds: [otherAdmin, s.owner],
      memberPermissions: { [otherAdmin]: "admin", [s.owner]: "admin" },
    });
    await db.doc(`households/pickB${RUN}`).set({
      ...base, createdBy: s.owner,
      members: [], memberUserIds: [s.owner],
      memberPermissions: { [s.owner]: "admin" },
      sourceGroupOwnerId: s.owner, sourceGroupId: `othergroup${RUN}`,
    });
    // Created by the owner but no longer administered by them.
    await db.doc(`households/pickC${RUN}`).set({
      ...base, createdBy: s.owner,
      members: [], memberUserIds: [otherAdmin, s.owner],
      memberPermissions: { [otherAdmin]: "admin", [s.owner]: "view" },
    });
    const res = await joinGroupHouseholdWithDeps(db, s.members[0], s.ref);
    check("join: never takes over a household someone else created, one the " +
      "owner does not administer, or one linked to another group",
    res.householdId === householdIdForGroup(s.ref),
    res.householdId);
  }

  {
    // The deterministic id taken by a document that is not this group's
    // household: refused rather than written into.
    const s = await seed("squat", 1);
    const squatter = `squatter${RUN}`;
    await db.doc(`households/${householdIdForGroup(s.ref)}`).set({
      name: "x", members: [], memberUserIds: [squatter],
      memberPermissions: { [squatter]: "admin" }, createdBy: squatter,
      createdAt: ts(), updatedAt: ts(),
    });
    await expectThrows("join: a squatted household id is refused",
      () => joinGroupHouseholdWithDeps(db, s.members[0], s.ref),
      "failed-precondition");
    check("join: the squatted document is untouched",
      JSON.stringify(
        (await household(householdIdForGroup(s.ref))).memberUserIds) ===
        JSON.stringify([squatter]));

    // The owner's own document at that id, linked to a DIFFERENT group, is
    // not this group's household either.
    const o = await seed("squat2", 1);
    await db.doc(`households/${householdIdForGroup(o.ref)}`).set({
      name: "x", members: [], memberUserIds: [o.owner],
      memberPermissions: { [o.owner]: "admin" }, createdBy: o.owner,
      createdAt: ts(), updatedAt: ts(),
      sourceGroupOwnerId: o.owner, sourceGroupId: `elsewhere${RUN}`,
    });
    await expectThrows("join: the id holding another group's household is " +
      "refused",
    () => joinGroupHouseholdWithDeps(db, o.members[0], o.ref),
    "failed-precondition");
  }

  {
    // A household someone else created that names this group must not be
    // joined into: the link only counts when the group's owner created it.
    const s = await seed("forged", 1);
    const forger = `forger${RUN}`;
    await db.doc(`households/forged${RUN}`).set({
      name: "x", members: [], memberUserIds: [forger],
      memberPermissions: { [forger]: "admin" }, createdBy: forger,
      createdAt: ts(), updatedAt: ts(),
      sourceGroupOwnerId: s.owner, sourceGroupId: s.groupId,
    });
    const res = await joinGroupHouseholdWithDeps(db, s.members[0], s.ref);
    check("forged link ignored by join", res.householdId !== `forged${RUN}` &&
      !(await household(`forged${RUN}`)).memberUserIds.includes(s.members[0]));
    await groupRef(s.owner, s.groupId).update({ friendUserIds: [s.owner] });
    await reconcileGroupHousehold(db, s.ref);
    check("forged link ignored by the trigger",
      (await household(`forged${RUN}`)).memberUserIds.includes(forger));
  }

  {
    const s = await seed("cap", MAX_HOUSEHOLD_MEMBERS, { soloHousehold: true });
    for (let i = 0; i < MAX_HOUSEHOLD_MEMBERS - 1; i++) {
      await joinGroupHouseholdWithDeps(db, s.members[i], s.ref);
    }
    check("cap: household filled to the cap",
      (await household(s.soloId!)).memberUserIds.length === MAX_HOUSEHOLD_MEMBERS);
    try {
      await joinGroupHouseholdWithDeps(
        db, s.members[MAX_HOUSEHOLD_MEMBERS - 1], s.ref);
      check("cap: one more join refused", false, "expected a throw");
    } catch (err) {
      const { code, message } = err as { code?: string; message?: string };
      check("cap: one more join refused as household-full",
        code === "failed-precondition" && message === "household-full",
        `code=${code} message=${message}`);
    }
  }

  {
    // The trigger: removal from the group.
    const s = await seed("remove", 2, { soloHousehold: true });
    await joinGroupHouseholdWithDeps(db, s.members[0], s.ref);
    await joinGroupHouseholdWithDeps(db, s.members[1], s.ref);
    const gone = await share(s.soloId!, s.members[0]);
    const kept = await share(s.soloId!, s.members[1]);
    const ownerShare = await share(s.soloId!, s.owner);

    await groupRef(s.owner, s.groupId)
      .update({ friendUserIds: [s.owner, s.members[1]] });
    const res = await reconcileGroupHousehold(db, s.ref);
    const h = await household(s.soloId!);
    check("removal: departed member out of the household",
      JSON.stringify(h.memberUserIds) ===
        JSON.stringify([s.owner, s.members[1]]) &&
        !(s.members[0] in h.memberPermissions) &&
        h.members.every((m: { userId: string }) => m.userId !== s.members[0]),
      JSON.stringify(h));
    check("removal: departed member's share deleted",
      !(await gone.get()).exists && res.removed.length === 1);
    check("removal: remaining member's share untouched",
      (await kept.get()).exists);
    check("removal: owner's share untouched", (await ownerShare.get()).exists);
    check("removal: link kept while the group is a household",
      h.sourceGroupId === s.groupId);

    const quiet = await reconcileGroupHousehold(db, s.ref);
    check("reconcile with nothing to do removes nothing",
      quiet.removed.length === 0 && quiet.unlinked === false);
  }

  {
    // The trigger: un-marking the group.
    const s = await seed("unmark", 2, { soloHousehold: true });
    await joinGroupHouseholdWithDeps(db, s.members[0], s.ref);
    await joinGroupHouseholdWithDeps(db, s.members[1], s.ref);
    const a = await share(s.soloId!, s.members[0]);
    const b = await share(s.soloId!, s.members[1]);
    const ownerShare = await share(s.soloId!, s.owner);

    await groupRef(s.owner, s.groupId).update({ isHousehold: false });
    const res = await reconcileGroupHousehold(db, s.ref);
    const h = await household(s.soloId!);
    check("un-mark: every non-owner removed, owner stays admin",
      JSON.stringify(h.memberUserIds) === JSON.stringify([s.owner]) &&
        h.memberPermissions[s.owner] === "admin" &&
        Object.keys(h.memberPermissions).length === 1 &&
        h.members.length === 1,
      JSON.stringify(h));
    check("un-mark: their shares deleted",
      !(await a.get()).exists && !(await b.get()).exists);
    check("un-mark: owner's share untouched", (await ownerShare.get()).exists);
    check("un-mark: link dropped",
      !("sourceGroupId" in h) && !("sourceGroupOwnerId" in h) &&
        res.unlinked === true);
  }

  {
    // The trigger: the group deleted.
    const s = await seed("delete", 1, { soloHousehold: true });
    await joinGroupHouseholdWithDeps(db, s.members[0], s.ref);
    const a = await share(s.soloId!, s.members[0]);
    await groupRef(s.owner, s.groupId).delete();
    await reconcileGroupHousehold(db, s.ref);
    const h = await household(s.soloId!);
    check("group deleted: member removed and share deleted",
      JSON.stringify(h.memberUserIds) === JSON.stringify([s.owner]) &&
        !(await a.get()).exists,
      JSON.stringify(h));
  }

  {
    // The deployed trigger's wrapper: which writes reach the reconcile.
    const fire = async (
      s: { owner: string; groupId: string },
      before: Record<string, unknown> | undefined,
      after: Record<string, unknown> | undefined,
    ) => onHouseholdGroupWritten.run({
      params: { ownerId: s.owner, groupId: s.groupId },
      data: {
        before: { data: () => before },
        after: { data: () => after },
      },
    });

    const s = await seed("wrapper", 2, { soloHousehold: true });
    await joinGroupHouseholdWithDeps(db, s.members[0], s.ref);
    await joinGroupHouseholdWithDeps(db, s.members[1], s.ref);

    // A write to a group that neither was nor is a household is skipped
    // without a read. Staged with the group un-marked behind the trigger's
    // back, so a reconcile WOULD act if it ran.
    await groupRef(s.owner, s.groupId).update({ isHousehold: false });
    await fire(s, { isHousehold: false }, { isHousehold: false });
    check("wrapper: a non-household write does not reconcile",
      (await household(s.soloId!)).memberUserIds.length === 3);

    // Un-marking is a write whose AFTER is not a household: the BEFORE side
    // is what brings it in.
    await fire(s, { isHousehold: true }, { isHousehold: false });
    const h = await household(s.soloId!);
    check("wrapper: un-marking reconciles",
      JSON.stringify(h.memberUserIds) === JSON.stringify([s.owner]),
      JSON.stringify(h));

    const t = await seed("wrapper2", 1, { soloHousehold: true });
    await joinGroupHouseholdWithDeps(db, t.members[0], t.ref);
    await groupRef(t.owner, t.groupId).update({ friendUserIds: [t.owner] });
    await fire(t, { isHousehold: true }, { isHousehold: true });
    check("wrapper: a member removed from a household group is reconciled",
      JSON.stringify((await household(t.soloId!)).memberUserIds) ===
        JSON.stringify([t.owner]));
  }

  await ownerErasureScenarios();
  await vanishedGroupScenarios();

  console.log(`\n${run - failed}/${run} passed` +
    (failed ? `, ${failed} failed` : ""));
  if (failed > 0) process.exit(1);
}

run_().catch((err) => {
  console.error(err);
  process.exit(1);
});
