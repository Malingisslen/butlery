/**
 * Firestore rules tests for the LIST QUERIES the app's screens send, for the
 * collections whose rule reads a field of the document or looks up a friend or
 * household. The Dart tests of these queries run against a fake that applies
 * no rules; the Art. 15 export's queries are in export-queries-rules.test.ts.
 *
 * Rules are not filters: a list query is refused unless the rule holds for
 * every document it could return. Each allowed case sends the shape the Dart
 * code sends (copied from the file named beside it) as the legitimate reader
 * and checks WHICH documents come back; each has a refused twin.
 *
 * The emulator answers a query whose index is missing, production refuses it,
 * so every query is also checked against firestore.indexes.json
 * ([missingIndex]). That file is what gets deployed; nothing here reads which
 * indexes production has.
 *
 * Prerequisite: Firestore emulator on 127.0.0.1:8080.
 * Run with: npx ts-node src/__tests__/app-list-queries-rules.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import {
  initializeTestEnvironment,
  RulesTestEnvironment,
  assertFails,
  assertSucceeds,
} from "@firebase/rules-unit-testing";
import {
  Firestore,
  Query,
  QueryConstraint,
  collection,
  collectionGroup,
  doc,
  documentId,
  getCountFromServer,
  getDocs,
  limit,
  orderBy,
  query,
  setDoc,
  updateDoc,
  where,
} from "firebase/firestore";

const INDEXES_PATH = path.resolve(__dirname, "../../../firestore.indexes.json");
const PROJECT_ID = "butlery-rules-app-list-queries";
const RULES_PATH = path.resolve(__dirname, "../../../firestore.rules");

const ME = "alq-me";
const FRIEND = "alq-friend";
const GROUP_MATE = "alq-group-mate"; // in a group with ME, not ME's friend
const STRANGER = "alq-stranger";

const HOUSEHOLD = "alq-household";
const GROUP = "alq-group";

const OLD = new Date("2026-03-01T10:00:00Z");
const MID = new Date("2026-04-01T10:00:00Z");
const NEW = new Date("2026-05-01T10:00:00Z");

let env: RulesTestEnvironment;

type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
function test(name: string, fn: TestFn): void {
  tests.push({ name, fn });
}

const as = (uid: string): Firestore =>
  env.authenticatedContext(uid).firestore() as unknown as Firestore;

type Build = (db: Firestore, uid: string) => Query;

const on =
  (coll: string, constraints: (uid: string) => QueryConstraint[]): Build =>
  (db, uid) => query(collection(db, coll), ...constraints(uid));

// ---------------------------------------------------------------------------
// Indexes
// ---------------------------------------------------------------------------

interface IndexField {
  fieldPath: string;
  order?: string;
  arrayConfig?: string;
}
interface IndexFile {
  indexes: {
    collectionGroup: string;
    queryScope: string;
    fields: IndexField[];
  }[];
  fieldOverrides: {
    collectionGroup: string;
    fieldPath: string;
    indexes: { queryScope: string; order?: string; arrayConfig?: string }[];
  }[];
}
const indexFile: IndexFile = JSON.parse(fs.readFileSync(INDEXES_PATH, "utf8"));

interface FieldRef {
  segments: string[];
}
interface InternalQuery {
  path: { segments: string[] };
  collectionGroup: string | null;
  filters: { field: FieldRef; op: string }[];
  explicitOrderBy: { field: FieldRef; dir: string }[];
}

/**
 * The index [q] needs and firestore.indexes.json lacks, or null. Equality
 * filters alone are served by merging single-field indexes; an equality next
 * to a range or a sort needs a composite one. A field override replaces the
 * automatic single-field indexes, and a collection-group query has none
 * without one.
 */
function missingIndex(q: Query): string | null {
  const { _query } = q as unknown as { _query: InternalQuery };
  const name = (f: FieldRef) => f.segments.join(".");
  const group = _query.collectionGroup;
  const coll = group ?? _query.path.segments.slice(-1)[0];
  const scope = group === null ? "COLLECTION" : "COLLECTION_GROUP";

  const isEquality = (op: string) => ["==", "in", "array-contains"].includes(op);
  const equal = _query.filters
    .filter((f) => isEquality(f.op))
    .map((f) => ({
      field: name(f.field),
      kind: f.op === "array-contains" ? "CONTAINS" : "ASCENDING",
    }));
  const sorted = _query.explicitOrderBy
    .map((o) => ({
      field: name(o.field),
      kind: o.dir === "desc" ? "DESCENDING" : "ASCENDING",
    }))
    .filter((o) => o.field !== "__name__");
  for (const f of _query.filters) {
    const field = name(f.field);
    if (isEquality(f.op) || field === "__name__") continue;
    if (!sorted.some((o) => o.field === field)) {
      sorted.push({ field, kind: "ASCENDING" });
    }
  }

  if ((equal.length > 0 && sorted.length > 0) || sorted.length > 1) {
    const has = indexFile.indexes.some((i) => {
      if (i.collectionGroup !== coll || i.queryScope !== scope) return false;
      if (i.fields.length !== equal.length + sorted.length) return false;
      const head = i.fields.slice(0, equal.length);
      const tail = i.fields.slice(equal.length);
      return (
        equal.every((e) =>
          head.some(
            (h) =>
              h.fieldPath === e.field &&
              (e.kind === "CONTAINS") === (h.arrayConfig === "CONTAINS")
          )
        ) &&
        sorted.every(
          (o, n) => tail[n].fieldPath === o.field && tail[n].order === o.kind
        )
      );
    });
    if (has) return null;
    const wanted = [...equal, ...sorted].map((f) => `${f.field} ${f.kind}`);
    return `${coll} (${scope}): ${wanted.join(", ")}`;
  }

  for (const f of [...equal, ...sorted]) {
    const override = indexFile.fieldOverrides.find(
      (o) => o.collectionGroup === coll && o.fieldPath === f.field
    );
    const has = override
      ? override.indexes.some(
          (i) =>
            i.queryScope === scope && (i.arrayConfig ?? i.order) === f.kind
        )
      : scope === "COLLECTION";
    if (!has) return `${coll} (${scope}): ${f.field} ${f.kind}`;
  }
  return null;
}

/**
 * App queries whose index the file lacks today. An entry that is no longer
 * missing fails the last case, so it has to leave the list with the fix. A
 * range filter with no sort reads in ascending order, which an index on the
 * same fields in descending order does not serve
 * (firebase.google.com/docs/firestore/query-data/index-overview).
 */
const KNOWN_MISSING_INDEXES = new Set<string>([
  "notification_delivery (COLLECTION): targetUserId ASCENDING, sentAt ASCENDING",
  "notification_engagement (COLLECTION): userId ASCENDING, timestamp ASCENDING",
]);
const seenMissing = new Set<string>();

function checkIndex(q: Query): void {
  const missing = missingIndex(q);
  if (missing === null) return;
  seenMissing.add(missing);
  if (!KNOWN_MISSING_INDEXES.has(missing)) {
    throw new Error(`no index in firestore.indexes.json for ${missing}`);
  }
}

async function idsOf(q: Query): Promise<string[]> {
  checkIndex(q);
  const snap = await assertSucceeds(getDocs(q));
  return snap.docs.map((d) => d.id);
}

function expectIds(actual: string[], expected: string[]): void {
  if (JSON.stringify(actual) !== JSON.stringify(expected)) {
    throw new Error(
      `expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`
    );
  }
}

/**
 * `build` as ME returns exactly `expected`, in order; the same query (still
 * asking for ME's rows) is refused to a stranger.
 */
function ownRows(name: string, build: Build, expected: string[]): void {
  test(`${name}: allowed to the reader`, async () => {
    expectIds(await idsOf(build(as(ME), ME)), expected);
  });
  test(`${name}: refused to a stranger`, async () => {
    await assertFails(getDocs(build(as(STRANGER), ME)));
  });
}

// ---------------------------------------------------------------------------
// Seed. Every collection also holds a row ME may not read, so a query that
// asks too wide is refused by a real document and not only in theory.
// ---------------------------------------------------------------------------

function socialRequest(
  type: string,
  fromUserId: string,
  toUserId: string,
  sentAt: Date,
  extra: Record<string, unknown> = {}
): Record<string, unknown> {
  return { type, fromUserId, toUserId, status: "pending", sentAt, ...extra };
}

const SEED: Record<string, Record<string, unknown>> = {
  [`users/${FRIEND}/friends/${ME}`]: { addedAt: OLD },
  [`users/${ME}/friends/${FRIEND}`]: { addedAt: OLD },

  [`households/${HOUSEHOLD}`]: {
    name: "Hemma",
    createdBy: ME,
    memberUserIds: [ME, FRIEND],
    memberPermissions: { [ME]: "admin", [FRIEND]: "editor" },
  },
  "households/alq-other-household": {
    name: "Grannen",
    createdBy: STRANGER,
    memberUserIds: [STRANGER],
    memberPermissions: { [STRANGER]: "admin" },
  },
  [`households/${HOUSEHOLD}/lists/main/household_list_items/open`]: {
    name: "Mjölk",
    bought: false,
  },
  [`households/${HOUSEHOLD}/lists/main/household_list_items/ticked`]: {
    name: "Ägg",
    bought: true,
    purchasedAt: NEW,
  },

  "social_requests/fr-in": socialRequest("friend", FRIEND, ME, OLD),
  "social_requests/fr-out": socialRequest("friend", ME, FRIEND, OLD),
  "social_requests/gi-in-old": socialRequest("groupInvitation", FRIEND, ME, OLD),
  "social_requests/gi-in-new": socialRequest("groupInvitation", FRIEND, ME, NEW),
  "social_requests/gi-out": socialRequest("groupInvitation", ME, FRIEND, MID),
  "social_requests/li-in": socialRequest("listInvitation", FRIEND, ME, MID, {
    listId: "l1",
  }),
  "social_requests/li-out": socialRequest("listInvitation", ME, FRIEND, MID, {
    listId: "l2",
  }),
  "social_requests/ri-in": socialRequest("recipeInvitation", FRIEND, ME, MID),
  // Through a group: no sender on the row.
  "social_requests/ri-out-group": {
    type: "recipeInvitation",
    recipeOwnerId: ME,
    viaGroupId: "g1",
    toUserId: FRIEND,
    status: "pending",
    sentAt: MID,
  },
  "social_requests/ri-in-group": {
    type: "recipeInvitation",
    recipeOwnerId: STRANGER,
    viaGroupId: "g1",
    toUserId: ME,
    status: "pending",
    sentAt: MID,
  },
  "social_requests/rsr-in-old": socialRequest("recipeShareRequest", FRIEND, ME, OLD, {
    recipeId: "r1",
  }),
  "social_requests/rsr-in-new": socialRequest("recipeShareRequest", GROUP_MATE, ME, NEW, {
    recipeId: "r1",
  }),
  "social_requests/rsr-in-other": socialRequest("recipeShareRequest", FRIEND, ME, MID, {
    recipeId: "r2",
  }),
  "social_requests/rsr-out": socialRequest("recipeShareRequest", ME, FRIEND, MID, {
    recipeId: "r1",
  }),
  "social_requests/ri-out": socialRequest("recipeInvitation", ME, FRIEND, MID),
  [`users/${ME}/invited_recipes/${FRIEND}_r1`]: { ownerId: FRIEND, state: "active" },
  [`recipe_invite_members/${ME}_r1`]: { ownerId: ME, recipeId: "r1", memberIds: [FRIEND] },
  [`recipe_invite_members/${FRIEND}_r1`]: { ownerId: FRIEND, recipeId: "r1", memberIds: [ME] },
  "social_requests/others": socialRequest("friend", STRANGER, FRIEND, OLD),

  "recipe_comments/mine": {
    recipeId: "r1",
    authorId: ME,
    recipeOwnerId: FRIEND,
    sharedWithUserIds: [],
    content: "Gott",
    createdAt: OLD,
  },
  "recipe_comments/shared": {
    recipeId: "r1",
    authorId: FRIEND,
    recipeOwnerId: FRIEND,
    sharedWithUserIds: [ME],
    content: "Tack",
    createdAt: MID,
  },
  "recipe_comments/on-mine": {
    recipeId: "r1",
    authorId: FRIEND,
    recipeOwnerId: ME,
    sharedWithUserIds: [],
    content: "Mer salt",
    createdAt: NEW,
  },
  "recipe_comments/hidden": {
    recipeId: "r1",
    authorId: STRANGER,
    recipeOwnerId: FRIEND,
    sharedWithUserIds: [],
    content: "Ej för dig",
    createdAt: NEW,
  },

  "activity_events/friend-old": {
    actorId: FRIEND,
    type: "cooked",
    recipeId: "r1",
    createdAt: OLD,
  },
  "activity_events/friend-new": {
    actorId: FRIEND,
    type: "cooked",
    recipeId: "r2",
    createdAt: NEW,
  },
  "activity_events/mate": {
    actorId: GROUP_MATE,
    type: "cooked",
    recipeId: "r3",
    createdAt: MID,
  },

  "shared_content/recipe-old": {
    contentType: "recipe",
    sharedByUserId: FRIEND,
    sharedToUserIds: [ME],
    sharedAt: OLD,
  },
  "shared_content/recipe-new": {
    contentType: "recipe",
    sharedByUserId: FRIEND,
    sharedToUserIds: [ME, GROUP_MATE],
    sharedAt: NEW,
  },
  "shared_content/menu": {
    contentType: "menu",
    sharedByUserId: FRIEND,
    sharedToUserIds: [ME],
    sharedAt: MID,
  },
  "shared_content/not-to-me": {
    contentType: "recipe",
    sharedByUserId: FRIEND,
    sharedToUserIds: [GROUP_MATE],
    sharedAt: NEW,
  },
  // Copies `shareRecipeCopies` sent: no `sharedByUserId`, and a held reader is
  // off the recipient list.
  "shared_content/rc_alq_mine": {
    contentType: "recipe",
    copySenderId: FRIEND,
    originalRecipeId: "copied",
    sharedToUserIds: [ME],
    sharedAt: OLD,
  },
  "shared_content/rc_alq_theirs": {
    contentType: "recipe",
    copySenderId: FRIEND,
    originalRecipeId: "copied",
    sharedToUserIds: [GROUP_MATE],
    sharedAt: OLD,
  },
  "shared_content/rc_alq_held": {
    contentType: "recipe",
    copySenderId: FRIEND,
    originalRecipeId: "copied",
    sharedToUserIds: [],
    blockHeldUserIds: [ME],
    sharedAt: OLD,
  },
  "shared_content/from-me": {
    contentType: "recipe",
    sharedByUserId: ME,
    sharedToUserIds: [FRIEND],
    originalRecipeId: "r1",
    sharedAt: MID,
  },
  [`shared_content/recipe-new/members/${ME}`]: {
    userId: ME,
    addedBy: FRIEND,
    addedAt: NEW,
  },
  [`shared_content/recipe-new/members/${GROUP_MATE}`]: {
    userId: GROUP_MATE,
    addedBy: FRIEND,
    addedAt: NEW,
  },

  "user_notifications/read": { userId: ME, isRead: true, createdAt: OLD },
  "user_notifications/unread": { userId: ME, isRead: false, createdAt: NEW },
  "user_notifications/theirs": {
    userId: FRIEND,
    isRead: false,
    createdAt: NEW,
  },
  "notification_history/h1": { userId: ME, opened: false, sentAt: OLD },
  "notification_history/h2": { userId: ME, opened: true, sentAt: NEW },
  "notification_history/theirs": { userId: FRIEND, opened: false, sentAt: NEW },
  "notification_batches/b1": { userId: ME, scheduledFor: OLD },
  "notification_batches/theirs": { userId: FRIEND, scheduledFor: OLD },
  "notification_delivery/d1": {
    senderId: FRIEND,
    targetUserId: ME,
    sentAt: NEW,
  },
  "notification_delivery/theirs": {
    senderId: FRIEND,
    targetUserId: GROUP_MATE,
    sentAt: NEW,
  },
  "notification_engagement/e1": { userId: ME, timestamp: NEW },
  "notification_engagement/theirs": { userId: FRIEND, timestamp: NEW },
  [`user_fcm_tokens/${ME}_d1`]: {
    userId: ME,
    isActive: true,
    lastSeen: OLD,
    token: "t1",
  },
  [`user_fcm_tokens/${FRIEND}_d1`]: {
    userId: FRIEND,
    isActive: true,
    lastSeen: OLD,
    token: "t2",
  },

  "conversations/c-old": { participantIds: [ME, FRIEND], updatedAt: OLD },
  "conversations/c-new": { participantIds: [ME, FRIEND], updatedAt: NEW },
  "conversations/c-theirs": {
    participantIds: [FRIEND, STRANGER],
    updatedAt: NEW,
  },

  [`users/${FRIEND}/friend_categories/${GROUP}`]: {
    ownerId: FRIEND,
    name: "Matlaget",
    friendUserIds: [ME, GROUP_MATE],
  },
  [`users/${FRIEND}/friend_categories/private`]: {
    ownerId: FRIEND,
    name: "Privat",
    friendUserIds: [STRANGER],
  },

  "realtime_resources/live": {
    type: "menu",
    ownerId: FRIEND,
    participantIds: [FRIEND, ME],
  },
  "realtime_resources/theirs": {
    type: "menu",
    ownerId: FRIEND,
    participantIds: [FRIEND],
  },
  "realtime_menus/legacy": { ownerId: FRIEND, participantIds: [FRIEND, ME] },
  "realtime_menus/theirs": { ownerId: FRIEND, participantIds: [FRIEND] },
  "menus/m1": { sharedByUserId: ME, menuTitle: "Vecka", sharedToUserIds: [] },
  "menus/theirs": {
    sharedByUserId: FRIEND,
    menuTitle: "Deras",
    sharedToUserIds: [],
  },

  [`public_profiles/${FRIEND}`]: { displayName: "Vän", isSearchable: true },
  [`public_profiles/${STRANGER}`]: { displayName: "Dold", isHidden: true },
  [`users/${FRIEND}/public_recipes/p-old`]: { title: "A", updatedAt: OLD },
  [`users/${FRIEND}/public_recipes/p-new`]: { title: "B", updatedAt: NEW },
  [`users/${STRANGER}/public_recipes/p1`]: { title: "C", updatedAt: NEW },

  "reports/rep1": { reporterId: ME, status: "new", createdAt: OLD },
  "reports/theirs": { reporterId: FRIEND, status: "new", createdAt: OLD },
  "parsing_corrections/pc1": { userId: ME, timestamp: OLD },
  "parsing_corrections/theirs": { userId: FRIEND, timestamp: OLD },
};

// ---------------------------------------------------------------------------
// Household (firebase_household_repository.dart getForUser / shareStanding,
// firebase_household_week_plan_repository.dart householdWeekOwner,
// household_shopping_repository.dart listQueries)
// ---------------------------------------------------------------------------

ownRows(
  "households: the user's households by memberUserIds",
  on("households", (uid) => [
    where("memberUserIds", "array-contains", uid),
    limit(50),
  ]),
  [HOUSEHOLD]
);

const LIST_ITEMS = `households/${HOUSEHOLD}/lists/main/household_list_items`;

ownRows(
  "household list: the rows not ticked",
  on(LIST_ITEMS, () => [where("bought", "==", false)]),
  ["open"]
);

ownRows(
  "household list: the rows ticked lately",
  on(LIST_ITEMS, () => [where("purchasedAt", ">=", MID)]),
  ["ticked"]
);

// ---------------------------------------------------------------------------
// Friend requests and invitations (firebase_social_request_repository.dart,
// list_invitation_repository.dart, incoming_invitations.dart,
// firebase_invited_recipe_repository.dart, friends_firebase_sync.dart)
// ---------------------------------------------------------------------------

const requests = (...c: QueryConstraint[]) =>
  on("social_requests", () => c);
const pendingFriend = [
  where("type", "==", "friend"),
  where("status", "==", "pending"),
  limit(50),
];

ownRows(
  "social requests: incoming friend requests",
  requests(where("toUserId", "==", ME), ...pendingFriend),
  ["fr-in"]
);
ownRows(
  "social requests: sent friend requests",
  requests(where("fromUserId", "==", ME), ...pendingFriend),
  ["fr-out"]
);
ownRows(
  "social requests: received group invitations, newest first",
  requests(
    where("toUserId", "==", ME),
    where("type", "==", "groupInvitation"),
    orderBy("sentAt", "desc"),
    limit(50)
  ),
  ["gi-in-new", "gi-in-old"]
);
ownRows(
  "social requests: sent group invitations",
  requests(
    where("fromUserId", "==", ME),
    where("type", "==", "groupInvitation"),
    orderBy("sentAt", "desc"),
    limit(50)
  ),
  ["gi-out"]
);
ownRows(
  "social requests: received list invitations",
  requests(
    where("toUserId", "==", ME),
    where("type", "==", "listInvitation"),
    where("status", "==", "pending"),
    limit(50)
  ),
  ["li-in"]
);
ownRows(
  "social requests: invitations sent for one list",
  requests(
    where("fromUserId", "==", ME),
    where("type", "==", "listInvitation"),
    where("listId", "==", "l2"),
    where("status", "==", "pending"),
    limit(50)
  ),
  ["li-out"]
);

ownRows(
  "social requests: received recipe invitations, a group's included",
  requests(
    where("toUserId", "==", ME),
    where("type", "==", "recipeInvitation"),
    where("status", "==", "pending"),
    limit(50)
  ),
  ["ri-in", "ri-in-group"]
);
// The app sorts these by `sentAt` itself; the ids come back in id order.
const askedToShare = (...c: QueryConstraint[]) =>
  requests(
    ...c,
    where("recipeId", "==", "r1"),
    where("type", "==", "recipeShareRequest"),
    where("status", "==", "pending"),
    limit(50)
  );
ownRows(
  "social requests: those asking the owner to share one recipe",
  askedToShare(where("toUserId", "==", ME)),
  ["rsr-in-new", "rsr-in-old"]
);
test("social requests: everyone's share requests for a recipe in one query is refused", async () => {
  await assertFails(getDocs(askedToShare()(as(ME), ME)));
});
test("social requests: only the owner may accept a share request, with the status alone", async () => {
  // recipe_share_request_module.dart, acceptRecipeShareRequest.
  const accept = (uid: string) =>
    updateDoc(doc(as(uid), "social_requests/rsr-in-other"), { status: "accepted" });
  await assertFails(accept(FRIEND));
  await assertFails(accept(STRANGER));
  await assertSucceeds(accept(ME));
});
ownRows(
  "social requests: list and recipe invitations in one listener",
  requests(
    where("toUserId", "==", ME),
    where("type", "in", ["listInvitation", "recipeInvitation"]),
    where("status", "==", "pending"),
    limit(100)
  ),
  ["li-in", "ri-in", "ri-in-group"]
);
ownRows(
  "social requests: recipe invitations I have sent by name, a group's left out",
  requests(
    where("fromUserId", "==", ME),
    where("type", "==", "recipeInvitation"),
    where("status", "==", "pending")
  ),
  ["ri-out"]
);
ownRows(
  "invited recipes: my reading copies",
  (db) => query(collection(db, `users/${ME}/invited_recipes`), limit(100)),
  [`${FRIEND}_r1`]
);
ownRows(
  "recipe invitations: those I have sent",
  (db) =>
    query(collection(db, "recipe_invite_members"), where("ownerId", "==", ME), limit(100)),
  [`${ME}_r1`]
);

test("social requests: rejecting or cancelling finds the unanswered ones between two", async () => {
  // friends_firebase_sync.dart, updateFriendRequestStatus.
  const between = (db: Firestore) =>
    query(
      collection(db, "social_requests"),
      where("fromUserId", "==", ME),
      where("toUserId", "==", FRIEND),
      where("type", "==", "friend"),
      where("status", "==", "pending")
    );
  expectIds(await idsOf(between(as(ME))), ["fr-out"]);
  expectIds(await idsOf(between(as(FRIEND))), ["fr-out"]);
  await assertFails(getDocs(between(as(STRANGER))));
});

// ---------------------------------------------------------------------------
// Comments (comment_visibility_queries.dart): three legs, merged on the client
// ---------------------------------------------------------------------------

const commentLeg = (leg: QueryConstraint): Build =>
  on("recipe_comments", () => [
    where("recipeId", "==", "r1"),
    leg,
    orderBy("createdAt"),
    limit(50),
  ]);

ownRows(
  "comments: on the reader's own recipe",
  commentLeg(where("recipeOwnerId", "==", ME)),
  ["on-mine"]
);
ownRows(
  "comments: shared with the reader",
  commentLeg(where("sharedWithUserIds", "array-contains", ME)),
  ["shared"]
);
ownRows(
  "comments: written by the reader",
  commentLeg(where("authorId", "==", ME)),
  ["mine"]
);

test("comments: every comment on a recipe in one query is refused", async () => {
  await assertFails(
    getDocs(
      query(
        collection(as(ME), "recipe_comments"),
        where("recipeId", "==", "r1"),
        orderBy("createdAt"),
        limit(50)
      )
    )
  );
});

// ---------------------------------------------------------------------------
// Activity feed (firebase_activity_event_repository.dart fetchFriendActivity)
// ---------------------------------------------------------------------------

const activityOf = (db: Firestore, actors: string[]) =>
  query(
    collection(db, "activity_events"),
    where("actorId", "in", actors),
    orderBy("createdAt", "desc"),
    limit(10)
  );

test("activity: friends' events, newest first", async () => {
  expectIds(await idsOf(activityOf(as(ME), [FRIEND])), [
    "friend-new",
    "friend-old",
  ]);
});

test("activity: refused to someone who is not a friend", async () => {
  await assertFails(getDocs(activityOf(as(STRANGER), [FRIEND])));
});

test("activity: one group member who is not a friend refuses the whole feed", async () => {
  // Why group_activity_feed.dart asks for the friends in the group only.
  await assertFails(getDocs(activityOf(as(ME), [FRIEND, GROUP_MATE])));
});

test("activity and cook snaps: the lookups follow the names, not the rows or the limit", async () => {
  // The rules make one friendship lookup per person named. Production allows
  // ten per query and the emulator twenty, so the app names ten at a time
  // (kFriendGatedWhereInLimit).
  const names = Array.from({ length: 21 }, (_, i) => `alq-many-${i}`);
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore() as unknown as Firestore;
    for (const n of names) {
      await setDoc(doc(db, `users/${n}/friends/${ME}`), { friendId: ME });
    }
  });
  const snapsOf = (people: string[]) =>
    query(
      collection(as(ME), "cook_snaps"),
      where("recipeId", "==", "r1"),
      where("userId", "in", people),
      where("visibility", "==", "sameAsRecipe"),
      orderBy("createdAt", "desc"),
      limit(1)
    );
  const eventsOf = (people: string[]) =>
    query(activityOf(as(ME), people), limit(1));
  for (const build of [snapsOf, eventsOf]) {
    checkIndex(build(names.slice(0, 10)));
    await assertSucceeds(getDocs(build(names.slice(0, 10))));
    await assertFails(getDocs(build(names)));
  }
});

// ---------------------------------------------------------------------------
// Shared content (firebase_group_shared_content_repository.dart,
// shared_recipe_owner_lookup.dart, received_copy_lookup.dart)
// ---------------------------------------------------------------------------

ownRows(
  "shared content: newest shares of one type to the reader",
  on("shared_content", (uid) => [
    where("contentType", "==", "recipe"),
    where("sharedToUserIds", "array-contains", uid),
    orderBy("sharedAt", "desc"),
    limit(100),
  ]),
  ["recipe-new", "recipe-old", "rc_alq_mine"]
);
ownRows(
  "shared content: the copies of one recipe the reader was sent",
  on("shared_content", (uid) => [
    where("copySenderId", "==", FRIEND),
    where("originalRecipeId", "==", "copied"),
    where("sharedToUserIds", "array-contains", uid),
    limit(50),
  ]),
  ["rc_alq_mine"]
);
ownRows(
  "shared content: the owner's shares of one recipe",
  on("shared_content", (uid) => [
    where("contentType", "==", "recipe"),
    where("sharedByUserId", "==", uid),
    where("originalRecipeId", "==", "r1"),
  ]),
  ["from-me"]
);

test("members: the reader's own memberships across all shares", async () => {
  const mine = (db: Firestore) =>
    query(collectionGroup(db, "members"), where("userId", "==", ME), limit(40));
  checkIndex(mine(as(ME)));
  const snap = await assertSucceeds(getDocs(mine(as(ME))));
  expectIds(
    snap.docs.map((d) => d.ref.path),
    [`shared_content/recipe-new/members/${ME}`]
  );
  await assertFails(getDocs(mine(as(STRANGER))));
});

// ---------------------------------------------------------------------------
// Notifications (firebase_notifications_repository.dart,
// firebase_notification_{history,batch,analytics}_repository.dart,
// firebase_device_repository.dart)
// ---------------------------------------------------------------------------

ownRows(
  "notifications: the inbox stream",
  on("user_notifications", (uid) => [
    where("userId", "==", uid),
    orderBy("createdAt", "desc"),
    limit(50),
  ]),
  ["unread", "read"]
);

test("notifications: the unread count", async () => {
  const unread = (db: Firestore) =>
    query(
      collection(db, "user_notifications"),
      where("userId", "==", ME),
      where("isRead", "==", false)
    );
  checkIndex(unread(as(ME)));
  const count = await assertSucceeds(getCountFromServer(unread(as(ME))));
  if (count.data().count !== 1) {
    throw new Error(`expected 1 unread, got ${count.data().count}`);
  }
  await assertFails(getCountFromServer(unread(as(STRANGER))));
});

ownRows(
  "notification history: newest first",
  on("notification_history", (uid) => [
    where("userId", "==", uid),
    orderBy("sentAt", "desc"),
    limit(50),
  ]),
  ["h2", "h1"]
);
ownRows(
  "notification batches: the ones due",
  on("notification_batches", (uid) => [
    where("userId", "==", uid),
    where("scheduledFor", "<=", MID),
  ]),
  ["b1"]
);
ownRows(
  "notification delivery: received since a date",
  on("notification_delivery", (uid) => [
    where("targetUserId", "==", uid),
    where("sentAt", ">", OLD),
  ]),
  ["d1"]
);
ownRows(
  "notification engagement: own since a date",
  on("notification_engagement", (uid) => [
    where("userId", "==", uid),
    where("timestamp", ">", OLD),
  ]),
  ["e1"]
);
ownRows(
  "push tokens: the user's active devices",
  on("user_fcm_tokens", (uid) => [
    where("userId", "==", uid),
    where("isActive", "==", true),
  ]),
  [`${ME}_d1`]
);
ownRows(
  "push tokens: the user's rows of one token",
  on("user_fcm_tokens", (uid) => [
    where("userId", "==", uid),
    where("token", "==", "t1"),
    where("isActive", "==", true),
  ]),
  [`${ME}_d1`]
);
ownRows(
  "push tokens: the user's old devices",
  on("user_fcm_tokens", (uid) => [
    where("userId", "==", uid),
    where("isActive", "==", true),
    where("lastSeen", "<", MID),
    limit(100),
  ]),
  [`${ME}_d1`]
);

// ---------------------------------------------------------------------------
// Chat and groups (conversation_query_module.dart,
// friend_category_repository.dart memberCategoriesStream, ping_service.dart)
// ---------------------------------------------------------------------------

ownRows(
  "conversations: the list, latest first",
  on("conversations", (uid) => [
    where("participantIds", "array-contains", uid),
    orderBy("updatedAt", "desc"),
    limit(50),
  ]),
  ["c-new", "c-old"]
);
ownRows(
  "groups: other people's groups the reader is in",
  (db, uid) =>
    query(
      collectionGroup(db, "friend_categories"),
      where("friendUserIds", "array-contains", uid),
      limit(200)
    ),
  [GROUP]
);

// ---------------------------------------------------------------------------
// Menus (unified_menu_service.dart)
// ---------------------------------------------------------------------------

ownRows(
  "menus: the user's saved menus",
  on("menus", (uid) => [where("sharedByUserId", "==", uid)]),
  ["m1"]
);
ownRows(
  "live menus: the ones the user has joined",
  on("realtime_resources", (uid) => [
    where("participantIds", "array-contains", uid),
  ]),
  ["live"]
);
ownRows(
  "live menus: the older collection",
  on("realtime_menus", (uid) => [
    where("participantIds", "array-contains", uid),
  ]),
  ["legacy"]
);

// ---------------------------------------------------------------------------
// Shown recipes on a profile (firebase_recipe_repository.dart)
// ---------------------------------------------------------------------------

const shownRecipes = (db: Firestore, owner: string) =>
  query(
    collection(db, `users/${owner}/public_recipes`),
    orderBy("updatedAt", "desc"),
    orderBy(documentId(), "desc"),
    limit(20)
  );

test("shown recipes: another person's profile, newest first", async () => {
  expectIds(await idsOf(shownRecipes(as(ME), FRIEND)), ["p-new", "p-old"]);
});

test("shown recipes: refused on a hidden profile and to someone the owner blocked", async () => {
  await assertFails(getDocs(shownRecipes(as(ME), STRANGER)));

  await assertSucceeds(getDocs(shownRecipes(as(GROUP_MATE), FRIEND)));
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(
      doc(
        ctx.firestore() as unknown as Firestore,
        `blocks/${FRIEND}_${GROUP_MATE}`
      ),
      { blockerId: FRIEND, blockedId: GROUP_MATE }
    );
  });
  await assertFails(getDocs(shownRecipes(as(GROUP_MATE), FRIEND)));
});

// ---------------------------------------------------------------------------
// Own reports and parse corrections (firebase_report_repository.dart,
// parsing_correction_repository.dart deleteUserCorrections)
// ---------------------------------------------------------------------------

ownRows(
  "reports: the reporter's own",
  on("reports", (uid) => [
    where("reporterId", "==", uid),
    orderBy("createdAt", "desc"),
    limit(50),
  ]),
  ["rep1"]
);
ownRows(
  "parse corrections: the user's own, for deletion",
  on("parsing_corrections", (uid) => [where("userId", "==", uid)]),
  ["pc1"]
);
test("parse corrections: the admin view's newest per site has its index", async () => {
  // parsing_details_viewmodel.dart
  checkIndex(
    query(
      collection(as(ME), "parsing_corrections"),
      where("domain", "==", "example.com"),
      orderBy("timestamp", "desc"),
      limit(50)
    )
  );
});

test("indexes: every known missing index is still missing", async () => {
  const fixed = [...KNOWN_MISSING_INDEXES].filter((k) => !seenMissing.has(k));
  if (fixed.length > 0) {
    throw new Error(`remove from KNOWN_MISSING_INDEXES: ${fixed.join("; ")}`);
  }
});

async function run(): Promise<void> {
  console.log("app list-query rules tests");
  console.log("==========================\n");
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: {
      rules: fs.readFileSync(RULES_PATH, "utf8"),
      host: "127.0.0.1",
      port: 8080,
    },
  });
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore() as unknown as Firestore;
    for (const [docPath, data] of Object.entries(SEED)) {
      await setDoc(doc(db, docPath), data);
    }
  });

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
  await env.cleanup();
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
