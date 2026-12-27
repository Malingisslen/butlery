/**
 * Integration test, BUT-2764: children's diner profiles are deleted when the
 * last adult has left the household, and never while an adult is there.
 *
 * Each case runs the server code that takes somebody out of a household
 * against the Firestore emulator, then hands the household's change to
 * `handleHouseholdWritten`, as the platform does.
 *
 * NOT covered: that the platform starts the trigger.
 *
 * Run: npm run test:integration:children-without-adult
 */

import { Query, Timestamp, getFirestore } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";

process.env.FIRESTORE_EMULATOR_HOST =
  process.env.FIRESTORE_EMULATOR_HOST ?? "127.0.0.1:8080";
if (!getApps().length) initializeApp({ projectId: "butlery-test-children-without-adult" });
const db = getFirestore();

/* eslint-disable @typescript-eslint/no-require-imports */
const { deleteFamilyData } = require("../account/cascade/family");
const { deleteChildProfilesWithoutAdult, isKnownMinor } =
  require("../family/children-without-adult");
const { reconcileGroupHousehold } = require("../family/on-household-group-written");
const { handleHouseholdWritten } = require("../family/on-household-written");
const { runDormantFamilyPurge } = require("../family/purge-dormant-family-data");
const { handOverGroupWithDeps } = require("../groups/hand-over-group");
/* eslint-enable @typescript-eslint/no-require-imports */

type Doc = Record<string, unknown>;

const HID = "cwa-household";
const GROUP = "cwa-group";
const ANNA = "cwa-anna";
const BO = "cwa-bo";
const TEEN = "cwa-teen";
const SIS = "cwa-sis";
const KID = "cwa-kid";
const NO_BAND = "cwa-no-band";
const GUEST = "cwa-guest";
const OTHER_KID = "cwa-other-kid";
const YEAR = new Date().getUTCFullYear();
const NOW = Timestamp.now();
const ALL = [GUEST, KID, NO_BAND];

let failed = 0;
function check(name: string, ok: boolean, detail = ""): void {
  console.log(`  ${ok ? "PASS" : "FAIL"}  ${name}${ok || detail === "" ? "" : `: ${detail}`}`);
  if (!ok) failed++;
}

/** The emulator refuses to read ids in falling order, so that query is turned. */
function ascendingWeeks(): void {
  const proto = Query.prototype as unknown as { orderBy: (...a: unknown[]) => unknown };
  const real = proto.orderBy;
  proto.orderBy = function (this: unknown, field: unknown, dir: unknown) {
    const { collectionId } = (this as { _queryOptions: { collectionId: string } })._queryOptions;
    return real.call(this, field, collectionId === "weeks" && typeof field !== "string" ? "asc" : dir);
  };
}

const people = (ids: string[], by = ids[0]): Doc => ({
  memberUserIds: ids, createdBy: by, sourceGroupOwnerId: by,
  members: ids.map((userId) => ({ userId, permission: userId === by ? "admin" : "edit", addedAt: NOW })),
});

/** A household of [ids]; the first owns it and its group. */
async function seed(ids: string[], users: Record<string, Doc> = {}): Promise<void> {
  for (const c of [
    "households", "household_allergen_shares", "diner_profiles", "weekly_menu_plans",
    "users", "family_ratings", "group_moves", "_internal", "recipe_cook_events",
  ]) await db.recursiveDelete(db.collection(c));
  const ages: Record<string, Doc> = {
    [ANNA]: { birthYear: 1980, isMinor: false }, [BO]: { birthYear: 1982, isMinor: false },
    [TEEN]: { birthYear: YEAR - 16, isMinor: true }, [SIS]: { birthYear: YEAR - 15, isMinor: true },
    ...users,
  };
  for (const uid of ids) await db.doc(`users/${uid}`).set({ displayName: uid, ...ages[uid] });
  await db.doc(`households/${HID}`).set({
    name: "Hemma", ...people(ids), sourceGroupId: GROUP, memberPermissions: {},
    createdAt: NOW, updatedAt: NOW,
  });
  await db.doc(`users/${ids[0]}/friend_categories/${GROUP}`).set({
    ownerId: ids[0], name: "Hemma", isHousehold: true, friendUserIds: ids.slice(1),
  });
  const profile = (over: Doc): Doc => ({
    householdId: HID, name: "Kim", createdBy: ids[0], createdAt: NOW, updatedAt: NOW, ...over,
  });
  await db.doc(`diner_profiles/${KID}`).set(profile({
    ageBand: "child", allergenPreferences: { trackedAllergens: ["mjölk"], trackedDietary: [] },
  }));
  await db.doc(`diner_profiles/${NO_BAND}`).set(profile({}));
  await db.doc(`diner_profiles/${GUEST}`).set(profile({ ageBand: "adult" }));
  await db.doc(`diner_profiles/${OTHER_KID}`).set(profile({ householdId: "cwa-other", ageBand: "child" }));
  for (const uid of ids) {
    await db.doc(`recipe_cook_events/${uid}/events/e1`).set({ attendeeMemberIds: [uid, KID], cookedAt: NOW });
    await db.doc(`weekly_menu_plans/${uid}_2090-W03`).set({
      userId: uid, weekStartDate: Timestamp.fromMillis(Date.UTC(2090, 0, 16)), entries: [],
      presenceBySlot: { mon: { middag: [uid, KID] } }, createdAt: NOW, updatedAt: NOW, revId: "old",
    });
  }
}

const household = async () => (await db.doc(`households/${HID}`).get()).data() as Doc;
const profiles = async () => (await db.collection("diner_profiles")
  .where("householdId", "==", HID).get()).docs.map((d) => d.id).sort();
async function expect(name: string, ids: string[]): Promise<void> {
  const now = (await profiles()).join();
  check(name, now === [...ids].sort().join(), now);
  check(`${name}: another household's child stays`,
    (await db.doc(`diner_profiles/${OTHER_KID}`).get()).exists);
}

type Change = { before: Doc; after: Doc };
const change = async (event: () => Promise<unknown>): Promise<Change> => {
  const before = await household();
  await event();
  return { before, after: await household() };
};
const deliver = ({ before, after }: Change, run: Doc = {}) =>
  handleHouseholdWritten(db, HID, before, after, new Date(), { wait: async () => undefined, ...run });
const happens = async (event: () => Promise<unknown>) => deliver(await change(event));

const groupBecomes = (owner: string, friendUserIds: string[]) => async () => {
  await db.doc(`users/${owner}/friend_categories/${GROUP}`).update({ friendUserIds });
  await reconcileGroupHousehold(db, { ownerId: owner, groupId: GROUP });
};
const erase = (uid: string) => () =>
  deleteFamilyData(db, uid, { getUser: async () => ({ customClaims: { ageCompliant: true } }) });
/** Membership as the server writers leave it. */
const membersBecome = (ids: string[]) => () => db.doc(`households/${HID}`).update(people(ids));

async function deletes(): Promise<void> {
  await seed([TEEN, ANNA]);
  await happens(groupBecomes(TEEN, []));
  await expect("the last adult leaves, or a teenage owner removes them", [GUEST]);

  await seed([TEEN, ANNA]);
  await happens(async () => {
    await db.doc(`users/${TEEN}/friend_categories/${GROUP}`).delete();
    await reconcileGroupHousehold(db, { ownerId: TEEN, groupId: GROUP });
  });
  await expect("a teenage owner deletes the group", [GUEST]);

  await seed([ANNA, TEEN]);
  await happens(() => handOverGroupWithDeps(
    db, ANNA, { groupId: GROUP, newOwnerId: TEEN }, { isAgeCompliant: async () => true }));
  await expect("the adult who created it hands it to a teenager", [GUEST]);

  await seed([ANNA, TEEN]);
  const erased = await change(erase(ANNA));
  check("the erasure itself leaves the profiles, owned by nobody",
    (await db.doc(`diner_profiles/${KID}`).get()).data()?.createdBy === "deleted");
  await deliver(erased);
  await expect("the last adult erases the account", [GUEST]);
  await deliver(erased);
  await expect("a second delivery changes nothing", [GUEST]);

  await seed([TEEN, SIS, ANNA, BO]);
  await happens(groupBecomes(TEEN, [SIS]));
  await expect("both adults go in one write, two teenagers stay", [GUEST]);

  await seed([TEEN, ANNA, BO]);
  const first = await change(groupBecomes(TEEN, [BO]));
  const second = await change(groupBecomes(TEEN, []));
  await deliver(first);
  await expect("two adults leave one after the other", [GUEST]);
  await deliver(second);
  for (const uid of [ANNA, BO]) {
    const week = (await db.doc(`weekly_menu_plans/${uid}_2090-W03`).get()).data();
    check(`${uid}'s own week no longer names the child`, !JSON.stringify(week).includes(KID), JSON.stringify(week));
    const cooked = (await db.doc(`recipe_cook_events/${uid}/events/e1`).get()).data();
    check(`${uid}'s cooked dish no longer names the child`,
      cooked?.attendeeMemberIds.join() === uid, JSON.stringify(cooked));
  }

  await seed([TEEN, ANNA]);
  await deliver(await change(groupBecomes(TEEN, [])), { eventTime: "2026-01-01T00:00:00Z" });
  await expect("an event past the hour still deletes", [GUEST]);
}

async function keeps(): Promise<void> {
  await seed([ANNA, BO, TEEN]);
  await happens(groupBecomes(ANNA, [TEEN]));
  await expect("one of two adults leaves", ALL);

  await seed([ANNA, BO, TEEN]);
  await happens(erase(ANNA));
  await expect("one of two adults erases the account", ALL);

  await seed([ANNA, TEEN]);
  await happens(groupBecomes(ANNA, []));
  await expect("the teenager leaves", ALL);

  await seed([ANNA, TEEN, SIS], { [ANNA]: { birthYear: YEAR - 18, isMinor: true } });
  await happens(groupBecomes(ANNA, [TEEN]));
  await expect("an adult by the year count, still marked as a minor", ALL);

  await seed([TEEN, ANNA]);
  const left = await change(membersBecome([TEEN]));
  await membersBecome([TEEN, ANNA])();
  await deliver(left);
  await expect("the adult is back before the event runs", ALL);

  await seed([TEEN, ANNA]);
  await membersBecome([TEEN])();
  // Called directly: through the trigger, an earlier transaction would bring
  // the adult back long before the deletion.
  const late = new Proxy(db, {
    get(target, key) {
      if (key === "runTransaction") {
        return async (body: never) => {
          await membersBecome([TEEN, ANNA])();
          return target.runTransaction(body);
        };
      }
      const value = Reflect.get(target, key);
      return typeof value === "function" ? value.bind(target) : value;
    },
  });
  await deleteChildProfilesWithoutAdult(late, HID);
  await expect("the adult is back just before the deletion", ALL);

  const unknown: [string, Doc][] = [
    ["neither age field", {}], ["only isMinor", { isMinor: true }],
    ["a birth year as text", { birthYear: String(YEAR - 16), isMinor: true }],
    ["a birth year ahead", { birthYear: YEAR + 1 }],
  ];
  for (const [name, user] of unknown) {
    await seed([TEEN, SIS, ANNA], { [SIS]: user });
    await happens(groupBecomes(TEEN, [SIS]));
    await expect(`a member with ${name}`, ALL);
  }
  await seed([TEEN, SIS, ANNA]);
  await db.doc(`users/${SIS}`).delete();
  await happens(groupBecomes(TEEN, [SIS]));
  await expect("a member without a user document", ALL);

  await seed([TEEN, ANNA]);
  await db.doc(`households/${HID}`).update({ memberUserIds: [TEEN] });
  await deleteChildProfilesWithoutAdult(db, HID);
  await expect("an adult only `members` still names", ALL);
  await db.doc(`households/${HID}`).update({ memberUserIds: [], members: [] });
  await deleteChildProfilesWithoutAdult(db, HID);
  await expect("a household that lists nobody", ALL);
  await db.doc(`households/${HID}`).delete();
  await deleteChildProfilesWithoutAdult(db, HID);
  await expect("a household that is gone", ALL);
}

/** The weekly sweep takes what a lost event left, and only that. */
async function sweep(): Promise<void> {
  const run = () => runDormantFamilyPurge(db, new Date(), 240_000, Date.now,
    { newestMemberUse: async () => Date.now(), push: async () => undefined });
  await seed([ANNA, TEEN]);
  await run();
  await expect("the sweep keeps them with an adult there", ALL);
  await membersBecome([TEEN])();
  await db.doc("family_ratings/r1").set({
    householdId: HID, memberId: KID, memberType: "profile", stars: 4, recipeId: "r", lastUpdatedAt: NOW,
  });
  const { failed: failures } = await run();
  await expect("the sweep deletes them without one", [GUEST]);
  check("the child's rating goes in the same pass",
    failures === 0 && !(await db.doc("family_ratings/r1").get()).exists, `failures ${failures}`);
}

async function main(): Promise<void> {
  console.log("children-without-adult");
  ascendingWeeks();
  check("17 is a minor, 18 is not",
    isKnownMinor({ birthYear: YEAR - 17 }, YEAR) && !isKnownMinor({ birthYear: YEAR - 18 }, YEAR));
  await deletes();
  await keeps();
  await sweep();
  console.log(failed === 0 ? "\nall passed" : `\n${failed} failed`);
  process.exit(failed === 0 ? 0 : 1);
}

main().catch((err) => {
  console.error("Test runner crashed:", err);
  process.exit(1);
});
