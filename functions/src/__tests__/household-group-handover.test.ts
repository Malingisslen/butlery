/**
 * Hushållet (villkor 13): the account-deletion step that hands an erased
 * owner's household group over (`account/cascade/group-handover.ts`), on the
 * in-memory Firestore: who is chosen, who is skipped, what is cleaned before
 * the handover, and the unlink when nobody can take over. The handover core
 * itself is replaced by a recorder here; it runs for real in
 * group-household.integration.test.ts.
 *
 * Run with: npx ts-node src/__tests__/household-group-handover.test.ts
 */

import { FieldValue, Timestamp } from "firebase-admin/firestore";
import { FakeFirestore } from "./_account-deletion-cascade-fake-firestore";
import { UID, asDb, check, finishSuite } from "./_account-deletion-cascade-test-seeds";
import { deleteFamilyData } from "../account/cascade/family";
import { MAX_HANDOVER_CANDIDATES } from "../account/cascade/group-handover-candidates";
import {
  MAX_OWNED_GROUP_HOUSEHOLDS,
  handOverErasedOwnersHouseholdGroups,
  settleChatAfterFailedHandover,
} from "../account/cascade/group-handover";
import {
  NO_HOUSEHOLD_OWNER,
  isAdultProfile,
} from "../account/cascade/household-successor";

const GID = "g1";
const HID = "hh1";
const CONV = "conv1";
const CHAT = "chat1";
const YEAR = new Date().getUTCFullYear();

interface AuthRecord {
  ageCompliant?: boolean;
  disabled?: boolean;
}

/** An Auth double: absent uids are `auth/user-not-found`. */
function fakeAuth(records: Record<string, AuthRecord>) {
  return {
    getUser: async (uid: string) => {
      const r = records[uid];
      if (!r) {
        throw Object.assign(new Error("no user"), { code: "auth/user-not-found" });
      }
      return {
        uid,
        disabled: r.disabled === true,
        customClaims: { ageCompliant: r.ageCompliant === true },
      };
    },
  } as unknown as import("firebase-admin/auth").Auth;
}

interface HandOverCall {
  callerUid: string;
  groupId: string;
  newOwnerId: string;
  options: { writeSystemMessage?: boolean };
  /** What the store held when the core was called. */
  chatMembers: unknown;
  dinerCreatedBy: unknown;
  ownRatingLeft: boolean;
}

function recorder(db: FakeFirestore, fail = false) {
  const calls: HandOverCall[] = [];
  const handOver = async (
    _db: unknown,
    callerUid: string,
    request: { groupId: string; newOwnerId: string },
    _deps: unknown,
    options: { writeSystemMessage?: boolean } = {},
  ) => {
    calls.push({
      callerUid,
      ...request,
      options,
      chatMembers: db.get(`chat_groups/${CHAT}`)?.memberIds,
      dinerCreatedBy: db.get("diner_profiles/ella")?.createdBy,
      ownRatingLeft: db.has("family_ratings/mine"),
    });
    if (fail) throw Object.assign(new Error("refused"), { code: "failed-precondition" });
    return {};
  };
  return { calls, handOver };
}

/** An adult account: claim and a birth year 18+ years back. */
function adult(db: FakeFirestore, uid: string, auth: Record<string, AuthRecord>) {
  db.set(`users/${uid}`, { birthYear: YEAR - 40 });
  auth[uid] = { ageCompliant: true };
}

function child(db: FakeFirestore, uid: string, auth: Record<string, AuthRecord>) {
  db.set(`users/${uid}`, { birthYear: YEAR - 16, isMinor: true });
  auth[uid] = { ageCompliant: true };
}

/**
 * The erased owner's group, its chat and the linked household. [members] in
 * joining order; each joined a minute after the previous.
 */
function seed(
  db: FakeFirestore,
  members: string[],
  opts: { addedAt?: Record<string, number | null> } = {},
) {
  const all = [UID, ...members];
  db.set(`users/${UID}/friend_categories/${GID}`, {
    ownerId: UID, friendUserIds: all, isHousehold: true, isDefault: false,
  });
  db.set(`chat_groups/${CHAT}`, {
    memberIds: all, adminIds: [UID], createdBy: UID, conversationId: CONV,
    sourceCategoryId: GID, sourceCategoryOwnerId: UID,
    memberAddedBy: Object.fromEntries(all.map((m) => [m, UID])),
  });
  db.set(`conversations/${CONV}`, {
    participantIds: all, householdId: HID, groupId: CHAT,
  });
  db.set(`households/${HID}`, {
    members: all.map((m, i) => {
      const at = opts.addedAt && m in opts.addedAt ? opts.addedAt[m] : i * 60000;
      return at === null ?
        { userId: m, permission: m === UID ? "admin" : "view" } :
        {
          userId: m,
          permission: m === UID ? "admin" : "view",
          addedAt: Timestamp.fromMillis(1_700_000_000_000 + at),
        };
    }),
    memberUserIds: all,
    memberPermissions: Object.fromEntries(
      all.map((m) => [m, m === UID ? "admin" : "view"])),
    createdBy: UID,
    sourceGroupId: GID,
    sourceGroupOwnerId: UID,
    conversationId: CONV,
  });
  db.set("diner_profiles/ella", { householdId: HID, createdBy: UID });
  db.set("family_ratings/mine", { householdId: HID, memberId: UID, enteredByUid: UID });
  db.set("family_ratings/proxy", { householdId: HID, memberId: "ella", enteredByUid: UID });
}

async function run(
  db: FakeFirestore,
  auth: Record<string, AuthRecord>,
  fail = false,
) {
  const rec = recorder(db, fail);
  const ok = await handOverErasedOwnersHouseholdGroups(
    asDb(db), UID, { auth: fakeAuth(auth), handOver: rec.handOver as never });
  return { ok, calls: rec.calls };
}

function unlinked(db: FakeFirestore): boolean {
  const h = db.get(`households/${HID}`);
  return h !== undefined && !("sourceGroupId" in h) &&
    !("sourceGroupOwnerId" in h) && !("conversationId" in h) &&
    !("householdId" in (db.get(`conversations/${CONV}`) ?? {}));
}

async function scenario_adultCheckMatchesTheRules(): Promise<void> {
  check("adult: 18 this year counts", isAdultProfile({ birthYear: YEAR - 18 }, YEAR));
  check("adult: a 17-year-old does not", !isAdultProfile({ birthYear: YEAR - 17 }, YEAR));
  check("adult: no birth year, isMinor false counts",
    isAdultProfile({ isMinor: false }, YEAR));
  check("adult: neither field is not adult (guest, old account)",
    !isAdultProfile({}, YEAR) && !isAdultProfile(undefined, YEAR));
  check("adult: the birth year wins over isMinor",
    !isAdultProfile({ birthYear: YEAR - 16, isMinor: false }, YEAR));
}

async function scenario_longestAdultTakesOverAfterCleanup(): Promise<void> {
  const db = new FakeFirestore();
  const auth: Record<string, AuthRecord> = {};
  // teen joined first, with the age claim; then two adults.
  child(db, "teen", auth);
  adult(db, "anna", auth);
  adult(db, "bo", auth);
  seed(db, ["teen", "anna", "bo"]);
  db.set(`chat_groups/${CHAT}`, {
    ...db.get(`chat_groups/${CHAT}`), departedUserIds: [UID],
  });

  const { ok, calls } = await run(db, auth);
  check("handover: step succeeds", ok === true);
  check("handover: a teen with the claim is skipped; the longest adult is chosen",
    calls.length === 1 && calls[0].newOwnerId === "anna",
    JSON.stringify(calls));
  check("handover: called as the erased owner for the linked group, no system message",
    calls[0]?.callerUid === UID && calls[0]?.groupId === GID &&
      calls[0]?.options.writeSystemMessage === false);
  check("handover: the erased uid was out of the chat before the handover",
    Array.isArray(calls[0]?.chatMembers) &&
      !(calls[0].chatMembers as string[]).includes(UID));
  check("handover: diner profile already named the new owner",
    calls[0]?.dinerCreatedBy === "anna");
  check("handover: the erased user's own rating was already gone",
    calls[0]?.ownRatingLeft === false);
  check("handover: proxy attribution scrubbed",
    db.get("family_ratings/proxy")?.enteredByUid === "deleted");
  const chat = db.get(`chat_groups/${CHAT}`);
  check("handover: erased uid out of the chat's admins",
    !(chat?.adminIds as string[]).includes(UID));
  check("handover: the erased uid's chat tombstone is gone",
    !(chat?.departedUserIds as string[] ?? []).includes(UID),
    JSON.stringify(chat?.departedUserIds));
}

async function scenario_tenureOrderAndTies(): Promise<void> {
  const db = new FakeFirestore();
  const auth: Record<string, AuthRecord> = {};
  for (const m of ["aaron", "amy", "kim"]) adult(db, m, auth);
  // aaron has no addedAt (last, though his uid sorts first); amy and kim
  // joined at the same time.
  seed(db, ["aaron", "kim", "amy"], { addedAt: { aaron: null, kim: 5, amy: 5 } });
  const { calls } = await run(db, auth);
  check("order: missing addedAt goes last, a tie to the lowest uid",
    calls[0]?.newOwnerId === "amy", JSON.stringify(calls));
}

async function scenario_ineligibleCandidatesAreSkipped(): Promise<void> {
  const flaws: Array<[string, (db: FakeFirestore, a: Record<string, AuthRecord>) => void]> = [
    ["id taken", (db) => db.set(`users/first/friend_categories/${GID}`, { ownerId: "first" })],
    ["auth disabled", (_db, a) => { a.first = { ageCompliant: true, disabled: true }; }],
    ["no age claim", (_db, a) => { a.first = {}; }],
    ["no account", (_db, a) => { delete a.first; }],
    ["pending deletion", (db) => db.set("account_deletion_requests/first", { reason: "x" })],
    ["hidden profile", (db) => db.set("public_profiles/first", { isHidden: true })],
    ["hiddenAt set", (db) => db.set("public_profiles/first", { hiddenAt: 1 })],
    ["moderation threshold", (db) => db.set("user_moderation/first", { totalReports: 5 })],
    ["open report against", (db) => db.set("reports/r1", { contentOwnerId: "first", status: "new" })],
    ["blocks a member", (db) => db.set("blocks/first_kid", { blockerId: "first" })],
    ["blocked by a member", (db) => db.set("blocks/kid_first", { blockerId: "kid" })],
    ["not in the chat", (db) => db.set(`chat_groups/${CHAT}`, {
      ...db.get(`chat_groups/${CHAT}`),
      memberIds: [UID, "second", "kid"],
    })],
    ["no birth year, isMinor true", (db) => db.set("users/first", { isMinor: true })],
  ];
  for (const [name, flaw] of flaws) {
    const db = new FakeFirestore();
    const auth: Record<string, AuthRecord> = {};
    adult(db, "first", auth);
    adult(db, "second", auth);
    child(db, "kid", auth);
    seed(db, ["first", "second", "kid"]);
    flaw(db, auth);
    const { ok, calls } = await run(db, auth);
    check(`skip (${name}): the next candidate takes over`,
      ok === true && calls.length === 1 && calls[0].newOwnerId === "second",
      JSON.stringify(calls));
    check(`skip (${name}): diner profile follows the chosen owner`,
      db.get("diner_profiles/ella")?.createdBy === "second");
  }
}

async function scenario_lastCheckedCandidateIsChosen(): Promise<void> {
  const db = new FakeFirestore();
  const auth: Record<string, AuthRecord> = {};
  const members = [...Array(MAX_HANDOVER_CANDIDATES).keys()].map((i) => `c${i + 1}`);
  for (const m of members) adult(db, m, auth);
  seed(db, members);
  for (const m of members.slice(0, -1)) {
    db.set(`users/${m}/friend_categories/${GID}`, { ownerId: m });
  }
  const { calls } = await run(db, auth);
  check("cap: the last candidate checked is chosen when those before fail",
    calls.length === 1 && calls[0].newOwnerId === members[members.length - 1],
    JSON.stringify(calls));
}

async function scenario_atMostFiveCandidates(): Promise<void> {
  const db = new FakeFirestore();
  const auth: Record<string, AuthRecord> = {};
  const members = ["c1", "c2", "c3", "c4", "c5", "c6"];
  for (const m of members) adult(db, m, auth);
  seed(db, members);
  for (const m of members.slice(0, 5)) {
    db.set(`users/${m}/friend_categories/${GID}`, { ownerId: m });
  }
  const { calls } = await run(db, auth);
  check("cap: a sixth candidate is never checked", calls.length === 0);
  check("cap: the household is unlinked instead", unlinked(db));
}

async function scenario_childrenOnlyKeepsNoOwner(): Promise<void> {
  const db = new FakeFirestore();
  const auth: Record<string, AuthRecord> = {};
  child(db, "kid1", auth);
  child(db, "kid2", auth);
  seed(db, ["kid1", "kid2"]);
  const { ok, calls } = await run(db, auth);
  const h = db.get(`households/${HID}`);
  check("children only: no handover", ok === true && calls.length === 0);
  check("children only: unlinked on both sides", unlinked(db), JSON.stringify(h));
  check("children only: createdBy is the no-owner marker, nobody admin",
    h?.createdBy === NO_HOUSEHOLD_OWNER &&
      !Object.entries(h?.memberPermissions ?? {})
        .some(([id, p]) => id !== UID && p === "admin"),
    JSON.stringify(h));
  check("children only: the erased uid stays for deleteFamilyData",
    (h?.memberUserIds as string[]).includes(UID));
  check("children only: the chat is left to the chat_groups leg",
    (db.get(`chat_groups/${CHAT}`)?.memberIds as string[]).includes(UID));
}

async function scenario_refusalsUnlinkWithTheLongestAdult(): Promise<void> {
  const refusals: Array<[string, (db: FakeFirestore) => void]> = [
    ["open report on the group", (db) => db.set("reports/rg", {
      contentType: "group", contentId: GID, contentOwnerId: UID, status: "in_review",
    })],
    ["open report on a message in the chat", (db) => {
      db.set("messages/m1", { conversationId: CONV, senderId: UID });
      db.set("reports/rm", {
        contentType: "message", contentId: "m1", contentOwnerId: UID, status: "new",
      });
    }],
    ["open report on an unreadable message", (db) => db.set("reports/rx", {
      contentType: "message", contentId: "gone", contentOwnerId: UID, status: "new",
    })],
    ["default group", (db) => db.set(`users/${UID}/friend_categories/${GID}`, {
      ...db.get(`users/${UID}/friend_categories/${GID}`), isDefault: true,
    })],
    ["group already deleted", (db) => {
      db.set(`users/${UID}/friend_categories/${GID}`, undefined as never);
    }],
  ];
  for (const [name, refusal] of refusals) {
    const db = new FakeFirestore();
    const auth: Record<string, AuthRecord> = {};
    child(db, "kid", auth);
    adult(db, "anna", auth);
    seed(db, ["kid", "anna"]);
    refusal(db);
    if (name === "group already deleted") {
      (db as unknown as { docs: Map<string, unknown> }).docs
        .delete(`users/${UID}/friend_categories/${GID}`);
    }
    const { ok, calls } = await run(db, auth);
    const h = db.get(`households/${HID}`);
    check(`refusal (${name}): no handover, step not failed`,
      ok === true && calls.length === 0, JSON.stringify(calls));
    check(`refusal (${name}): unlinked, longest adult createdBy and admin`,
      unlinked(db) && h?.createdBy === "anna" &&
        (h?.memberPermissions as Record<string, string>)?.anna === "admin" &&
        (h?.members as Array<{ userId: string; permission: string }>)
          .some((m) => m.userId === "anna" && m.permission === "admin"),
      JSON.stringify(h));
  }
  {
    const db = new FakeFirestore();
    const auth: Record<string, AuthRecord> = {};
    adult(db, "anna", auth);
    seed(db, ["anna"]);
    db.set("reports/closed", {
      contentType: "group", contentId: GID, contentOwnerId: UID, status: "closed",
    });
    const { calls } = await run(db, auth);
    check("a closed report does not stop the handover", calls.length === 1);
  }
}

async function scenario_failedHandoverUnlinksToTheCandidate(): Promise<void> {
  const db = new FakeFirestore();
  const auth: Record<string, AuthRecord> = {};
  adult(db, "anna", auth);
  adult(db, "bo", auth);
  seed(db, ["anna", "bo"]);
  const { ok, calls } = await run(db, auth, true);
  const h = db.get(`households/${HID}`);
  check("refused in the core: tried once", calls.length === 1);
  check("refused in the core: step not failed", ok === true);
  check("refused in the core: unlinked, createdBy is whom the diner profiles name",
    unlinked(db) && h?.createdBy === "anna" &&
      db.get("diner_profiles/ella")?.createdBy === h?.createdBy,
    JSON.stringify(h));
}

async function scenario_failedCleanupFailsTheStep(): Promise<void> {
  const db = new FakeFirestore();
  const auth: Record<string, AuthRecord> = {};
  adult(db, "anna", auth);
  seed(db, ["anna"]);
  db.batchFailures.set("family_ratings/proxy", 14);
  const { ok, calls } = await run(db, auth);
  const h = db.get(`households/${HID}`);
  check("failed cleanup: no handover", calls.length === 0);
  check("failed cleanup: the step reports failure", ok === false);
  check("failed cleanup: the household is unlinked anyway, uid kept",
    unlinked(db) && (h?.memberUserIds as string[]).includes(UID),
    JSON.stringify(h));
}

async function scenario_minorsSeatedByTheOwner(): Promise<void> {
  const db = new FakeFirestore();
  const auth: Record<string, AuthRecord> = {};
  adult(db, "anna", auth);
  child(db, "friendkid", auth);
  child(db, "strangerkid", auth);
  adult(db, "bo", auth);
  seed(db, ["anna", "friendkid", "strangerkid", "bo"]);
  db.set("users/friendkid/friends/anna", { since: 1 });
  await run(db, auth);
  const addedBy = (db.get(`chat_groups/${CHAT}`)?.memberAddedBy ??
    {}) as Record<string, unknown>;
  check("seats: a minor whose friend is the new owner now names the new owner",
    addedBy.friendkid === "anna", JSON.stringify(addedBy));
  check("seats: a minor who is not the new owner's friend keeps the old adder",
    addedBy.strangerkid === UID, JSON.stringify(addedBy));
  check("seats: an adult's seat is left", addedBy.bo === UID);
  check("seats: the erased owner's own seat is gone", !(UID in addedBy));
}

async function scenario_noSeatsWritesNoSeatList(): Promise<void> {
  const db = new FakeFirestore();
  const auth: Record<string, AuthRecord> = {};
  adult(db, "anna", auth);
  seed(db, ["anna"]);
  const seated = await run(db, auth);
  check("seat list: a seat by the erased owner puts both in the list",
    // The fake stores the array union as written.
    seated.ok && FieldValue.arrayUnion(UID, "anna").isEqual(
      db.get(`chat_groups/${CHAT}`)?.seatedByUserIds as FieldValue),
    JSON.stringify(db.get(`chat_groups/${CHAT}`)?.seatedByUserIds));

  // The owner added nobody but had left before: only that trace is written.
  const bare = new FakeFirestore();
  adult(bare, "anna", auth);
  seed(bare, ["anna"]);
  bare.set(`chat_groups/${CHAT}`, {
    ...bare.get(`chat_groups/${CHAT}`),
    memberAddedBy: { anna: "anna" }, departedUserIds: [UID],
  });
  await run(bare, auth);
  const chat = bare.get(`chat_groups/${CHAT}`);
  check("seat list: with no seat by the erased owner their uid is not written there",
    chat?.seatedByUserIds === undefined &&
      !(chat?.departedUserIds as string[]).includes(UID),
    JSON.stringify(chat));
}

async function scenario_soleMemberIsLeftToFamilyData(): Promise<void> {
  const db = new FakeFirestore();
  seed(db, []);
  const { ok, calls } = await run(db, {});
  check("sole member: nothing done here", ok === true && calls.length === 0 &&
    db.get(`households/${HID}`)?.sourceGroupId === GID);
}

async function scenario_chatAdminWhenCreatorIsNotInTheChat(): Promise<void> {
  const db = new FakeFirestore();
  seed(db, ["late", "early"], { addedAt: { early: 1, late: 9 } });
  db.set(`chat_groups/${CHAT}`, {
    memberIds: ["late", "early"], adminIds: [], createdBy: UID,
    conversationId: CONV,
  });
  const chats = await (db.collection("chat_groups") as unknown as {
    where: (f: string, o: string, v: unknown) => { get: () => Promise<{ docs: never[] }> };
  }).where("conversationId", "==", CONV).get();
  await settleChatAfterFailedHandover(asDb(db), UID, chats.docs,
    db.get(`households/${HID}`), "anna");
  const chat = db.get(`chat_groups/${CHAT}`);
  check("chat admin: with createdBy outside the chat, the longest-standing member",
    JSON.stringify(chat?.adminIds) === JSON.stringify(["early"]) &&
      chat?.createdBy === "early",
    JSON.stringify(chat));
}

async function scenario_authDownStillUnlinks(): Promise<void> {
  const db = new FakeFirestore();
  const auth: Record<string, AuthRecord> = {};
  adult(db, "anna", auth);
  seed(db, ["anna"]);
  const authDown = {
    getUser: async () => {
      throw Object.assign(new Error("internal"), { code: "auth/internal-error" });
    },
  };
  const rec = recorder(db);
  const ok = await handOverErasedOwnersHouseholdGroups(asDb(db), UID, {
    auth: authDown,
    handOver: rec.handOver as never,
  });
  const h = db.get(`households/${HID}`);
  check("auth down: no handover, the step fails", ok === false && rec.calls.length === 0);
  check("auth down: unlinked on both sides anyway", unlinked(db), JSON.stringify(h));
  check("auth down: createdBy left as it was, nobody made admin, members kept",
    h?.createdBy === UID &&
      (h?.memberPermissions as Record<string, unknown>).anna === "view" &&
      JSON.stringify(h?.memberUserIds) === JSON.stringify([UID, "anna"]),
    JSON.stringify(h));

  const stillDown = await deleteFamilyData(asDb(db), UID, authDown);
  check("auth down: tier 1 fails too and keeps the uid for the retry",
    stillDown === false &&
      (db.get(`households/${HID}`)?.memberUserIds as string[]).includes(UID));
  const recovered = await deleteFamilyData(asDb(db), UID, fakeAuth(auth));
  const after = db.get(`households/${HID}`);
  check("auth back: the retry makes the longest adult createdBy and admin",
    recovered === true && after?.createdBy === "anna" &&
      (after?.memberPermissions as Record<string, unknown>).anna === "admin" &&
      (after?.members as Array<{ userId: string; permission: string }>)
        .find((m) => m.userId === "anna")?.permission === "admin" &&
      !(after?.memberUserIds as string[]).includes(UID),
    JSON.stringify(after));
}

async function scenario_overTheCapHandlesTheFirstAndFails(): Promise<void> {
  const db = new FakeFirestore();
  const auth: Record<string, AuthRecord> = {};
  child(db, "kid", auth);
  const linked = (i: number) => db.get(`households/h${i}`)?.sourceGroupOwnerId === UID;
  for (let i = 0; i <= MAX_OWNED_GROUP_HOUSEHOLDS; i++) {
    // No group behind the link, so each is unlinked rather than handed over.
    db.set(`households/h${i}`, {
      members: [{ userId: UID }, { userId: "kid" }],
      memberUserIds: [UID, "kid"],
      createdBy: UID,
      sourceGroupOwnerId: UID,
    });
  }
  const ids = [...Array(MAX_OWNED_GROUP_HOUSEHOLDS + 1).keys()];
  const first = await run(db, auth);
  check("over the cap: the step fails, and all but one are unlinked",
    first.ok === false && ids.filter(linked).length === 1,
    `${first.ok} ${ids.filter(linked).length}`);
  const second = await run(db, auth);
  check("over the cap: the retry unlinks the rest",
    second.ok === true && ids.filter(linked).length === 0);
}

async function main(): Promise<void> {
  await scenario_adultCheckMatchesTheRules();
  await scenario_longestAdultTakesOverAfterCleanup();
  await scenario_tenureOrderAndTies();
  await scenario_ineligibleCandidatesAreSkipped();
  await scenario_lastCheckedCandidateIsChosen();
  await scenario_atMostFiveCandidates();
  await scenario_childrenOnlyKeepsNoOwner();
  await scenario_refusalsUnlinkWithTheLongestAdult();
  await scenario_failedHandoverUnlinksToTheCandidate();
  await scenario_failedCleanupFailsTheStep();
  await scenario_minorsSeatedByTheOwner();
  await scenario_noSeatsWritesNoSeatList();
  await scenario_soleMemberIsLeftToFamilyData();
  await scenario_chatAdminWhenCreatorIsNotInTheChat();
  await scenario_authDownStillUnlinks();
  await scenario_overTheCapHandlesTheFirstAndFails();
  finishSuite("Hushållet: household group handover on account deletion");
}

main().catch((err) => {
  console.error("Test runner crashed:", err);
  process.exit(1);
});
