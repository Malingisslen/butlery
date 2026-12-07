/**
 * Hushållet del 1c — `startHouseholdWeek` (`family/start-household-week.ts`).
 *
 * The planner cases pin which group dishes land in which household week; the
 * store cases run the transaction against the in-memory double and assert
 * what is left in the household, its weeks and the group's weeks. The double
 * has no isolation, so nothing here is evidence about concurrency.
 *
 * The double's transaction has no `getAll`; `withTxGetAll` adds one built on
 * its `get`, which reads the same stored state.
 *
 * Run with: npx ts-node src/__tests__/start-household-week.test.ts
 */

import { getApps, initializeApp } from "firebase-admin/app";
import { Firestore, Timestamp } from "firebase-admin/firestore";
import { runTests, assertEqual, UnitCase } from "./_unit-runner";
import { FakeFirestore } from "./_fake-firestore";
import {
  MAX_WEEK_CONTRIBUTORS,
  currentWeekKey,
  groupWeekKeyOf,
  isAccountAdult,
  planHouseholdWeekStart,
  startHouseholdWeekWithDeps,
} from "../family/start-household-week";

if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-start-household-week" });
}

type Doc = Record<string, unknown>;

const HID = "hh-1";
const CID = "chat-1";
const ADULT = "adult-a";
const PARTNER = "adult-b";
const TEEN = "teen-c";
const FLAG_ADULT = "flag-adult-d";
const NO_AGE = "no-age-e";
const OUTSIDER = "outsider";
const MEMBERS = [ADULT, PARTNER, TEEN, FLAG_ADULT, NO_AGE];

// Wednesday 9 December 2026, ISO week 2026-W50.
const NOW = new Date("2026-12-09T10:00:00Z");
const NOW_TS = Timestamp.fromDate(NOW);
const STAMP = Timestamp.fromMillis(1_800_000_000_000);
const W49_START = Timestamp.fromDate(new Date("2026-11-30T00:00:00+01:00"));
const W50_START = Timestamp.fromDate(new Date("2026-12-07T00:00:00+01:00"));
const W51_START = Timestamp.fromDate(new Date("2026-12-14T00:00:00+01:00"));
const STORED_CREATED = Timestamp.fromMillis(1_700_000_000_000);

function json(v: unknown): string {
  return JSON.stringify(v);
}

function revs(): () => string {
  let n = 0;
  return () => `rev-new-${++n}`;
}

function entry(id: string, day: string, slot: string, over: Doc = {}): Doc {
  return { id, day, slot, recipeId: `r-${id}`, recipeTitle: `Rätt ${id}`, ...over };
}

function groupWeek(start: Timestamp, entries: unknown[]): Doc {
  return {
    groupId: CID,
    weekStartDate: start,
    entries,
    participants: [{ userId: ADULT, permission: "admin" }],
    memberPermissions: { [ADULT]: "admin" },
    contributorUserIds: [ADULT, OUTSIDER],
  };
}

function seedBase(fake: FakeFirestore, household: Doc = {}): void {
  fake.seed(`households/${HID}`, {
    name: "Vårt hushåll",
    memberUserIds: MEMBERS,
    memberPermissions: Object.fromEntries(MEMBERS.map((u) => [u, "view"])),
    conversationId: CID,
    ...household,
  });
  fake.seed(`users/${ADULT}`, { birthYear: 1990, isMinor: false });
  fake.seed(`users/${PARTNER}`, { birthYear: 1988 });
  // A birth year decides over the flag, as in the rule.
  fake.seed(`users/${TEEN}`, { birthYear: 2010, isMinor: false });
  fake.seed(`users/${FLAG_ADULT}`, { isMinor: false });
  fake.seed(`users/${NO_AGE}`, { displayName: "Ingen ålder" });
  fake.seed(`users/${OUTSIDER}`, { birthYear: 1980 });
}

/** Group weeks around NOW: a past one, this one, the next, and noise. */
function seedGroupWeeks(fake: FakeFirestore): void {
  fake.seed(`group_weekly_menu_plans/${CID}_2026-W49`, groupWeek(W49_START, [
    entry("past", "mon", "middag"),
  ]));
  fake.seed(`group_weekly_menu_plans/${CID}_2026-W50`, groupWeek(W50_START, [
    entry("g1", "mon", "middag", { proposedBy: OUTSIDER, votedInBy: [OUTSIDER, PARTNER] }),
    entry("g2", "tue", "middag", { proposedBy: PARTNER, votedInBy: [PARTNER, ADULT], recipeImageUrl: "https://img/x.jpg" }),
    entry("g3", "wed", "lunch"),
  ]));
  fake.seed(`group_weekly_menu_plans/${CID}_2026-W51`, groupWeek(W51_START, [
    entry("g4", "fri", "middag", { proposedBy: ADULT }),
  ]));
  fake.seed(`group_weekly_menu_plans/${CID}_2026-W5`, groupWeek(W51_START, [entry("bad", "sat", "middag")]));
  fake.seed(`group_weekly_menu_plans/other-chat_2026-W50`, groupWeek(W50_START, [entry("other", "sun", "middag")]));
}

/** The household's own W50, holding a Monday middag and a Wednesday lunchbox. */
function seedStoredW50(fake: FakeFirestore, over: Doc = {}): void {
  fake.seed(`households/${HID}/weeks/2026-W50`, {
    userId: HID,
    householdId: HID,
    weekStartDate: W50_START,
    entries: [entry("own", "mon", "middag", { proposedBy: ADULT })],
    lunchboxes: { wed: { source: "leftovers", fromDay: "tue", portions: 2, takerIds: [] } },
    createdAt: STORED_CREATED,
    updatedAt: STORED_CREATED,
    schemaVersion: 1,
    revId: "rev-stored",
    contributorUserIds: [ADULT, TEEN],
    ...over,
  });
}

/** The double, with a `getAll` on its transaction built on its own `get`. */
function withTxGetAll(fake: FakeFirestore): Firestore {
  return new Proxy(fake, {
    get(target, prop) {
      if (prop === "runTransaction") {
        return (fn: (tx: unknown) => Promise<unknown>) =>
          target.runTransaction((tx) => {
            const inner = tx as { get: (ref: unknown) => Promise<unknown> };
            return fn({
              ...inner,
              getAll: (...refs: unknown[]) => Promise.all(refs.map((r) => inner.get(r))),
            });
          });
      }
      const value = Reflect.get(target, prop);
      return typeof value === "function" ? value.bind(target) : value;
    },
  }) as unknown as Firestore;
}

function store(): FakeFirestore {
  return new FakeFirestore({ now: STAMP });
}

function start(fake: FakeFirestore, caller = ADULT, hid = HID) {
  return startHouseholdWeekWithDeps(withTxGetAll(fake), caller, hid, NOW, revs());
}

async function refusal(p: Promise<unknown>): Promise<{ code?: string; message?: string } | null> {
  try {
    await p;
    return null;
  } catch (err) {
    return err as { code?: string; message?: string };
  }
}

function planInput(over: Partial<Parameters<typeof planHouseholdWeekStart>[0]> = {}) {
  return {
    householdId: HID,
    callerUid: ADULT,
    members: MEMBERS,
    groupWeeks: [{ weekKey: "2026-W50", data: groupWeek(W50_START, [entry("g1", "mon", "middag")]) }],
    householdWeeks: new Map<string, Doc | undefined>(),
    now: NOW_TS,
    mintRevId: revs(),
    ...over,
  };
}

const cases: UnitCase[] = [
  // --- pure helpers ----------------------------------------------------------
  {
    name: "adult: birth year decides by the UTC year count; 18 passes, 17 does not",
    fn: () => {
      assertEqual(isAccountAdult({ birthYear: 2008 }, NOW), true, "2026-2008");
      assertEqual(isAccountAdult({ birthYear: 2009, isMinor: false }, NOW), false, "2026-2009 over the flag");
      assertEqual(isAccountAdult({ isMinor: false }, NOW), true, "flag only");
      assertEqual(isAccountAdult({ isMinor: true }, NOW), false, "minor flag");
      assertEqual(isAccountAdult({}, NOW), false, "neither");
      assertEqual(isAccountAdult(undefined, NOW), false, "no users doc");
      assertEqual(isAccountAdult({ birthYear: "1990" }, NOW), false, "string year falls to the flag, which is missing");
    },
  },
  {
    name: "week key: the Swedish date decides (Sunday 23:30 UTC is Monday in Stockholm)",
    fn: () => {
      assertEqual(currentWeekKey(NOW), "2026-W50", "Wednesday");
      assertEqual(currentWeekKey(new Date("2026-12-13T22:30:00Z")), "2026-W50", "Sunday 23:30 Stockholm");
      assertEqual(currentWeekKey(new Date("2026-12-13T23:30:00Z")), "2026-W51", "Monday 00:30 Stockholm");
      assertEqual(currentWeekKey(new Date("2027-01-01T12:00:00Z")), "2026-W53", "ISO year boundary");
    },
  },
  {
    name: "group week key: only this chat's zero-padded ISO weeks",
    fn: () => {
      assertEqual(groupWeekKeyOf(CID, `${CID}_2026-W50`), "2026-W50", "valid");
      assertEqual(groupWeekKeyOf(CID, `${CID}_2026-W5`), null, "unpadded");
      assertEqual(groupWeekKeyOf(CID, `${CID}_2026-W54`), null, "week 54");
      assertEqual(groupWeekKeyOf(CID, `other_2026-W50`), null, "other chat");
      assertEqual(groupWeekKeyOf(CID, `${CID}_x_2026-W50`), null, "longer chat id");
    },
  },
  // --- planner ---------------------------------------------------------------
  {
    name: "plan: a new week copies the dish with recipe fields, household fields and caller as contributor",
    fn: () => {
      const { writes, moved } = planHouseholdWeekStart(planInput());
      assertEqual(moved, 1, "moved");
      assertEqual(writes.length, 1, "writes");
      assertEqual(writes[0].update, null, "a create");
      assertEqual(json(writes[0].data), json({
        userId: HID,
        householdId: HID,
        weekStartDate: W50_START,
        entries: [entry("g1", "mon", "middag")],
        createdAt: NOW_TS,
        updatedAt: NOW_TS,
        schemaVersion: 1,
        revId: "rev-new-1",
        contributorUserIds: [ADULT],
      }), "data");
    },
  },
  {
    name: "plan: lunch and middag take one dish, övrigt takes every dish, a box blocks its meal, an existing id is skipped",
    fn: () => {
      const stored = {
        entries: [entry("own", "mon", "middag")],
        lunchboxes: { tue: {}, tue_middag: {}, thu_ovrigt: {} },
        revId: "rev-stored",
        contributorUserIds: [ADULT],
      };
      const { writes, moved } = planHouseholdWeekStart(planInput({
        householdWeeks: new Map([["2026-W50", stored]]),
        groupWeeks: [{ weekKey: "2026-W50", data: groupWeek(W50_START, [
          entry("a", "mon", "middag"),
          entry("b", "wed", "middag"),
          entry("c", "wed", "middag"),
          entry("d", "thu", "ovrigt"),
          entry("e", "thu", "ovrigt"),
          entry("f", "tue", "lunch"),
          entry("g", "tue", "middag"),
          entry("own", "fri", "lunch"),
          { id: "h", day: "fri", slot: "brunch", recipeId: "r", recipeTitle: "x" },
          { id: "i", day: "fri", slot: "middag", recipeTitle: "no recipe id" },
          "not a map",
        ]) }],
      }));
      const ids = (writes[0].data.entries as Doc[]).map((e) => e.id);
      assertEqual(json(ids), json(["own", "b", "d", "e"]), "entries");
      assertEqual(moved, 3, "moved");
    },
  },
  {
    name: "plan: provenance is kept for members only; voters are de-duplicated and an emptied list is omitted",
    fn: () => {
      const { writes } = planHouseholdWeekStart(planInput({
        groupWeeks: [{ weekKey: "2026-W50", data: groupWeek(W50_START, [
          entry("a", "mon", "middag", { proposedBy: OUTSIDER, votedInBy: [OUTSIDER, PARTNER, PARTNER] }),
          entry("b", "tue", "middag", { proposedBy: PARTNER, votedInBy: [OUTSIDER] }),
        ]) }],
      }));
      const [a, b] = writes[0].data.entries as Doc[];
      assertEqual(json(a), json({ ...entry("a", "mon", "middag"), votedInBy: [PARTNER] }), "a");
      assertEqual(json(b), json({ ...entry("b", "tue", "middag"), proposedBy: PARTNER }), "b");
      assertEqual(json(writes[0].data.contributorUserIds), json([ADULT, PARTNER]), "contributors");
    },
  },
  {
    name: "plan: a week the copy would push past the contributor cap is skipped, not truncated",
    fn: () => {
      const full = Array.from({ length: MAX_WEEK_CONTRIBUTORS }, (_, i) => `u${i}`);
      const result = planHouseholdWeekStart(planInput({
        householdWeeks: new Map([["2026-W50", { entries: [], revId: "r", contributorUserIds: full }]]),
      }));
      assertEqual(result.writes.length, 0, "writes");
      assertEqual(result.moved, 0, "moved");
      assertEqual(result.skippedOverCap, 1, "skipped");
    },
  },
  {
    name: "plan: nothing to copy writes nothing",
    fn: () => {
      const result = planHouseholdWeekStart(planInput({
        householdWeeks: new Map([["2026-W50", { entries: [entry("own", "mon", "middag")], revId: "r" }]]),
      }));
      assertEqual(result.writes.length, 0, "writes");
    },
  },
  // --- refusals --------------------------------------------------------------
  {
    name: "refused: a non-member, a teen by birth year, an account without age data, a missing users doc",
    fn: async () => {
      for (const [caller, why] of [
        [OUTSIDER, "not a member"],
        [TEEN, "teen by birth year"],
        [NO_AGE, "no age fields"],
        ["no-users-doc", "no users doc"],
      ]) {
        const fake = store();
        seedBase(fake, caller === "no-users-doc" ? { memberUserIds: [...MEMBERS, caller] } : {});
        seedGroupWeeks(fake);
        const e = await refusal(start(fake, caller));
        assertEqual(e?.code, "permission-denied", `${why}: code`);
        assertEqual(fake.writes.length, 0, `${why}: writes`);
        assertEqual(fake.read(`households/${HID}`)?.householdWeekStartedAt, undefined, `${why}: no stamp`);
      }
    },
  },
  {
    name: "refused: a missing household gets the non-member's answer and no week is created",
    fn: async () => {
      const outsider = store();
      seedBase(outsider);
      const notMember = await refusal(start(outsider, OUTSIDER));
      const fake = store();
      seedBase(fake);
      seedGroupWeeks(fake);
      fake.docs.delete(`households/${HID}`);
      const e = await refusal(start(fake));
      assertEqual(e?.code, "permission-denied", "code");
      assertEqual(e?.message, notMember?.message, "same message as a non-member");
      assertEqual(typeof e?.message, "string", "message present");
      assertEqual(fake.writes.length, 0, "writes");
      assertEqual(fake.childPaths(`households/${HID}/weeks`).length, 0, "weeks");
    },
  },
  // --- runs ------------------------------------------------------------------
  {
    name: "an adult by `isMinor == false` alone may start",
    fn: async () => {
      const fake = store();
      seedBase(fake);
      seedGroupWeeks(fake);
      const res = await start(fake, FLAG_ADULT);
      assertEqual(json(res), json({ started: true, moved: 4, alreadyStarted: false }), "response");
    },
  },
  {
    name: "already started: nothing is written",
    fn: async () => {
      const fake = store();
      seedBase(fake, { householdWeekStartedAt: STAMP });
      seedGroupWeeks(fake);
      const res = await start(fake);
      assertEqual(json(res), json({ started: true, moved: 0, alreadyStarted: true }), "response");
      assertEqual(fake.writes.length, 0, "writes");
    },
  },
  {
    name: "no linked chat: not started, not stamped, nothing written",
    fn: async () => {
      const fake = store();
      seedBase(fake, { conversationId: null });
      seedGroupWeeks(fake);
      const res = await start(fake);
      assertEqual(json(res), json({ started: false, moved: 0 }), "response");
      assertEqual(fake.writes.length, 0, "writes");
    },
  },
  {
    name: "start: coming weeks land in free places, nothing is overwritten, the stamp is written last",
    fn: async () => {
      const fake = store();
      seedBase(fake);
      seedGroupWeeks(fake);
      seedStoredW50(fake);
      const res = await start(fake);
      assertEqual(json(res), json({ started: true, moved: 2, alreadyStarted: false }), "response");

      const w50 = fake.read(`households/${HID}/weeks/2026-W50`)!;
      // g1 (Monday middag) is taken by "own"; g3 (Wednesday lunch) by the box.
      assertEqual(json((w50.entries as Doc[]).map((e) => e.id)), json(["own", "g2"]), "W50 entries");
      assertEqual(json((w50.entries as Doc[])[1]), json({
        ...entry("g2", "tue", "middag"),
        recipeImageUrl: "https://img/x.jpg",
        proposedBy: PARTNER,
        votedInBy: [PARTNER, ADULT],
      }), "copied dish");
      assertEqual(w50.revId, "rev-new-1", "W50 revId");
      assertEqual(w50.baseRevId, "rev-stored", "W50 baseRevId");
      assertEqual(w50.createdAt, STORED_CREATED, "W50 createdAt untouched");
      assertEqual(json(w50.updatedAt), json(NOW_TS), "W50 updatedAt");
      assertEqual(json(w50.contributorUserIds), json([ADULT, TEEN, PARTNER]), "W50 contributors only grow");
      assertEqual(json(w50.lunchboxes), json({ wed: { source: "leftovers", fromDay: "tue", portions: 2, takerIds: [] } }), "W50 box");

      const w51 = fake.read(`households/${HID}/weeks/2026-W51`)!;
      assertEqual(json(w51), json({
        userId: HID,
        householdId: HID,
        weekStartDate: W51_START,
        entries: [entry("g4", "fri", "middag", { proposedBy: ADULT })],
        createdAt: NOW_TS,
        updatedAt: NOW_TS,
        schemaVersion: 1,
        revId: "rev-new-2",
        contributorUserIds: [ADULT],
      }), "W51 created");

      assertEqual(fake.has(`households/${HID}/weeks/2026-W49`), false, "past week not copied");
      assertEqual(fake.childPaths(`households/${HID}/weeks`).length, 2, "only W50 and W51");
      assertEqual(fake.read(`households/${HID}`)?.householdWeekStartedAt, STAMP, "stamp");
      const last = fake.writes[fake.writes.length - 1];
      assertEqual(`${last.op} ${last.path}`, `update households/${HID}`, "stamp is the last write");
      assertEqual(json(Object.keys(last.data ?? {})), json(["householdWeekStartedAt"]), "stamp writes only itself");
      for (const key of ["2026-W49", "2026-W50", "2026-W51"]) {
        assertEqual(fake.has(`group_weekly_menu_plans/${CID}_${key}`), true, `group ${key} left in place`);
      }
      assertEqual(fake.writes.some((w) => w.path.startsWith("group_weekly_menu_plans/")), false, "group weeks unwritten");
    },
  },
  {
    name: "start: a stored week without revId gets one and no baseRevId",
    fn: async () => {
      const fake = store();
      seedBase(fake);
      seedGroupWeeks(fake);
      seedStoredW50(fake, { revId: undefined, baseRevId: "stale" });
      await start(fake);
      const w50 = fake.read(`households/${HID}/weeks/2026-W50`)!;
      assertEqual(w50.revId, "rev-new-1", "revId");
      assertEqual("baseRevId" in w50, false, "baseRevId removed");
    },
  },
  {
    name: "a second call changes nothing",
    fn: async () => {
      const fake = store();
      seedBase(fake);
      seedGroupWeeks(fake);
      seedStoredW50(fake);
      await start(fake);
      const before = fake.writes.length;
      const w50 = json(fake.read(`households/${HID}/weeks/2026-W50`));
      const res = await start(fake, PARTNER);
      assertEqual(json(res), json({ started: true, moved: 0, alreadyStarted: true }), "response");
      assertEqual(fake.writes.length, before, "no new writes");
      assertEqual(json(fake.read(`households/${HID}/weeks/2026-W50`)), w50, "W50 unchanged");
    },
  },
  {
    name: "a chat with no coming weeks still stamps, moving nothing",
    fn: async () => {
      const fake = store();
      seedBase(fake);
      const res = await start(fake);
      assertEqual(json(res), json({ started: true, moved: 0, alreadyStarted: false }), "response");
      assertEqual(fake.read(`households/${HID}`)?.householdWeekStartedAt, STAMP, "stamp");
      assertEqual(fake.writes.length, 1, "only the stamp");
    },
  },
];

runTests("startHouseholdWeek (hushållet del 1c)", cases).catch((err) => {
  console.error(err);
  process.exit(1);
});
