/**
 * Integration test: the family-data storage-limitation sweep (warn → purge).
 *
 * Runs `runDormantFamilyPurge` against the Firestore emulator with an injected
 * `now`. One pass, four households exercising every branch:
 *   - active (recent rating)            → untouched, no schedule
 *   - fresh-dormant (no schedule yet)    → WARNED (scheduled + notified), data kept
 *   - grace-elapsed (schedule in past)   → PURGED (family data deleted)
 *   - in-grace (schedule in future)      → kept (waiting out the grace window)
 *
 * Run: FIRESTORE_EMULATOR_HOST=localhost:8080 \
 *   ts-node src/__tests__/purge-dormant-family-data.integration.test.ts
 */

import { Timestamp, getFirestore } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";
import { readFileSync } from "fs";
import { join } from "path";
import type { InboxRow } from "../notifications/recipient-inbox";

process.env.FIRESTORE_EMULATOR_HOST =
  process.env.FIRESTORE_EMULATOR_HOST ?? "localhost:8080";
if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-family-purge" });
}
const db = getFirestore();

// eslint-disable-next-line @typescript-eslint/no-require-imports
const {
  runDormantFamilyPurge,
  purgeRunFailure,
  PURGE_CURSOR_DOC,
} = require("../family/purge-dormant-family-data");

// eslint-disable-next-line @typescript-eslint/no-require-imports
const { newestMemberUseFromAuth, pushWarning } = require("../family/dormant-household-warning");

const RUN = Date.now().toString(36);
const NOW = new Date(Date.UTC(2027, 0, 15));
const DAY = 24 * 60 * 60 * 1000;
const ts = (msFromNow: number) =>
  Timestamp.fromMillis(NOW.getTime() + msFromNow);
const dormant = ts(-800 * DAY); // > 24 months ago
const recent = ts(-10 * DAY);

/** Pushes sent, and when a member last used the app (0 when not listed). */
const pushed: InboxRow[] = [];
const lastUse = new Map<string, number>();
const askedAbout: string[] = [];
const deps = () => ({
  newestMemberUse: async (uids: string[]) => {
    askedAbout.push(...uids);
    return Math.max(0, ...uids.map((u) => lastUse.get(u) ?? 0));
  },
  push: async (row: InboxRow) => {
    pushed.push(row);
  },
});

/**
 * The collection the app's notification list reads, taken from the app's own
 * source: a warning written anywhere else is seen by nobody (BUT-2721).
 */
function appInboxCollection(): string {
  const lib = join(__dirname, "../../../lib");
  const repo = readFileSync(
    join(lib, "repositories/firebase/firebase_notification_history_repository.dart"),
    "utf8"
  );
  const constant = /collectionName => FirestoreCollections\.(\w+);/.exec(repo)?.[1];
  const name = new RegExp(`String ${constant}\\s*=\\s*'([^']+)'`).exec(
    readFileSync(join(lib, "core/constants/firestore_collections.dart"), "utf8")
  )?.[1];
  if (!name) throw new Error("the app's notification list collection was not found");
  return name;
}
const INBOX = appInboxCollection();

let failed = 0;
function assert(cond: boolean, msg: string): void {
  console.log(`  ${cond ? "PASS" : "FAIL"}  ${msg}`);
  if (!cond) failed++;
}

async function seedHousehold(
  id: string,
  opts: {
    activity: Timestamp;
    scheduledAt?: Timestamp;
    member: string;
  }
): Promise<void> {
  const hh: Record<string, unknown> = {
    name: "HH",
    members: [{ userId: opts.member, permission: "admin" }],
    memberUserIds: [opts.member],
    createdBy: opts.member,
    updatedAt: dormant, // household itself old; activity comes from children
  };
  if (opts.scheduledAt) hh.familyDataPurgeScheduledAt = opts.scheduledAt;
  await db.collection("households").doc(id).set(hh);
  await db.collection("diner_profiles").doc(`${id}|dp`).set({
    householdId: id,
    name: "Emma",
    createdBy: opts.member,
    updatedAt: opts.activity,
  });
  await db.collection("family_ratings").doc(`${id}|fr`).set({
    householdId: id,
    recipeId: "r1",
    memberId: `${id}|dp`,
    memberType: "profile",
    stars: 4,
    enteredByUid: opts.member,
    lastUpdatedAt: opts.activity,
  });
}

async function exists(coll: string, id: string): Promise<boolean> {
  return (await db.collection(coll).doc(id).get()).exists;
}

/** Hushållet del 4: a household with no family data, only what is given. */
async function seedBareHousehold(
  id: string,
  member: string,
  scheduledAt?: Timestamp
): Promise<void> {
  await db.collection("households").doc(id).set({
    name: "HH",
    members: [{ userId: member, permission: "admin" }],
    memberUserIds: [member],
    createdBy: member,
    updatedAt: dormant,
    ...(scheduledAt ? { familyDataPurgeScheduledAt: scheduledAt } : {}),
  });
}

/** Hushållet del 4: a list head, one row and one pantry row. */
async function seedShares(
  id: string,
  rowAt: Timestamp | null,
  pantryAt: Timestamp | null
): Promise<void> {
  await db.doc(`households/${id}/lists/main`).set({ updatedAt: dormant });
  await db.doc(`households/${id}/lists/main/household_list_items/i1`).set({
    name: "Lök",
    ...(rowAt ? { updatedAt: rowAt } : {}),
  });
  if (pantryAt) {
    await db.doc(`households/${id}/household_pantry/p1`).set({
      ingredientName: "Mjölk",
      updatedAt: pantryAt,
    });
  }
}

/** Hushållet del 4 (matlådorna): one household meal box. */
async function seedBox(id: string, at: Timestamp): Promise<void> {
  await db.doc(`households/${id}/household_meal_boxes/b1`).set({
    recipeTitle: "Linssoppa",
    location: "freezer",
    storedOn: dormant,
    count: 2,
    updatedBy: "someone",
    updatedAt: at,
  });
}

async function sharesLeft(id: string): Promise<number> {
  const [lists, items, pantry, boxes] = await Promise.all([
    db.collection(`households/${id}/lists`).listDocuments(),
    db.collection(`households/${id}/lists/main/household_list_items`).get(),
    db.collection(`households/${id}/household_pantry`).get(),
    db.collection(`households/${id}/household_meal_boxes`).get(),
  ]);
  return lists.length + items.size + pantry.size + boxes.size;
}

// BUT-1600: an ACTIVE household (never purged) with a valid in-roster rating,
// an ORPHAN rating whose rater left the roster, and a member recipe copy whose
// denormalised family pill still counts the orphan. Both ratings are on the same
// recipe so the recompute is a clean count 2 → 1.
async function seedReconcileHousehold(
  id: string,
  member: string
): Promise<void> {
  await db.collection("households").doc(id).set({
    name: "HH",
    members: [{ userId: member, permission: "admin" }],
    memberUserIds: [member],
    createdBy: member,
    updatedAt: recent,
  });
  await db.collection("diner_profiles").doc(`${id}|dp`).set({
    householdId: id,
    name: "Emma",
    createdBy: member,
    updatedAt: recent,
  });
  // Valid: rater is the existing diner profile → kept.
  await db.collection("family_ratings").doc(`${id}|valid`).set({
    householdId: id,
    recipeId: "r1",
    memberId: `${id}|dp`,
    memberType: "profile",
    stars: 4,
    enteredByUid: member,
    lastUpdatedAt: recent,
  });
  // Orphan: rater `ghost` is neither an account nor an existing diner → deleted.
  await db.collection("family_ratings").doc(`${id}|orphan`).set({
    householdId: id,
    recipeId: "r1",
    memberId: `${id}|ghost`,
    memberType: "profile",
    stars: 2,
    enteredByUid: member,
    lastUpdatedAt: recent,
  });
  // Member's own recipe copy, denormalised pill still counting both ratings.
  await db
    .collection("users")
    .doc(member)
    .collection("recipes")
    .doc("r1")
    .set({ core: { familyAverage: 3, familyRatingCount: 2 } });
}

// BUT-1600 fail-closed guard: a household whose roster reads EMPTY (no
// memberUserIds, no diner profiles) but still holds a rating must NOT have that
// rating deleted. An empty keep-set means an under-populated read, not "everyone
// left" — deleting on it would irreversibly wipe every rating.
async function seedEmptyRosterHousehold(id: string): Promise<void> {
  await db.collection("households").doc(id).set({
    name: "HH",
    members: [],
    memberUserIds: [],
    createdBy: "system",
    updatedAt: recent,
  });
  await db.collection("family_ratings").doc(`${id}|stranded`).set({
    householdId: id,
    recipeId: "r1",
    memberId: `${id}|someone`,
    memberType: "profile",
    stars: 5,
    enteredByUid: "system",
    lastUpdatedAt: recent,
  });
}

// BUT-1600: the `memberUserIds` half of the keep-set is load-bearing — an
// ACCOUNT-HOLDER orphan (memberType user, uid no longer in memberUserIds) must
// be deleted. Guards against a regression dropping the `...memberUserIds` spread
// in rosterMemberIds, which would silently keep departed-account ratings.
async function seedAccountOrphanHousehold(
  id: string,
  member: string
): Promise<void> {
  await db.collection("households").doc(id).set({
    name: "HH",
    members: [{ userId: member, permission: "admin" }],
    memberUserIds: [member],
    createdBy: member,
    updatedAt: recent,
  });
  await db.collection("family_ratings").doc(`${id}|acct-valid`).set({
    householdId: id,
    recipeId: "r1",
    memberId: member,
    memberType: "user",
    stars: 5,
    enteredByUid: member,
    lastUpdatedAt: recent,
  });
  await db.collection("family_ratings").doc(`${id}|acct-orphan`).set({
    householdId: id,
    recipeId: "r1",
    memberId: `${id}|gone`,
    memberType: "user",
    stars: 1,
    enteredByUid: member,
    lastUpdatedAt: recent,
  });
}

// BUT-1600 asymmetric fail-closed: `memberUserIds` empty/missing WHILE a diner
// profile still exists. `roster` is non-empty (the diner id) so the empty-roster
// guard does NOT fire — but the account-id half has collapsed, so an
// account-holder (user-type) rating must still be KEPT, not deleted, because the
// account projection can't be trusted. (A diner-type orphan in the same household
// is still correctly reaped — the diner query is authoritative.)
async function seedEmptyAccountHalfHousehold(id: string): Promise<void> {
  await db.collection("households").doc(id).set({
    name: "HH",
    members: [],
    memberUserIds: [], // account half collapsed...
    createdBy: "system",
    updatedAt: recent,
  });
  await db.collection("diner_profiles").doc(`${id}|dp`).set({
    householdId: id, // ...but a diner profile survives → roster.size > 0
    name: "Emma",
    createdBy: "system",
    updatedAt: recent,
  });
  await db.collection("family_ratings").doc(`${id}|acct-rating`).set({
    householdId: id,
    recipeId: "r1",
    memberId: `${id}|adult`, // a uid, absent from the (empty) memberUserIds
    memberType: "user",
    stars: 4,
    enteredByUid: `${id}|adult`,
    lastUpdatedAt: recent,
  });
}

// BUT-1600 unknown-type fail-closed: a rating whose memberType is missing or
// unrecognised (legacy/corrupt doc) whose memberId is off the roster must be
// KEPT, not deleted — the sweep only reaps ratings it can positively attribute
// to a trusted keep-half. Populated roster so only the type ambiguity is tested.
async function seedUnknownTypeHousehold(id: string, member: string): Promise<void> {
  await db.collection("households").doc(id).set({
    name: "HH",
    members: [{ userId: member, permission: "admin" }],
    memberUserIds: [member],
    createdBy: member,
    updatedAt: recent,
  });
  await db.collection("family_ratings").doc(`${id}|untyped`).set({
    householdId: id,
    recipeId: "r1",
    memberId: `${id}|mystery`, // off the roster...
    // memberType intentionally omitted → unrecognised → must fail closed
    stars: 3,
    enteredByUid: member,
    lastUpdatedAt: recent,
  });
}

async function main(): Promise<void> {
  console.log("family-data dormancy sweep integration\n");
  await db.doc(PURGE_CURSOR_DOC).delete();

  const active = `hh-active-${RUN}`;
  const fresh = `hh-fresh-${RUN}`;
  const elapsed = `hh-elapsed-${RUN}`;
  const inGrace = `hh-ingrace-${RUN}`;

  await seedHousehold(active, { activity: recent, member: `m-active-${RUN}` });
  await seedHousehold(fresh, { activity: dormant, member: `m-fresh-${RUN}` });
  await seedHousehold(elapsed, {
    activity: dormant,
    scheduledAt: ts(-1 * DAY), // grace already elapsed
    member: `m-elapsed-${RUN}`,
  });
  await seedHousehold(inGrace, {
    activity: dormant,
    scheduledAt: ts(10 * DAY), // still inside grace
    member: `m-ingrace-${RUN}`,
  });
  const reactivated = `hh-reactivated-${RUN}`;
  await seedHousehold(reactivated, {
    activity: recent, // active again...
    scheduledAt: ts(5 * DAY), // ...but a purge was pending from a prior pass
    member: `m-react-${RUN}`,
  });
  const reconcile = `hh-reconcile-${RUN}`;
  await seedReconcileHousehold(reconcile, `m-reconcile-${RUN}`);
  const emptyRoster = `hh-emptyroster-${RUN}`;
  await seedEmptyRosterHousehold(emptyRoster);
  const acctOrphan = `hh-acctorphan-${RUN}`;
  await seedAccountOrphanHousehold(acctOrphan, `m-acct-${RUN}`);
  const emptyAcctHalf = `hh-emptyaccthalf-${RUN}`;
  await seedEmptyAccountHalfHousehold(emptyAcctHalf);
  const untyped = `hh-untyped-${RUN}`;
  await seedUnknownTypeHousehold(untyped, `m-untyped-${RUN}`);
  // Hushållet del 1: dormant by every other signal, but its weeks are in use.
  const planning = `hh-planning-${RUN}`;
  await seedHousehold(planning, { activity: dormant, member: `m-planning-${RUN}` });
  // The fresh week is neither the lowest nor the highest id.
  await db.doc(`households/${planning}/weeks/2024-W01`).set({ updatedAt: dormant });
  await db.doc(`households/${planning}/weeks/2026-W49`).set({ updatedAt: recent });
  await db.doc(`households/${planning}/weeks/2027-W02`).set({ updatedAt: dormant });

  // Hushållet del 4: the list and pantry.
  const sharesElapsed = `hh-shares-elapsed-${RUN}`;
  await seedBareHousehold(sharesElapsed, `m-se-${RUN}`, ts(-1 * DAY));
  await seedShares(sharesElapsed, dormant, dormant);
  const sharesFresh = `hh-shares-fresh-${RUN}`;
  await seedBareHousehold(sharesFresh, `m-sf-${RUN}`);
  await seedShares(sharesFresh, null, dormant);
  // A row the app wrote without `updatedAt` is still found.
  const unstampedElapsed = `hh-unstamped-${RUN}`;
  await seedBareHousehold(unstampedElapsed, `m-us-${RUN}`, ts(-1 * DAY));
  await seedShares(unstampedElapsed, null, null);
  // Nor a list head: only the row itself shows there is a list.
  const headlessElapsed = `hh-headless-${RUN}`;
  await seedBareHousehold(headlessElapsed, `m-hl-${RUN}`, ts(-1 * DAY));
  await db.doc(`households/${headlessElapsed}/lists/main/household_list_items/i1`)
    .set({ name: "Lök" });
  const bare = `hh-bare-${RUN}`;
  await seedBareHousehold(bare, `m-bare-${RUN}`);
  // BUT-2539: nothing but usual weeks.
  const usualWeeks = { weeks: [{ name: "Barnvecka" }], people: [], epoch: 0 };
  const usualElapsed = `hh-usual-elapsed-${RUN}`;
  await seedBareHousehold(usualElapsed, `m-ue-${RUN}`, ts(-1 * DAY));
  await db.doc(`households/${usualElapsed}`).update({ usualWeeks, usualWeeksEpoch: 3 });
  const usualFresh = `hh-usual-fresh-${RUN}`;
  await seedBareHousehold(usualFresh, `m-uf-${RUN}`);
  await db.doc(`households/${usualFresh}`).update({ usualWeeks });
  const pantryInUse = `hh-pantry-inuse-${RUN}`;
  await seedHousehold(pantryInUse, { activity: dormant, member: `m-pi-${RUN}` });
  await seedShares(pantryInUse, dormant, recent);
  const listInUse = `hh-list-inuse-${RUN}`;
  await seedHousehold(listInUse, {
    activity: dormant,
    scheduledAt: ts(-1 * DAY),
    member: `m-li-${RUN}`,
  });
  await seedShares(listInUse, recent, null);
  const allElapsed = `hh-all-elapsed-${RUN}`;
  await seedHousehold(allElapsed, {
    activity: dormant,
    scheduledAt: ts(-1 * DAY),
    member: `m-ae-${RUN}`,
  });
  await seedShares(allElapsed, dormant, dormant);
  await seedBox(allElapsed, dormant);
  // Hushållet del 4 (matlådorna).
  const boxesElapsed = `hh-boxes-elapsed-${RUN}`;
  await seedBareHousehold(boxesElapsed, `m-be-${RUN}`, ts(-1 * DAY));
  await seedBox(boxesElapsed, dormant);
  const oldBoxOnly = `hh-old-box-${RUN}`;
  await seedBareHousehold(oldBoxOnly, `m-ob-${RUN}`);
  await seedBox(oldBoxOnly, dormant);
  const newBoxInUse = `hh-new-box-${RUN}`;
  await seedHousehold(newBoxInUse, {
    activity: dormant,
    scheduledAt: ts(-1 * DAY),
    member: `m-nb-${RUN}`,
  });
  await seedBox(newBoxInUse, recent);
  const oldBoxDormant = `hh-old-box-family-${RUN}`;
  await seedHousehold(oldBoxDormant, { activity: dormant, member: `m-obf-${RUN}` });
  await seedBox(oldBoxDormant, dormant);

  const firstRun = await runDormantFamilyPurge(db, NOW, undefined, undefined, deps());
  assert(
    firstRun.passComplete && !(await db.doc(PURGE_CURSOR_DOC).get()).exists,
    "a run that reaches the end completes the pass and deletes the cursor"
  );

  // Active → untouched, never scheduled.
  const activeHh = (await db.collection("households").doc(active).get()).data();
  assert(
    (await exists("family_ratings", `${active}|fr`)) &&
      activeHh?.familyDataPurgeScheduledAt === undefined,
    "active household: data kept, no purge scheduled"
  );

  const planningHh = (await db.collection("households").doc(planning).get()).data();
  assert(
    (await exists("family_ratings", `${planning}|fr`)) &&
      planningHh?.familyDataPurgeScheduledAt === undefined,
    "household planning its weeks: data kept, no purge scheduled"
  );

  // Fresh-dormant → warned (scheduled + notified), data kept this pass.
  const freshHh = (await db.collection("households").doc(fresh).get()).data();
  const notif = await inboxWarnings(`m-fresh-${RUN}`);
  assert(
    freshHh?.familyDataPurgeScheduledAt !== undefined &&
      (await exists("family_ratings", `${fresh}|fr`)),
    "fresh-dormant: purge scheduled, data NOT yet deleted"
  );
  assert(notif.size === 1, `fresh-dormant: the warning is in the app's list (${INBOX})`);
  const warning = notif.docs[0]?.data();
  assert(
    warning?.category === "system" &&
      warning?.sentAt?.toMillis() === NOW.getTime() &&
      warning?.data?.title !== "" &&
      String(warning?.data?.body).includes("matprofiler") &&
      String(warning?.data?.body).includes("delade allergier") &&
      warning?.data?.route === "/home",
    "the warning carries what the list shows, sorts by and opens"
  );
  assert(
    pushed.filter((r) => r.userId === `m-fresh-${RUN}`).length === 1,
    "fresh-dormant: the warning is also pushed once"
  );
  assert(
    !askedAbout.includes(`m-active-${RUN}`),
    "a household with recent data costs no Auth lookup"
  );

  // Grace-elapsed → purged.
  assert(
    !(await exists("diner_profiles", `${elapsed}|dp`)) &&
      !(await exists("family_ratings", `${elapsed}|fr`)),
    "grace-elapsed: family data purged"
  );
  const elapsedHh = (
    await db.collection("households").doc(elapsed).get()
  ).data();
  assert(
    elapsedHh?.familyDataPurgedAt !== undefined,
    "grace-elapsed: household stamped familyDataPurgedAt"
  );

  // In-grace → kept (waiting out the window).
  assert(
    await exists("family_ratings", `${inGrace}|fr`),
    "in-grace: data kept until the grace window elapses"
  );

  // Reactivated → pending purge cancelled, data kept.
  const reactHh = (
    await db.collection("households").doc(reactivated).get()
  ).data();
  assert(
    reactHh?.familyDataPurgeScheduledAt === undefined &&
      (await exists("family_ratings", `${reactivated}|fr`)),
    "reactivated: scheduled purge cancelled, data kept"
  );

  // BUT-1600 reconciliation: orphan deleted, valid rating kept, card recomputed.
  assert(
    !(await exists("family_ratings", `${reconcile}|orphan`)),
    "reconcile: orphaned rating (departed rater) deleted"
  );
  assert(
    await exists("family_ratings", `${reconcile}|valid`),
    "reconcile: in-roster rating kept"
  );
  const reconcileCard = (
    await db
      .collection("users")
      .doc(`m-reconcile-${RUN}`)
      .collection("recipes")
      .doc("r1")
      .get()
  ).data();
  assert(
    reconcileCard?.core?.familyRatingCount === 1 &&
      reconcileCard?.core?.familyAverage === 4 &&
      reconcileCard?.core?.familyLowest === 4,
    "reconcile: recipe-card family pill recomputed to the surviving rating"
  );

  // Empty-roster fail-closed guard: rating survives (never diff-deleted against ∅).
  assert(
    await exists("family_ratings", `${emptyRoster}|stranded`),
    "empty-roster: rating kept (fail closed, not wiped on an empty keep-set)"
  );

  // Account-holder orphan: memberUserIds half of the keep-set is enforced.
  assert(
    !(await exists("family_ratings", `${acctOrphan}|acct-orphan`)),
    "account-orphan: departed-account rating (uid off memberUserIds) deleted"
  );
  assert(
    await exists("family_ratings", `${acctOrphan}|acct-valid`),
    "account-orphan: current-account rating kept"
  );

  // Asymmetric fail-closed: empty memberUserIds + a live diner must NOT wipe the
  // account-holder rating (account half untrusted while diner half keeps roster non-empty).
  assert(
    await exists("family_ratings", `${emptyAcctHalf}|acct-rating`),
    "empty-account-half: account rating kept (account projection untrusted, diner half alive)"
  );

  // Unknown/missing memberType must fail closed: kept despite being off-roster.
  assert(
    await exists("family_ratings", `${untyped}|untyped`),
    "unknown-type: off-roster rating with no memberType kept (fail closed)"
  );

  const hhData = async (id: string) =>
    (await db.collection("households").doc(id).get()).data();
  assert(
    (await sharesLeft(sharesElapsed)) === 0 &&
      (await hhData(sharesElapsed))?.familyDataPurgedAt !== undefined,
    "list and pantry only, grace elapsed: list head, row and pantry purged, household kept"
  );
  assert(
    (await sharesLeft(sharesFresh)) === 3 &&
      (await hhData(sharesFresh))?.familyDataPurgeScheduledAt !== undefined,
    "list and pantry only, dormant: purge scheduled, nothing deleted yet"
  );
  assert(
    (await sharesLeft(unstampedElapsed)) === 0,
    "a list row without updatedAt is found and purged"
  );
  assert(
    (await sharesLeft(headlessElapsed)) === 0 &&
      (await hhData(headlessElapsed))?.familyDataPurgedAt !== undefined,
    "a list row without updatedAt under a missing list head is found and purged"
  );
  assert(
    (await hhData(bare))?.familyDataPurgeScheduledAt === undefined,
    "no family data, no list or pantry: nothing scheduled"
  );
  const purgedUsual = await hhData(usualElapsed);
  assert(
    purgedUsual?.usualWeeks === undefined && purgedUsual?.usualWeeksEpoch === 4 &&
      purgedUsual?.familyDataPurgedAt !== undefined,
    "usual weeks only, grace elapsed: the usual weeks purged, the epoch raised, the household kept"
  );
  const warnedUsual = await hhData(usualFresh);
  assert(
    warnedUsual?.usualWeeks !== undefined &&
      warnedUsual?.familyDataPurgeScheduledAt !== undefined,
    "usual weeks only, dormant: purge scheduled, nothing deleted yet"
  );
  assert(
    (await exists("family_ratings", `${pantryInUse}|fr`)) &&
      (await hhData(pantryInUse))?.familyDataPurgeScheduledAt === undefined,
    "a recently changed pantry row keeps the household in use"
  );
  assert(
    (await exists("family_ratings", `${listInUse}|fr`)) &&
      (await sharesLeft(listInUse)) === 2 &&
      (await hhData(listInUse))?.familyDataPurgeScheduledAt === undefined,
    "a recently changed list row cancels a pending purge"
  );
  assert(
    !(await exists("family_ratings", `${allElapsed}|fr`)) &&
      (await sharesLeft(allElapsed)) === 0,
    "family data, list, pantry and a meal box, grace elapsed: all purged"
  );
  assert(
    (await sharesLeft(boxesElapsed)) === 0 &&
      (await hhData(boxesElapsed))?.familyDataPurgedAt !== undefined,
    "meal boxes only, grace elapsed: the boxes purged, household kept"
  );
  assert(
    (await sharesLeft(oldBoxOnly)) === 1 &&
      (await hhData(oldBoxOnly))?.familyDataPurgeScheduledAt !== undefined,
    "an old meal box only: dormant, purge scheduled, nothing deleted yet"
  );
  assert(
    (await exists("family_ratings", `${newBoxInUse}|fr`)) &&
      (await sharesLeft(newBoxInUse)) === 1 &&
      (await hhData(newBoxInUse))?.familyDataPurgeScheduledAt === undefined,
    "a recently changed meal box keeps the household in use and cancels a pending purge"
  );
  assert(
    (await exists("family_ratings", `${oldBoxDormant}|fr`)) &&
      (await hhData(oldBoxDormant))?.familyDataPurgeScheduledAt !== undefined,
    "an old meal box does not keep a household with family data in use"
  );

  await cursorScenario();
  await appUseScenario();
  await authAndPushScenario();
  await allergyScenario();

  console.log(`\n${failed === 0 ? "ALL PASS" : `${failed} FAILED`}`);
  if (failed > 0) process.exit(1);
}

// A household whose processing THROWS: its orphan rating leads the card
// recompute to `users/bad/uid/recipes/r1`, which is not a document path.
async function seedPoisonHousehold(id: string): Promise<void> {
  await db.collection("households").doc(id).set({
    name: "HH",
    memberUserIds: ["bad/uid"],
    createdBy: "system",
    updatedAt: dormant,
  });
  await db.collection("diner_profiles").doc(`${id}|dp`).set({
    householdId: id,
    name: "Emma",
    createdBy: "system",
    updatedAt: dormant,
  });
  await db.collection("family_ratings").doc(`${id}|orphan`).set({
    householdId: id,
    recipeId: "r1",
    memberId: `${id}|ghost`,
    memberType: "profile",
    stars: 2,
    enteredByUid: "system",
    lastUpdatedAt: dormant,
  });
}

function inboxWarnings(member: string) {
  return db
    .collection(INBOX)
    .where("userId", "==", member)
    .where("data.notificationType", "==", "family_data_retention")
    .get();
}

async function warnings(member: string): Promise<number> {
  return (await inboxWarnings(member)).size;
}

/** The production halves the sweep's tests replace. */
async function authAndPushScenario(): Promise<void> {
  console.log("\nAuth lookup and push (BUT-2721)");
  const at = (days: number) => ts(-days * DAY).toDate().toUTCString();
  const users: Record<string, Record<string, string>> = {
    u0: { creationTime: at(1500), lastSignInTime: at(1400), lastRefreshTime: at(900) },
    u120: { creationTime: at(1500), lastSignInTime: at(1400), lastRefreshTime: at(3) },
    never: { creationTime: at(1000) },
  };
  const auth = () => ({
    getUsers: async (ids: { uid: string }[]) => {
      if (ids.length > 100) throw new Error("too many identifiers");
      return {
        users: ids.filter((i) => users[i.uid]).map((i) => ({ metadata: users[i.uid] })),
        notFound: [],
      };
    },
  });
  const many = Array.from({ length: 121 }, (_, i) => `u${i}`);
  assert(
    (await newestMemberUseFromAuth(["u0"], auth)) === Date.parse(at(900)) &&
      (await newestMemberUseFromAuth(["never"], auth)) === Date.parse(at(1000)),
    "the token refresh counts as use, else the newest time the account has"
  );
  assert(
    (await newestMemberUseFromAuth(many, auth)) === Date.parse(at(3)),
    "a member past the first hundred counts"
  );
  assert((await newestMemberUseFromAuth(["erased"], auth)) === 0, "an erased account is unused");
  let passedOn = false;
  await newestMemberUseFromAuth(["u0"], () => ({
    getUsers: async () => { throw new Error("down"); },
  })).catch(() => { passedOn = true; });
  assert(passedOn, "a failed lookup is passed on");

  const row = {
    id: "r", userId: "u", senderId: null, category: "system", title: "t", body: "b",
    route: "/home", targetId: "", notificationType: "family_data_retention",
  };
  let sent: unknown[] = [];
  const send = async (...args: unknown[]) => { sent = args; };
  let queued: { payload?: { data: Record<string, string> } } = {};
  await pushWarning(row, NOW, async (o: typeof queued) => {
    queued = o;
    return { action: "delayed" };
  }, send);
  assert(
    sent.length === 0 && queued.payload?.data.category === "system",
    "quiet hours queue the push under its own category"
  );
  await pushWarning(row, NOW, async () => ({ action: "proceed" }), send);
  assert(sent[0] === "u" && sent[2] === "system", "outside quiet hours it is sent");
}

/** BUT-2721: nothing is deleted from a household whose members use the app. */
async function appUseScenario(): Promise<void> {
  console.log("\nmembers' use of the app (BUT-2721)");
  const all = await db.collection("households").get();
  await Promise.all(all.docs.map((d) => d.ref.delete()));
  await db.doc(PURGE_CURSOR_DOC).delete();
  const scheduled = async (id: string) =>
    (await db.collection("households").doc(id).get()).data()
      ?.familyDataPurgeScheduledAt !== undefined;
  const kept = async (id: string) =>
    (await exists("diner_profiles", `${id}|dp`)) &&
    (await exists("family_ratings", `${id}|fr`));

  const used = `hh-used-${RUN}`;
  const back = `hh-back-${RUN}`;
  const unused = `hh-unused-${RUN}`;
  await seedHousehold(used, { activity: dormant, member: `m-used-${RUN}` });
  await seedHousehold(back, {
    activity: dormant, scheduledAt: ts(-1 * DAY), member: `m-back-${RUN}`,
  });
  await seedHousehold(unused, {
    activity: dormant, scheduledAt: ts(-1 * DAY), member: `m-unused-${RUN}`,
  });
  lastUse.set(`m-used-${RUN}`, recent.toMillis());
  lastUse.set(`m-back-${RUN}`, ts(-2 * DAY).toMillis());
  lastUse.set(`m-unused-${RUN}`, dormant.toMillis());

  // A failed lookup must stop the purge, not read as "nobody uses it".
  const blind = await runDormantFamilyPurge(db, NOW, undefined, undefined, {
    ...deps(),
    newestMemberUse: async () => {
      throw new Error("auth unavailable");
    },
  });
  assert(
    blind.failed === 3 && blind.purged === 0 && blind.warned === 0 &&
      (await kept(unused)),
    `a failed lookup deletes and warns nothing, got ${JSON.stringify(blind)}`
  );

  await runDormantFamilyPurge(db, NOW, undefined, undefined, deps());
  assert(
    (await kept(used)) && !(await scheduled(used)) &&
      (await warnings(`m-used-${RUN}`)) === 0,
    "old household data but a member who uses the app: not warned, not scheduled"
  );
  assert(
    (await kept(back)) && !(await scheduled(back)),
    "a member who opened the app after the warning cancels the purge"
  );
  assert(!(await kept(unused)), "a household nobody uses is purged after its grace");

  // The projection reads empty: the members are still asked about and warned.
  const unlisted = `hh-unlisted-${RUN}`;
  await seedHousehold(unlisted, { activity: dormant, member: `m-unlisted-${RUN}` });
  await db.collection("households").doc(unlisted).update({ memberUserIds: [] });
  await runDormantFamilyPurge(db, NOW, undefined, undefined, deps());
  assert(
    askedAbout.includes(`m-unlisted-${RUN}`) &&
      (await warnings(`m-unlisted-${RUN}`)) === 1,
    "an empty memberUserIds falls back to the members list"
  );

  // No warning, no date: the row and the date are one batch.
  const unsaved = `hh-unsaved-${RUN}`;
  await seedHousehold(unsaved, { activity: dormant, member: `m-unsaved-${RUN}` });
  const noInbox = new Proxy(db, {
    get(target, prop) {
      if (prop === "collection") {
        return (name: string) => {
          if (name === INBOX) throw new Error("inbox unavailable");
          return target.collection(name);
        };
      }
      const value = Reflect.get(target, prop, target);
      return typeof value === "function" ? value.bind(target) : value;
    },
  });
  const pushesBefore = pushed.length;
  const lost = await runDormantFamilyPurge(noInbox, NOW, undefined, undefined, deps());
  assert(
    lost.failed === 1 && !(await scheduled(unsaved)) && pushed.length === pushesBefore,
    "a warning that cannot be saved sets no purge date"
  );
}

/**
 * BUT-1671: a pass that outgrows one run resumes where it stopped. The clock
 * advances one second per reading and the budget is 2.5 s, so each run
 * processes three households and defers the rest.
 */
async function allergyScenario(): Promise<void> {
  const all = await db.collection("households").get();
  await Promise.all(all.docs.map((d) => d.ref.delete()));
  await db.doc(PURGE_CURSOR_DOC).delete();
  const id = (s: string) => `allergy-${s}-${RUN}`;
  const ref = (s: string) => db.doc(`household_allergen_shares/${id(s)}_member`);
  for (const s of ["old", "new", "legacy", "back"]) {
    await seedBareHousehold(id(s), id(s), s === "legacy" ? ts(-DAY) : undefined);
    await ref(s).set({ householdId: id(s), userId: id(s), consentGrantedAt: dormant,
      updatedAt: s === "new" ? recent : dormant });
  }
  await runDormantFamilyPurge(db, NOW, undefined, undefined, deps());
  assert(await warnings(id("old")) === 1 && await warnings(id("legacy")) === 1 &&
    (await ref("legacy").get()).exists, "even an earlier schedule requires notice for shares");
  assert(await warnings(id("new")) === 0, "a recent share keeps the household active");
  await ref("back").update({updatedAt: ts(5 * DAY)});
  await runDormantFamilyPurge(db, new Date(NOW.getTime()+29*DAY), undefined, undefined, deps());
  assert((await ref("old").get()).exists && await warnings(id("old")) === 1,
    "one warning and a full grace period for shares alone");
  await runDormantFamilyPurge(db, new Date(NOW.getTime()+31*DAY), undefined, undefined, deps());
  assert(!(await ref("old").get()).exists && !(await ref("legacy").get()).exists &&
    (await ref("new").get()).exists && (await ref("back").get()).exists &&
    await exists("households", id("old")), "only dormant shares go; the household and renewed shares stay");
}

async function cursorScenario(): Promise<void> {
  console.log("\nresumable pass (BUT-1671)");
  const all = await db.collection("households").get();
  await Promise.all(all.docs.map((d) => d.ref.delete()));
  await db.doc(PURGE_CURSOR_DOC).delete();

  const id = (n: number) => `c${n}-${RUN}`;
  const member = (n: number) => `m-c${n}-${RUN}`;
  for (const n of [0, 2, 3, 4]) {
    await seedHousehold(id(n), { activity: dormant, member: member(n) });
  }
  await seedPoisonHousehold(id(1));

  const steppingClock = () => {
    let t = 0;
    return () => (t += 1000);
  };
  const run1 = await runDormantFamilyPurge(db, NOW, 2500, steppingClock(), deps());
  const cursor = (await db.doc(PURGE_CURSOR_DOC).get()).data() ?? {};
  assert(
    !run1.passComplete && run1.scanned === 3 && run1.failed === 1,
    `run 1 defers after 3 households with 1 failure, got scanned ${run1.scanned} failed ${run1.failed} complete ${run1.passComplete}`
  );
  assert(
    (await warnings(member(2))) === 1,
    "the household after the failing one is still evaluated in the same run"
  );
  assert(
    cursor.lastHouseholdId === id(2) &&
      JSON.stringify(Object.keys(cursor).sort()) ===
        JSON.stringify(["lastHouseholdId", "passStartedAt", "updatedAt"]),
    `cursor holds the last household and only the three fields, got ${JSON.stringify(Object.keys(cursor))}`
  );
  assert(
    (await warnings(member(3))) === 0,
    "households past the budget are left for the next run"
  );

  // The cursor household disappears between runs (e.g. an account erasure).
  await db.collection("households").doc(id(2)).delete();
  const run2 = await runDormantFamilyPurge(db, NOW, 2500, steppingClock(), deps());
  assert(
    run2.passComplete && run2.scanned === 2 && run2.failed === 0,
    `run 2 resumes after the deleted cursor household and completes, got scanned ${run2.scanned} complete ${run2.passComplete}`
  );
  assert(
    purgeRunFailure(run1) !== null && purgeRunFailure(run2) === null,
    `a run with a failed household is recorded failed and a clean one is not, got ${purgeRunFailure(run1)} / ${purgeRunFailure(run2)}`
  );
  assert(
    !(await db.doc(PURGE_CURSOR_DOC).get()).exists,
    "a completed pass deletes the cursor"
  );
  let warnedOnce = true;
  for (const n of [0, 2, 3, 4]) warnedOnce &&= (await warnings(member(n))) === 1;
  assert(warnedOnce, "across both runs every household was warned exactly once");

  // The next pass starts over inside the grace window: nothing is purged, and
  // a household that became active since its warning is reactivated.
  await db.collection("diner_profiles").doc(`${id(3)}|dp`).update({ updatedAt: recent });
  await runDormantFamilyPurge(db, NOW, 2500, steppingClock(), deps());
  await runDormantFamilyPurge(db, NOW, 2500, steppingClock(), deps());
  assert(
    await exists("family_ratings", `${id(0)}|fr`),
    "a warned household is not purged before its date when the pass wraps"
  );
  const c3 = (await db.collection("households").doc(id(3)).get()).data();
  assert(
    c3?.familyDataPurgeScheduledAt === undefined &&
      (await exists("family_ratings", `${id(3)}|fr`)),
    "a household active again after its warning is reactivated, not purged"
  );

  // A pass older than 28 days is reported overdue.
  await db.doc(PURGE_CURSOR_DOC).set({
    lastHouseholdId: id(0),
    passStartedAt: ts(-30 * DAY),
    updatedAt: ts(-7 * DAY),
  });
  const late = await runDormantFamilyPurge(db, NOW, 2500, steppingClock(), deps());
  assert(
    late.overdue && late.passAgeDays === 30,
    `a 30-day-old pass is overdue, got ${late.passAgeDays} days overdue=${late.overdue}`
  );
  assert(
    purgeRunFailure({ ...late, failed: 0 }) !== null,
    "an overdue pass is recorded failed even with no failed household"
  );
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
