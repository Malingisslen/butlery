/**
 * Hushållet del 1 — the household ↔ group chat link
 * (`family/household-chat-link.ts`) and its three callers: `ensureCategoryChat`
 * (found and created chat), `joinGroupHousehold` and the reconcile behind
 * `onHouseholdGroupWritten`.
 *
 * The planner cases pin the decision; the store cases run the writers against
 * the in-memory double and assert what is left in both documents, and that
 * nothing but the two link fields was written. The double has no isolation,
 * so nothing here is evidence about concurrency.
 *
 * Run with: npx ts-node src/__tests__/household-chat-link.test.ts
 */

import { getApps, initializeApp } from "firebase-admin/app";
import { runTests, assertEqual, UnitCase } from "./_unit-runner";
import { FakeFirestore } from "./_fake-firestore";
import {
  HouseholdChatLinkInput,
  planHouseholdChatLink,
  syncHouseholdChatLink,
} from "../family/household-chat-link";
import { ensureCategoryChatWithDeps } from "../groups/ensure-category-chat";
import { joinGroupHouseholdWithDeps } from "../family/join-group-household";
import { reconcileGroupHousehold } from "../family/on-household-group-written";

if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-household-chat-link" });
}

const HID = "hh-1";
const OWNER = "owner";
const FRIEND = "friend";
const STRANGER = "stranger";
const GROUP = "cat-1";
const CHAT = "chat-1";

function json(v: unknown): string {
  return JSON.stringify(v);
}

function input(over: Partial<HouseholdChatLinkInput> = {}): HouseholdChatLinkInput {
  return {
    householdId: HID,
    household: { memberUserIds: [OWNER, FRIEND], conversationId: null, groupLinked: true },
    chat: { id: CHAT, participantIds: [OWNER, FRIEND], householdId: null },
    previous: null,
    ...over,
  };
}

function seedPerson(fake: FakeFirestore, uid: string): void {
  fake.seed(`users/${uid}`, { isMinor: false });
  fake.seed(`public_profiles/${uid}`, { displayName: uid, avatarUrl: null });
}

function seedGroup(fake: FakeFirestore, members: string[], isHousehold = true): void {
  fake.seed(`users/${OWNER}/friend_categories/${GROUP}`, {
    ownerId: OWNER,
    name: "Familjen",
    friendUserIds: members,
    isHousehold,
  });
}

function seedHousehold(
  fake: FakeFirestore,
  members: string[],
  extra: Record<string, unknown> = {},
): void {
  fake.seed(`households/${HID}`, {
    name: "Vårt hushåll",
    members: members.map((userId) => ({
      userId,
      permission: userId === OWNER ? "admin" : "view",
    })),
    memberUserIds: members,
    memberPermissions: Object.fromEntries(
      members.map((u) => [u, u === OWNER ? "admin" : "view"]),
    ),
    createdBy: OWNER,
    sourceGroupOwnerId: OWNER,
    sourceGroupId: GROUP,
    ...extra,
  });
}

/** An existing chat for the group, at an id that is not the derived one. */
function seedChat(
  fake: FakeFirestore,
  participants: string[],
  convoExtra: Record<string, unknown> = {},
): void {
  fake.seed(`chat_groups/${CHAT}`, {
    name: "Familjen",
    memberIds: participants,
    adminIds: [OWNER],
    conversationId: CHAT,
    sourceCategoryId: GROUP,
    sourceCategoryOwnerId: OWNER,
    categorySeatedUserIds: [],
    departedUserIds: [],
    memberDisplayNames: Object.fromEntries(participants.map((u) => [u, u])),
  });
  fake.seed(`conversations/${CHAT}`, {
    participantIds: participants,
    groupId: CHAT,
    memberSince: {},
    ...convoExtra,
  });
}

/** Every update to a conversation wrote only its link field. */
function assertOnlyLinkFieldsWritten(fake: FakeFirestore, from = 0): void {
  for (const w of fake.writes.slice(from)) {
    if (w.op !== "update") continue;
    const keys = Object.keys(w.data ?? {}).sort();
    if (w.path.startsWith("conversations/")) {
      assertEqual(json(keys), json(["householdId"]), `keys written to ${w.path}`);
    }
  }
}

const cases: UnitCase[] = [
  // --- planner -----------------------------------------------------------
  {
    name: "plan: a group-linked household and a chat of members only are linked both ways",
    fn: () => {
      const plan = planHouseholdChatLink(input());
      assertEqual(plan.household, CHAT, "household.conversationId");
      assertEqual(json(plan.conversations), json([{ conversationId: CHAT, householdId: HID }]), "conversation");
    },
  },
  {
    name: "plan: a chat with fewer people than the household still links (subset)",
    fn: () => {
      const plan = planHouseholdChatLink(input({
        household: { memberUserIds: [OWNER, FRIEND, "third"], conversationId: null, groupLinked: true },
      }));
      assertEqual(plan.household, CHAT, "household.conversationId");
    },
  },
  {
    name: "plan: an existing link that still holds writes nothing",
    fn: () => {
      const plan = planHouseholdChatLink(input({
        household: { memberUserIds: [OWNER, FRIEND], conversationId: CHAT, groupLinked: true },
        chat: { id: CHAT, participantIds: [OWNER, FRIEND], householdId: HID },
      }));
      assertEqual(plan.household, undefined, "household untouched");
      assertEqual(plan.conversations.length, 0, "no conversation write");
    },
  },
  {
    name: "plan: someone in the chat who is not in the household is never linked",
    fn: () => {
      const plan = planHouseholdChatLink(input({
        chat: { id: CHAT, participantIds: [OWNER, FRIEND, STRANGER], householdId: null },
      }));
      assertEqual(plan.household, undefined, "household untouched (no link to remove)");
      assertEqual(plan.conversations.length, 0, "no conversation write");
    },
  },
  {
    name: "plan: an existing link is removed on both sides when the chat gains a non-member",
    fn: () => {
      const plan = planHouseholdChatLink(input({
        household: { memberUserIds: [OWNER, FRIEND], conversationId: CHAT, groupLinked: true },
        chat: { id: CHAT, participantIds: [OWNER, FRIEND, STRANGER], householdId: HID },
      }));
      assertEqual(plan.household, null, "household link removed");
      assertEqual(json(plan.conversations), json([{ conversationId: CHAT, householdId: null }]), "conversation link removed");
    },
  },
  {
    name: "plan: a household that lost its group link is unlinked on both sides",
    fn: () => {
      const plan = planHouseholdChatLink(input({
        household: { memberUserIds: [OWNER, FRIEND], conversationId: CHAT, groupLinked: false },
        chat: { id: CHAT, participantIds: [OWNER, FRIEND], householdId: HID },
      }));
      assertEqual(plan.household, null, "household link removed");
      assertEqual(json(plan.conversations), json([{ conversationId: CHAT, householdId: null }]), "conversation link removed");
    },
  },
  {
    name: "plan: a chat already linked to another household is left to it",
    fn: () => {
      const plan = planHouseholdChatLink(input({
        chat: { id: CHAT, participantIds: [OWNER, FRIEND], householdId: "other-hh" },
      }));
      assertEqual(plan.household, undefined, "household untouched");
      assertEqual(plan.conversations.length, 0, "the other household's link is not touched");
    },
  },
  {
    name: "plan: a deleted household's previous conversation is unlinked",
    fn: () => {
      const plan = planHouseholdChatLink(input({
        household: null,
        chat: null,
        previous: { id: CHAT, participantIds: [OWNER, FRIEND], householdId: HID },
      }));
      assertEqual(plan.household, undefined, "no household to write");
      assertEqual(json(plan.conversations), json([{ conversationId: CHAT, householdId: null }]), "conversation link removed");
    },
  },
  {
    name: "plan: moving to the group's chat unlinks the conversation the household pointed at",
    fn: () => {
      const plan = planHouseholdChatLink(input({
        household: { memberUserIds: [OWNER, FRIEND], conversationId: "old", groupLinked: true },
        previous: { id: "old", participantIds: [OWNER, FRIEND], householdId: HID },
      }));
      assertEqual(plan.household, CHAT, "household now points at the group's chat");
      assertEqual(
        json(plan.conversations),
        json([
          { conversationId: CHAT, householdId: HID },
          { conversationId: "old", householdId: null },
        ]),
        "both conversations",
      );
    },
  },
  {
    name: "plan: a chat with no participants is not linked",
    fn: () => {
      const plan = planHouseholdChatLink(input({
        chat: { id: CHAT, participantIds: [], householdId: null },
      }));
      assertEqual(plan.household, undefined, "household untouched");
      assertEqual(plan.conversations.length, 0, "no conversation write");
    },
  },

  // --- writer ------------------------------------------------------------
  {
    name: "sync: links both documents and writes no other field",
    fn: async () => {
      const fake = new FakeFirestore();
      seedHousehold(fake, [OWNER, FRIEND]);
      seedChat(fake, [OWNER, FRIEND]);
      const before = fake.read(`conversations/${CHAT}`);

      await syncHouseholdChatLink(fake.db, HID);

      assertEqual(fake.read(`households/${HID}`)?.conversationId, CHAT, "household.conversationId");
      const after = fake.read(`conversations/${CHAT}`);
      assertEqual(after?.householdId, HID, "conversation.householdId");
      assertEqual(json(after?.participantIds), json(before?.participantIds), "participants untouched");
      assertEqual(fake.writes.length, 2, "one write per document");
      const keys = fake.writes.map((w) => Object.keys(w.data ?? {}).join(",")).sort();
      assertEqual(json(keys), json(["conversationId", "householdId"]), "only the two link fields");
    },
  },
  {
    name: "sync: a household whose chat holds a non-member stays unlinked",
    fn: async () => {
      const fake = new FakeFirestore();
      seedHousehold(fake, [OWNER, FRIEND]);
      seedChat(fake, [OWNER, FRIEND, STRANGER]);

      await syncHouseholdChatLink(fake.db, HID);

      assertEqual(fake.read(`households/${HID}`)?.conversationId, undefined, "no household link");
      assertEqual(fake.read(`conversations/${CHAT}`)?.householdId, undefined, "no conversation link");
      assertEqual(fake.writes.length, 0, "nothing written");
    },
  },
  {
    name: "sync: a household someone else created cannot claim the group's chat",
    fn: async () => {
      const fake = new FakeFirestore();
      seedHousehold(fake, [OWNER, FRIEND], { createdBy: FRIEND });
      seedChat(fake, [OWNER, FRIEND]);

      await syncHouseholdChatLink(fake.db, HID);

      assertEqual(fake.read(`conversations/${CHAT}`)?.householdId, undefined, "no conversation link");
      assertEqual(fake.writes.length, 0, "nothing written");
    },
  },

  // --- callers -----------------------------------------------------------
  {
    name: "ensureCategoryChat: an older chat found by its source fields gets the link",
    fn: async () => {
      const fake = new FakeFirestore();
      seedPerson(fake, OWNER);
      seedPerson(fake, FRIEND);
      seedGroup(fake, [OWNER, FRIEND]);
      seedHousehold(fake, [OWNER, FRIEND]);
      seedChat(fake, [OWNER, FRIEND]);

      const res = await ensureCategoryChatWithDeps(fake.db, FRIEND, OWNER, GROUP);

      assertEqual(res.created, false, "found, not created");
      assertEqual(res.conversationId, CHAT, "the older chat");
      assertEqual(fake.read(`households/${HID}`)?.conversationId, CHAT, "household linked");
      assertEqual(fake.read(`conversations/${CHAT}`)?.householdId, HID, "conversation linked");
      assertOnlyLinkFieldsWritten(fake);
    },
  },
  {
    name: "ensureCategoryChat: a new chat is linked, and a household group still gets one chat",
    fn: async () => {
      const fake = new FakeFirestore();
      seedPerson(fake, OWNER);
      seedPerson(fake, FRIEND);
      seedGroup(fake, [OWNER, FRIEND]);
      seedHousehold(fake, [OWNER, FRIEND]);

      const first = await ensureCategoryChatWithDeps(fake.db, OWNER, OWNER, GROUP);
      assertEqual(first.created, true, "created");
      assertEqual(fake.read(`households/${HID}`)?.conversationId, first.conversationId, "household linked");
      assertEqual(
        fake.read(`conversations/${first.conversationId}`)?.householdId, HID, "conversation linked",
      );
      const writesAfterFirst = fake.writes.length;

      const second = await ensureCategoryChatWithDeps(fake.db, FRIEND, OWNER, GROUP);
      assertEqual(second.groupId, first.groupId, "same chat");
      assertEqual(fake.childPaths("chat_groups").length, 1, "one chat for the group");
      assertEqual(fake.writes.length, writesAfterFirst, "second call writes nothing");
    },
  },
  {
    name: "ensureCategoryChat: a group not marked as household links nothing",
    fn: async () => {
      const fake = new FakeFirestore();
      seedPerson(fake, OWNER);
      seedPerson(fake, FRIEND);
      seedGroup(fake, [OWNER, FRIEND], false);
      seedHousehold(fake, [OWNER, FRIEND]);
      seedChat(fake, [OWNER, FRIEND]);

      await ensureCategoryChatWithDeps(fake.db, FRIEND, OWNER, GROUP);

      assertEqual(fake.read(`households/${HID}`)?.conversationId, undefined, "household not linked");
    },
  },
  {
    name: "joinGroupHousehold: the member who completes the household links the existing chat",
    fn: async () => {
      const fake = new FakeFirestore();
      seedGroup(fake, [OWNER, FRIEND]);
      seedHousehold(fake, [OWNER]);
      seedChat(fake, [OWNER, FRIEND]);

      await syncHouseholdChatLink(fake.db, HID);
      assertEqual(fake.read(`households/${HID}`)?.conversationId, undefined, "premise: not linked before the join");

      const res = await joinGroupHouseholdWithDeps(fake.db, FRIEND, { ownerId: OWNER, groupId: GROUP });

      assertEqual(res.householdId, HID, "joined the linked household");
      assertEqual(fake.read(`households/${HID}`)?.conversationId, CHAT, "household linked");
      assertEqual(fake.read(`conversations/${CHAT}`)?.householdId, HID, "conversation linked");
    },
  },
  {
    name: "reconcile: a member leaving the group unlinks both sides in the same write",
    fn: async () => {
      const fake = new FakeFirestore();
      seedGroup(fake, [OWNER]);
      seedHousehold(fake, [OWNER, FRIEND], { conversationId: CHAT });
      seedChat(fake, [OWNER, FRIEND], { householdId: HID });

      const result = await reconcileGroupHousehold(fake.db, { ownerId: OWNER, groupId: GROUP });

      assertEqual(json(result.removed), json([FRIEND]), "friend removed");
      const hh = fake.read(`households/${HID}`);
      assertEqual(json(hh?.memberUserIds), json([OWNER]), "membership");
      assertEqual(hh?.conversationId, undefined, "household link removed");
      assertEqual(fake.read(`conversations/${CHAT}`)?.householdId, undefined, "conversation link removed");
      assertEqual(json(fake.read(`conversations/${CHAT}`)?.participantIds), json([OWNER, FRIEND]), "participants untouched");
      assertOnlyLinkFieldsWritten(fake);
    },
  },
  {
    name: "reconcile: a group un-marked as household unlinks both sides",
    fn: async () => {
      const fake = new FakeFirestore();
      seedGroup(fake, [OWNER, FRIEND], false);
      seedHousehold(fake, [OWNER, FRIEND], { conversationId: CHAT });
      seedChat(fake, [OWNER, FRIEND], { householdId: HID });

      const result = await reconcileGroupHousehold(fake.db, { ownerId: OWNER, groupId: GROUP });

      assertEqual(result.unlinked, true, "group link dropped");
      assertEqual(fake.read(`households/${HID}`)?.conversationId, undefined, "household link removed");
      assertEqual(fake.read(`conversations/${CHAT}`)?.householdId, undefined, "conversation link removed");
    },
  },
  {
    name: "reconcile: a member leaving whose chat still holds only members keeps the link",
    fn: async () => {
      const fake = new FakeFirestore();
      seedGroup(fake, [OWNER, FRIEND]);
      seedHousehold(fake, [OWNER, FRIEND, "third"], { conversationId: CHAT });
      seedChat(fake, [OWNER, FRIEND], { householdId: HID });

      await reconcileGroupHousehold(fake.db, { ownerId: OWNER, groupId: GROUP });

      assertEqual(fake.read(`households/${HID}`)?.conversationId, CHAT, "household link kept");
      assertEqual(fake.read(`conversations/${CHAT}`)?.householdId, HID, "conversation link kept");
      const convoWrites = fake.writes.filter((w) => w.path.startsWith("conversations/"));
      assertEqual(convoWrites.length, 0, "conversation not written");
    },
  },
  {
    name: "reconcile: a group write that removes nobody reads no chat",
    fn: async () => {
      const fake = new FakeFirestore();
      seedGroup(fake, [OWNER, FRIEND]);
      seedHousehold(fake, [OWNER, FRIEND], { conversationId: CHAT });
      seedChat(fake, [OWNER, FRIEND], { householdId: HID });
      const read: string[] = [];
      const run = fake.runTransaction.bind(fake);
      fake.runTransaction = (fn) => run((tx) => {
        const inner = tx as { get: (ref: { path?: string }) => Promise<unknown> };
        return fn({
          ...inner,
          get: (ref: { path?: string }) => {
            if (typeof ref.path === "string") read.push(ref.path);
            return inner.get(ref);
          },
        });
      });

      const result = await reconcileGroupHousehold(fake.db, { ownerId: OWNER, groupId: GROUP });

      assertEqual(json(result.removed), json([]), "nobody removed");
      assertEqual(read.some((p) => p.startsWith("conversations/")), false, "no chat read");
      assertEqual(read.length > 0, true, "the transaction did read (control)");
    },
  },
];

runTests("Hushållet del 1 — household chat link", cases);
