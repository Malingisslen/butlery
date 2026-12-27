/**
 * Hushållet del 5a — `household-week-handover.ts`, called from
 * `onHouseholdWritten`.
 *
 * - A member the household week stops applying to (leaving, left alone, the
 *   group link gone) gets the dishes of this and coming weeks as their own
 *   week, through the allowlist.
 * - Their own week is created where none exists, overwritten where it was
 *   last written clearly before the household week applied to them, and left
 *   where it was written since or cannot be dated.
 * - Nothing is copied for an account being erased, a missing profile, a
 *   member another household week applies to, a household whose week never
 *   started, or a member who is back by the time the event runs.
 * - A repeat run writes nothing new.
 *
 * Run with: npx ts-node src/__tests__/household-week-handover.test.ts
 */

import { Timestamp } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";
import { runTests, assertEqual, UnitCase } from "./_unit-runner";
import { FakeFirestore } from "./_fake-firestore";
import {
  CLOCK_MARGIN_MS,
  copiedEntry,
  handOverHouseholdWeek,
  handoverCandidates,
  mayWriteOver,
  personalWeekCopy,
} from "../family/household-week-handover";
import { handleHouseholdWritten as handleWritten } from "../family/on-household-written";

if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-household-week-handover" });
}

/** The real handler without the seconds it gives a consent being renewed. */
const handleHouseholdWritten = (...[db, id, before, after, now, run]: Parameters<typeof handleWritten>) =>
  handleWritten(db, id, before, after, now, { wait: async () => undefined, ...run });

type Doc = Record<string, unknown>;

const HID = "hh-1";
const OWNER = "owner-a";
const LEAVER = "leaver-b";
const THIRD = "third-c";
// Wednesday 16 Dec 2026, ISO week 2026-W51 in Stockholm.
const NOW = new Date("2026-12-16T12:00:00Z");
const ADDED = Timestamp.fromDate(new Date("2026-11-01T10:00:00Z"));
const STARTED = Timestamp.fromDate(new Date("2026-11-02T10:00:00Z"));

function member(userId: string, permission = "view"): Doc {
  return { userId, permission, addedAt: ADDED };
}

function household(memberIds: string[], over: Doc = {}): Doc {
  return {
    createdBy: OWNER,
    sourceGroupId: "group-1",
    sourceGroupOwnerId: OWNER,
    createdAt: Timestamp.fromDate(new Date("2026-10-01T10:00:00Z")),
    members: memberIds.map((id) => member(id, id === OWNER ? "admin" : "view")),
    memberUserIds: memberIds,
    householdWeekStartedAt: STARTED,
    ...over,
  };
}

function dish(id: string, over: Doc = {}): Doc {
  return {
    id,
    day: "mon",
    slot: "middag",
    recipeId: `r-${id}`,
    recipeTitle: `Rätt ${id}`,
    recipeImageUrl: `https://img/${id}.jpg`,
    proposedBy: THIRD,
    votedInBy: [OWNER, THIRD],
    recipeOwnerId: THIRD,
    changedBy: OWNER,
    changedAt: Timestamp.fromDate(NOW),
    ...over,
  };
}

function hhWeek(key: string, entries: Doc[]): Doc {
  return {
    userId: HID,
    householdId: HID,
    weekStartDate: Timestamp.fromDate(new Date("2026-12-14T00:00:00Z")),
    entries,
    presenceBySlot: { "mon_middag": [OWNER, THIRD] },
    awayBySlot: { "mon_middag": [THIRD] },
    lunchboxes: { mon: { mealBoxId: "box-1", takerIds: [OWNER] } },
    eaterCounts: { "mon_middag": 4 },
    contributorUserIds: [OWNER, THIRD],
    lastChangedBy: OWNER,
    revId: "rev-x",
    createdAt: Timestamp.fromDate(NOW),
    updatedAt: Timestamp.fromDate(NOW),
    schemaVersion: 1,
  };
}

function store(householdNow: Doc | undefined): FakeFirestore {
  const fs = new FakeFirestore();
  if (householdNow !== undefined) fs.seed(`households/${HID}`, householdNow);
  fs.seed(`households/${HID}/weeks/2026-W50`, hhWeek("2026-W50", [dish("past")]));
  fs.seed(`households/${HID}/weeks/2026-W51`, hhWeek("2026-W51", [dish("d1"), dish("d2")]));
  fs.seed(`households/${HID}/weeks/2026-W52`, hhWeek("2026-W52", [dish("d3")]));
  for (const uid of [OWNER, LEAVER, THIRD]) fs.seed(`users/${uid}`, { displayName: uid });
  return fs;
}

const BEFORE = household([OWNER, LEAVER, THIRD]);
const AFTER = household([OWNER, THIRD]);

async function leave(fs: FakeFirestore, before = BEFORE, ...rest: [Doc | undefined] | []) {
  // A rest argument, so an explicit `undefined` (household gone) is not
  // replaced by the default.
  const after = rest.length === 0 ? AFTER : rest[0];
  let n = 0;
  return handOverHouseholdWeek(fs.db, HID, before, after, NOW, () => `rev-${++n}`);
}

function own(fs: FakeFirestore, uid: string, key: string): Doc | undefined {
  return fs.read(`weekly_menu_plans/${uid}_${key}`);
}

const cases: UnitCase[] = [
  {
    name: "a leaver gets this and coming weeks as their own, past weeks not",
    fn: async () => {
      const fs = store(AFTER);
      const r = await leave(fs);
      assertEqual(r.handedOver, 1, "one person handed over");
      assertEqual(r.weeksWritten, 2, "two weeks written");
      assertEqual(own(fs, LEAVER, "2026-W50"), undefined, "past week not copied");
      const w51 = own(fs, LEAVER, "2026-W51")!;
      assertEqual(w51.userId, LEAVER, "own week belongs to the leaver");
      assertEqual((w51.entries as Doc[]).length, 2, "both dishes copied");
      assertEqual(own(fs, OWNER, "2026-W51"), undefined, "a stayer gets nothing");
      assertEqual(own(fs, THIRD, "2026-W51"), undefined, "a stayer gets nothing");
    },
  },
  {
    name: "the copy holds only allowlisted keys and no other member's id anywhere",
    fn: async () => {
      const fs = store(AFTER);
      await leave(fs);
      const w51 = own(fs, LEAVER, "2026-W51")!;
      assertEqual(
        Object.keys(w51).sort().join(","),
        "createdAt,entries,revId,schemaVersion,updatedAt,userId,weekStartDate",
        "week keys",
      );
      assertEqual(
        Object.keys((w51.entries as Doc[])[0]).sort().join(","),
        "day,id,recipeId,recipeImageUrl,recipeTitle,slot",
        "dish keys",
      );
      const text = JSON.stringify(w51);
      for (const other of [OWNER, THIRD, HID, "box-1"]) {
        assertEqual(text.includes(other), false, `no trace of ${other}`);
      }
    },
  },
  {
    name: "an own week written after the household week applied is left alone",
    fn: async () => {
      const fs = store(AFTER);
      const mine = { userId: LEAVER, entries: [], updatedAt: Timestamp.fromDate(new Date("2026-12-01T10:00:00Z")) };
      fs.seed(`weekly_menu_plans/${LEAVER}_2026-W51`, mine);
      await leave(fs);
      assertEqual(JSON.stringify(own(fs, LEAVER, "2026-W51")), JSON.stringify(mine), "kept");
      assertEqual((own(fs, LEAVER, "2026-W52")!.entries as Doc[]).length, 1, "next week copied");
    },
  },
  {
    name: "an own week from before the household week is replaced",
    fn: async () => {
      const fs = store(AFTER);
      fs.seed(`weekly_menu_plans/${LEAVER}_2026-W51`, {
        userId: LEAVER,
        entries: [dish("old")],
        updatedAt: Timestamp.fromDate(new Date("2026-10-20T10:00:00Z")),
      });
      await leave(fs);
      const ids = (own(fs, LEAVER, "2026-W51")!.entries as Doc[]).map((e) => e.id).join(",");
      assertEqual(ids, "d1,d2", "household dishes replace the old plan");
    },
  },
  {
    name: "an own week that cannot be dated is left alone",
    fn: async () => {
      const fs = store(AFTER);
      fs.seed(`weekly_menu_plans/${LEAVER}_2026-W51`, { userId: LEAVER, entries: [dish("old")] });
      await leave(fs);
      assertEqual(((own(fs, LEAVER, "2026-W51")!.entries as Doc[])[0]).id, "old", "kept");
    },
  },
  {
    name: "an account being erased gets nothing",
    fn: async () => {
      const fs = store(AFTER);
      fs.seed(`erasures_in_progress/${LEAVER}`, { startedAtMs: NOW.getTime() - 1000 });
      const r = await leave(fs);
      assertEqual(r.weeksWritten, 0, "nothing written");
      assertEqual(own(fs, LEAVER, "2026-W51"), undefined, "no week");
    },
  },
  {
    name: "a missing profile gets nothing",
    fn: async () => {
      const fs = store(AFTER);
      fs.docs.delete(`users/${LEAVER}`);
      await leave(fs);
      assertEqual(own(fs, LEAVER, "2026-W51"), undefined, "no week");
    },
  },
  {
    name: "a leaver whose week followed another household gets nothing",
    fn: async () => {
      const fs = store(AFTER);
      fs.seed("households/hh-2", {
        ...household([LEAVER, "x"], {
          createdBy: LEAVER,
          sourceGroupOwnerId: LEAVER,
          sourceGroupId: "group-2",
        }),
      });
      await leave(fs);
      assertEqual(own(fs, LEAVER, "2026-W51"), undefined, "no week");
    },
  },
  {
    name: "a leaver whom another household week applies to after leaving gets nothing",
    fn: async () => {
      const fs = store(AFTER);
      // Linked to a group the leaver joined and younger than hh-1, so hh-1
      // was the one their app picked until they left it.
      fs.seed("households/hh-2", household([LEAVER, "x"], {
        createdBy: "x",
        sourceGroupOwnerId: "x",
        sourceGroupId: "group-2",
        createdAt: Timestamp.fromDate(new Date("2026-11-15T10:00:00Z")),
      }));
      await leave(fs);
      assertEqual(own(fs, LEAVER, "2026-W51"), undefined, "no week");
    },
  },
  {
    name: "left alone (2 to 1): the one who stays gets the weeks too",
    fn: async () => {
      const before = household([OWNER, LEAVER]);
      const after = household([OWNER]);
      const fs = store(after);
      const r = await leave(fs, before, after);
      assertEqual(r.handedOver, 2, "both handed over");
      assertEqual((own(fs, OWNER, "2026-W51")!.entries as Doc[]).length, 2, "stayer has the week");
    },
  },
  {
    name: "the group link going hands the weeks to everyone",
    fn: async () => {
      const after = household([OWNER, LEAVER, THIRD], { sourceGroupId: null });
      const fs = store(after);
      const r = await leave(fs, BEFORE, after);
      assertEqual(r.handedOver, 3, "all three handed over");
    },
  },
  {
    name: "a household whose week never started copies nothing and reads nothing",
    fn: async () => {
      const before = household([OWNER, LEAVER, THIRD], { householdWeekStartedAt: null });
      const after = household([OWNER, THIRD], { householdWeekStartedAt: null });
      assertEqual(handoverCandidates(before, after).length, 0, "no candidates");
      const fs = store(after);
      const r = await leave(fs, before, after);
      assertEqual(r.weeksWritten, 0, "nothing written");
    },
  },
  {
    name: "a member who is back before the event runs gets nothing",
    fn: async () => {
      const fs = store(BEFORE);
      await leave(fs);
      assertEqual(own(fs, LEAVER, "2026-W51"), undefined, "no week");
    },
  },
  {
    name: "a repeat run writes nothing new",
    fn: async () => {
      const fs = store(AFTER);
      await leave(fs);
      const first = JSON.stringify(own(fs, LEAVER, "2026-W51"));
      const writes = fs.writes.length;
      const r = await leave(fs);
      assertEqual(r.weeksWritten, 0, "second run writes nothing");
      assertEqual(fs.writes.length, writes, "no write applied");
      assertEqual(JSON.stringify(own(fs, LEAVER, "2026-W51")), first, "copy unchanged");
    },
  },
  {
    name: "a week with no copyable dish creates no own week",
    fn: async () => {
      const fs = store(AFTER);
      fs.seed(`households/${HID}/weeks/2026-W52`, hhWeek("2026-W52", [{ id: "x", day: "mon" }]));
      await leave(fs);
      assertEqual(own(fs, LEAVER, "2026-W52"), undefined, "no own week");
    },
  },
  {
    name: "a household that is gone still hands its weeks over",
    fn: async () => {
      const before = household([OWNER, LEAVER]);
      const fs = store(undefined);
      const r = await leave(fs, before, undefined);
      assertEqual(r.handedOver, 2, "both handed over");
      assertEqual((own(fs, LEAVER, "2026-W51")!.entries as Doc[]).length, 2, "copied");
    },
  },
  {
    name: "trigger: a deleted household hands its weeks over before they are deleted",
    fn: async () => {
      const fs = store(undefined);
      await handleHouseholdWritten(fs.db, HID, household([OWNER, LEAVER]), undefined, NOW);
      assertEqual((own(fs, LEAVER, "2026-W51")!.entries as Doc[]).length, 2, "leaver copied");
      assertEqual((own(fs, OWNER, "2026-W52")!.entries as Doc[]).length, 1, "owner copied");
      assertEqual(fs.childPaths(`households/${HID}/weeks`).length, 0, "household weeks deleted");
    },
  },
  {
    name: "trigger: an update that ends the household week hands the weeks over",
    fn: async () => {
      // The link going, with nobody leaving, so the trigger reaches the
      // handover without the departed scrub, whose query the fake lacks.
      const after = household([OWNER, LEAVER, THIRD], { sourceGroupId: null });
      const fs = store(after);
      await handleHouseholdWritten(fs.db, HID, BEFORE, after, NOW);
      assertEqual((own(fs, LEAVER, "2026-W51")!.entries as Doc[]).length, 2, "leaver copied");
      assertEqual((own(fs, OWNER, "2026-W52")!.entries as Doc[]).length, 1, "owner copied");
    },
  },
  {
    name: "swaps and rows of an unknown kind come along without reason or person; choices, swaps on one person's portion and rows of an uncopied dish do not",
    fn: async () => {
      const fs = store(AFTER);
      const row = (entryId: string, over: Doc = {}): Doc => ({
        entryId, ingredientIndex: 2, lineHash: "0123456789abcdef", chosen: "2 dl havregrädde",
        kind: "swap", reasonKey: "mjölk", auto: false, personId: THIRD, ...over,
      });
      const { kind: _kind, ...noKind } = row("d1");
      void _kind;
      fs.seed(`households/${HID}/weeks/2026-W51`, {
        ...hhWeek("2026-W51", [dish("d1"), dish("d2"), { id: "broken", day: "mon" }]),
        variants: [
          row("d1"),
          row("d1", { kind: "choice", chosen: "margarin" }),
          row("d1", { kind: "portionSwap", personId: null }),
          row("d2", { kind: "later-kind", extra: 1 }),
          noKind,
          row("broken"),
          row("gone"),
          null, "x", 7, ["d1"], {},
        ],
      });
      await leave(fs);
      const w51 = own(fs, LEAVER, "2026-W51")!;
      const bare = { reasonKey: null, personId: null };
      assertEqual(JSON.stringify(w51.variants), JSON.stringify([
        row("d1", bare),
        row("d2", { kind: "later-kind", ...bare, extra: 1 }),
        { ...noKind, ...bare },
      ]), "the copied rows");
      assertEqual(JSON.stringify(w51).includes(THIRD), false, "no trace of the person");
    },
  },
  {
    name: "no swap to carry, or variants that are not a list, leaves no `variants` key",
    fn: async () => {
      const choice = { entryId: "d1", kind: "choice", chosen: "margarin" };
      for (const variants of [undefined, null, "x", 7, { 0: { entryId: "d1", kind: "swap" } }, [], [choice], [null]]) {
        const copy = personalWeekCopy(
          LEAVER, { ...hhWeek("2026-W51", [dish("d1")]), variants }, NOW, "rev-1");
        assertEqual(copy !== null, true, "copied");
        assertEqual("variants" in copy!, false, `no key for ${JSON.stringify(variants)}`);
      }
    },
  },
  {
    name: "copiedEntry keeps the allowlist and refuses a dish without its required keys",
    fn: () => {
      assertEqual(copiedEntry({ id: "a" }), null, "missing keys refused");
      assertEqual(copiedEntry("x"), null, "not a map");
      const e = copiedEntry(dish("a"))!;
      assertEqual("proposedBy" in e, false, "proposedBy dropped");
      assertEqual("recipeOwnerId" in e, false, "recipeOwnerId dropped");
    },
  },
  {
    name: "a party stays with the household: only its main dish is copied (BUT-2546)",
    fn: async () => {
      const copy = personalWeekCopy(LEAVER, {
        ...hhWeek("2026-W51", [
          dish("main"),
          { ...dish("cake"), slot: "ovrigt", course: "dessert" },
        ]),
        parties: "sat;",
        partyNeeds: "sat:nötter;",
        eaterCounts: { sat: { middag: 10 } },
      }, NOW, "rev-1")!;
      assertEqual(copy.entries.map((e: { id: string }) => e.id).join(), "main", "the dishes");
      for (const field of ["parties", "partyNeeds", "eaterCounts"]) {
        assertEqual(field in copy, false, field);
      }
      assertEqual(JSON.stringify(copy).includes("nötter"), false, "no trace of the need");
    },
  },
  {
    name: "mayWriteOver sits on the clock margin",
    fn: () => {
      const since = Date.UTC(2026, 10, 2, 10);
      const at = (ms: number) => ({ updatedAt: Timestamp.fromMillis(ms) });
      assertEqual(mayWriteOver(undefined, null), true, "no own week");
      assertEqual(mayWriteOver(at(since - CLOCK_MARGIN_MS - 1), since), true, "clearly before");
      assertEqual(mayWriteOver(at(since - CLOCK_MARGIN_MS), since), false, "on the margin");
      assertEqual(mayWriteOver(at(since - CLOCK_MARGIN_MS - 1), null), false, "no start");
    },
  },
];

void runTests("household-week-handover (del 5a)", cases);
