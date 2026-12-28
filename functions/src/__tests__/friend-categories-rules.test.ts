/**
 * Firestore rules tests for the BUT-464 friend_categories member-update
 * tightening. Members may only add/remove their OWN UID from
 * `friendUserIds`; bulk edits stay owner-only.
 *
 * Rules under test (users/{ownerUid}/friend_categories/{categoryId}):
 *   - Owner: bulk add/remove arbitrary UIDs allowed.
 *   - Member: add/remove SELF only.
 *   - Member: cannot add a third UID.
 *   - Member: cannot remove someone else.
 *   - Member: cannot mix self + foreign UID in one update.
 *   - Stranger (not in friendUserIds): cannot update at all.
 *   - Member: cannot mutate non-allowed fields (e.g. `name`).
 *   - Member: no-op update (only updatedAt) is allowed.
 *   - Member: cannot rewrite `ownerId` (BUT-2321).
 *   - Owner: create only with `ownerId` == the path uid (BUT-2321).
 *   - Owner: cannot recreate a group id `handOverGroup` moved away
 *     (`group_moves` tombstone); clients cannot read or write `group_moves`.
 *   - Owner: cannot rewrite `ownerId` on update; a handover moves the
 *     document server-side instead (BUT-2321, `handOverGroup`).
 *
 * Prerequisite: Firestore emulator must be running locally
 *   (`firebase emulators:start --only firestore`).
 *
 * Run with: npx ts-node src/__tests__/friend-categories-rules.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import {
  initializeTestEnvironment,
  RulesTestEnvironment,
  assertFails,
  assertSucceeds,
} from "@firebase/rules-unit-testing";
import { arrayRemove, arrayUnion, deleteField } from "firebase/firestore";

const PROJECT_ID = "butlery-friend-categories-test";
// Mutation probes point these at a mutated copy and a fresh namespace, so the
// real rules file is never edited.
const ACTIVE_PROJECT_ID = process.env.PROBE_PROJECT_ID ?? PROJECT_ID;
const RULES_PATH =
  process.env.PROBE_RULES_PATH ??
  path.resolve(__dirname, "../../../firestore.rules");

const OWNER_UID = "owner-uid";
const STRANGER_UID = "stranger-uid";
const FOREIGN_UID = "foreign-uid";

let env: RulesTestEnvironment;

async function setup(): Promise<void> {
  const rules = fs.readFileSync(RULES_PATH, "utf8");
  env = await initializeTestEnvironment({
    projectId: ACTIVE_PROJECT_ID,
    firestore: { rules, host: "127.0.0.1", port: 8080 },
  });
  // Suites share one long-lived emulator; leftovers from an earlier run
  // turn a create-only write into a denied update.
  await env.clearFirestore();
}

async function teardown(): Promise<void> {
  if (env) await env.cleanup();
}

async function seedCategory(
  categoryId: string,
  data: Record<string, unknown>
): Promise<void> {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx
      .firestore()
      .doc(`users/${OWNER_UID}/friend_categories/${categoryId}`)
      .set({
        ownerId: OWNER_UID,
        name: "Test category",
        createdAt: Date.now(),
        updatedAt: Date.now(),
        ...data,
      });
  });
}

type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
function test(name: string, fn: TestFn): void {
  tests.push({ name, fn });
}

interface MemberUpdateCase {
  description: string;
  actorUid: string;
  categoryId: string;
  seedFriendIds: string[];
  updatePayload: Record<string, unknown>;
  expect: typeof assertSucceeds | typeof assertFails;
}

async function runMemberUpdateCase(c: MemberUpdateCase): Promise<void> {
  await seedCategory(c.categoryId, { friendUserIds: c.seedFriendIds });
  const ctx = env.authenticatedContext(c.actorUid);
  await c.expect(
    ctx
      .firestore()
      .doc(`users/${OWNER_UID}/friend_categories/${c.categoryId}`)
      .update({ updatedAt: Date.now(), ...c.updatePayload })
  );
}

// ========================================
// MEMBER UPDATES — self add/remove only
// ========================================

const memberUpdateCases: MemberUpdateCase[] = [
  {
    description: "member can REMOVE self from friendUserIds",
    actorUid: "member-remove-self",
    categoryId: "cat-remove-self",
    seedFriendIds: ["member-remove-self", STRANGER_UID],
    updatePayload: { friendUserIds: [STRANGER_UID] },
    expect: assertSucceeds,
  },
  {
    // Symmetric-difference is empty when the array is unchanged — empty set
    // satisfies hasOnly([uid]).
    description: "member can submit no-op update (only updatedAt)",
    actorUid: "member-noop",
    categoryId: "cat-noop",
    seedFriendIds: ["member-noop", STRANGER_UID],
    updatePayload: { friendUserIds: ["member-noop", STRANGER_UID] },
    expect: assertSucceeds,
  },
  {
    description: "member CANNOT add a third UID (not their own)",
    actorUid: "member-add-foreign",
    categoryId: "cat-add-foreign",
    seedFriendIds: ["member-add-foreign", STRANGER_UID],
    updatePayload: {
      friendUserIds: ["member-add-foreign", STRANGER_UID, FOREIGN_UID],
    },
    expect: assertFails,
  },
  {
    description: "member CANNOT remove someone else",
    actorUid: "member-remove-other",
    categoryId: "cat-remove-other",
    seedFriendIds: ["member-remove-other", STRANGER_UID],
    updatePayload: { friendUserIds: ["member-remove-other"] },
    expect: assertFails,
  },
  {
    description: "member CANNOT add self + foreign UID in one update",
    actorUid: "member-self-and-foreign",
    categoryId: "cat-self-and-foreign",
    seedFriendIds: ["member-self-and-foreign", STRANGER_UID],
    updatePayload: {
      friendUserIds: [
        "member-self-and-foreign",
        STRANGER_UID,
        FOREIGN_UID,
      ],
    },
    expect: assertFails,
  },
  {
    description: "STRANGER (not in friendUserIds) CANNOT update at all",
    actorUid: "stranger-not-in-list",
    categoryId: "cat-stranger-deny",
    seedFriendIds: [STRANGER_UID],
    updatePayload: {
      friendUserIds: [STRANGER_UID, "stranger-not-in-list"],
    },
    expect: assertFails,
  },
  {
    description: "member CANNOT mutate non-allowed fields (name)",
    actorUid: "member-mutate-name",
    categoryId: "cat-mutate-name",
    seedFriendIds: ["member-mutate-name", STRANGER_UID],
    updatePayload: {
      friendUserIds: [STRANGER_UID],
      name: "hijacked-name",
    },
    expect: assertFails,
  },
  // MO1 + MO2 (BUT-2321): same member, same document, same seed. MO2 is
  // MO1's fail-closed control.
  {
    // MO1
    description: "member CANNOT rewrite ownerId to themselves",
    actorUid: "member-takeover",
    categoryId: "cat-member-takeover",
    seedFriendIds: ["member-takeover", STRANGER_UID],
    updatePayload: { ownerId: "member-takeover" },
    expect: assertFails,
  },
  {
    // MO2
    description: "member can touch updatedAt alone on the takeover fixture",
    actorUid: "member-takeover",
    categoryId: "cat-member-takeover",
    seedFriendIds: ["member-takeover", STRANGER_UID],
    updatePayload: {},
    expect: assertSucceeds,
  },
];

for (const c of memberUpdateCases) {
  test(c.description, () => runMemberUpdateCase(c));
}

// ========================================
// OWNER UPDATES — bulk allowed
// ========================================

test(
  "owner can bulk-add multiple foreign UIDs",
  async () => {
    const categoryId = "cat-owner-bulk-add";
    await seedCategory(categoryId, { friendUserIds: [STRANGER_UID] });
    const ctx = env.authenticatedContext(OWNER_UID);
    await assertSucceeds(
      ctx
        .firestore()
        .doc(`users/${OWNER_UID}/friend_categories/${categoryId}`)
        .update({
          friendUserIds: [STRANGER_UID, FOREIGN_UID, "newcomer-uid"],
          updatedAt: Date.now(),
        })
    );
  }
);

test(
  "owner can bulk-remove multiple UIDs",
  async () => {
    const categoryId = "cat-owner-bulk-remove";
    await seedCategory(categoryId, {
      friendUserIds: [STRANGER_UID, FOREIGN_UID, "extra-uid"],
    });
    const ctx = env.authenticatedContext(OWNER_UID);
    await assertSucceeds(
      ctx
        .firestore()
        .doc(`users/${OWNER_UID}/friend_categories/${categoryId}`)
        .update({
          friendUserIds: [STRANGER_UID],
          updatedAt: Date.now(),
        })
    );
  }
);

// ====================================================================
// OWNER CREATE — ownerId bound to the path uid (BUT-2321)
// ====================================================================

const CREATE_CATEGORY_ID = "cat-owner-create";
const HANDOVER_TARGET_UID = "handover-target-uid";

// The key set `FriendCategory.toFirestore()` writes.
function validCategoryBody(
  extra: Record<string, unknown> = {}
): Record<string, unknown> {
  return {
    ownerId: OWNER_UID,
    name: "Familjen",
    description: null,
    emoji: null,
    friendUserIds: [OWNER_UID],
    createdAt: new Date(),
    updatedAt: new Date(),
    sortOrder: 0,
    isDefault: false,
    isHousehold: false,
    ...extra,
  };
}

// Every create case writes the same id, so the document must be absent
// before each one or the write is evaluated as an UPDATE.
async function ensureCreateTargetAbsent(): Promise<void> {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const ref = ctx
      .firestore()
      .doc(`users/${OWNER_UID}/friend_categories/${CREATE_CATEGORY_ID}`);
    await ref.delete();
    if ((await ref.get()).exists) {
      throw new Error(`fixture: ${CREATE_CATEGORY_ID} must be absent`);
    }
  });
}

function createAs(uid: string, body: Record<string, unknown>) {
  return env
    .authenticatedContext(uid)
    .firestore()
    .doc(`users/${OWNER_UID}/friend_categories/${CREATE_CATEGORY_ID}`)
    .set(body);
}

// OC1: the allow control for OC2-OC4.
test("owner can create a group whose ownerId is their own uid", async () => {
  await ensureCreateTargetAbsent();
  await assertSucceeds(createAs(OWNER_UID, validCategoryBody()));
});

// OC2: differs from OC1 only in the ownerId value.
test("owner CANNOT create a group whose ownerId names another uid", async () => {
  await ensureCreateTargetAbsent();
  await assertFails(
    createAs(OWNER_UID, validCategoryBody({ ownerId: HANDOVER_TARGET_UID }))
  );
});

// OC3: differs from OC1 only in the ownerId key being absent.
test("owner CANNOT create a group without ownerId", async () => {
  await ensureCreateTargetAbsent();
  const body = validCategoryBody();
  delete body.ownerId;
  await assertFails(createAs(OWNER_UID, body));
});

// OC4: differs from OC1 only in the actor.
test("stranger CANNOT create a group under another user's account", async () => {
  await ensureCreateTargetAbsent();
  await assertFails(createAs(STRANGER_UID, validCategoryBody()));
});

// OC5: differs from OC1 only in a tombstone existing for the id. An app from
// before BUT-2326 saves an owner edit with `set()`, which on a moved group is
// a create of the same id under the old owner.
test("owner CANNOT recreate a group id that was handed over", async () => {
  await ensureCreateTargetAbsent();
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(`group_moves/${CREATE_CATEGORY_ID}`)
      .set({ movedAt: new Date() });
  });
  try {
    await assertFails(createAs(OWNER_UID, validCategoryBody()));
  } finally {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc(`group_moves/${CREATE_CATEGORY_ID}`).delete();
    });
  }
});

test("a client can neither read nor write a group_moves tombstone", async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc("group_moves/cat-tombstone-acl")
      .set({ movedAt: new Date() });
  });
  const db = env.authenticatedContext(OWNER_UID).firestore();
  await assertFails(db.doc("group_moves/cat-tombstone-acl").get());
  await assertFails(db.doc("group_moves/cat-tombstone-acl").delete());
  await assertFails(db.doc("group_moves/cat-tombstone-new").set({ movedAt: new Date() }));
});

// ====================================================================
// OWNER UPDATE — ownerId is immutable; no field-only transfer (BUT-2321)
// ====================================================================

const OWNER_UPDATE_ID = "cat-owner-update";

function ownerUpdate(payload: Record<string, unknown>) {
  return env
    .authenticatedContext(OWNER_UID)
    .firestore()
    .doc(`users/${OWNER_UID}/friend_categories/${OWNER_UPDATE_ID}`)
    .update({ updatedAt: Date.now(), ...payload });
}

// OU1: the update the removed ownership-transfer limb used to allow.
test(
  "owner CANNOT hand a group over by rewriting ownerId (ownerId + updatedAt)",
  async () => {
    await seedCategory(OWNER_UPDATE_ID, {
      friendUserIds: [HANDOVER_TARGET_UID],
    });
    await assertFails(ownerUpdate({ ownerId: HANDOVER_TARGET_UID }));
  }
);

// OU2: OU1's fail-closed control; same owner, same seed, `name` instead of
// `ownerId`.
test("owner can rename the same group (name + updatedAt)", async () => {
  await seedCategory(OWNER_UPDATE_ID, {
    friendUserIds: [HANDOVER_TARGET_UID],
  });
  await assertSucceeds(ownerUpdate({ name: "Nytt namn" }));
});

// ====================================================================
// A HOUSEHOLD'S TEENAGE OWNER takes no adult out (BUT-2764)
// ====================================================================

const TEEN = "household-teen-owner";
const ADULT = "household-adult";
const OTHER_TEEN = "household-other-teen";
const THIRD_TEEN = "household-third-teen";
const UNKNOWN_AGE = "household-unknown-age";
const FLAG_ONLY_MINOR = "household-flag-only-minor";
const FUTURE_BORN = "household-future-born";
const TEXT_AGE = "household-text-age";
const TURNS_18 = "household-turns-18";
const NO_ACCOUNT = "household-no-account";
const UNFRIENDED_TEEN = "household-unfriended-teen";
const YEAR = new Date().getUTCFullYear();

const AGES: Record<string, Record<string, unknown>> = {
  [TEEN]: { birthYear: YEAR - 16, isMinor: true },
  [ADULT]: { birthYear: YEAR - 40, isMinor: false },
  [OTHER_TEEN]: { birthYear: YEAR - 15, isMinor: true },
  [THIRD_TEEN]: { birthYear: YEAR - 17, isMinor: true },
  [UNFRIENDED_TEEN]: { birthYear: YEAR - 15, isMinor: true },
  [UNKNOWN_AGE]: {},
  [FLAG_ONLY_MINOR]: { isMinor: true },
  [FUTURE_BORN]: { birthYear: YEAR + 1 },
  [TEXT_AGE]: { birthYear: String(YEAR - 15) },
  [TURNS_18]: { birthYear: YEAR - 18, isMinor: true },
};

function householdRef(actor: string, owner: string) {
  return env
    .authenticatedContext(actor)
    .firestore()
    .doc(`users/${owner}/friend_categories/household-group`);
}

async function seedHousehold(
  owner: string,
  others: string[],
  extra: Record<string, unknown> = {}
): Promise<void> {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    for (const [uid, data] of Object.entries(AGES)) {
      await db.doc(`users/${uid}`).set(data);
      const friendRow = db.doc(`users/${uid}/friends/${owner}`);
      if (uid === UNFRIENDED_TEEN) await friendRow.delete();
      else await friendRow.set({ friendId: owner });
    }
    await db.doc(`users/${NO_ACCOUNT}`).delete();
    await db.doc(`users/${owner}/friend_categories/household-group`).set({
      ...validCategoryBody({
        ownerId: owner,
        friendUserIds: [owner, ...others],
        isHousehold: true,
      }),
      ...extra,
    });
  });
}

interface HouseholdCase {
  name: string;
  others: string[];
  owner?: string;
  extra?: Record<string, unknown>;
  /** The update; absent means the group is deleted. */
  write?: Record<string, unknown>;
  allowed: boolean;
}

const without = (uid: string) => ({
  friendUserIds: arrayRemove(uid),
});

const householdCases: HouseholdCase[] = [
  { name: "a teen owner CANNOT remove an adult",
    others: [ADULT, OTHER_TEEN], write: without(ADULT), allowed: false },
  { name: "a teen owner CANNOT remove one of two adults",
    others: [ADULT, TURNS_18], write: without(ADULT), allowed: false },
  { name: "a teen owner can remove another teen",
    others: [ADULT, OTHER_TEEN], write: without(OTHER_TEEN), allowed: true },
  { name: "a teen owner CANNOT remove a teen who does not have them as a friend",
    others: [UNFRIENDED_TEEN], write: without(UNFRIENDED_TEEN),
    allowed: false },
  { name: "an adult owner can remove a teen who does not have them as a friend",
    owner: ADULT, others: [UNFRIENDED_TEEN], write: without(UNFRIENDED_TEEN),
    allowed: true },
  { name: "a teen owner CANNOT remove someone of unknown age",
    others: [UNKNOWN_AGE], write: without(UNKNOWN_AGE), allowed: false },
  { name: "a teen owner CANNOT remove someone only the old flag calls a minor",
    others: [FLAG_ONLY_MINOR], write: without(FLAG_ONLY_MINOR), allowed: false },
  { name: "a teen owner CANNOT remove someone born in the future",
    others: [FUTURE_BORN], write: without(FUTURE_BORN), allowed: false },
  { name: "a teen owner CANNOT remove someone whose birth year is text",
    others: [TEXT_AGE], write: without(TEXT_AGE), allowed: false },
  { name: "a teen owner CANNOT remove someone who turns 18 this year",
    others: [TURNS_18], write: without(TURNS_18), allowed: false },
  { name: "a teen owner can remove an account that no longer exists",
    others: [NO_ACCOUNT, ADULT], write: without(NO_ACCOUNT), allowed: true },
  { name: "a teen owner CANNOT remove two in one write",
    others: [OTHER_TEEN, THIRD_TEEN],
    write: { friendUserIds: [TEEN] }, allowed: false },
  { name: "a teen owner CANNOT swap an adult for a teen",
    others: [ADULT],
    write: { friendUserIds: [TEEN, OTHER_TEEN] }, allowed: false },
  { name: "a teen owner CANNOT drop the member list",
    others: [ADULT], write: { friendUserIds: deleteField() },
    allowed: false },
  { name: "a teen owner CANNOT replace the member list with text",
    others: [ADULT], write: { friendUserIds: TEEN }, allowed: false },
  { name: "a teen owner can add someone",
    others: [ADULT],
    write: { friendUserIds: arrayUnion(OTHER_TEEN) },
    allowed: true },
  { name: "a teen owner can rename the household's group",
    others: [ADULT], write: { name: "Hemma" }, allowed: true },
  { name: "a teen owner CANNOT unmark the household while an adult is in it",
    others: [ADULT], write: { isHousehold: false }, allowed: false },
  { name: "a teen owner CANNOT unmark the household by dropping the field",
    others: [ADULT], write: { isHousehold: deleteField() },
    allowed: false },
  { name: "a teen owner CANNOT unmark the household while a teen is in it",
    others: [OTHER_TEEN], write: { isHousehold: false }, allowed: false },
  { name: "a teen owner CANNOT remove the last teen and unmark in one write",
    others: [OTHER_TEEN],
    write: { isHousehold: false, friendUserIds: [TEEN] }, allowed: false },
  { name: "a teen owner alone in the household can unmark it",
    others: [], write: { isHousehold: false }, allowed: true },
  { name: "a teen owner CANNOT delete the household's group with others in it",
    others: [ADULT], allowed: false },
  { name: "a teen owner alone in the household can delete its group",
    others: [], allowed: true },
  { name: "an adult owner can remove an adult",
    owner: ADULT, others: [TURNS_18], write: without(TURNS_18), allowed: true },
  { name: "an adult owner can remove two at once and unmark",
    owner: ADULT, others: [OTHER_TEEN, TURNS_18],
    write: { friendUserIds: [ADULT], isHousehold: false }, allowed: true },
  { name: "an adult owner can delete the household's group",
    owner: ADULT, others: [TEEN], allowed: true },
  { name: "an owner of unknown age CANNOT remove an adult",
    owner: UNKNOWN_AGE, others: [ADULT], write: without(ADULT),
    allowed: false },
  { name: "a teen owner can remove an adult from an ordinary group",
    others: [ADULT], extra: { isHousehold: false }, write: without(ADULT),
    allowed: true },
  { name: "a teen owner can delete an ordinary group with an adult in it",
    others: [ADULT], extra: { isHousehold: false }, allowed: true },
];

for (const c of householdCases) {
  test(c.name, async () => {
    const owner = c.owner ?? TEEN;
    await seedHousehold(owner, c.others, c.extra);
    const ref = householdRef(owner, owner);
    const done = c.write
      ? ref.update({ updatedAt: Date.now(), ...c.write })
      : ref.delete();
    await (c.allowed ? assertSucceeds(done) : assertFails(done));
  });
}

test("the adult can leave a teen's household by themself", async () => {
  await seedHousehold(TEEN, [ADULT]);
  await assertSucceeds(
    householdRef(ADULT, TEEN).update({
      updatedAt: Date.now(),
      ...without(ADULT),
    })
  );
});

test("a teen owner CANNOT forge the friend row that lets them remove", async () => {
  await seedHousehold(TEEN, [UNFRIENDED_TEEN]);
  const db = env.authenticatedContext(TEEN).firestore();
  await assertFails(
    db.doc(`users/${UNFRIENDED_TEEN}/friends/${TEEN}`).set({ friendId: TEEN })
  );
});

test("two writes in one batch CANNOT take an adult out", async () => {
  await seedHousehold(TEEN, [ADULT, OTHER_TEEN]);
  const db = env.authenticatedContext(TEEN).firestore();
  const ref = db.doc(`users/${TEEN}/friend_categories/household-group`);
  const batch = db.batch();
  batch.update(ref, without(OTHER_TEEN));
  batch.update(ref, without(ADULT));
  await assertFails(batch.commit());
});

// BUT-2777: changing household is one batch over two groups.
async function swapHousehold(owner: string) {
  await seedHousehold(owner, [OTHER_TEEN]);
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx
      .firestore()
      .doc(`users/${owner}/friend_categories/new-group`)
      .set(validCategoryBody({ ownerId: owner, friendUserIds: [owner] }));
  });
  const db = env.authenticatedContext(owner).firestore();
  const batch = db.batch();
  const mark = (id: string, isHousehold: boolean) =>
    batch.update(db.doc(`users/${owner}/friend_categories/${id}`), {
      isHousehold,
      updatedAt: Date.now(),
    });
  mark("household-group", false);
  mark("new-group", true);
  return batch.commit();
}

async function expectMarks(owner: string, expected: boolean[]): Promise<void> {
  const actual: unknown[] = [];
  await env.withSecurityRulesDisabled(async (ctx) => {
    for (const id of ["household-group", "new-group"]) {
      const doc = await ctx
        .firestore()
        .doc(`users/${owner}/friend_categories/${id}`)
        .get();
      actual.push(doc.data()?.isHousehold);
    }
  });
  if (JSON.stringify(actual) !== JSON.stringify(expected)) {
    throw new Error(`household marks ${actual}, expected ${expected}`);
  }
}

test("an adult owner can swap household in one batch", async () => {
  await assertSucceeds(swapHousehold(ADULT));
  await expectMarks(ADULT, [false, true]);
});

test("a teen owner's swap is refused whole, neither group changes", async () => {
  await assertFails(swapHousehold(TEEN));
  await expectMarks(TEEN, [true, false]);
});

async function run(): Promise<void> {
  console.log("Friend-categories rules tests (BUT-464)\n");
  console.log("=============================\n");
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
      (failed ? `, ${failed} failed` : "")
  );
  if (failed > 0) process.exit(1);
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
