/**
 * Hushållet del 5c — "Mitt hem": `setHomeHouseholdWithDeps`, the home choice
 * in `pickActiveHousehold`, and del 5a's handover reading the choice.
 *
 * - The home household wins while the person is a member of it; an id they
 *   are not in, or a field that is not a usable id, is no choice.
 * - Switching away from a household whose shared week applied to them, to one
 *   without, copies its weeks to their own; to one with its own week, not.
 * - A household that does not exist and one they are not in get the same
 *   error; an account being erased or without a profile is refused; nothing is
 *   written then.
 * - The same choice again reads one document and writes nothing; back and
 *   forth writes no week twice.
 * - The handover copies on leaving only the household that was their choice.
 *
 * Run with: npx ts-node src/__tests__/set-home-household.test.ts
 */

import { Firestore, Timestamp } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";
import { HttpsError } from "firebase-functions/v2/https";
import { runTests, assertEqual, UnitCase } from "./_unit-runner";
import { FakeFirestore } from "./_fake-firestore";
import {
  homeHouseholdIdOf,
  pickActiveHousehold,
} from "../family/active-household";
import { handOverHouseholdWeek } from "../family/household-week-handover";
import { NOT_YOUR_HOUSEHOLD, setHomeHouseholdWithDeps } from "../family/set-home-household";
import { RATE_LIMIT_CONFIGS } from "../middleware/rate_limiter";

if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-set-home-household" });
}

type Doc = Record<string, unknown>;

const ME = "me-1";
const PARENT = "parent-a";
const OTHER = "other-b";
const THIRD = "third-c";
// Linked to a group I joined, with a started week: the automatic pick.
const SHARED = "hh-shared";
// One I made myself, not linked: no shared week.
const PLAIN = "hh-plain";
// Linked to another group I joined, with its own started week, younger.
const SECOND = "hh-second";
// Wednesday 16 Dec 2026, ISO week 2026-W51 in Stockholm.
const NOW = new Date("2026-12-16T12:00:00Z");
const ADDED = Timestamp.fromDate(new Date("2026-11-01T10:00:00Z"));
const STARTED = Timestamp.fromDate(new Date("2026-11-02T10:00:00Z"));
const SETTINGS = `users/${ME}/settings/preferences`;

function household(createdBy: string, members: string[], over: Doc = {}): Doc {
  return {
    createdBy,
    sourceGroupId: `group-${createdBy}`,
    sourceGroupOwnerId: createdBy,
    createdAt: Timestamp.fromDate(new Date("2026-10-01T10:00:00Z")),
    members: members.map((userId) => ({ userId, permission: "view", addedAt: ADDED })),
    memberUserIds: members,
    householdWeekStartedAt: STARTED,
    ...over,
  };
}

function week(dishIds: string[]): Doc {
  return {
    weekStartDate: Timestamp.fromDate(new Date("2026-12-14T00:00:00Z")),
    entries: dishIds.map((id) => ({
      id, day: "mon", slot: "middag", recipeId: `r-${id}`, recipeTitle: `Rätt ${id}`,
    })),
  };
}

function store(): FakeFirestore {
  const fs = new FakeFirestore();
  fs.seed(`households/${SHARED}`, household(PARENT, [PARENT, ME]));
  fs.seed(`households/${PLAIN}`, household(ME, [ME], {
    sourceGroupId: null, sourceGroupOwnerId: null, householdWeekStartedAt: null,
  }));
  fs.seed(`households/${SHARED}/weeks/2026-W51`, week(["d1", "d2"]));
  fs.seed(`households/${SHARED}/weeks/2026-W52`, week(["d3"]));
  fs.seed(`users/${ME}`, { displayName: "me" });
  return fs;
}

function withSecond(fs: FakeFirestore): void {
  fs.seed(`households/${SECOND}`, household(OTHER, [OTHER, ME], {
    createdAt: Timestamp.fromDate(new Date("2026-10-05T10:00:00Z")),
  }));
}

let rev = 0;
const set = (fs: FakeFirestore, id: string | null) =>
  setHomeHouseholdWithDeps(fs.db, ME, id, NOW, () => `rev-${++rev}`);

function ownWeek(fs: FakeFirestore, key: string): Doc | undefined {
  return fs.read(`weekly_menu_plans/${ME}_${key}`);
}

async function rejects(p: Promise<unknown>): Promise<HttpsError> {
  try {
    await p;
  } catch (e) {
    if (e instanceof HttpsError) return e;
    throw e;
  }
  throw new Error("expected a refusal");
}

const choice = (id: string, data: Doc) => ({ id, data });

const cases: UnitCase[] = [
  {
    name: "pickActiveHousehold: home wins while a member, else the ranking",
    fn: () => {
      const all = [
        choice(SHARED, household(PARENT, [PARENT, ME])),
        choice(PLAIN, household(ME, [ME], { sourceGroupId: null })),
      ];
      assertEqual(pickActiveHousehold(all, ME)?.id, SHARED, "no home: ranking");
      assertEqual(pickActiveHousehold(all, ME, PLAIN)?.id, PLAIN, "home set");
      assertEqual(pickActiveHousehold(all, ME, SHARED)?.id, SHARED, "home is the ranked one");
      assertEqual(pickActiveHousehold(all, ME, "gone")?.id, SHARED, "home not in the list");
      const left = [all[0], choice(PLAIN, household(ME, [OTHER], { sourceGroupId: null }))];
      assertEqual(pickActiveHousehold(left, ME, PLAIN)?.id, SHARED, "home I left is no choice");
    },
  },
  {
    name: "homeHouseholdIdOf reads only a usable id",
    fn: () => {
      assertEqual(homeHouseholdIdOf(undefined), null, "no settings");
      assertEqual(homeHouseholdIdOf({ homeHouseholdId: 7 }), null, "a number");
      assertEqual(homeHouseholdIdOf({ homeHouseholdId: "" }), null, "empty");
      assertEqual(homeHouseholdIdOf({ homeHouseholdId: "a/b" }), null, "a path");
      assertEqual(homeHouseholdIdOf({ homeHouseholdId: PLAIN }), PLAIN, "an id");
    },
  },
  {
    name: "switching from a shared week to a household without one copies its weeks",
    fn: async () => {
      const fs = store();
      const r = await set(fs, PLAIN);
      assertEqual(r.changed, true, "changed");
      assertEqual(r.weeksCopied, 2, "two weeks copied");
      assertEqual(fs.read(SETTINGS)?.homeHouseholdId, PLAIN, "choice stored");
      const ids = (ownWeek(fs, "2026-W51")!.entries as Doc[]).map((e) => e.id).join(",");
      assertEqual(ids, "d1,d2", "dishes copied");
      assertEqual(ownWeek(fs, "2026-W51")!.userId, ME, "own week is mine");
    },
  },
  {
    name: "switching to a household with its own shared week copies nothing",
    fn: async () => {
      const fs = store();
      withSecond(fs);
      const r = await set(fs, SECOND);
      assertEqual(r.changed, true, "changed");
      assertEqual(r.weeksCopied, 0, "no copy");
      assertEqual(ownWeek(fs, "2026-W51"), undefined, "no own week");
      assertEqual(fs.read(SETTINGS)?.homeHouseholdId, SECOND, "choice stored");
    },
  },
  {
    name: "choosing the household that already applies copies nothing",
    fn: async () => {
      const fs = store();
      const r = await set(fs, SHARED);
      assertEqual(r.weeksCopied, 0, "no copy");
      assertEqual(fs.read(SETTINGS)?.homeHouseholdId, SHARED, "choice stored");
    },
  },
  {
    name: "a missing household and one I am not in get the same error, and nothing is written",
    fn: async () => {
      const fs = store();
      fs.seed("households/hh-strangers", household(OTHER, [OTHER, PARENT]));
      const missing = await rejects(set(fs, "hh-nowhere"));
      const strangers = await rejects(set(fs, "hh-strangers"));
      assertEqual(missing.code, "failed-precondition", "missing: code");
      assertEqual(strangers.code, missing.code, "same code");
      assertEqual(strangers.message, missing.message, "same message");
      assertEqual(missing.message, NOT_YOUR_HOUSEHOLD, "message names no id");
      assertEqual(fs.read(SETTINGS), undefined, "no settings written");
      assertEqual(fs.writes.length, 0, "no writes");
    },
  },
  {
    name: "a household left between the query and the transaction is judged on the fresh read",
    fn: async () => {
      // The query sees me in PLAIN and SHARED; before the transaction runs,
      // I am taken out of the target, then out of the old pick.
      const leaveBeforeTx = (fs: FakeFirestore, path: string, keep: string[]) =>
        new Proxy(fs.db as object, {
          get: (target, prop) => {
            if (prop === "runTransaction") {
              return (fn: unknown) => {
                const doc = fs.read(path)!;
                fs.seed(path, {
                  ...doc,
                  memberUserIds: keep,
                  members: keep.map((userId) => ({ userId, permission: "view", addedAt: ADDED })),
                });
                return (target as { runTransaction: (f: unknown) => unknown }).runTransaction(fn);
              };
            }
            return (target as Record<string | symbol, unknown>)[prop];
          },
        }) as unknown as Firestore;

      const fromTarget = store();
      const e = await rejects(setHomeHouseholdWithDeps(
        leaveBeforeTx(fromTarget, `households/${PLAIN}`, [OTHER]), ME, PLAIN, NOW, () => "rev"));
      assertEqual(e.message, NOT_YOUR_HOUSEHOLD, "target left: refused");
      assertEqual(fromTarget.writes.length, 0, "target left: no writes");

      const fromOld = store();
      const r = await setHomeHouseholdWithDeps(
        leaveBeforeTx(fromOld, `households/${SHARED}`, [PARENT]), ME, PLAIN, NOW, () => "rev");
      assertEqual(r.changed, true, "choice stored");
      assertEqual(r.weeksCopied, 0, "old pick left: its week no longer applied, no copy here");
    },
  },
  {
    name: "an account being erased, or without a profile, is refused with no write",
    fn: async () => {
      const erasing = store();
      erasing.seed(`erasures_in_progress/${ME}`, { startedAtMs: NOW.getTime() - 1000 });
      const e1 = await rejects(set(erasing, PLAIN));
      assertEqual(e1.code, "failed-precondition", "erasing refused");
      assertEqual(erasing.writes.length, 0, "erasing: no writes");

      const gone = store();
      gone.docs.delete(`users/${ME}`);
      const e2 = await rejects(set(gone, PLAIN));
      assertEqual(e2.code, "failed-precondition", "no profile refused");
      assertEqual(gone.read(SETTINGS), undefined, "settings not recreated");
      assertEqual(gone.writes.length, 0, "no profile: no writes");
    },
  },
  {
    name: "the same choice again writes nothing, null to null included",
    fn: async () => {
      const fs = store();
      const none = await set(fs, null);
      assertEqual(none.changed, false, "null to null");
      await set(fs, PLAIN);
      const before = fs.writes.length;
      const again = await set(fs, PLAIN);
      assertEqual(again.changed, false, "same id");
      assertEqual(fs.writes.length, before, "no new writes");
    },
  },
  {
    name: "null takes the choice away and the automatic pick applies again",
    fn: async () => {
      const fs = store();
      await set(fs, PLAIN);
      const r = await set(fs, null);
      assertEqual(r.changed, true, "changed");
      assertEqual(r.weeksCopied, 0, "back to the shared week: no copy");
      assertEqual("homeHouseholdId" in (fs.read(SETTINGS) ?? {}), false, "field removed");
    },
  },
  {
    name: "back and forth writes no week twice",
    fn: async () => {
      const fs = store();
      await set(fs, PLAIN);
      await set(fs, SHARED);
      const weekWrites = () =>
        fs.writes.filter((w) => w.path.startsWith("weekly_menu_plans/")).length;
      const first = weekWrites();
      const r = await set(fs, PLAIN);
      assertEqual(r.weeksCopied, 0, "own weeks written since are kept");
      assertEqual(weekWrites(), first, "no week written again");
    },
  },
  {
    name: "an own week written after joining but before choosing is kept",
    fn: async () => {
      const fs = store();
      const mine = {
        userId: ME, entries: [], updatedAt: Timestamp.fromDate(new Date("2026-12-01T10:00:00Z")),
      };
      fs.seed(`weekly_menu_plans/${ME}_2026-W51`, mine);
      const r = await set(fs, PLAIN);
      assertEqual(r.weeksCopied, 1, "only the free week copied");
      assertEqual(JSON.stringify(ownWeek(fs, "2026-W51")), JSON.stringify(mine), "kept");
    },
  },
  {
    name: "handover: leaving a household that was not my choice copies nothing",
    fn: async () => {
      const fs = store();
      fs.seed(SETTINGS, { homeHouseholdId: PLAIN });
      const before = household(PARENT, [PARENT, THIRD, ME]);
      const after = household(PARENT, [PARENT, THIRD]);
      fs.seed(`households/${SHARED}`, after);
      const r = await handOverHouseholdWeek(fs.db, SHARED, before, after, NOW, () => "rev");
      assertEqual(r.candidates, 1, "one candidate");
      assertEqual(r.handedOver, 0, "not handed over");
      assertEqual(ownWeek(fs, "2026-W51"), undefined, "no own week");
    },
  },
  {
    name: "handover: leaving the household I chose copies its weeks, by the choice not the ranking",
    fn: async () => {
      const run = async (home: string | null) => {
        const fs = store();
        // SHARED is older and wins the ranking, but has no started week;
        // SECOND has one and is my choice.
        fs.seed(`households/${SHARED}`, household(PARENT, [PARENT, ME], {
          householdWeekStartedAt: null,
        }));
        const younger = { createdAt: Timestamp.fromDate(new Date("2026-10-05T10:00:00Z")) };
        const before = household(OTHER, [OTHER, THIRD, ME], younger);
        const after = household(OTHER, [OTHER, THIRD], younger);
        fs.seed(`households/${SECOND}`, after);
        fs.seed(`households/${SECOND}/weeks/2026-W51`, week(["s1"]));
        if (home !== null) fs.seed(SETTINGS, { homeHouseholdId: home });
        const r = await handOverHouseholdWeek(fs.db, SECOND, before, after, NOW, () => "rev");
        return { r, fs };
      };
      const chosen = await run(SECOND);
      assertEqual(chosen.r.candidates, 1, "one candidate");
      assertEqual(chosen.r.handedOver, 1, "handed over");
      assertEqual(
        ((ownWeek(chosen.fs, "2026-W51")!.entries as Doc[])[0]).id, "s1", "SECOND's dish copied");
      const ranked = await run(null);
      assertEqual(ranked.r.handedOver, 0, "without the choice SECOND never applied");
    },
  },
  {
    name: "handover: with nobody losing the week nothing is read",
    fn: async () => {
      const throwing = new Proxy({}, {
        get: () => {
          throw new Error("read attempted");
        },
      }) as unknown as Firestore;
      const h = household(PARENT, [PARENT, ME]);
      const r = await handOverHouseholdWeek(throwing, SHARED, h, h, NOW, () => "rev");
      assertEqual(r.candidates, 0, "no candidates, no reads");
    },
  },
  {
    name: "the rate bucket carries the callable's name and a daily cap",
    fn: () => {
      const b = RATE_LIMIT_CONFIGS.setHomeHousehold;
      assertEqual(b?.dailyLimit, 20, "daily cap");
      assertEqual(b?.maxTokens, 5, "burst");
    },
  },
];

void runTests("set-home-household (del 5c)", cases);
