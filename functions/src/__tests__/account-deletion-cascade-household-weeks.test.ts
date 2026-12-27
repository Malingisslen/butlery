/**
 * Hushållet del 1 (1a-ii): account deletion reaches the household's weeks
 * (`households/{hid}/weeks/{YYYY-Www}`, `account/cascade/household-weeks.ts`).
 *
 * - The planner takes the uid out of every person field in the shape
 *   `weeklyMenuPlanToFirestore` writes, mints a new `revId` with the old one
 *   as base, and leaves other members, `createdAt` and `updatedAt` alone. A
 *   uid only in a change stamp (`changedBy`, `lastChangedBy`) is erased too,
 *   in a household the user is in and one they left.
 * - Teardown deletes the weeks with the household.
 * - A member who stays erased from a household that lives on is taken out of
 *   every week before the membership update.
 * - A household they left earlier is found through `contributorUserIds`, and
 *   a `weeks` collection outside `households` is not touched.
 * - The probe counts what the cascade left.
 * - A failure on any leg reports the run incomplete and leaves the household
 *   where the retry finds it.
 *
 * Run with: npx ts-node src/__tests__/account-deletion-cascade-household-weeks.test.ts
 */

import { FakeFirestore } from "./_account-deletion-cascade-fake-firestore";
import {
  OTHER,
  THIRD,
  UID,
  asDb,
  check,
  finishSuite,
} from "./_account-deletion-cascade-test-seeds";
import {
  isHouseholdWeekPath,
  planErasedWeekScrub,
  probeHouseholdWeeks,
} from "../account/cascade/household-weeks";
import { WEEK_PAGE_SIZE } from "../family/on-household-written";
import { Collections } from "../shared/collections";

// eslint-disable-next-line @typescript-eslint/no-require-imports
const {
  deleteFamilyData,
  probeResidualData,
} = require("../account/account-deletion-cascade");

type Doc = Record<string, unknown>;

/** An Auth with no accounts. */
const noAccounts = {
  getUser: async () => {
    throw Object.assign(new Error("no user"), { code: "auth/user-not-found" });
  },
};

function json(v: unknown): string {
  return JSON.stringify(v);
}

/** A week as `weeklyMenuPlanToFirestore` writes it, plus the household fields. */
function week(hid: string, over: Doc = {}): Doc {
  return {
    userId: hid,
    householdId: hid,
    weekStartDate: "2026-12-07T00:00:00.000Z",
    entries: [
      { id: "e1", day: "mon", slot: "middag", recipeId: "r1", recipeTitle: "Soppa", proposedBy: UID, votedInBy: [UID, OTHER] },
      { id: "e2", day: "tue", slot: "middag", recipeId: "r2", recipeTitle: "Gryta", proposedBy: OTHER, votedInBy: [UID] },
      { id: "e3", day: "wed", slot: "middag", recipeId: "r3", recipeTitle: "Pasta" },
    ],
    createdAt: "created-stamp",
    updatedAt: "updated-stamp",
    schemaVersion: 1,
    revId: "rev-old",
    presenceBySlot: { mon: { middag: [UID, OTHER] } },
    awayBySlot: { tue: { middag: [UID] } },
    lunchboxes: { mon: { source: "leftover", portions: 2, takerIds: [UID, OTHER] } },
    eaterCounts: { mon: { middag: 5 } },
    contributorUserIds: [UID, OTHER],
    ...over,
  };
}

function household(members: string[], extra: Doc = {}): Doc {
  return {
    name: "Hemma",
    members: members.map((userId) => ({ userId, permission: "view" })),
    memberUserIds: members,
    memberPermissions: Object.fromEntries(members.map((m) => [m, "view"])),
    createdBy: members[0],
    ...extra,
  };
}

/** True when [doc] names [uid] in any person field. */
function names(doc: Doc | undefined, uid: string): boolean {
  return doc !== undefined && json(doc).includes(`"${uid}"`);
}

function scenario_plannerErasesEveryPersonField(): void {
  const patch = planErasedWeekScrub(week("hh"), UID, () => "rev-new");
  check("planner: a week naming the uid gets a patch", patch !== null);
  if (patch === null) return;
  check(
    "planner: presence, away and takers lose only the uid, and the numbers follow",
    json(patch.presenceBySlot) === json({ mon: { middag: [OTHER] } }) &&
      json(patch.awayBySlot) === json({ tue: { middag: [] } }) &&
      json(patch.lunchboxes) ===
        json({ mon: { source: "leftover", portions: 1, takerIds: [OTHER] } }) &&
      json(patch.eaterCounts) === json({ mon: { middag: 4 } }),
    json(patch),
  );
  check(
    "planner: proposer and votes lose the uid, other members' stay",
    json(patch.entries) === json([
      { id: "e1", day: "mon", slot: "middag", recipeId: "r1", recipeTitle: "Soppa", votedInBy: [OTHER] },
      { id: "e2", day: "tue", slot: "middag", recipeId: "r2", recipeTitle: "Gryta", proposedBy: OTHER },
      { id: "e3", day: "wed", slot: "middag", recipeId: "r3", recipeTitle: "Pasta" },
    ]),
    json(patch.entries),
  );
  check(
    "planner: new revId on the stored base, contributor removed, stamps untouched",
    patch.revId === "rev-new" && patch.baseRevId === "rev-old" &&
      patch.removeContributor === true &&
      !("createdAt" in patch) && !("updatedAt" in patch),
    json(patch),
  );
  check(
    "planner: a week that never names the uid is left alone",
    planErasedWeekScrub(week("hh", {
      entries: [], presenceBySlot: {}, awayBySlot: {}, lunchboxes: {},
      contributorUserIds: [OTHER],
    }), UID) === null,
  );
  const onlyContributor = planErasedWeekScrub(week("hh", {
    entries: [], presenceBySlot: {}, awayBySlot: {}, lunchboxes: {},
  }), UID, () => "r");
  check(
    "planner: a uid only in contributorUserIds still gets a patch",
    onlyContributor !== null && onlyContributor.removeContributor &&
      onlyContributor.entries === undefined,
    json(onlyContributor),
  );
}

/** A week that names [uid] only in change stamps, as the app's save writes them. */
function stampOnlyWeek(hid: string, uid: string, over: Doc = {}): Doc {
  return week(hid, {
    entries: [
      { id: "e1", day: "mon", slot: "middag", recipeId: "r1", recipeTitle: "Soppa", changedBy: uid, changedAt: "t1" },
      { id: "e2", day: "tue", slot: "middag", recipeId: "r2", recipeTitle: "Gryta", changedBy: OTHER, changedAt: "t2" },
    ],
    presenceBySlot: {}, awayBySlot: {}, lunchboxes: {},
    lastChangedBy: OTHER,
    lastChangedAt: "t3",
    contributorUserIds: [uid, OTHER],
    ...over,
  });
}

function scenario_plannerErasesRecipeOwner(): void {
  const owned = planErasedWeekScrub(week("hh", {
    entries: [
      { id: "e1", day: "mon", slot: "middag", recipeId: "r1", recipeTitle: "Soppa", recipeOwnerId: UID },
      { id: "e2", day: "tue", slot: "middag", recipeId: "r2", recipeTitle: "Gryta", recipeOwnerId: OTHER },
    ],
    presenceBySlot: {}, awayBySlot: {}, lunchboxes: {}, contributorUserIds: [OTHER],
  }), UID, () => "rev-new");
  check(
    "planner: a uid only as recipeOwnerId gets a patch; another owner's dish is kept",
    owned !== null && json(owned.entries) === json([
      { id: "e1", day: "mon", slot: "middag", recipeId: "r1", recipeTitle: "Soppa" },
      { id: "e2", day: "tue", slot: "middag", recipeId: "r2", recipeTitle: "Gryta", recipeOwnerId: OTHER },
    ]) && owned.removeContributor === false,
    json(owned),
  );
}

function scenario_plannerErasesCook(): void {
  const cooked = planErasedWeekScrub(week("hh", {
    entries: [
      { id: "e1", day: "mon", slot: "middag", recipeId: "r1", recipeTitle: "Soppa", cookId: UID },
      { id: "e2", day: "tue", slot: "middag", recipeId: "r2", recipeTitle: "Gryta", cookId: OTHER },
    ],
    presenceBySlot: {}, awayBySlot: {}, lunchboxes: {}, contributorUserIds: [OTHER],
  }), UID, () => "rev-new");
  check(
    "planner: a uid only as cookId gets a patch; another member's cook mark is kept",
    cooked !== null && json(cooked.entries) === json([
      { id: "e1", day: "mon", slot: "middag", recipeId: "r1", recipeTitle: "Soppa" },
      { id: "e2", day: "tue", slot: "middag", recipeId: "r2", recipeTitle: "Gryta", cookId: OTHER },
    ]) && cooked.removeContributor === false,
    json(cooked),
  );
}

function scenario_plannerErasesChangeStamps(): void {
  const dish = planErasedWeekScrub(
    stampOnlyWeek("hh", UID, { contributorUserIds: [OTHER] }),
    UID,
    () => "rev-new",
  );
  check(
    "planner: a uid only as changedBy gets a patch, without the pair, other members' stamps kept",
    dish !== null && json(dish.entries) === json([
      { id: "e1", day: "mon", slot: "middag", recipeId: "r1", recipeTitle: "Soppa" },
      { id: "e2", day: "tue", slot: "middag", recipeId: "r2", recipeTitle: "Gryta", changedBy: OTHER, changedAt: "t2" },
    ]) && dish.removeLastChanged === false && dish.removeContributor === false,
    json(dish),
  );
  const last = planErasedWeekScrub(
    stampOnlyWeek("hh", OTHER, { lastChangedBy: UID, contributorUserIds: [OTHER] }),
    UID,
    () => "rev-new",
  );
  check(
    "planner: a uid only as lastChangedBy gets a patch that removes the pair and nothing else",
    last !== null && last.removeLastChanged === true &&
      last.entries === undefined && last.removeContributor === false,
    json(last),
  );
  check(
    "planner: other members' stamps alone give no patch",
    planErasedWeekScrub(
      stampOnlyWeek("hh", OTHER, { contributorUserIds: [OTHER] }),
      UID,
    ) === null,
  );
}

async function scenario_stampsErasedOnBothLegs(): Promise<void> {
  const db = new FakeFirestore();
  db.set("households/shared", household([OTHER, UID]));
  db.set("households/shared/weeks/2026-W50", stampOnlyWeek("shared", UID, {
    lastChangedBy: UID,
  }));
  // A household the user left: found through `contributorUserIds`, which the
  // app's save keeps holding every uid it stamps.
  db.set("households/left", household([OTHER]));
  db.set("households/left/weeks/2026-W40", stampOnlyWeek("left", UID, {
    lastChangedBy: UID,
  }));

  const ok = await deleteFamilyData(asDb(db), UID, noAccounts);

  for (const path of [
    "households/shared/weeks/2026-W50",
    "households/left/weeks/2026-W40",
  ]) {
    const w = db.get(path) as Doc;
    const e2 = (w.entries as Doc[])[1];
    check(
      `stamps (${path.split("/")[1]}): the uid is gone from every stamp, another member's dish stamp stays`,
      ok === true && !names(w, UID) && !("lastChangedBy" in w) &&
        !("lastChangedAt" in w) && e2.changedBy === OTHER,
      json(w),
    );
  }
}

function scenario_householdWeekPath(): void {
  check(
    "path: only households/{hid}/weeks/{week} counts",
    isHouseholdWeekPath("households/h/weeks/2026-W50") &&
      !isHouseholdWeekPath("chat_groups/g/weeks/2026-W50") &&
      !isHouseholdWeekPath("households/h/weeks/2026-W50/x/y"),
  );
}

async function scenario_teardownDeletesWeeks(): Promise<void> {
  const db = new FakeFirestore();
  db.set("households/solo", household([UID]));
  db.set("households/solo/weeks/2026-W50", week("solo"));
  db.set("households/solo/weeks/2026-W51", week("solo"));

  const ok = await deleteFamilyData(asDb(db), UID, noAccounts);

  check(
    "teardown: the household and every week are gone",
    ok === true && !db.has("households/solo") &&
      db.pathsUnder("households/solo/weeks").length === 0,
    `ok=${ok}; weeks left: ${db.pathsUnder("households/solo/weeks").length}`,
  );
}

async function scenario_stayingHouseholdIsScrubbedBeforeMembership(): Promise<void> {
  const db = new FakeFirestore();
  db.set("households/shared", household([OTHER, UID, THIRD]));
  // More than a page, so the second page is walked too.
  const total = WEEK_PAGE_SIZE + 3;
  for (let i = 0; i < total; i++) {
    const key = `2026-W${String(i).padStart(3, "0")}`;
    db.set(`households/shared/weeks/${key}`, week("shared"));
  }
  db.set("households/shared/weeks/2027-W01", week("shared", {
    entries: [], presenceBySlot: {}, awayBySlot: {}, lunchboxes: {},
    contributorUserIds: [OTHER], revId: "untouched",
  }));
  // Another adult marked the user as eating; only the per-household leg can
  // find this, since `contributorUserIds` does not name them.
  db.set("households/shared/weeks/2027-W02", week("shared", {
    entries: [], awayBySlot: {}, lunchboxes: {},
    presenceBySlot: { mon: { middag: [UID, OTHER] } },
    contributorUserIds: [OTHER],
  }));

  const ok = await deleteFamilyData(asDb(db), UID, noAccounts);

  const weeks = db.pathsUnder("households/shared/weeks");
  const stillNaming = weeks.filter((p) => names(db.get(p), UID));
  check(
    "staying household: no week names the uid, on either page",
    ok === true && weeks.length === total + 2 && stillNaming.length === 0,
    `ok=${ok}; weeks ${weeks.length}; still naming: ${stillNaming.slice(0, 3).join(", ")}`,
  );
  const first = db.get(weeks[0]) as Doc;
  check(
    "staying household: other members stay, revId moves, updatedAt stays",
    names(first, OTHER) && first.revId !== "rev-old" &&
      first.baseRevId === "rev-old" && first.updatedAt === "updated-stamp" &&
      first.createdAt === "created-stamp",
    json(first),
  );
  check(
    "staying household: a week not naming the uid keeps its revId",
    (db.get("households/shared/weeks/2027-W01") as Doc).revId === "untouched",
  );
  const hh = db.get("households/shared") as Doc;
  check(
    "staying household: the uid left the membership after the weeks",
    !(hh.memberUserIds as string[]).includes(UID),
  );
}

async function scenario_formerHouseholdFoundThroughContributors(): Promise<void> {
  const db = new FakeFirestore();
  // The user left this household earlier: the trigger already took their
  // role fields, their name stays on the dishes.
  db.set("households/left", household([OTHER]));
  db.set("households/left/weeks/2026-W40", week("left", {
    presenceBySlot: { mon: { middag: [OTHER] } },
    awayBySlot: {},
    lunchboxes: {},
  }));
  // A `weeks` collection somewhere else is not the household's.
  db.set("elsewhere/x/weeks/2026-W40", { contributorUserIds: [UID], entries: [] });

  const ok = await deleteFamilyData(asDb(db), UID, noAccounts);

  const left = db.get("households/left/weeks/2026-W40") as Doc;
  check(
    "former household: the dish names and contributor trail lose the uid",
    ok === true && !names(left, UID) && names(left, OTHER),
    json(left),
  );
  check(
    "former household: a non-household weeks collection is untouched",
    names(db.get("elsewhere/x/weeks/2026-W40"), UID),
  );
  check(
    "former household: the household itself is untouched",
    json((db.get("households/left") as Doc).memberUserIds) === json([OTHER]),
  );
}

async function scenario_probeCountsWhatIsLeft(): Promise<void> {
  const db = new FakeFirestore();
  check("probe: a clean store counts zero",
    (await probeHouseholdWeeks(asDb(db), UID)) === 0);
  db.set("households/h/weeks/2026-W40", week("h"));
  check("probe: a week still naming the uid counts",
    (await probeHouseholdWeeks(asDb(db), UID)) === 1);
}

/** A week that names [uid] only where another adult marked them as eating. */
function presenceOnlyWeek(hid: string, uid: string): Doc {
  return week(hid, {
    entries: [], awayBySlot: {}, lunchboxes: {},
    presenceBySlot: { mon: { middag: [uid, OTHER] } },
    contributorUserIds: [OTHER],
  });
}

async function scenario_failedWeekScrubKeepsMembership(): Promise<void> {
  const db = new FakeFirestore();
  db.set("households/shared", household([OTHER, UID]));
  // The failing week sorts last, so the one before it has been written when
  // the failure lands.
  db.set("households/shared/weeks/2026-W01", presenceOnlyWeek("shared", UID));
  db.set("households/shared/weeks/2026-W02", presenceOnlyWeek("shared", UID));
  db.readFailures.add("households/shared/weeks/2026-W02");

  const ok = await deleteFamilyData(asDb(db), UID, noAccounts);

  check("failed week scrub: the run is reported incomplete", ok === false);
  check(
    "failed week scrub: the uid stays in memberUserIds, so the retry finds the household",
    ((db.get("households/shared") as Doc).memberUserIds as string[])
      .includes(UID),
    json(db.get("households/shared")),
  );
  check(
    "failed week scrub: the week before the failure no longer names the uid",
    !names(db.get("households/shared/weeks/2026-W01"), UID),
    json(db.get("households/shared/weeks/2026-W01")),
  );
  check(
    "failed week scrub: the week whose read failed still names the uid",
    names(db.get("households/shared/weeks/2026-W02"), UID),
  );
}

async function scenario_failedFormerWeekMakesRunIncomplete(): Promise<void> {
  const path = "households/left/weeks/2026-W40";
  const readFails = new FakeFirestore();
  readFails.set("households/left", household([OTHER]));
  readFails.set(path, week("left"));
  readFails.readFailures.add(path);

  const okAfterRead = await deleteFamilyData(asDb(readFails), UID, noAccounts);

  check(
    "former household: a failed week read reports the run incomplete",
    okAfterRead === false,
  );
  check(
    "former household: the week whose read failed still names the uid",
    names(readFails.get(path), UID),
  );

  const writeFails = new FakeFirestore();
  writeFails.set("households/left", household([OTHER]));
  writeFails.set(path, week("left"));
  writeFails.updateFailures.set(path, 14);

  const okAfterWrite = await deleteFamilyData(asDb(writeFails), UID, noAccounts);

  check(
    "former household: a failed week write reports the run incomplete",
    okAfterWrite === false,
  );
  check(
    "former household: the week whose write failed still names the uid",
    names(writeFails.get(path), UID),
  );
}

async function scenario_weekLeftAfterTeardownKeepsHousehold(): Promise<void> {
  const db = new FakeFirestore();
  db.set("households/solo", household([UID]));
  db.set("households/solo/weeks/2026-W50", week("solo"));
  db.set("households/solo/weeks/2026-W51", week("solo"));
  db.recursiveDeleteSkips.add("households/solo/weeks/2026-W51");

  const ok = await deleteFamilyData(asDb(db), UID, noAccounts);

  check("teardown: a week the delete left behind reports the run incomplete",
    ok === false);
  check(
    "teardown: the household stays while a week is left, so the retry finds it",
    db.has("households/solo"),
  );
}

async function scenario_failedProbeCountReadsAsResidue(): Promise<void> {
  const db = new FakeFirestore();
  db.countFailures.add(Collections.householdWeeks);
  check(
    "probe: a failed count on a clean store counts as residue",
    (await probeHouseholdWeeks(asDb(db), UID)) === 1,
  );
}

async function scenario_residualProbeSeesHouseholdWeeks(): Promise<void> {
  const emptyResult = () => ({
    deletedCollections: [],
    failedCollections: [] as string[],
    errors: [],
    retained: [],
  });
  // The two stores differ only in whether the week's contributors name the
  // uid, so the dirty flag can come from the weeks leg alone.
  const seed = (contributors: string[]): FakeFirestore => {
    const db = new FakeFirestore();
    db.set("households/x", household([OTHER]));
    db.set("households/x/weeks/2026-W40", week("x", {
      entries: [], presenceBySlot: {}, awayBySlot: {}, lunchboxes: {},
      contributorUserIds: contributors,
    }));
    return db;
  };

  const cleanResult = emptyResult();
  await probeResidualData(asDb(seed([OTHER])), UID, cleanResult);
  check(
    "residual probe: a week not naming the uid leaves the run clean",
    !cleanResult.failedCollections.includes("residual_data_detected"),
    json(cleanResult.failedCollections),
  );

  const dirtyResult = emptyResult();
  await probeResidualData(asDb(seed([UID, OTHER])), UID, dirtyResult);
  check(
    "residual probe: a household week still naming the uid is residual data",
    dirtyResult.failedCollections.includes("residual_data_detected"),
    json(dirtyResult.failedCollections),
  );
}

async function main(): Promise<void> {
  scenario_plannerErasesEveryPersonField();
  scenario_plannerErasesCook();
  scenario_plannerErasesChangeStamps();
  scenario_plannerErasesRecipeOwner();
  await scenario_stampsErasedOnBothLegs();
  scenario_householdWeekPath();
  await scenario_teardownDeletesWeeks();
  await scenario_stayingHouseholdIsScrubbedBeforeMembership();
  await scenario_formerHouseholdFoundThroughContributors();
  await scenario_probeCountsWhatIsLeft();
  await scenario_failedWeekScrubKeepsMembership();
  await scenario_failedFormerWeekMakesRunIncomplete();
  await scenario_weekLeftAfterTeardownKeepsHousehold();
  await scenario_failedProbeCountReadsAsResidue();
  await scenario_residualProbeSeesHouseholdWeeks();
  finishSuite("Hushållet del 1: household weeks in the deletion cascade");
}

main().catch((err) => {
  console.error("Test runner crashed:", err);
  process.exit(1);
});
