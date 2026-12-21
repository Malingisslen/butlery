/**
 * Firestore rules tests for the LIST QUERIES the client Art. 15 export and
 * the client cleanup paths send (BUT-2581).
 *
 * Rules are not filters: a list query is refused unless the rule can prove
 * every document the query could return is readable, whatever the data. So
 * each case below sends the query shape the Dart code sends (where / orderBy /
 * limit / startAfter copied from the repository named above it) as the
 * legitimate requester, against documents shaped like the real writer's.
 *
 * A case whose legitimate requester is REFUSED is kept, inverted to
 * `assertFails`, and named "MEASUREMENT (BUT-2581 gap):" — the file stays
 * green while the gap is open, and turns red the day the rule (or the query)
 * is fixed, which is the moment the inversion must be removed.
 *
 * `weekly_menu_plans` is measured in weekly-menu-plans-rules.test.ts.
 *
 * Prerequisite: Firestore emulator running locally
 * (`firebase emulators:start --only firestore --project demo-test`).
 *
 * Run with: npx ts-node src/__tests__/export-queries-rules.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import {
  initializeTestEnvironment,
  RulesTestEnvironment,
  RulesTestContext,
  assertFails,
  assertSucceeds,
} from "@firebase/rules-unit-testing";
// Modular helpers — the compat instance from ctx.firestore() is unwrapped via
// getModularInstance inside these, so the cast in `db()` is safe. Modular is
// used because `documentId()` and `startAfter(snapshot)` read closest to the
// Dart query builders.
import {
  Firestore,
  collection,
  doc,
  documentId,
  getDoc,
  getDocs,
  limit,
  orderBy,
  query,
  startAfter,
  where,
} from "firebase/firestore";

const PROJECT_ID = "butlery-rules-export-queries";
const RULES_PATH = path.resolve(__dirname, "../../../firestore.rules");

const OWNER_UID = "xq-owner-uid";
const MEMBER_UID = "xq-member-uid";
const STRANGER_UID = "xq-stranger-uid";

const HOUSEHOLD_ID = "xq-household";
const DM_ID = `direct_${MEMBER_UID}_${OWNER_UID}`;
const GROUP_CONV_ID = "xq-group-conv";
const GROUP_ID = "xq-group";

const EARLY = new Date("2026-03-01T10:00:00Z");
const JOINED = new Date("2026-04-01T10:00:00Z");
const LATER = new Date("2026-05-01T10:00:00Z");

let env: RulesTestEnvironment;

async function setup(): Promise<void> {
  const rules = fs.readFileSync(RULES_PATH, "utf8");
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules, host: "127.0.0.1", port: 8080 },
  });
  await env.clearFirestore();
  await seed();
}

async function teardown(): Promise<void> {
  if (env) await env.cleanup();
}

type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
function test(name: string, fn: TestFn): void {
  tests.push({ name, fn });
}

function db(ctx: RulesTestContext): Firestore {
  return ctx.firestore() as unknown as Firestore;
}
const as = (uid: string): Firestore => db(env.authenticatedContext(uid));

// ---------------------------------------------------------------------------
// Builders — shapes follow the real writers (named per builder).
// ---------------------------------------------------------------------------

/** `FirebaseFeedbackRepository` create, the keys the create rule allows. */
function feedbackBody(uid: string): Record<string, unknown> {
  return {
    id: `fb-${uid}`,
    userId: uid,
    category: "bug",
    description: "Knappen svarar inte",
    recentInteractions: [],
    createdAt: EARLY,
    status: "new",
  };
}

/** `message.dart` text message. */
function messageBody(
  conversationId: string,
  senderId: string,
  sentAt: Date
): Record<string, unknown> {
  return {
    conversationId,
    senderId,
    content: "Hej!",
    type: "text",
    sentAt,
    metadata: null,
  };
}

/** `chat-group-writes.ts` conversation for a group. */
function groupConversationBody(): Record<string, unknown> {
  return {
    participantIds: [OWNER_UID, MEMBER_UID],
    participantDisplayNames: { [OWNER_UID]: "Ägare", [MEMBER_UID]: "Medlem" },
    participantAvatarUrls: { [OWNER_UID]: null, [MEMBER_UID]: null },
    lastReadTimestamps: { [OWNER_UID]: EARLY, [MEMBER_UID]: JOINED },
    // MEMBER_UID joined after the first message was sent.
    memberSince: { [OWNER_UID]: EARLY, [MEMBER_UID]: JOINED },
    perUserSettings: {},
    groupId: GROUP_ID,
    isGroup: true,
    title: "Gruppen",
    lastMessage: null,
    metadata: { creatorId: OWNER_UID },
    createdAt: EARLY,
    updatedAt: EARLY,
  };
}

/** `GroupWeeklyMenuPlan.toFirestore`. */
function groupPlanBody(
  groupId: string,
  perms: Record<string, string>
): Record<string, unknown> {
  return {
    groupId,
    weekStartDate: new Date("2026-04-27T00:00:00Z"),
    entries: [],
    participants: Object.entries(perms).map(([userId, permission]) => ({
      userId,
      permission,
    })),
    participantUserIds: Object.keys(perms),
    memberPermissions: perms,
    contributorUserIds: Object.keys(perms),
    createdAt: EARLY,
    lastModifiedAt: EARLY,
  };
}

/** `unified_shared_shopping_lists` after an invitation was accepted. */
function sharedListBody(
  ownerId: string,
  perms: Record<string, string>
): Record<string, unknown> {
  return {
    ownerId,
    name: "Veckohandling",
    memberPermissions: perms,
    items: [],
    createdAt: EARLY,
    updatedAt: EARLY,
  };
}

function householdBody(memberUids: string[]): Record<string, unknown> {
  return {
    name: "Hushållet",
    members: memberUids.map((userId) => ({ userId, role: "admin" })),
    memberUserIds: memberUids,
    memberPermissions: Object.fromEntries(
      memberUids.map((u, i) => [u, i === 0 ? "admin" : "edit"])
    ),
    createdBy: memberUids[0],
    createdAt: EARLY,
    updatedAt: EARLY,
  };
}

function listItemBody(id: string): Record<string, unknown> {
  return {
    id,
    name: `Vara ${id}`,
    amount: 1,
    unit: "st",
    category: "Övrigt",
    bought: false,
    addedByUserId: OWNER_UID,
    addedByDisplayName: "Ägare",
    addedAt: EARLY,
    updatedAt: EARLY,
  };
}

function pantryBody(name: string): Record<string, unknown> {
  return {
    ingredientName: name,
    quantity: 2,
    unit: "st",
    location: "pantry",
    isStaple: false,
    updatedBy: OWNER_UID,
    updatedAt: EARLY,
  };
}

function mealBoxBody(title: string): Record<string, unknown> {
  return {
    recipeId: "r1",
    recipeTitle: title,
    location: "freezer",
    storedOn: EARLY,
    count: 2,
    updatedBy: OWNER_UID,
    updatedAt: EARLY,
  };
}

function dishWishBody(recipeId: string): Record<string, unknown> {
  return {
    recipeId,
    recipeOwnerId: OWNER_UID,
    recipeTitle: "Soppa",
    proposedBy: OWNER_UID,
    votedInBy: [OWNER_UID],
    forProfileIds: [],
    contributorUserIds: [OWNER_UID],
    createdAt: EARLY,
    updatedAt: EARLY,
  };
}

function householdWeekBody(weekStart: Date): Record<string, unknown> {
  return {
    userId: HOUSEHOLD_ID,
    householdId: HOUSEHOLD_ID,
    weekStartDate: weekStart,
    entries: [{ recipeId: "r1", day: "mon" }],
    revId: "rev-1",
    contributorUserIds: [OWNER_UID],
    createdAt: EARLY,
    updatedAt: EARLY,
  };
}

function dinerBody(householdId: string): Record<string, unknown> {
  return {
    householdId,
    name: "Lisa",
    ageBand: "child",
    createdBy: OWNER_UID,
    createdAt: EARLY,
    updatedAt: EARLY,
  };
}

function familyRatingBody(householdId: string): Record<string, unknown> {
  return {
    recipeId: "r1",
    householdId,
    memberId: "diner-1",
    memberType: "diner",
    stars: 4,
    enteredByUid: OWNER_UID,
    createdAt: EARLY,
    lastUpdatedAt: EARLY,
  };
}

async function seed(): Promise<void> {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const f = ctx.firestore();
    await f.doc(`feedback/fb-own`).set(feedbackBody(OWNER_UID));
    await f.doc(`feedback/fb-other`).set(feedbackBody(STRANGER_UID));

    await f.doc(`conversations/${DM_ID}`).set({
      participantIds: [MEMBER_UID, OWNER_UID],
      createdAt: EARLY,
      updatedAt: EARLY,
      lastMessage: null,
    });
    await f.doc(`messages/dm-1`).set(messageBody(DM_ID, OWNER_UID, EARLY));
    await f.doc(`messages/dm-2`).set(messageBody(DM_ID, MEMBER_UID, LATER));

    await f.doc(`conversations/${GROUP_CONV_ID}`).set(groupConversationBody());
    // Sent before MEMBER_UID joined: the row the cut-off exists to hide.
    await f
      .doc(`messages/grp-1`)
      .set(messageBody(GROUP_CONV_ID, OWNER_UID, EARLY));
    await f
      .doc(`messages/grp-2`)
      .set(messageBody(GROUP_CONV_ID, MEMBER_UID, LATER));

    await f
      .doc(`group_weekly_menu_plans/${GROUP_ID}_2026-W18`)
      .set(groupPlanBody(GROUP_ID, { [OWNER_UID]: "admin", [MEMBER_UID]: "edit" }));
    await f
      .doc(`group_weekly_menu_plans/xq-other-group_2026-W18`)
      .set(groupPlanBody("xq-other-group", { [STRANGER_UID]: "admin" }));

    await f
      .doc(`unified_shared_shopping_lists/xq-list-1`)
      .set(sharedListBody(OWNER_UID, { [OWNER_UID]: "admin", [MEMBER_UID]: "edit" }));
    await f
      .doc(`unified_shared_shopping_lists/xq-list-2`)
      .set(sharedListBody(STRANGER_UID, { [STRANGER_UID]: "admin" }));

    await f
      .doc(`households/${HOUSEHOLD_ID}`)
      .set(householdBody([OWNER_UID, MEMBER_UID]));
    await f.doc(`households/xq-other-household`).set(householdBody([STRANGER_UID]));
    const hh = `households/${HOUSEHOLD_ID}`;
    // Three rows each, so a page of two leaves a second page for startAfter.
    for (const id of ["a", "b", "c"]) {
      await f
        .doc(`${hh}/lists/main/household_list_items/item-${id}`)
        .set(listItemBody(`item-${id}`));
      await f.doc(`${hh}/household_pantry/p-${id}`).set(pantryBody(`Mjöl ${id}`));
      await f.doc(`${hh}/household_meal_boxes/m-${id}`).set(mealBoxBody(`Gryta ${id}`));
      await f.doc(`${hh}/dish_wishes/${OWNER_UID}_r-${id}`).set(dishWishBody(`r-${id}`));
    }
    await f.doc(`${hh}/household_away/${MEMBER_UID}`).set({
      uid: MEMBER_UID, from: "2026-12-21", to: "2026-12-24", updatedAt: EARLY,
    });
    await f
      .doc(`${hh}/weeks/2026-W50`)
      .set(householdWeekBody(new Date("2026-12-07T00:00:00Z")));
    await f
      .doc(`${hh}/weeks/2026-W51`)
      .set(householdWeekBody(new Date("2026-12-14T00:00:00Z")));
    await f
      .doc(`${hh}/weeks/2026-W52`)
      .set(householdWeekBody(new Date("2026-12-21T00:00:00Z")));

    await f.doc(`diner_profiles/xq-diner-1`).set(dinerBody(HOUSEHOLD_ID));
    await f.doc(`diner_profiles/xq-diner-2`).set(dinerBody("xq-other-household"));
    await f.doc(`family_ratings/r1|diner-1`).set(familyRatingBody(HOUSEHOLD_ID));
    await f
      .doc(`family_ratings/r1|diner-9`)
      .set(familyRatingBody("xq-other-household"));
  });
}

// ====================================================================
// FEEDBACK — FirebaseFeedbackRepository.exportFeedbackByUser
// ====================================================================

const feedbackQuery = (as: Firestore, uid: string) =>
  query(collection(as, "feedback"), where("userId", "==", uid), limit(1000));

// F1
test("feedback: the owner lists their own feedback by userId", async () => {
  const snap = await assertSucceeds(
    getDocs(feedbackQuery(as(OWNER_UID), OWNER_UID))
  );
  const ids = snap.docs.map((d) => d.id);
  if (ids.join(",") !== "fb-own") throw new Error(`unexpected rows: ${ids}`);
});

// F1b: the owner arm reads the stored userId, so an unfiltered list fails.
test("feedback: an unfiltered list is refused to a non-admin", async () => {
  await assertFails(getDocs(query(collection(as(OWNER_UID), "feedback"), limit(10))));
});

// F2
test("feedback: a stranger cannot list another user's feedback", async () => {
  await assertFails(getDocs(feedbackQuery(as(STRANGER_UID), OWNER_UID)));
});

// ====================================================================
// CHAT MESSAGES — FirebaseDataExportRepository conversations export and
// MessageDeletionModule._eraseOneConversation
// ====================================================================

// The export's conversation list, which every message query depends on.
// M0
test("messages: the conversation list by participantIds is allowed", async () => {
  await assertSucceeds(
    getDocs(
      query(
        collection(as(MEMBER_UID), "conversations"),
        where("participantIds", "array-contains", MEMBER_UID),
        limit(500)
      )
    )
  );
});

/** The export's message query, built the way the Dart loop builds it. */
async function exportMessagesQuery(fs_: Firestore, uid: string, convId: string) {
  const convo = await getDoc(doc(fs_, "conversations", convId));
  const ownStamp = (convo.data()?.memberSince ?? {})[uid];
  const base = collection(fs_, "messages");
  return ownStamp
    ? query(
        base,
        where("conversationId", "==", convId),
        where("sentAt", ">=", ownStamp),
        orderBy("sentAt"),
        limit(501)
      )
    : query(
        base,
        where("conversationId", "==", convId),
        orderBy("sentAt"),
        limit(501)
      );
}

// M1
test("messages: DM export query is allowed to a participant", async () => {
  const fs_ = as(MEMBER_UID);
  await assertSucceeds(getDocs(await exportMessagesQuery(fs_, MEMBER_UID, DM_ID)));
});

// M2
test("messages: DM export query is refused to a non-participant", async () => {
  await assertFails(
    getDocs(
      query(
        collection(as(STRANGER_UID), "messages"),
        where("conversationId", "==", DM_ID),
        orderBy("sentAt"),
        limit(501)
      )
    )
  );
});

// M3
test("messages: group export query with the memberSince cut-off is allowed to a late joiner", async () => {
  const fs_ = as(MEMBER_UID);
  const q = await exportMessagesQuery(fs_, MEMBER_UID, GROUP_CONV_ID);
  const snap = await assertSucceeds(getDocs(q));
  // The cut-off filter really applied: grp-1 predates the join.
  const ids = snap.docs.map((d) => d.id);
  if (ids.includes("grp-1") || !ids.includes("grp-2")) {
    throw new Error(`unexpected rows: ${ids.join(",")}`);
  }
});

// M4: the control that makes M3 about the cut-off.
test("messages: group export query WITHOUT the cut-off is refused to a late joiner", async () => {
  await assertFails(
    getDocs(
      query(
        collection(as(MEMBER_UID), "messages"),
        where("conversationId", "==", GROUP_CONV_ID),
        orderBy("sentAt"),
        limit(501)
      )
    )
  );
});

const ownMessagesIn = (fs_: Firestore, convId: string, uid: string) =>
  query(
    collection(fs_, "messages"),
    where("conversationId", "==", convId),
    where("senderId", "==", uid)
  );

// M5
test("messages: cleanup query for own messages in a DM is allowed", async () => {
  await assertSucceeds(getDocs(ownMessagesIn(as(MEMBER_UID), DM_ID, MEMBER_UID)));
});

// M6
test("messages: cleanup query in a DM is refused to a non-participant", async () => {
  await assertFails(
    getDocs(ownMessagesIn(as(STRANGER_UID), DM_ID, STRANGER_UID))
  );
});

// M7: the group read limb needs sentAt >= memberSince, which this query
// cannot prove. `deleteAllMessagesForUser` has no caller in lib/; account
// erasure runs on the server.
test("MEASUREMENT (BUT-2581 gap): cleanup query for own messages in a group is refused to a member", async () => {
  await assertFails(
    getDocs(ownMessagesIn(as(MEMBER_UID), GROUP_CONV_ID, MEMBER_UID))
  );
});

// ====================================================================
// GROUP WEEKLY PLANS — FirebaseGroupWeeklyMenuPlanRepository export
// ====================================================================

const byMemberKey = (fs_: Firestore, coll: string, uid: string, n: number) =>
  query(collection(fs_, coll), where(`memberPermissions.${uid}`, "!=", null), limit(n));

// G1
test("group plans: export by memberPermissions.<uid> is allowed to a member", async () => {
  const snap = await assertSucceeds(
    getDocs(byMemberKey(as(MEMBER_UID), "group_weekly_menu_plans", MEMBER_UID, 1000))
  );
  if (snap.size !== 1) throw new Error(`expected 1 plan, got ${snap.size}`);
});

// G2
test("group plans: a stranger cannot query by another user's memberPermissions key", async () => {
  await assertFails(
    getDocs(byMemberKey(as(STRANGER_UID), "group_weekly_menu_plans", MEMBER_UID, 1000))
  );
});

// ====================================================================
// SHARED SHOPPING LISTS — exportSharedShoppingListsAsMember and
// ShoppingRepositoryQueryModule (limit 20 / 200)
// ====================================================================

// S1
test("shared lists: export by memberPermissions.<uid> is allowed to a member", async () => {
  const snap = await assertSucceeds(
    getDocs(byMemberKey(as(MEMBER_UID), "unified_shared_shopping_lists", MEMBER_UID, 500))
  );
  if (snap.size !== 1) throw new Error(`expected 1 list, got ${snap.size}`);
});

// S2
test("shared lists: the app's limit-20 member query is allowed", async () => {
  await assertSucceeds(
    getDocs(byMemberKey(as(MEMBER_UID), "unified_shared_shopping_lists", MEMBER_UID, 20))
  );
});

// S3
test("shared lists: the app's limit-200 member stream query is allowed", async () => {
  await assertSucceeds(
    getDocs(byMemberKey(as(MEMBER_UID), "unified_shared_shopping_lists", MEMBER_UID, 200))
  );
});

// S4
test("shared lists: a stranger cannot query by another user's memberPermissions key", async () => {
  await assertFails(
    getDocs(byMemberKey(as(STRANGER_UID), "unified_shared_shopping_lists", MEMBER_UID, 500))
  );
});

// ====================================================================
// HOUSEHOLD ROWS — FirebaseHouseholdRepository._exportRows / exportWeeks
// ====================================================================

const ROW_COLLECTIONS: [string, string[]][] = [
  ["list items", ["lists", "main", "household_list_items"]],
  ["pantry", ["household_pantry"]],
  ["meal boxes", ["household_meal_boxes"]],
  ["dish wishes", ["dish_wishes"]],
  ["weeks", ["weeks"]],
];

for (const [label, segments] of ROW_COLLECTIONS) {
  const rows = (fs_: Firestore) =>
    collection(fs_, "households", HOUSEHOLD_ID, ...segments);

  // H1..H5
  test(`household ${label}: paged export (orderBy documentId, startAfter) is allowed to a member`, async () => {
    const fs_ = as(MEMBER_UID);
    const ordered = query(rows(fs_), orderBy(documentId()));
    const first = await assertSucceeds(getDocs(query(ordered, limit(2))));
    if (first.size !== 2) throw new Error(`page 1: ${first.size} rows`);
    const second = await assertSucceeds(
      getDocs(query(ordered, startAfter(first.docs[1]), limit(2)))
    );
    if (second.size !== 1) throw new Error(`page 2: ${second.size} rows`);
  });

  // H6..H10
  test(`household ${label}: export query is refused to a non-member`, async () => {
    await assertFails(
      getDocs(query(rows(as(STRANGER_UID)), orderBy(documentId()), limit(2)))
    );
  });
}

// ====================================================================
// HOUSEHOLD AWAY — FirebaseHouseholdRepository.exportOwnAway reads the
// requester's own trip by id, not a list
// ====================================================================

// HA1
test("household away: the requester's own trip is readable by id", async () => {
  const snap = await assertSucceeds(
    getDoc(doc(as(MEMBER_UID), "households", HOUSEHOLD_ID, "household_away", MEMBER_UID))
  );
  if (snap.data()?.to !== "2026-12-24") throw new Error("the trip was not read");
});

// HA2
test("household away: the same read is refused to a non-member", async () => {
  await assertFails(
    getDoc(doc(as(STRANGER_UID), "households", HOUSEHOLD_ID, "household_away", MEMBER_UID))
  );
});

// ====================================================================
// DINER PROFILES / FAMILY RATINGS — getByHousehold / getForHousehold
// ====================================================================

// D1
test("diner profiles: query by householdId is allowed to a member", async () => {
  const snap = await assertSucceeds(
    getDocs(
      query(collection(as(MEMBER_UID), "diner_profiles"), where("householdId", "==", HOUSEHOLD_ID))
    )
  );
  if (snap.size !== 1) throw new Error(`expected 1 profile, got ${snap.size}`);
});

// D2
test("diner profiles: query by householdId is refused to a non-member", async () => {
  await assertFails(
    getDocs(
      query(collection(as(STRANGER_UID), "diner_profiles"), where("householdId", "==", HOUSEHOLD_ID))
    )
  );
});

// FR1
test("family ratings: query by householdId is allowed to a member", async () => {
  const snap = await assertSucceeds(
    getDocs(
      query(collection(as(MEMBER_UID), "family_ratings"), where("householdId", "==", HOUSEHOLD_ID))
    )
  );
  if (snap.size !== 1) throw new Error(`expected 1 rating, got ${snap.size}`);
});

// FR2
test("family ratings: the per-recipe stream query is allowed to a member", async () => {
  await assertSucceeds(
    getDocs(
      query(
        collection(as(MEMBER_UID), "family_ratings"),
        where("householdId", "==", HOUSEHOLD_ID),
        where("recipeId", "==", "r1"),
        limit(50)
      )
    )
  );
});

// FR3
test("family ratings: query by householdId is refused to a non-member", async () => {
  await assertFails(
    getDocs(
      query(collection(as(STRANGER_UID), "family_ratings"), where("householdId", "==", HOUSEHOLD_ID))
    )
  );
});

// ====================================================================
// HOUSEHOLD WEEK SCRUB — FirebaseHouseholdWeekPlanRepository
// .removeRecipeFromAllPlans
// ====================================================================

const scrubQuery = (fs_: Firestore) =>
  query(
    collection(fs_, "households", HOUSEHOLD_ID, "weeks"),
    where(documentId(), ">=", "2026-W51"),
    limit(60)
  );

// W1
test("household weeks: recipe-delete scrub query (documentId >= week) is allowed to a member", async () => {
  const snap = await assertSucceeds(getDocs(scrubQuery(as(MEMBER_UID))));
  if (snap.size !== 2) throw new Error(`expected 2 weeks, got ${snap.size}`);
});

// W2
test("household weeks: recipe-delete scrub query is refused to a non-member", async () => {
  await assertFails(getDocs(scrubQuery(as(STRANGER_UID))));
});

async function run(): Promise<void> {
  console.log("export / cleanup list-query rules tests (BUT-2581)");
  console.log("==================================================\n");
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
