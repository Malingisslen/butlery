/**
 * BUT-2729 — what accounts keep for themselves when people are gone: the last
 * step of `onHouseholdWritten` when a member leaves
 * (`family/own-weeks-people-scrub.ts`) and `onDinerProfileDeleted`.
 *
 * - A deleted diner profile leaves the household's weeks, every member's own
 *   weeks and all their usual weeks; it stays as cook.
 * - A profile whose id is an account's, or a member's by the time a pass
 *   starts, changes nothing.
 * - A leave goes both ways, except between people who still share a household.
 * - A failed week does not stop the others, a repeat lowers nothing twice, and
 *   a week or an account deleted meanwhile is not created again.
 * - No log row and no error holds an id.
 * - BUT-2740: an allergy nobody has any more is no dish's reason, after a
 *   deletion or a withdrawn consent (`onDinerProfileUpdated`).
 * - BUT-2748: nor after an adult leaves, erases their account or stops sharing
 *   (`onHouseholdAllergenShareWritten`).
 * - BUT-2739: who is gone also leaves who ate what somebody has cooked.
 *
 * Run with: npm run test:own-weeks-people-scrub
 */

import * as logger from "firebase-functions/logger";
import { Timestamp } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";
import { runTests, assertEqual, UnitCase } from "./_unit-runner";
import { FakeFirestore, FakeFirestoreOptions } from "./_fake-firestore";
import { handleDinerProfileDeleted } from "../family/on-diner-profile-deleted";
import { handleDinerProfileUpdated, onDinerProfileUpdated } from "../family/on-diner-profile-updated";
import { handleHouseholdWritten as handleWritten } from "../family/on-household-written";
import { handleHouseholdAllergenShareWritten } from "../family/on-household-allergen-share-written";
import { mayWriteOver } from "../family/household-week-handover";
import { scrubPeopleFromOwnWeeks } from "../family/own-weeks-people-scrub";
import { WEEK_PAGE_SIZE } from "../family/week-people-scrub";
import { RENEWAL_WAIT_MS } from "../family/week-reason-scrub";
import { CASCADE_MAX_EVENT_AGE_MS, CASCADE_TIMEOUT_MS } from "../shared/with-timeout";

if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-own-weeks-people-scrub" });
}

/** The real handler without the seconds it gives a consent being renewed. */
const handleHouseholdWritten = (...[db, id, before, after, now, run]: Parameters<typeof handleWritten>) =>
  handleWritten(db, id, before, after, now, { wait: async () => undefined, ...run });

type Doc = Record<string, unknown>;

const HID = "household-id-1";
const OTHER_HID = "household-id-2";
const ANNA = "uid-anna";
const BO = "uid-bo";
const CILLA = "uid-cilla";
const CHILD = "diner-child";
const STAMP = Timestamp.fromMillis(1_790_000_000_000);
const NOW = new Date("2026-12-27T12:00:00Z");

const json = (v: unknown): string => JSON.stringify(v);

const household = (members: string[], extra: Doc = {}): Doc => ({
  name: "Hemma",
  memberUserIds: members,
  members: members.map((userId) => ({ userId })),
  createdBy: members[0],
  updatedAt: STAMP,
  ...extra,
});

/** A week naming everyone in [ids] in every people field. */
const week = (userId: string, ids: string[], extra: Doc = {}): Doc => ({
  userId,
  entries: [{ id: "e1", day: "mon", slot: "middag", recipeId: "r1", recipeTitle: "Soppa", cookId: CHILD }],
  presenceBySlot: { mon: { middag: ids } },
  awayBySlot: { tue: { middag: ids } },
  usualEaters: { wed: { middag: ids } },
  lunchboxes: { mon: { source: "leftovers", fromDay: "sun", portions: ids.length, takerIds: ids } },
  eaterCounts: { mon: { middag: ids.length + 2 }, fri: { middag: 5 } },
  updatedAt: STAMP,
  revId: "old",
  ...extra,
});

const usual = (away: string[], epoch: number): Doc => ({
  weeks: [{ id: "w1", name: "Barnvecka", away: [] }, { id: "w2", name: "Egen", away }],
  people: away,
  epoch,
});

const prefs = (away: string[], epoch: number): Doc => ({
  theme: "dark",
  allergenPreferences: { trackedAllergens: ["gluten"], consentVersion: "v1", consentGrantedAt: STAMP },
  usualWeeks: usual(away, epoch),
  usualWeeksEpoch: epoch,
});

const own = (uid: string, key = "2026-W52") => `weekly_menu_plans/${uid}_${key}`;
const prefsOf = (uid: string) => `users/${uid}/settings/preferences`;
const shared = (key = "2026-W52") => `households/${HID}/weeks/${key}`;

/** Two adults and a child, who has just been deleted. */
function family(options: FakeFirestoreOptions = {}, everyone = [ANNA, BO, CHILD]): FakeFirestore {
  const fs = new FakeFirestore(options);
  fs.seed(`households/${HID}`, household([ANNA, BO], {
    usualWeeks: usual([BO, CHILD], 3), usualWeeksEpoch: 3,
  }));
  fs.seed(shared(), week(HID, everyone));
  for (const uid of [ANNA, BO]) {
    fs.seed(`users/${uid}`, { displayName: uid });
    fs.seed(prefsOf(uid), prefs([CHILD], 2));
    fs.seed(own(uid), week(uid, everyone));
    fs.seed(own(uid, "2025-W10"), week(uid, everyone));
  }
  return fs;
}

const snapshot = (fs: FakeFirestore): string =>
  json([...fs.docs.entries()].sort(([a], [b]) => (a < b ? -1 : 1)));

const deleteChild = (fs: FakeFirestore, id = CHILD) =>
  handleDinerProfileDeleted(fs.db, id, { householdId: HID, name: "Kim" });

const names = (doc: Doc | undefined, id: string): boolean => {
  // The cook stays (H-86) and is checked by itself.
  const { entries: _entries, ...rest } = doc ?? {};
  return json(rest).includes(`"${id}"`);
};

async function failureOf(run: Promise<unknown>): Promise<string> {
  try {
    await run;
  } catch (err) {
    return `${(err as Error).name}: ${(err as Error).message}\n${(err as Error).stack}`;
  }
  return "";
}

/** Everything written to stdout and stderr while [run] runs. */
async function logged(run: () => Promise<unknown>): Promise<string> {
  let out = "";
  const streams = [process.stdout, process.stderr];
  const real = streams.map((s) => s.write);
  streams.forEach((s) => {
    s.write = ((chunk: unknown) => {
      out += String(chunk);
      return true;
    }) as typeof s.write;
  });
  try {
    await run();
  } finally {
    streams.forEach((s, i) => { s.write = real[i]; });
  }
  return out;
}

function checkScrubbed(before: Doc, after: Doc | undefined, id: string, label: string): void {
  if (after === undefined) throw new Error(`${label} is gone`);
  assertEqual(names(after, id), false, `${label} names nobody who is gone`);
  assertEqual((after.updatedAt as Timestamp).isEqual(STAMP), true, `${label} updatedAt`);
  assertEqual(after.baseRevId, "old", `${label} baseRevId`);
  assertEqual(json(after.entries), json(before.entries), `${label} dishes and cook`);
}

/** A diner profile as the app writes it (`DinerProfile.toFirestore`). */
const profileWith = (allergens: string[], diets: string[] = []): Doc => ({
  householdId: HID,
  name: "Kim",
  ageBand: "child",
  allergenPreferences: {
    trackedAllergens: allergens, trackedDietary: diets,
    showOnDetail: true, showCoverage: true, includeUnknownInMenu: null,
  },
  guardianConsent: {
    byUid: ANNA, at: STAMP, consentVersion: "v2", includesAllergenConsent: true,
  },
  createdBy: ANNA, createdAt: STAMP, updatedAt: STAMP, schemaVersion: 1,
});

/** The same profile after "Ta tillbaka samtycket": the whole document, set. */
const withdrawn = (profile: Doc): Doc => {
  const { allergenPreferences: _gone, ...rest } = profile;
  return {
    ...rest,
    guardianConsent: { ...(rest.guardianConsent as Doc), includesAllergenConsent: false },
  };
};

const row = (kind: string, reasonKey: string | null, extra: Doc = {}): Doc => ({
  entryId: "e1", ingredientIndex: 0, lineHash: "0123456789abcdef",
  chosen: "margarin", kind, reasonKey, auto: true, personId: null, ...extra,
});
const ROWS = [
  row("choice", "mjölk"),
  row("swap", "mjölk", { ingredientIndex: 1 }),
  row("portionSwap", "mjölk", { ingredientIndex: 2 }),
  row("choice", "ägg", { ingredientIndex: 3 }),
];
const WITHOUT_REASON = [
  row("choice", null), row("swap", null, { ingredientIndex: 1 }), ROWS[3],
];

/** [family] where every week holds [ROWS] and Bo shares that he avoids eggs. */
function familyWithChoices(options: FakeFirestoreOptions = {}, extra: Doc = {}): FakeFirestore {
  const fs = family(options);
  for (const path of [shared(), own(ANNA), own(BO)]) {
    Object.assign(fs.docs.get(path) as Doc, { variants: ROWS, ...extra });
  }
  fs.seed(`household_allergen_shares/${HID}_${BO}`, {
    householdId: HID, userId: BO, trackedAllergens: ["ägg"], trackedDietary: [], consentVersion: "v3",
  });
  return fs;
}

const variantsAt = (fs: FakeFirestore, path: string): string => json(fs.read(path)?.variants);
const milk = profileWith(["mjölk"]);
const deleteKim = (fs: FakeFirestore) => handleDinerProfileDeleted(fs.db, CHILD, milk);
/** Kim's stored profile loses its allergies, and the trigger is delivered. */
const withdrawKim = (fs: FakeFirestore) => {
  fs.seed(`diner_profiles/${CHILD}`, withdrawn(milk));
  return handleDinerProfileUpdated(fs.db, milk, withdrawn(milk));
};
const bothWays: [string, (fs: FakeFirestore) => Promise<void>][] =
  [["deleted", deleteKim], ["consent withdrawn", withdrawKim]];

/** More than the scrub reads at a time. */
const COOKED = 60;
const cooked = (uid: string, i: number) => `recipe_cook_events/${uid}/events/e${String(i).padStart(3, "0")}`;
const COOK_EVENT: Doc = { recipeId: "r1", cookedAt: STAMP, attendeeMemberIds: [ANNA, BO, CHILD], rating: 4, note: "Mer salt" };
const ALONE: Doc = { recipeId: "r2", cookedAt: STAMP, attendeeMemberIds: [ANNA] };

/** [family] who have cooked and ticked who ate. */
function withCookedDishes(options: FakeFirestoreOptions = {}): FakeFirestore {
  const fs = family(options);
  for (const uid of [ANNA, BO]) {
    for (let i = 0; i < COOKED; i++) fs.seed(cooked(uid, i), { ...COOK_EVENT });
    fs.seed(cooked(uid, 900), { ...ALONE });
  }
  return fs;
}

const cases: UnitCase[] = [
  {
    name: "an allergy nobody has is no reason in any week: own food stays, a portion's swap goes",
    fn: async () => {
      for (const [label, run] of bothWays) {
        const fs = familyWithChoices();
        await run(fs);
        for (const uid of [ANNA, BO]) {
          const stored = fs.read(own(uid)) as Doc;
          assertEqual(json(stored.variants), json(WITHOUT_REASON), `${label}: ${uid}'s week`);
          assertEqual(stored.baseRevId, "old", `${label}: one new revision, people and reasons together`);
          assertEqual((stored.updatedAt as Timestamp).isEqual(STAMP), true, `${label}: updatedAt`);
        }
        // The household's week refuses a choice without a reason (H-84).
        assertEqual(variantsAt(fs, shared()), json(WITHOUT_REASON.slice(1)), `${label}: the household's week`);
        assertEqual(names(fs.read(own(ANNA)), CHILD), label !== "deleted", `${label}: who eats`);
        const writes = fs.writes.length;
        await run(fs);
        assertEqual(
          fs.writes.slice(writes).filter((w) => w.path.includes("20")).length, 0,
          `${label}: a second delivery writes no week`);
      }
    },
  },
  {
    name: "a need somebody still has stays the reason: a sibling's, a member's, one's own or another household's",
    fn: async () => {
      const kept: [string, (fs: FakeFirestore) => void, string[]][] = [
        ["a sibling", (fs) => fs.seed("diner_profiles/lo", milk), [shared(), own(ANNA), own(BO)]],
        ["Bo's share", (fs) => fs.seed(`household_allergen_shares/${HID}_${BO}`, {
          householdId: HID, userId: BO, trackedAllergens: ["ägg", "mjölk"], trackedDietary: [],
        }), [shared(), own(ANNA), own(BO)]],
        ["Anna's own list, not shared", (fs) => fs.seed(prefsOf(ANNA), {
          allergenPreferences: { trackedAllergens: ["mjölk"], trackedDietary: [] },
        }), [own(ANNA)]],
        ["Anna's other household", (fs) => {
          fs.seed(`households/${OTHER_HID}`, household([ANNA]));
          fs.seed("diner_profiles/mio", { ...milk, householdId: OTHER_HID });
        }, [own(ANNA)]],
      ];
      for (const [way, run] of bothWays) {
        for (const [label, seed, stays] of kept) {
          const fs = familyWithChoices();
          seed(fs);
          await run(fs);
          for (const path of [shared(), own(ANNA), own(BO)]) {
            assertEqual(variantsAt(fs, path) === json(ROWS), stays.includes(path), `${way}, ${label}: ${path}`);
          }
        }
      }
    },
  },
  {
    name: "a portion's swap a party's guests need stays in one's own week; the choice keeps its food, not its reason",
    fn: async () => {
      for (const [label, run] of bothWays) {
        // A week far ahead, so the party is never over when this runs.
        const path = own(ANNA, "2090-W10");
        const fs = familyWithChoices();
        fs.seed(path, week(ANNA, [ANNA], { variants: ROWS, partyNeeds: "mon:mjölk;" }));
        await run(fs);
        assertEqual(variantsAt(fs, path),
          json([WITHOUT_REASON[0], WITHOUT_REASON[1], ROWS[2], ROWS[3]]), label);
        assertEqual(variantsAt(fs, own(ANNA)), json(WITHOUT_REASON), `${label}: the week without a party`);
      }
    },
  },
  {
    name: "when it cannot be read who has a need no reason goes, the people still do, and the next run finishes",
    fn: async () => {
      for (const unread of ["household_allergen_shares", "diner_profiles"]) {
        const fs = familyWithChoices();
        let broken = true;
        const real = fs.collection.bind(fs);
        fs.collection = ((name: string) => {
          const col = real(name);
          return !broken || name !== unread ? col : {
            ...col,
            where: () => ({ get: async () => { throw Object.assign(new Error(`refused at ${name}/x`), { code: 14 }); } }),
          };
        }) as typeof fs.collection;
        const failure = await failureOf(deleteKim(fs));
        assertEqual(failure.includes("did not finish (code 14)"), true, failure);
        for (const word of [unread, "mjölk", HID, ANNA]) {
          assertEqual(failure.includes(`${word}/`) || failure.includes(ANNA), false, failure);
        }
        for (const path of [shared(), own(ANNA), own(BO)]) {
          assertEqual(variantsAt(fs, path), json(ROWS), `${unread}: ${path} reasons`);
          assertEqual(names(fs.read(path), CHILD), false, `${unread}: ${path} people`);
        }
        broken = false;
        await deleteKim(fs);
        assertEqual(variantsAt(fs, own(ANNA)), json(WITHOUT_REASON), `${unread}: the next run`);
        assertEqual(variantsAt(fs, shared()), json(WITHOUT_REASON.slice(1)), `${unread}: the household's week`);
      }
    },
  },
  {
    name: "a profile that loses nothing, or gets it back before the run, changes nothing",
    fn: async () => {
      const fs = familyWithChoices();
      const before = snapshot(fs);
      fs.collection = (() => { throw new Error("nothing is to be read"); }) as typeof fs.collection;
      await handleDinerProfileUpdated(fs.db, milk, { ...milk, name: "Kimmy" });
      await handleDinerProfileUpdated(fs.db, milk, profileWith(["mjölk", "ägg"], ["vegansk"]));
      await handleDinerProfileUpdated(fs.db, withdrawn(milk), milk);
      await handleDinerProfileUpdated(fs.db, undefined, undefined);
      assertEqual(snapshot(fs), before, "untouched");

      const back = familyWithChoices();
      back.seed(`diner_profiles/${CHILD}`, milk);
      await handleDinerProfileUpdated(back.db, milk, withdrawn(milk));
      assertEqual(back.writes.length, 0, "the need is back");
    },
  },
  {
    name: "a dish added between the page and the transaction stays, and only the reason leaves",
    fn: async () => {
      let edited = false;
      const fs = familyWithChoices({
        retryTransactions: 2,
        onTransactionAttempt: (_n, store) => {
          const doc = store.docs.get(own(ANNA)) as Doc;
          if (!edited) (doc.entries as Doc[]).push({ id: "e2", day: "tue", slot: "middag", recipeId: "r2", recipeTitle: "Paj" });
          edited = true;
        },
      });
      await withdrawKim(fs);
      assertEqual((fs.read(own(ANNA))?.entries as Doc[]).length, 2, "the new dish");
      assertEqual(variantsAt(fs, own(ANNA)), json(WITHOUT_REASON), "rows");
    },
  },
  {
    name: "a week left without rows has no `variants` field",
    fn: async () => {
      const fs = familyWithChoices({}, { variants: [ROWS[2]] });
      await withdrawKim(fs);
      for (const path of [shared(), own(ANNA)]) {
        assertEqual("variants" in (fs.read(path) as Doc), false, path);
      }
    },
  },
  {
    name: "no log row of a removed reason holds the key or an id",
    fn: async () => {
      for (const [label, run] of bothWays) {
        const out = await logged(() => run(familyWithChoices()));
        assertEqual(out.length > 0, true, `${label} logs`);
        for (const word of ["mjölk", HID, ANNA, BO, CHILD, "weekly_menu_plans"]) {
          assertEqual(out.includes(word), false, `${label}: ${out}`);
        }
      }
    },
  },
  {
    name: "onDinerProfileUpdated listens to the profiles and is retried",
    fn: () => {
      const { eventTrigger } = (onDinerProfileUpdated as unknown as {
        __endpoint: { eventTrigger: { retry: boolean; eventType: string; eventFilterPathPatterns: { document: string } } };
      }).__endpoint;
      assertEqual(eventTrigger.eventFilterPathPatterns.document, "diner_profiles/{profileId}", "path");
      assertEqual(eventTrigger.eventType.endsWith(".updated"), true, eventTrigger.eventType);
      assertEqual(eventTrigger.retry, true, "retry");
    },
  },
  {
    name: "a deleted diner profile leaves every week and usual week, and stays as cook",
    fn: async () => {
      const fs = family();
      const before = week("x", [ANNA, BO, CHILD]);
      await deleteChild(fs);

      for (const path of [shared(), ...[ANNA, BO].flatMap((u) => [own(u), own(u, "2025-W10")])]) {
        const stored = fs.read(path);
        checkScrubbed(before, stored, CHILD, path);
        assertEqual(json(stored?.presenceBySlot), json({ mon: { middag: [ANNA, BO] } }), `${path} presence`);
        assertEqual(json(stored?.eaterCounts), json({ mon: { middag: 4 }, fri: { middag: 5 } }), `${path} counts`);
        assertEqual(((stored?.lunchboxes as Doc).mon as Doc).portions, 2, `${path} boxes`);
      }

      const hh = fs.read(`households/${HID}`) as Doc;
      assertEqual(json(hh.usualWeeks), json(usual([BO], 4)), "the household's usual weeks");
      assertEqual(hh.usualWeeksEpoch, 4, "the household's epoch");
      assertEqual((hh.updatedAt as Timestamp).isEqual(STAMP), true, "the household's activity stamp");
      for (const uid of [ANNA, BO]) {
        const { usualWeeks, usualWeeksEpoch, ...rest } = fs.read(prefsOf(uid)) as Doc;
        const { usualWeeks: _w, usualWeeksEpoch: _e, ...restBefore } = prefs([CHILD], 2);
        assertEqual(json(usualWeeks), json(usual([], 3)), `${uid} usual weeks`);
        assertEqual(usualWeeksEpoch, 3, `${uid} epoch`);
        assertEqual(json(rest), json(restBefore), `${uid} allergens, consent and the rest`);
      }
      const written = fs.writes.filter((w) => w.path.endsWith("/preferences"));
      assertEqual(
        written.every((w) => w.op === "update" &&
          json(Object.keys(w.data as Doc).sort()) === json(["usualWeeks", "usualWeeksEpoch"])),
        true, "the usual weeks and the epoch in one update, nothing else");
    },
  },
  {
    name: "the usual weeks are written before the weeks",
    fn: async () => {
      const fs = family();
      await deleteChild(fs);
      const kinds = fs.writes.map((w) =>
        w.path === `households/${HID}` || w.path.startsWith("users/") ? "usual" : "week");
      assertEqual(kinds.lastIndexOf("usual") < kinds.indexOf("week"), true, kinds.join(","));
    },
  },
  {
    name: "the epoch is raised when no usual week names the child, and no settings document is created",
    fn: async () => {
      const fs = family();
      fs.seed(prefsOf(ANNA), { theme: "dark" });
      fs.docs.delete(prefsOf(BO));
      await deleteChild(fs);
      assertEqual(json(fs.read(prefsOf(ANNA))), json({ theme: "dark", usualWeeksEpoch: 1 }), "epoch only");
      assertEqual(fs.has(prefsOf(BO)), false, "no document created");
    },
  },
  {
    name: "a repeated delivery changes no week",
    fn: async () => {
      const fs = family();
      await deleteChild(fs);
      const weeks = () => json([...fs.docs.entries()].filter(([p]) => p.includes("20")));
      const once = weeks();
      await deleteChild(fs);
      assertEqual(weeks(), once, "weeks");
    },
  },
  {
    name: "the number is worked out from the week as the transaction reads it",
    fn: async () => {
      let edited = false;
      const fs = family({
        retryTransactions: 2,
        // Someone changes the count between the first try and the second.
        onTransactionAttempt: (_n, store) => {
          const doc = store.docs.get(shared()) as Doc;
          if (!edited) doc.eaterCounts = { mon: { middag: 9 } };
          edited = true;
        },
      });
      await deleteChild(fs);
      assertEqual(json(fs.read(shared())?.eaterCounts), json({ mon: { middag: 8 } }), "one less than the new count");
    },
  },
  {
    name: "a profile with an account's id changes nothing: a co-member's, or someone's from another household",
    fn: async () => {
      for (const id of [BO, CILLA]) {
        const fs = family({}, [ANNA, BO, CILLA]);
        fs.seed(`users/${CILLA}`, { displayName: "Cilla" });
        fs.seed(`households/${OTHER_HID}`, household([ANNA, CILLA]));
        const before = snapshot(fs);
        await deleteChild(fs, id);
        assertEqual(snapshot(fs), before, `${id} untouched`);
      }
    },
  },
  {
    name: "an id that becomes a member's between two passes is let go from then on",
    fn: async () => {
      const fs = family({
        retryTransactions: 2,
        onTransactionAttempt: (_n, store) => {
          // During the first pass, over the household's usual weeks.
          (store.docs.get(`households/${HID}`) as Doc).memberUserIds = [ANNA, BO, CHILD];
        },
      });
      await deleteChild(fs);
      assertEqual(fs.writes.length, 0, json(fs.writes));
    },
  },
  {
    name: "nothing is done when the profile exists again or the household is gone",
    fn: async () => {
      const back = family();
      back.seed(`diner_profiles/${CHILD}`, { householdId: HID });
      await deleteChild(back);
      assertEqual(back.writes.length, 0, "profile back");
      const gone = family();
      gone.docs.delete(`households/${HID}`);
      await deleteChild(gone);
      assertEqual(gone.writes.length, 0, "household gone");
      await handleDinerProfileDeleted(family().db, CHILD, undefined);
      await handleDinerProfileDeleted(family().db, CHILD, { householdId: "a/b" });
    },
  },
  {
    name: "a week that cannot be written stops no other, and the next run finishes without lowering twice",
    fn: async () => {
      let broken = true;
      // Anna's first week in reading order, so a run that stops at it leaves
      // her next one untouched.
      const first = own(ANNA, "2025-W10");
      const fs = family({ failUpdateAt: (p) => broken && (p === first || p === shared()) });
      const failure = await failureOf(deleteChild(fs));
      assertEqual(failure.startsWith("ScrubStepError"), true, failure);
      for (const path of [own(ANNA), own(BO), own(BO, "2025-W10")]) {
        assertEqual(names(fs.read(path), CHILD), false, `${path} scrubbed`);
      }
      assertEqual(names(fs.read(first), CHILD), true, "the broken week");
      broken = false;
      await deleteChild(fs);
      for (const path of [shared(), first, own(ANNA), own(BO), own(BO, "2025-W10")]) {
        assertEqual(names(fs.read(path), CHILD), false, `${path} scrubbed`);
        assertEqual(json((fs.read(path)?.eaterCounts as Doc).mon), json({ middag: 4 }), `${path} lowered once`);
      }
    },
  },
  {
    name: "no log row and no error holds an id",
    fn: async () => {
      const ids = [HID, ANNA, BO, CILLA, CHILD];
      const runs: [string, () => Promise<unknown>][] = [
        ["success", () => deleteChild(family())],
        ["account id", () => deleteChild(family(), BO)],
        ["failure", () => failureOf(deleteChild(family({ failUpdateAt: () => true })))],
      ];
      for (const [label, run] of runs) {
        const out = await logged(run);
        assertEqual(out.length > 0 || label === "failure", true, `${label} logs`);
        for (const id of ids) assertEqual(out.includes(id), false, `${label}: ${out}`);
      }
      const failure = await failureOf(deleteChild(family({ failUpdateAt: () => true })));
      assertEqual(failure.includes("code 13"), true, failure);
      for (const id of ids) assertEqual(failure.includes(id), false, failure);
      logger.debug("log capture restored");
    },
  },
  {
    name: "a week or an account deleted meanwhile is not created again",
    fn: async () => {
      const fs = family({
        retryTransactions: 2,
        onTransactionAttempt: (_n, store) => {
          store.docs.delete(own(ANNA));
          store.docs.delete(prefsOf(ANNA));
        },
      });
      await deleteChild(fs);
      assertEqual(fs.has(own(ANNA)) || fs.has(prefsOf(ANNA)), false, "still gone");
      assertEqual(names(fs.read(own(BO)), CHILD), false, "the others are done");
    },
  },
  {
    name: "when the time is out the run fails, and the next one takes over without rewriting finished weeks",
    fn: async () => {
      const fs = new FakeFirestore();
      const total = WEEK_PAGE_SIZE + 10;
      for (let i = 0; i < total; i++) {
        fs.seed(own(ANNA, `k${String(i).padStart(3, "0")}`), week(ANNA, [ANNA, CHILD]));
      }
      let ticks = 0;
      const failure = await failureOf(scrubPeopleFromOwnWeeks(
        fs.db, ANNA, new Set([CHILD]), { clock: () => ticks++, endsAtMs: 20 }));
      assertEqual(failure.includes("out of time"), true, failure);
      const done = fs.writes.length;
      assertEqual(done > 0 && done < total, true, `${done} written before the time was out`);
      await scrubPeopleFromOwnWeeks(fs.db, ANNA, new Set([CHILD]));
      assertEqual(fs.writes.length, total, "each week written once");
    },
  },
  {
    name: "a leave goes both ways, and the leaver loses the household's children too",
    fn: async () => {
      const fs = family();
      fs.seed(`diner_profiles/${CHILD}`, { householdId: HID });
      fs.seed(`households/${HID}`, household([ANNA]));
      const before = week("x", [ANNA, BO, CHILD]);
      await handleHouseholdWritten(fs.db, HID, household([ANNA, BO]), household([ANNA]), NOW);

      const annas = fs.read(own(ANNA));
      checkScrubbed(before, annas, BO, "Anna's week");
      assertEqual(json(annas?.presenceBySlot), json({ mon: { middag: [ANNA, CHILD] } }), "Anna keeps the child");
      assertEqual(json((annas?.eaterCounts as Doc).mon), json({ middag: 4 }), "Anna's count");
      const bos = fs.read(own(BO));
      checkScrubbed(before, bos, ANNA, "Bo's week");
      assertEqual(json(bos?.presenceBySlot), json({ mon: { middag: [BO] } }), "Bo is alone");
      assertEqual(json((bos?.eaterCounts as Doc).mon), json({ middag: 3 }), "Bo's count");
      assertEqual(json((fs.read(prefsOf(BO)) as Doc).usualWeeks), json(usual([], 3)), "Bo's usual weeks");
      assertEqual((fs.read(prefsOf(ANNA)) as Doc).usualWeeksEpoch, 3, "Anna's epoch");
      const since = STAMP.toMillis() + 60 * 60 * 1000;
      assertEqual(mayWriteOver(annas, since), mayWriteOver(before, since), "a handover decides as before");
    },
  },
  {
    name: "a deleted diner profile leaves who ate what every member has cooked, and only that",
    fn: async () => {
      const fs = withCookedDishes();
      await deleteChild(fs);
      for (const uid of [ANNA, BO]) {
        for (let i = 0; i < COOKED; i++) {
          assertEqual(json(fs.read(cooked(uid, i))), json({ ...COOK_EVENT, attendeeMemberIds: [ANNA, BO] }), `${uid} ${i}`);
        }
        assertEqual(json(fs.read(cooked(uid, 900))), json(ALONE), `${uid}: a dish that does not name the child`);
      }
      assertEqual(fs.writes.some((w) => w.path === cooked(ANNA, 900)), false, "and it is not written");
      const writes = fs.writes.filter((w) => w.path.includes("cook_events")).length;
      await deleteChild(fs);
      assertEqual(fs.writes.filter((w) => w.path.includes("cook_events")).length, writes, "a second delivery");
    },
  },
  {
    name: "a leave takes the leaver out of the others' cooked dishes, and everybody out of the leaver's",
    fn: async () => {
      const fs = withCookedDishes();
      fs.seed(`diner_profiles/${CHILD}`, { householdId: HID });
      fs.seed(`households/${HID}`, household([ANNA]));
      await handleHouseholdWritten(fs.db, HID, household([ANNA, BO]), household([ANNA]), NOW);
      assertEqual(json(fs.read(cooked(ANNA, 0))?.attendeeMemberIds), json([ANNA, CHILD]), "Anna's");
      assertEqual(json(fs.read(cooked(BO, 0))?.attendeeMemberIds), json([BO]), "Bo's");

      const still = withCookedDishes();
      still.seed(`households/${HID}`, household([ANNA]));
      still.seed(`households/${OTHER_HID}`, household([ANNA, BO]));
      await handleHouseholdWritten(still.db, HID, household([ANNA, BO]), household([ANNA]), NOW);
      assertEqual(json(still.read(cooked(ANNA, 0))), json(COOK_EVENT), "they still share another household");
    },
  },
  {
    name: "a cooked dish that cannot be written stops no other, and one undone meanwhile is no failure",
    fn: async () => {
      let broken = true;
      const bad = cooked(ANNA, 0);
      const fs = withCookedDishes({ failUpdateAt: (p) => broken && p === bad });
      const failure = await failureOf(deleteChild(fs));
      assertEqual(failure.includes("cooked dishes did not finish (code 13)"), true, failure);
      for (const id of [ANNA, BO, CHILD]) assertEqual(failure.includes(id), false, failure);
      assertEqual(names(fs.read(cooked(ANNA, COOKED - 1)), CHILD), false, "Anna's others");
      assertEqual(names(fs.read(own(ANNA)), CHILD), false, "her weeks");
      broken = false;
      await deleteChild(fs);
      assertEqual(names(fs.read(bad), CHILD), false, "the next run finishes");

      const undone = withCookedDishes();
      const gone = {
        ref: { path: "x", update: async () => { throw Object.assign(new Error("gone"), { code: 5 }); } },
      };
      const query = { where: () => query, orderBy: () => query, limit: () => query, get: async () => ({ docs: [gone] }) };
      const real = undone.collection.bind(undone);
      undone.collection = ((name: string) => name !== "recipe_cook_events" ? real(name) :
        { doc: () => ({ collection: () => query }) }) as unknown as typeof undone.collection;
      assertEqual(await failureOf(deleteChild(undone)), "", "undone meanwhile");
    },
  },
  {
    name: "a leaver's own weeks lose every reason but those of their own list, another household or a coming party",
    fn: async () => {
      const keys = ["ägg", "mjölk", "nötter", "fisk", "soja"];
      const portions = keys.map((key, i) => row("portionSwap", key, { ingredientIndex: i }));
      const start = () => {
        const fs = family();
        // Bo has eggs himself, Mio in his other household nuts, and his guests fish.
        fs.seed(prefsOf(BO), { allergenPreferences: { trackedAllergens: ["ägg"], trackedDietary: [] } });
        fs.seed(`households/${OTHER_HID}`, household([BO]));
        fs.seed("diner_profiles/mio", { householdId: OTHER_HID, allergenPreferences: { trackedAllergens: ["nötter"] } });
        fs.seed(own(BO, "2090-W10"), week(BO, [BO], {
          variants: [...portions, row("choice", "mjölk", { ingredientIndex: 9 })], partyNeeds: "mon:fisk;",
        }));
        fs.seed(`households/${HID}`, household([ANNA]));
        return fs;
      };
      const kept = json([portions[0], portions[2], portions[3], row("choice", null, { ingredientIndex: 9 })]);
      const fs = start();
      await handleHouseholdWritten(fs.db, HID, household([ANNA, BO]), household([ANNA]), NOW);
      assertEqual(variantsAt(fs, own(BO, "2090-W10")), kept, "Bo's week");

      // Mio's parent renews the consent just then: the need is away while the
      // people are taken out, and back before the reasons are judged.
      const renewing = start();
      const mio = renewing.read("diner_profiles/mio") as Doc;
      renewing.docs.delete("diner_profiles/mio");
      const waits: number[] = [];
      await handleWritten(renewing.db, HID, household([ANNA, BO]), household([ANNA]), NOW, {
        wait: async (ms) => { waits.push(ms); renewing.seed("diner_profiles/mio", mio); },
      });
      assertEqual(waits.join(), String(RENEWAL_WAIT_MS), "one wait");
      assertEqual(variantsAt(renewing, own(BO, "2090-W10")), kept, "a renewal under way costs nothing");

      const unread = start();
      const real = unread.collection.bind(unread);
      unread.collection = ((name: string) => name !== "diner_profiles" ? real(name) : {
        ...real(name),
        where: (...where: unknown[]) => where[2] === HID ?
          (real(name) as unknown as { where: (...a: unknown[]) => unknown }).where(...where) :
          { get: async () => { throw Object.assign(new Error("away"), { code: 14 }); } },
      }) as typeof unread.collection;
      const failure = await failureOf(
        handleHouseholdWritten(unread.db, HID, household([ANNA, BO]), household([ANNA]), NOW));
      assertEqual(failure.includes("did not finish (code 14)"), true, failure);
      assertEqual((unread.read(own(BO, "2090-W10"))?.variants as Doc[]).length, 6, "an unread household takes nothing");
    },
  },
  {
    name: "a leaver who shares another household with everyone still loses the first one's diners' needs",
    fn: async () => {
      const fs = familyWithChoices();
      fs.seed(prefsOf(BO), { allergenPreferences: { trackedAllergens: ["ägg"] } });
      fs.seed(`households/${HID}`, household([ANNA]));
      fs.seed(`households/${OTHER_HID}`, household([ANNA, BO]));
      await handleHouseholdWritten(fs.db, HID, household([ANNA, BO]), household([ANNA]), NOW);
      assertEqual(variantsAt(fs, own(BO)), json(WITHOUT_REASON), "Bo's");
      assertEqual(variantsAt(fs, own(ANNA)), json(ROWS), "Anna's: nobody has left her");
    },
  },
  {
    name: "someone stops sharing: the others' own weeks forget it at once, a swap on their portion too",
    fn: async () => {
      const coming = own(ANNA, "2090-W10");
      const start = () => {
        const fs = familyWithChoices();
        fs.seed(prefsOf(ANNA), { allergenPreferences: { trackedAllergens: ["ägg"] } });
        fs.docs.delete(`diner_profiles/${CHILD}`);
        fs.seed(own(ANNA, "2025-W10"), week(ANNA, [ANNA], { variants: ROWS }));
        fs.seed(coming, week(ANNA, [ANNA], { variants: ROWS }));
        return fs;
      };
      const shared = { householdId: HID, userId: BO, trackedAllergens: ["mjölk"], trackedDietary: [] };
      const stop = (fs: FakeFirestore, run = {}, wait = async () => undefined) =>
        handleHouseholdAllergenShareWritten(fs.db, shared, undefined, wait, undefined, run);

      const fs = start();
      await stop(fs);
      assertEqual(variantsAt(fs, coming), json(WITHOUT_REASON), "a week that is not over");
      assertEqual(variantsAt(fs, own(ANNA, "2025-W10")), json(WITHOUT_REASON), "a week that is");
      assertEqual(variantsAt(fs, own(BO)), json(ROWS), "Bo's own weeks are his (BUT-2569)");
      const writes = fs.writes.length;
      await stop(fs);
      assertEqual(fs.writes.length, writes, "a second delivery writes nothing");

      const renewing = start();
      await stop(renewing, {}, async () => {
        renewing.seed(`household_allergen_shares/${HID}_${BO}`, shared);
      });
      assertEqual(variantsAt(renewing, coming), json(ROWS), "a consent renewed within the wait costs nothing");

      const needed = start();
      needed.seed(`diner_profiles/${CHILD}`, { householdId: HID, allergenPreferences: { trackedAllergens: ["mjölk"] } });
      await stop(needed);
      assertEqual(variantsAt(needed, coming), json(ROWS), "somebody else at home has the need");

      const old = start();
      await stop(old, { eventTime: new Date(Date.now() - CASCADE_MAX_EVENT_AGE_MS - 60_000).toISOString() });
      assertEqual(variantsAt(old, coming), json(ROWS), "an old event gives up on the own weeks");
      assertEqual(variantsAt(old, `households/${HID}/weeks/2026-W52`), json(WITHOUT_REASON.slice(1)),
        "but not on the household's");
    },
  },
  {
    name: "when the household's weeks fail the others' own are done all the same, and the run fails",
    fn: async () => {
      const fs = familyWithChoices();
      const real = fs.collection.bind(fs);
      fs.collection = ((name: string) => {
        const col = real(name);
        return name !== "households" ? col : {
          ...col,
          where: (col as unknown as { where: unknown }).where,
          doc: (id: string) => Object.assign(col.doc(id), {
            collection: () => { throw Object.assign(new Error("refused"), { code: 9 }); },
          }),
        };
      }) as typeof fs.collection;
      const failure = await failureOf(handleHouseholdAllergenShareWritten(
        fs.db, { householdId: HID, userId: BO, trackedAllergens: ["mjölk"] }, undefined, async () => undefined));
      assertEqual(failure.includes("reasons in household weeks did not finish (code 9)"), true, failure);
      assertEqual(variantsAt(fs, own(ANNA, "2026-W52")) === json(ROWS), false, "Anna's own week is done");
    },
  },
  {
    name: "two who share another household keep each other",
    fn: async () => {
      const fs = family();
      fs.seed(`diner_profiles/${CHILD}`, { householdId: HID });
      fs.seed(`households/${HID}`, household([ANNA]));
      fs.seed(`households/${OTHER_HID}`, household([ANNA, BO]));
      const annas = json(fs.read(own(ANNA)));
      await handleHouseholdWritten(fs.db, HID, household([ANNA, BO]), household([ANNA]), NOW);
      assertEqual(json(fs.read(own(ANNA))), annas, "Anna's week as it was");
      assertEqual(
        json(fs.read(own(BO))?.presenceBySlot), json({ mon: { middag: [ANNA, BO] } }),
        "Bo loses only the household's child");
    },
  },
  {
    name: "someone who is back is left in every week, theirs included",
    fn: async () => {
      const fs = family();
      fs.seed(`diner_profiles/${CHILD}`, { householdId: HID });
      const before = snapshot(fs);
      await handleHouseholdWritten(fs.db, HID, household([ANNA, BO]), household([ANNA]), NOW);
      assertEqual(snapshot(fs), before, "nothing changed");
    },
  },
  {
    name: "a planted profile with the leaver's own id does not take them out of their own weeks",
    fn: async () => {
      const fs = family();
      fs.seed(`diner_profiles/${BO}`, { householdId: HID });
      fs.seed(`households/${HID}`, household([ANNA]));
      await handleHouseholdWritten(fs.db, HID, household([ANNA, BO]), household([ANNA]), NOW);
      assertEqual(json(fs.read(own(BO))?.presenceBySlot), json({ mon: { middag: [BO, CHILD] } }), "Bo is still there");
    },
  },
  {
    name: "a leave more than an hour old skips the own weeks only, and one out of time fails",
    fn: async () => {
      const left = () => {
        const fs = family();
        fs.seed(`households/${HID}`, household([ANNA]));
        return fs;
      };
      const run = (fs: FakeFirestore, options: Parameters<typeof handleHouseholdWritten>[5]) =>
        handleHouseholdWritten(fs.db, HID, household([ANNA, BO]), household([ANNA]), NOW, options);

      const old = left();
      await run(old, { eventTime: new Date(Date.now() - CASCADE_MAX_EVENT_AGE_MS - 60_000).toISOString() });
      assertEqual(names(old.read(shared()), BO), false, "the household's week is scrubbed");
      assertEqual(names(old.read(own(ANNA)), BO), true, "the own week is not");

      const late = left();
      let clock = 0;
      const failure = await failureOf(run(late, {
        startedAtMs: 0,
        // The household's own weeks are done before the time is out.
        clock: () => (late.read(shared())?.revId === "old" ? clock : (clock = CASCADE_TIMEOUT_MS)),
      }));
      assertEqual(failure.includes("out of time"), true, failure);
      assertEqual(names(late.read(own(ANNA)), BO), true, "the own week waits for the next run");
    },
  },
];

runTests("BUT-2729 — own weeks when people are gone", cases);
