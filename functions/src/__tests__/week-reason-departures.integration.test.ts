/**
 * Integration test, BUT-2748: every way a person leaves a household, or stops
 * telling it what they avoid, takes that need out of the weeks as a reason:
 * the household's, the remaining members' own and the leaver's own.
 *
 * Each case runs the production code behind the event against the Firestore
 * emulator, then hands every document that changed to its trigger's handler,
 * as the platform does. The whole week document is searched for the key, so a
 * new field that keeps it is found too.
 *
 * NOT covered: that the platform starts the triggers, and the page query over
 * the household's weeks. The emulator refuses to read ids in falling order, so
 * [ascendingWeeks] turns that one query around.
 *
 * Run: npm run test:integration:week-reason-departures
 */

import * as fs from "fs";
import * as path from "path";
import { initializeTestEnvironment } from "@firebase/rules-unit-testing";
import { Query, Timestamp, getFirestore } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";

process.env.FIRESTORE_EMULATOR_HOST =
  process.env.FIRESTORE_EMULATOR_HOST ?? "127.0.0.1:8080";
const PROJECT_ID = "butlery-test-week-reason-departures";
if (!getApps().length) initializeApp({ projectId: PROJECT_ID });
const db = getFirestore();

/* eslint-disable @typescript-eslint/no-require-imports */
const { deleteFamilyData } = require("../account/cascade/family");
const { deleteHouseholdAllergenShares } = require("../account/cascade/own-account-data");
const { eraseUidFromOthersWeeklyMenus } = require("../account/cascade/others-weekly-menu-plans");
const { handleDinerProfileDeleted } = require("../family/on-diner-profile-deleted");
const { handleDinerProfileUpdated } = require("../family/on-diner-profile-updated");
const { handleHouseholdAllergenShareWritten } = require("../family/on-household-allergen-share-written");
const { reconcileGroupHousehold } = require("../family/on-household-group-written");
const { handleHouseholdWritten } = require("../family/on-household-written");
const { runDormantFamilyPurge } = require("../family/purge-dormant-family-data");
const { handOverGroupWithDeps } = require("../groups/hand-over-group");
/* eslint-enable @typescript-eslint/no-require-imports */

const RULES_PATH = process.env.RULES_PATH ??
  path.resolve(__dirname, "../../../firestore.rules");

type Doc = Record<string, unknown>;
type State = Map<string, Doc>;

const HID = "wrd-household";
const GROUP = "wrd-group";
const ANNA = "wrd-anna";
const BO = "wrd-bo";
const TEEN = "wrd-teen";
const KID = "wrd-kid";
const ACCOUNTS = [ANNA, BO, TEEN];
const NEEDS: Record<string, string> = { [ANNA]: "gluten", [BO]: "soja", [TEEN]: "nötter", [KID]: "mjölk" };
const OLD = Timestamp.fromDate(new Date("2024-01-01T00:00:00Z"));
/** Monday 16 January 2090: a week that is not over whenever this runs. */
const COMING = "2090-W03";
const COMING_MONDAY = Date.UTC(2090, 0, 16);
const PAST = "2024-W03";

let failed = 0;
function check(name: string, ok: boolean, detail = ""): void {
  console.log(`  ${ok ? "PASS" : "FAIL"}  ${name}${ok || detail === "" ? "" : `: ${detail}`}`);
  if (!ok) failed++;
}
const read = async (p: string) => (await db.doc(p).get()).data() as Doc | undefined;
/** Compares whatever order the emulator gives a map's keys. */
const stable = (v: unknown): string => JSON.stringify(v, (_k, x) =>
  x !== null && typeof x === "object" && !Array.isArray(x) ?
    Object.fromEntries(Object.entries(x).sort(([a], [b]) => (a < b ? -1 : 1))) : x);

function ascendingWeeks(): void {
  const proto = Query.prototype as unknown as { orderBy: (...a: unknown[]) => unknown };
  const real = proto.orderBy;
  proto.orderBy = function (this: unknown, field: unknown, dir: unknown) {
    const { collectionId } = (this as { _queryOptions: { collectionId: string } })._queryOptions;
    const byId = collectionId === "weeks" && typeof field !== "string";
    return real.call(this, field, byId ? "asc" : dir);
  };
}

const own = (uid: string, key: string) => `weekly_menu_plans/${uid}_${key}`;
const ours = (key: string) => `households/${HID}/weeks/${key}`;
const shareOf = (uid: string) => `household_allergen_shares/${HID}_${uid}`;
const settingsOf = (uid: string) => `users/${uid}/settings/preferences`;

const row = (kind: string, reasonKey: string | null, ingredientIndex: number): Doc => ({
  entryId: "e1", ingredientIndex, lineHash: "0123456789abcdef",
  chosen: "margarin", kind, reasonKey, auto: true, personId: null,
});
/** For each person a choice and a swap on their portion, and Bo's whole dish. */
const ROWS = [
  ...Object.values(NEEDS).flatMap((key, i) => [row("choice", key, 2 * i), row("portionSwap", key, 2 * i + 1)]),
  row("swap", NEEDS[BO], 8),
];
/** [ROWS] in somebody's own week when [gone] have left it. */
const without = (gone: string[]) => ROWS
  .filter((r) => r.kind !== "portionSwap" || !gone.includes(r.reasonKey as string))
  .map((r) => gone.includes(r.reasonKey as string) ? { ...r, reasonKey: null } : r);

async function seed(): Promise<void> {
  for (const c of [
    "households", "household_allergen_shares", "diner_profiles", "weekly_menu_plans",
    "users", "family_ratings", "erasures_in_progress", "_internal", "chat_groups",
  ]) await db.recursiveDelete(db.collection(c));
  await db.doc(`households/${HID}`).set({
    name: "Hemma", createdBy: ANNA, sourceGroupId: GROUP, sourceGroupOwnerId: ANNA,
    memberUserIds: ACCOUNTS, members: ACCOUNTS.map((userId) => ({ userId, permission: "admin" })),
    memberPermissions: {}, createdAt: OLD, updatedAt: OLD, familyDataPurgeScheduledAt: OLD,
  });
  await db.doc(`diner_profiles/${KID}`).set({
    householdId: HID, name: "Kim", createdBy: ANNA, updatedAt: OLD,
    allergenPreferences: { trackedAllergens: [NEEDS[KID]], trackedDietary: [] },
  });
  await db.doc(`users/${ANNA}/friend_categories/${GROUP}`).set({
    ownerId: ANNA, name: "Hemma", isHousehold: true, friendUserIds: [BO, TEEN],
  });
  for (const [key, monday] of [[COMING, COMING_MONDAY], [PAST, Date.UTC(2024, 0, 15)]] as const) {
    const stored = (userId: string, extra: Doc = {}): Doc => ({
      userId, weekStartDate: Timestamp.fromMillis(monday),
      entries: [{ id: "e1", day: "wed", slot: "middag", recipeId: "r1", recipeTitle: "Kaka" }],
      variants: ROWS, createdAt: OLD, updatedAt: OLD, revId: "old", ...extra,
    });
    for (const uid of ACCOUNTS) await db.doc(own(uid, key)).set(stored(uid));
    // A household's week takes no more than eight rows from the app.
    await db.doc(ours(key)).set(stored(HID, { householdId: HID, variants: ROWS.slice(0, 8) }));
  }
  for (const uid of ACCOUNTS) {
    const list = { trackedAllergens: [NEEDS[uid]], trackedDietary: [] };
    await db.doc(`users/${uid}`).set({ displayName: uid, birthYear: 1980 });
    await db.doc(settingsOf(uid)).set({ allergenPreferences: list });
    await db.doc(shareOf(uid)).set({ householdId: HID, userId: uid, ...list, consentVersion: "v3" });
  }
}

const WATCHED = ["households", "household_allergen_shares", "diner_profiles"];
async function state(): Promise<State> {
  const out: State = new Map();
  for (const c of WATCHED) {
    for (const d of (await db.collection(c).get()).docs) out.set(d.ref.path, d.data());
  }
  return out;
}

const noWait = async () => undefined;
type Delivery = { path: string; before?: Doc; after?: Doc };

/** Hands each change to the handler of its trigger. */
async function deliver(changes: Delivery[]): Promise<void> {
  for (const { path: at, before, after } of changes) {
    const id = at.split("/")[1];
    if (at.startsWith("households/")) {
      await handleHouseholdWritten(db, id, before, after, new Date(), { wait: noWait });
    } else if (at.startsWith("household_allergen_shares/")) {
      await handleHouseholdAllergenShareWritten(db, before, after, noWait);
    } else if (before !== undefined && after === undefined) {
      await handleDinerProfileDeleted(db, id, before);
    } else if (before !== undefined) {
      await handleDinerProfileUpdated(db, before, after);
    }
  }
}

/** Runs [event] and delivers what it changed. Returns the deliveries. */
async function happens(event: () => Promise<unknown>): Promise<Delivery[]> {
  const before = await state();
  await event();
  const after = await state();
  const changes = [...new Set([...before.keys(), ...after.keys()])]
    .filter((p) => stable(before.get(p)) !== stable(after.get(p)))
    .map((p) => ({ path: p, before: before.get(p), after: after.get(p) }));
  await deliver(changes);
  return changes;
}

const groupBecomes = (friendUserIds: string[]) => async () => {
  await db.doc(`users/${ANNA}/friend_categories/${GROUP}`).update({ friendUserIds });
  await reconcileGroupHousehold(db, { ownerId: ANNA, groupId: GROUP });
};
const stopSharing = (uid: string) => () => db.doc(shareOf(uid)).delete();
/** The steps of the account erasure that touch the household and the weeks. */
const erase = (uid: string) => async () => {
  await db.doc(`erasures_in_progress/${uid}`).set({ startedAtMs: Date.now() });
  await deleteHouseholdAllergenShares(db, uid);
  await deleteFamilyData(db, uid, { getUser: async () => ({ customClaims: {} }) });
  for (const key of [COMING, PAST]) await db.doc(own(uid, key)).delete();
  await eraseUidFromOthersWeeklyMenus(db, uid);
  await db.recursiveDelete(db.doc(`users/${uid}`));
};

interface Case {
  name: string;
  event: () => Promise<unknown>;
  /** Whose needs leave each account's own weeks. */
  own: Record<string, string[]>;
  /** Whose needs leave the household's weeks. */
  household: string[];
}

const everyoneBut = (uid: string) => Object.keys(NEEDS).filter((id) => id !== uid);

const CASES: Case[] = [
  {
    // Leaving by oneself and being taken out by the owner write the same thing.
    name: "Bo leaves",
    event: groupBecomes([TEEN]),
    own: { [ANNA]: [BO], [TEEN]: [BO], [BO]: everyoneBut(BO) },
    household: [BO],
  },
  {
    name: "the group is deleted, and Bo and the teenager leave together",
    event: async () => {
      await db.doc(`users/${ANNA}/friend_categories/${GROUP}`).delete();
      await reconcileGroupHousehold(db, { ownerId: ANNA, groupId: GROUP });
    },
    own: { [ANNA]: [BO, TEEN], [BO]: everyoneBut(BO), [TEEN]: everyoneBut(TEEN) },
    household: [BO, TEEN],
  },
  {
    name: "Anna hands the group over to Bo, and with that leaves it",
    event: async () => {
      await handOverGroupWithDeps(
        db, ANNA, { groupId: GROUP, newOwnerId: BO }, { isAgeCompliant: async () => true });
      await reconcileGroupHousehold(db, { ownerId: ANNA, groupId: GROUP });
      await reconcileGroupHousehold(db, { ownerId: BO, groupId: GROUP });
    },
    own: { [BO]: [ANNA], [TEEN]: [ANNA], [ANNA]: everyoneBut(ANNA) },
    household: [ANNA],
  },
  {
    name: "both adults leave, and the child's profile goes with them",
    event: async () => {
      await db.doc(`users/${TEEN}`).update({ birthYear: new Date().getUTCFullYear() - 16 });
      await happens(groupBecomes([TEEN]));
      await happens(async () => {
        await handOverGroupWithDeps(
          db, ANNA, { groupId: GROUP, newOwnerId: TEEN }, { isAgeCompliant: async () => true });
      });
      check("the child's profile is deleted", await read(`diner_profiles/${KID}`) === undefined);
    },
    own: { [TEEN]: [ANNA, BO, KID], [ANNA]: everyoneBut(ANNA), [BO]: everyoneBut(BO) },
    household: [ANNA, BO, KID],
  },
  {
    name: "Bo stops sharing and still lives there",
    event: stopSharing(BO),
    own: { [ANNA]: [BO], [TEEN]: [BO], [BO]: [] },
    household: [BO],
  },
  {
    name: "Bo takes one allergy off what he shares",
    event: () => db.doc(shareOf(BO)).update({ trackedAllergens: [] }),
    own: { [ANNA]: [BO], [TEEN]: [BO], [BO]: [] },
    household: [BO],
  },
  {
    name: "Bo erases his account",
    event: erase(BO),
    own: { [ANNA]: [BO], [TEEN]: [BO] },
    household: [BO],
  },
  {
    name: "a diner profile is deleted",
    event: () => db.doc(`diner_profiles/${KID}`).delete(),
    own: { [ANNA]: [KID], [BO]: [KID], [TEEN]: [KID] },
    household: [KID],
  },
  {
    name: "a diner's consent is withdrawn",
    event: async () => {
      const { allergenPreferences: _gone, ...rest } = await read(`diner_profiles/${KID}`) as Doc;
      await db.doc(`diner_profiles/${KID}`).set(rest);
    },
    own: { [ANNA]: [KID], [BO]: [KID], [TEEN]: [KID] },
    household: [KID],
  },
  {
    // The old schedule did not warn about allergy shares. The new warning
    // must protect all the data for a full month before the sweep.
    name: "a dormant household is purged",
    event: async () => {
      const sweep = (day: number) => runDormantFamilyPurge(
        db, new Date(Date.UTC(2027, 0, 1 + day)), 240_000, Date.now,
        { newestMemberUse: async () => 0, push: noWait });
      const notice = await sweep(0);
      check("a previous notice gets renewed for the shares",
        notice.warned === 1 && notice.purged === 0 && notice.failed === 0);
      check("the grace period protects child and adult data",
        (await sweep(29)).purged === 0 && !!await read(`diner_profiles/${KID}`) &&
          !!await read(shareOf(ANNA)));
      const { purged, failed: failures } = await sweep(30);
      check("the purge took the household", purged === 1 && failures === 0, `${purged}/${failures}`);
      for (const uid of ACCOUNTS) {
        check(`${uid} keeps private settings but no household grant`,
          !!await read(settingsOf(uid)) && !await read(shareOf(uid)));
      }
    },
    own: { [ANNA]: [KID, BO, TEEN], [BO]: [KID, ANNA, TEEN], [TEEN]: [KID, ANNA, BO] },
    household: [KID, ...ACCOUNTS],
  },
];

const keysOf = (ids: string[]) => ids.map((id) => NEEDS[id]);
const mentions = (week: Doc | undefined, key: string) => stable(week).includes(`"${key}"`);

async function checkWeeks(name: string, c: Case): Promise<void> {
  for (const [uid, who] of Object.entries(c.own)) {
    const gone = keysOf(who);
    for (const key of [COMING, PAST]) {
      const week = await read(own(uid, key));
      check(`${name}: ${uid}'s ${key} holds exactly what it should`,
        stable(week?.variants) === stable(without(gone)), stable(week?.variants));
      check(`${name}: ${uid}'s ${key} names no lost need anywhere`,
        gone.every((k) => !mentions(week, k)), stable(week));
    }
  }
  const gone = keysOf(c.household);
  for (const key of [COMING, PAST]) {
    const week = await read(ours(key));
    if (week === undefined) {
      check(`${name}: the household's ${key} is gone with it`, c.name.includes("dormant"));
      continue;
    }
    check(`${name}: the household's ${key} names no lost need, and the others stay`,
      gone.every((k) => !mentions(week, k)) &&
        Object.values(NEEDS).every((k) => gone.includes(k) || mentions(week, k)), stable(week));
  }
}

async function everyWayOut(): Promise<void> {
  for (const c of CASES) {
    await seed();
    const changes = await happens(c.event);
    await checkWeeks(c.name, c);
    const weeks = async () => stable(
      (await db.collection("weekly_menu_plans").get()).docs.map((d) => [d.id, d.data()]));
    const once = await weeks();
    await deliver(changes);
    check(`${c.name}: a second delivery writes no own week`, await weeks() === once);
  }
}

/** The rules take the phone's next save of a week the server has cleaned. */
async function phoneSavesAfterwards(): Promise<void> {
  const env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules: fs.readFileSync(RULES_PATH, "utf8"), host: "127.0.0.1", port: 8080 },
  });
  await seed();
  await happens(groupBecomes([TEEN]));
  const phone = env.authenticatedContext(ANNA, { ageCompliant: true }).firestore();
  const now = await read(own(ANNA, COMING)) as Doc;
  const save = (revId: string, baseRevId: unknown) => phone.doc(own(ANNA, COMING)).set({
    ...now,
    weekStartDate: new Date(COMING_MONDAY), createdAt: OLD.toDate(), updatedAt: new Date(),
    revId, baseRevId,
  }).then(() => "saved", (err: { code?: string }) => err.code ?? "error");
  check("a phone holding the week from before is refused", await save("p1", "old") === "permission-denied");
  const answer = await save("p2", now.revId);
  check("one that has read it since may save", answer === "saved", answer);
  await env.cleanup();
}

async function main(): Promise<void> {
  console.log("week-reason-departures");
  ascendingWeeks();
  await everyWayOut();
  await phoneSavesAfterwards();
  console.log(failed === 0 ? "\nall passed" : `\n${failed} failed`);
  process.exit(failed === 0 ? 0 : 1);
}

main().catch((err) => {
  console.error("Test runner crashed:", err);
  process.exit(1);
});
