/**
 * Hushållet del 1 — `onHouseholdWritten` (`family/on-household-written.ts`).
 *
 * - The planner takes departed members out of the week's role fields
 *   (`presenceBySlot`, `awayBySlot`, the lunchboxes' `takerIds`), with the
 *   numbers that follow them (`week-people-scrub.test.ts`), in the shape
 *   `weeklyMenuPlanToFirestore` writes, and leaves the dishes' names,
 *   `contributorUserIds`, `createdAt` and `updatedAt` alone. Their change
 *   stamps (`entries[].changedBy`/`changedAt`, `lastChangedBy`/
 *   `lastChangedAt`) go in the same write.
 * - A household write that changes no member reads nothing; one that only
 *   adds a member reads the recipe grants (del 3a) and no week.
 * - Departed members are scrubbed from every week across pages, only changed
 *   weeks get a new `revId`, and a repeat changes nothing.
 * - Past the scan cap the newest weeks are the ones scrubbed.
 * - The transaction plans from its own read, so a client edit that lands
 *   after the page read is kept.
 * - A deleted household's weeks are deleted and its chat link removed,
 *   unless the household exists again when the event runs.
 * - A leaver's keys in `pantryMergedBy` and `mealBoxesMergedBy` come off the
 *   household in one write planned from a fresh read; a retry, a rejoined
 *   member's stamp and a gone household are not written.
 * - A leaver comes off the household's dish wishes (del 6).
 * - A leaver's own trip in the household is deleted, nobody else's (del 5b).
 *
 * The store double below is local: it models only the verbs this trigger
 * calls and counts reads. It has no isolation.
 *
 * Run with: npx ts-node src/__tests__/on-household-written.test.ts
 */

import { FieldValue, Firestore } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";
import { runTests, assertEqual, UnitCase } from "./_unit-runner";
import {
  WEEK_PAGE_SIZE,
  WEEK_SCAN_CAP,
  departedMembers,
  handleHouseholdWritten as handleWritten,
  onHouseholdWritten,
  planDepartedWeekScrub,
} from "../family/on-household-written";

if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-on-household-written" });
}

/** The real handler without the seconds it gives a consent being renewed. */
const handleHouseholdWritten = (...[db, id, before, after, now, run]: Parameters<typeof handleWritten>) =>
  handleWritten(db, id, before, after, now, { wait: async () => undefined, ...run });

type Doc = Record<string, unknown>;

function json(v: unknown): string {
  return JSON.stringify(v);
}

const HID = "hh-1";
const A = "adult-a";
const B = "leaver-b";
const C = "teen-c";

/** A week as `weeklyMenuPlanToFirestore` writes it, plus the household fields. */
function week(over: Doc = {}): Doc {
  return {
    userId: HID,
    householdId: HID,
    weekStartDate: "2026-12-07T00:00:00.000Z",
    entries: [
      { id: "e1", day: "mon", slot: "middag", recipeId: "r1", recipeTitle: "Soppa", proposedBy: B, votedInBy: [B, A] },
    ],
    createdAt: "created-stamp",
    updatedAt: "updated-stamp",
    schemaVersion: 1,
    revId: "rev-old",
    baseRevId: "rev-older",
    presenceBySlot: { mon: { middag: [A, B, C], lunch: [B] } },
    awayBySlot: { tue: { middag: [B] } },
    lunchboxes: {
      mon: { source: "leftover", portions: 2, takerIds: [A, B], fromDay: "sun" },
      tue_middag: { source: "recipe", recipeId: "r2", portions: 1, takerIds: [C] },
    },
    contributorUserIds: [A, B],
    ...over,
  };
}

class WeeksStore {
  readonly docs = new Map<string, Doc>();
  reads = 0;
  updates: { path: string; data: Doc }[] = [];
  readonly householdSnapshots: Doc[] = [];
  /** Runs as a transaction starts: a client write that lands after the page read. */
  beforeTx: (() => void) | undefined;

  seed(path: string, data: Doc): void {
    this.docs.set(path, JSON.parse(JSON.stringify(data)));
  }

  private snap(path: string) {
    // Frozen at read time, as a real snapshot is.
    const stored = this.docs.get(path);
    const data = stored === undefined ? undefined : (JSON.parse(JSON.stringify(stored)) as Doc);
    return {
      id: path.split("/").pop() as string,
      exists: data !== undefined,
      ref: this.doc(path),
      data: () => (data === undefined ? undefined : JSON.parse(JSON.stringify(data))),
      get: (f: string) => data?.[f],
    };
  }

  private applyUpdate(path: string, data: Doc): void {
    const current = this.docs.get(path);
    if (current === undefined) throw new Error(`update on missing ${path}`);
    for (const [k, v] of Object.entries(data)) {
      const isDelete = v instanceof FieldValue && v.isEqual(FieldValue.delete());
      // A dotted key is a field path, as in Firestore; only a delete one map
      // down is modelled.
      if (k.includes(".")) {
        const [head, key, ...rest] = k.split(".");
        if (!isDelete || rest.length > 0) throw new Error(`unmodelled field path ${k}`);
        const map = current[head];
        if (map !== null && typeof map === "object") delete (map as Doc)[key];
        continue;
      }
      if (isDelete) delete current[k];
      else if (v instanceof FieldValue) throw new Error(`unmodelled sentinel at ${k}`);
      else current[k] = JSON.parse(JSON.stringify(v));
    }
    this.updates.push({ path, data });
    if (path === `households/${HID}`) {
      this.householdSnapshots.push(JSON.parse(JSON.stringify(current)));
    }
  }

  doc(path: string): any { // eslint-disable-line @typescript-eslint/no-explicit-any
    return {
      path,
      id: path.split("/").pop(),
      collection: (name: string) => this.collection(`${path}/${name}`),
      get: async () => {
        this.reads++;
        return this.snap(path);
      },
      // As Firestore's: deleting a document that is not there succeeds.
      delete: async () => {
        this.docs.delete(path);
        this.deletes.push(path);
      },
    };
  }

  /** Every path `delete()` was called on, in order. */
  readonly deletes: string[] = [];

  collection(path: string): any { // eslint-disable-line @typescript-eslint/no-explicit-any
    const children = () =>
      [...this.docs.keys()]
        .filter((p) => p.startsWith(`${path}/`) && p.split("/").length === path.split("/").length + 1)
        .sort();
    type Match = (doc: Doc) => boolean;
    const query = (
      limit: number | null, after: string | null, desc: boolean, match: Match = () => true,
    ): unknown => ({
      limit: (n: number) => query(n, after, desc, match),
      startAfter: (s: { ref: { path: string } }) => query(limit, s.ref.path, desc, match),
      orderBy: (_field: unknown, dir?: string) => query(limit, after, dir === "desc", match),
      select: () => query(limit, after, desc, match),
      get: async () => {
        let paths = children().filter((p) => match(this.docs.get(p) as Doc));
        if (desc) paths.reverse();
        if (after !== null) paths = paths.filter((p) => (desc ? p < after : p > after));
        if (limit !== null) paths = paths.slice(0, limit);
        this.reads += Math.max(1, paths.length);
        const docs = paths.map((p) => this.snap(p));
        return { size: docs.length, empty: docs.length === 0, docs };
      },
    });
    return {
      path,
      doc: (id: string) => this.doc(`${path}/${id}`),
      orderBy: (_field: unknown, dir?: string) => query(null, null, dir === "desc"),
      where: (field: string, op: string, value: unknown) => {
        if (op !== "==" && op !== "array-contains") throw new Error(`unmodelled operator ${op}`);
        return query(null, null, false, (doc) => op === "=="
          ? doc[field] === value
          : Array.isArray(doc[field]) && (doc[field] as unknown[]).includes(value));
      },
      // As Firestore's: a document that is gone but still has rows below it
      // is listed too.
      listDocuments: async () => [...new Set([...this.docs.keys()]
        .filter((p) => p.startsWith(`${path}/`))
        .map((p) => p.slice(path.length + 1).split("/")[0]))]
        .map((id) => this.doc(`${path}/${id}`)),
    };
  }

  /** Del 3a's recipe grants; none are seeded here, so every query is empty. */
  groupQueries: string[] = [];
  collectionGroup(name: string): any { // eslint-disable-line @typescript-eslint/no-explicit-any
    const query: unknown = {
      where: () => query,
      limit: () => query,
      startAfter: () => query,
      get: async () => {
        this.reads++;
        this.groupQueries.push(name);
        return { size: 0, empty: true, docs: [] };
      },
    };
    return query;
  }

  /** Every path a transaction read, in order. */
  readonly txReads: string[] = [];

  async runTransaction<T>(fn: (tx: unknown) => Promise<T>): Promise<T> {
    const pending: { path: string; data: Doc }[] = [];
    const tx = {
      get: async (ref: { path: string; get?: () => Promise<unknown> }) => {
        // A query has no path; the diner profiles are read by one.
        if (ref.path === undefined) return ref.get?.();
        this.reads++;
        this.txReads.push(ref.path);
        return this.snap(ref.path);
      },
      update: (ref: { path: string }, data: Doc) => void pending.push({ path: ref.path, data }),
    };
    this.beforeTx?.();
    const result = await fn(tx);
    for (const w of pending) this.applyUpdate(w.path, w.data);
    return result;
  }

  /** Paths `recursiveDelete` leaves behind, as a failed delete would. */
  readonly recursiveDeleteSkips = new Set<string>();

  async recursiveDelete(ref: { path: string }): Promise<void> {
    for (const p of [...this.docs.keys()]) {
      if (p.startsWith(`${ref.path}/`) && !this.recursiveDeleteSkips.has(p)) this.docs.delete(p);
    }
  }

  get db(): Firestore {
    return this as unknown as Firestore;
  }
}

/** A Firestore that fails the test on any use at all. */
const untouchable = new Proxy({}, {
  get: (_t, prop) => {
    throw new Error(`Firestore touched: ${String(prop)}`);
  },
}) as unknown as Firestore;

function household(members: string[], extra: Doc = {}): Doc {
  return { name: "Vårt hushåll", memberUserIds: members, createdBy: A, ...extra };
}

const cases: UnitCase[] = [
  {
    name: "trigger: declares the longest timeout an event trigger may have",
    fn: () => {
      const endpoint = (onHouseholdWritten as unknown as { __endpoint: { timeoutSeconds?: unknown } }).__endpoint;
      assertEqual(endpoint.timeoutSeconds, 540, "timeoutSeconds");
    },
  },
  {
    name: "departedMembers: only uids the after-state no longer holds",
    fn: () => {
      assertEqual(json(departedMembers(household([A, B, C]), household([A, C]))), json([B]), "one left");
      assertEqual(json(departedMembers(household([A]), household([A, B]))), json([]), "a join departs nobody");
      assertEqual(json(departedMembers(undefined, household([A]))), json([]), "a create departs nobody");
    },
  },
  {
    name: "plan: departed uid leaves presence, away and takers; names, contributors and stamps stay",
    fn: () => {
      const patch = planDepartedWeekScrub(week(), new Set([B]), () => "rev-new");
      if (patch === null) throw new Error("expected a patch");
      assertEqual(json(patch.presenceBySlot), json({ mon: { middag: [A, C], lunch: [] } }), "presenceBySlot");
      assertEqual(json(patch.awayBySlot), json({ tue: { middag: [] } }), "awayBySlot");
      assertEqual(
        json(patch.lunchboxes),
        json({
          mon: { source: "leftover", portions: 1, takerIds: [A], fromDay: "sun" },
          tue_middag: { source: "recipe", recipeId: "r2", portions: 1, takerIds: [C] },
        }),
        "lunchboxes",
      );
      assertEqual(patch.revId, "rev-new", "new revId");
      assertEqual(patch.baseRevId, "rev-old", "baseRevId is the stored revId");
      assertEqual(
        json(Object.keys(patch).sort()),
        json(["awayBySlot", "baseRevId", "lunchboxes", "presenceBySlot", "revId"]),
        "no other field is written",
      );
    },
  },
  {
    name: "plan: a week that does not name the departed uid in a role field is left alone",
    fn: () => {
      const untouched = week({
        presenceBySlot: { mon: { middag: [A] } },
        awayBySlot: {},
        lunchboxes: { mon: { takerIds: [A] } },
      });
      // B is still on the dish and in contributorUserIds: neither is a role.
      assertEqual(planDepartedWeekScrub(untouched, new Set([B])), null, "no patch");
    },
  },
  {
    name: "plan: only the field that named the uid is written",
    fn: () => {
      const patch = planDepartedWeekScrub(
        week({ presenceBySlot: { mon: { middag: [A] } }, awayBySlot: { tue: { middag: [B] } }, lunchboxes: {} }),
        new Set([B]),
        () => "rev-new",
      );
      assertEqual(json(Object.keys(patch ?? {}).sort()), json(["awayBySlot", "baseRevId", "revId"]), "keys");
    },
  },
  {
    name: "plan: the departed's change stamps go in the same write, other members' stay",
    fn: () => {
      const patch = planDepartedWeekScrub(
        week({
          entries: [
            { id: "e1", day: "mon", slot: "middag", recipeId: "r1", recipeTitle: "Soppa", proposedBy: B, changedBy: B, changedAt: "t1" },
            { id: "e2", day: "tue", slot: "middag", recipeId: "r2", recipeTitle: "Gryta", changedBy: A, changedAt: "t2" },
            "not-a-map",
          ],
          lastChangedBy: B,
          lastChangedAt: "t3",
        }),
        new Set([B]),
        () => "rev-new",
      );
      if (patch === null) throw new Error("expected a patch");
      assertEqual(
        json(patch.entries),
        json([
          { id: "e1", day: "mon", slot: "middag", recipeId: "r1", recipeTitle: "Soppa", proposedBy: B },
          { id: "e2", day: "tue", slot: "middag", recipeId: "r2", recipeTitle: "Gryta", changedBy: A, changedAt: "t2" },
          "not-a-map",
        ]),
        "only B's dish stamp is removed; proposedBy stays",
      );
      assertEqual(patch.removeLastChanged, true, "the week's lastChanged pair goes");
      assertEqual(
        json(Object.keys(patch).sort()),
        json(["awayBySlot", "baseRevId", "entries", "lunchboxes", "presenceBySlot", "removeLastChanged", "revId"]),
        "keys",
      );
    },
  },
  {
    name: "plan: a week naming the departed only in a change stamp still gets a patch",
    fn: () => {
      const roleless = { presenceBySlot: {}, awayBySlot: {}, lunchboxes: {} };
      const dishOnly = planDepartedWeekScrub(
        week({
          ...roleless,
          entries: [{ id: "e1", day: "mon", slot: "middag", recipeId: "r1", recipeTitle: "Soppa", changedBy: B, changedAt: "t1" }],
        }),
        new Set([B]),
        () => "rev-new",
      );
      assertEqual(json(Object.keys(dishOnly ?? {}).sort()), json(["baseRevId", "entries", "revId"]), "dish stamp only");
      const weekOnly = planDepartedWeekScrub(
        week({ ...roleless, lastChangedBy: B, lastChangedAt: "t3" }),
        new Set([B]),
        () => "rev-new",
      );
      assertEqual(json(Object.keys(weekOnly ?? {}).sort()), json(["baseRevId", "removeLastChanged", "revId"]), "week stamp only");
      assertEqual(
        planDepartedWeekScrub(week({ ...roleless, lastChangedBy: A, lastChangedAt: "t3" }), new Set([B])),
        null,
        "another member's week stamp is left alone",
      );
    },
  },
  {
    name: "trigger: the departed's change stamps are removed from the stored week",
    fn: async () => {
      const store = new WeeksStore();
      const path = `households/${HID}/weeks/2026-W50`;
      store.seed(path, week({
        presenceBySlot: {},
        awayBySlot: {},
        lunchboxes: {},
        entries: [
          { id: "e1", day: "mon", slot: "middag", recipeId: "r1", recipeTitle: "Soppa", changedBy: B, changedAt: "t1" },
          { id: "e2", day: "tue", slot: "middag", recipeId: "r2", recipeTitle: "Gryta", changedBy: A, changedAt: "t2" },
        ],
        lastChangedBy: B,
        lastChangedAt: "t3",
      }));

      await handleHouseholdWritten(store.db, HID, household([A, B]), household([A]));

      const stored = store.docs.get(path) as Doc;
      const entries = stored.entries as Doc[];
      assertEqual("changedBy" in entries[0] || "changedAt" in entries[0], false, "B's dish stamp gone");
      assertEqual(entries[1].changedBy, A, "A's dish stamp kept");
      assertEqual("lastChangedBy" in stored || "lastChangedAt" in stored, false, "week stamp gone");
      assertEqual("removeLastChanged" in stored, false, "the flag is not written");
      assertEqual(stored.baseRevId, "rev-old", "a new revision on the stored one");
    },
  },
  {
    name: "plan: the departed's cook marks go, their proposedBy stays, another cook is kept",
    fn: () => {
      const patch = planDepartedWeekScrub(week({
        presenceBySlot: {},
        awayBySlot: {},
        lunchboxes: {},
        entries: [
          { id: "e1", day: "mon", slot: "middag", recipeId: "r1", recipeTitle: "Soppa", proposedBy: B, cookId: B },
          { id: "e2", day: "tue", slot: "middag", recipeId: "r2", recipeTitle: "Gryta", cookId: A },
        ],
      }), new Set([B]), () => "rev-new");
      const entries = patch?.entries as Doc[] | undefined;
      assertEqual(entries !== undefined, true, "a patch with entries");
      assertEqual("cookId" in (entries as Doc[])[0], false, "B's cook mark gone");
      assertEqual((entries as Doc[])[0].proposedBy, B, "B's proposedBy kept until erasure");
      assertEqual((entries as Doc[])[1].cookId, A, "A's cook mark kept");
    },
  },
  {
    name: "plan: a week without a revId gets one, with no base",
    fn: () => {
      const stored = week();
      delete stored.revId;
      const patch = planDepartedWeekScrub(stored, new Set([B]), () => "rev-new");
      assertEqual(patch?.baseRevId, null, "baseRevId");
      assertEqual(patch?.revId, "rev-new", "revId");
    },
  },
  {
    name: "trigger: a write that changes no member reads nothing",
    fn: async () => {
      await handleHouseholdWritten(untouchable, HID, household([A, B]), household([A, B], { name: "Nytt namn" }));
      await handleHouseholdWritten(untouchable, HID, household([A, B], { conversationId: "c1" }), household([A, B]));
    },
  },
  {
    // Del 3a: a joiner becomes a reader of the household's recipe grants.
    name: "trigger: a joiner reads the recipe grants and no week",
    fn: async () => {
      for (const [before, after] of [
        [household([A]), household([A, B])],
        [undefined, household([A])],
      ] as const) {
        const store = new WeeksStore();
        store.seed(`households/${HID}/weeks/2026-W01`, week());
        await handleHouseholdWritten(store as unknown as Firestore, HID, before, after);
        assertEqual(store.groupQueries.join(","), "household_recipe_grants", "one grant query");
        assertEqual(store.reads, 1, "nothing else is read");
      }
    },
  },
  {
    name: "trigger: a departed member is scrubbed from every week across pages, changed weeks only",
    fn: async () => {
      const store = new WeeksStore();
      const total = WEEK_PAGE_SIZE * 2 + 7;
      const named: string[] = [];
      for (let i = 0; i < total; i++) {
        const key = `2026-W${String(i).padStart(3, "0")}`;
        const namesB = i % 10 === 0 || i === total - 1;
        if (namesB) named.push(key);
        store.seed(`households/${HID}/weeks/${key}`, namesB ? week() : week({
          presenceBySlot: { mon: { middag: [A] } },
          awayBySlot: {},
          lunchboxes: {},
        }));
      }
      store.seed(`households/${HID}/weeks/zz-untouched-other`, week({ presenceBySlot: {}, awayBySlot: {}, lunchboxes: {} }));

      await handleHouseholdWritten(store.db, HID, household([A, B, C]), household([A, C]));

      assertEqual(store.updates.length, named.length, "one write per week that named B");
      for (const key of named) {
        const stored = store.docs.get(`households/${HID}/weeks/${key}`) as Doc;
        assertEqual(json(stored.presenceBySlot), json({ mon: { middag: [A, C], lunch: [] } }), `${key} presence`);
        assertEqual(stored.baseRevId, "rev-old", `${key} baseRevId`);
        assertEqual(stored.revId !== "rev-old" && typeof stored.revId === "string", true, `${key} new revId`);
        assertEqual(stored.createdAt, "created-stamp", `${key} createdAt`);
        assertEqual(stored.updatedAt, "updated-stamp", `${key} updatedAt`);
        assertEqual(json(stored.contributorUserIds), json([A, B]), `${key} contributors kept`);
        assertEqual((stored.entries as Doc[])[0].proposedBy, B, `${key} proposedBy kept`);
      }
      const last = store.docs.get(`households/${HID}/weeks/${named[named.length - 1]}`) as Doc;
      assertEqual(json((last.lunchboxes as Doc).mon), json({ source: "leftover", portions: 1, takerIds: [A], fromDay: "sun" }), "takers on the last page");

      const writes = store.updates.length;
      await handleHouseholdWritten(store.db, HID, household([A, B, C]), household([A, C]));
      assertEqual(store.updates.length, writes, "a retry of the same event writes nothing");
    },
  },
  {
    // Del 6: the leaver comes off the household's dish wishes too
    // (`household-dish-wishes-leave.test.ts` holds the helper's own cases).
    name: "trigger: a departed member is taken off the household's dish wishes",
    fn: async () => {
      const store = new WeeksStore();
      const path = `households/${HID}/dish_wishes/${A}_r1`;
      store.seed(path, {
        recipeId: "r1", recipeOwnerId: A, recipeTitle: "Soppa", proposedBy: B,
        votedInBy: [B, A], forProfileIds: [], contributorUserIds: [B, A],
        createdAt: "created-stamp", updatedAt: "updated-stamp",
      });

      await handleHouseholdWritten(store.db, HID, household([A, B, C]), household([A, C]));

      const stored = store.docs.get(path) as Doc;
      assertEqual(json(stored.votedInBy), json([A]), "heart");
      assertEqual(json(stored.contributorUserIds), json([A]), "contributors");
      assertEqual(stored.proposedBy, null, "proposedBy");
      assertEqual(stored.updatedAt, "updated-stamp", "updatedAt as stored");
    },
  },
  {
    // Del 5b: the leaver's own trip in the household goes; the others' stay.
    name: "trigger: a departed member's trip is deleted, the others' are kept",
    fn: async () => {
      const store = new WeeksStore();
      const trip = (uid: string) => ({ uid, from: "2026-12-21", to: "2026-12-24", updatedAt: "stamp" });
      store.seed(`households/${HID}/household_away/${B}`, trip(B));
      store.seed(`households/${HID}/household_away/${C}`, trip(C));
      store.seed(`households/other/household_away/${B}`, trip(B));

      await handleHouseholdWritten(store.db, HID, household([A, B, C]), household([A, C]));

      assertEqual(store.docs.has(`households/${HID}/household_away/${B}`), false, "leaver's trip");
      assertEqual(store.docs.has(`households/${HID}/household_away/${C}`), true, "a remaining member's trip");
      assertEqual(store.docs.has(`households/other/household_away/${B}`), true, "the leaver's trip in another household");

      // A retry of the same event finds nothing to delete and does not throw.
      await handleHouseholdWritten(store.db, HID, household([A, B, C]), household([A, C]));
      assertEqual(store.docs.has(`households/${HID}/household_away/${C}`), true, "retry keeps the others'");
    },
  },
  {
    name: "trigger: a write that removes nobody deletes no trip",
    fn: async () => {
      const store = new WeeksStore();
      store.seed(`households/${HID}/household_away/${B}`, { uid: B, from: "2026-12-21", to: "2026-12-24" });

      await handleHouseholdWritten(store.db, HID, household([A, B]), household([A, B, C]));

      assertEqual(json(store.deletes), json([]), "no delete");
    },
  },
  {
    name: "trigger: a deleted household's weeks are deleted and its chat unlinked",
    fn: async () => {
      const store = new WeeksStore();
      store.seed(`households/${HID}/weeks/2026-W50`, week());
      store.seed(`households/${HID}/weeks/2026-W51`, week());
      store.seed("households/other/weeks/2026-W50", week());
      store.seed("conversations/c1", { participantIds: [A, B], householdId: HID });

      await handleHouseholdWritten(store.db, HID, household([A, B], { conversationId: "c1" }), undefined);

      assertEqual(store.docs.has(`households/${HID}/weeks/2026-W50`), false, "W50 deleted");
      assertEqual(store.docs.has(`households/${HID}/weeks/2026-W51`), false, "W51 deleted");
      assertEqual(store.docs.has("households/other/weeks/2026-W50"), true, "another household's week kept");
      const convo = store.docs.get("conversations/c1") as Doc;
      assertEqual("householdId" in convo, false, "conversation link removed");
      assertEqual(json(convo.participantIds), json([A, B]), "participants untouched");
    },
  },
  {
    name: "trigger: a deleted household's list, rows, pantry and meal boxes are deleted with it (del 4)",
    fn: async () => {
      const store = new WeeksStore();
      store.seed(`households/${HID}/lists/main`, { name: "Lista" });
      store.seed(`households/${HID}/lists/main/household_list_items/i1`, { name: "Lök", addedByUserId: A });
      store.seed(`households/${HID}/household_pantry/p1`, { ingredientName: "Mjölk", updatedBy: B });
      store.seed(`households/${HID}/household_meal_boxes/b1`, { recipeTitle: "Soppa", updatedBy: B });
      store.seed("households/other/household_pantry/p1", { ingredientName: "Mjölk", updatedBy: A });
      store.seed("households/other/household_meal_boxes/b1", { recipeTitle: "Soppa", updatedBy: A });

      await handleHouseholdWritten(store.db, HID, household([A, B]), undefined);

      const left = [...store.docs.keys()].filter((p) => p.startsWith(`households/${HID}/`));
      assertEqual(json(left), json([]), "nothing left under the household");
      assertEqual(store.docs.has("households/other/household_pantry/p1"), true, "another household's pantry kept");
      assertEqual(store.docs.has("households/other/household_meal_boxes/b1"), true, "another household's meal box kept");
    },
  },
  {
    name: "trigger: a row the delete left behind fails the run, so the event is retried, and the chat stays linked",
    fn: async () => {
      const store = new WeeksStore();
      const row = `households/${HID}/lists/main/household_list_items/i1`;
      store.seed(row, { name: "Lök" });
      store.seed("conversations/c1", { participantIds: [A, B], householdId: HID });
      store.recursiveDeleteSkips.add(row);

      let failure = "";
      try {
        await handleHouseholdWritten(store.db, HID, household([A, B], { conversationId: "c1" }), undefined);
      } catch (err) {
        failure = String(err);
      }

      assertEqual(failure.includes("still has lists after delete"), true, "the run fails on the left-behind row");
      assertEqual(store.groupQueries.includes("household_recipe_grants"), true, "access revoked before the failing delete");
      assertEqual((store.docs.get("conversations/c1") as Doc).householdId, HID, "chat link kept");
    },
  },
  {
    name: "trigger: a leaver's list rows, pantry rows and meal boxes are left as they are (del 4)",
    fn: async () => {
      const store = new WeeksStore();
      const row = { name: "Lök", addedByUserId: B, addedByDisplayName: "B", purchasedByUserId: B, lastModifiedByUserId: B };
      const stock = { ingredientName: "Mjölk", updatedBy: B };
      const box = { recipeTitle: "Soppa", location: "freezer", count: 2, takes: { "2026-12-21": 1 }, updatedBy: B, updatedAt: "box-stamp" };
      store.seed(`households/${HID}/lists/main/household_list_items/i1`, row);
      store.seed(`households/${HID}/household_pantry/p1`, stock);
      store.seed(`households/${HID}/household_meal_boxes/b1`, box);

      await handleHouseholdWritten(store.db, HID, household([A, B]), household([A]));

      assertEqual(json(store.docs.get(`households/${HID}/lists/main/household_list_items/i1`)), json(row), "list row untouched");
      assertEqual(json(store.docs.get(`households/${HID}/household_pantry/p1`)), json(stock), "pantry row untouched");
      assertEqual(json(store.docs.get(`households/${HID}/household_meal_boxes/b1`)), json(box), "meal box untouched, updatedAt and updatedBy included");
      assertEqual(store.updates.length, 0, "no write");
    },
  },
  {
    name: "trigger: a leaver's pantry and meal box merge stamps come off the household in one write, a retry writes nothing",
    fn: async () => {
      const store = new WeeksStore();
      const hh = `households/${HID}`;
      const stamps = {
        pantryMergedBy: { [A]: "a-stamp", [B]: "b-stamp" },
        mealBoxesMergedBy: { [B]: "b-stamp" },
        updatedAt: "hh-stamp",
      };
      store.seed(hh, household([A], stamps));
      const after = household([A], stamps);

      await handleHouseholdWritten(store.db, HID, household([A, B]), after);

      const stored = store.docs.get(hh) as Doc;
      assertEqual(json(stored.pantryMergedBy), json({ [A]: "a-stamp" }), "the remaining member's pantry stamp stays");
      assertEqual(json(stored.mealBoxesMergedBy), json({}), "the leaver's meal box stamp is gone");
      assertEqual(stored.updatedAt, "hh-stamp", "updatedAt untouched");
      const writes = store.updates.filter((u) => u.path === hh && !("usualWeeksEpoch" in u.data));
      assertEqual(writes.length, 1, "one stamp write to the household");
      assertEqual(
        json(Object.keys(writes[0].data).sort()),
        json([`mealBoxesMergedBy.${B}`, `pantryMergedBy.${B}`]),
        "only the leaver's two keys are written",
      );

      await handleHouseholdWritten(store.db, HID, household([A, B]), after);

      assertEqual(store.updates.filter((u) => u.path === hh).length, 2, "stamps and epoch once each, the retry writes nothing more");
    },
  },
  {
    name: "trigger: each household write after departure reaches a fixed point",
    fn: async () => {
      const store = new WeeksStore();
      const hh = `households/${HID}`;
      const left = household([A], {
        pantryMergedBy: { [B]: "stamp" },
        mealBoxesMergedBy: { [B]: "stamp" },
      });
      store.seed(hh, left);
      await handleHouseholdWritten(store.db, HID, household([A, B]), left);
      const events = [...store.householdSnapshots];
      assertEqual(events.length, 2, "exercise the epoch and merge stamp writes");
      const writes = store.updates.length;
      const deletes = store.deletes.length;
      let previous = left;
      for (const next of events) {
        await handleHouseholdWritten(store.db, HID, previous, next);
        assertEqual(store.updates.length, writes, "a follow-up event cannot write again");
        assertEqual(store.deletes.length, deletes, "no repeated cleanup");
        previous = next;
      }
    },
  },
  {
    name: "trigger: a leave with no merge stamp of theirs reads the household once and writes only the epoch",
    fn: async () => {
      const store = new WeeksStore();
      const stamps = { pantryMergedBy: { [A]: "a-stamp" } };
      store.seed(`households/${HID}`, household([A], stamps));

      await handleHouseholdWritten(store.db, HID, household([A, B]), household([A], stamps));

      assertEqual(store.txReads.filter((p) => p === `households/${HID}`).length, 1, "one household read");
      assertEqual(json(store.updates), json([{ path: `households/${HID}`, data: { usualWeeksEpoch: 1 } }]), "the epoch only");
    },
  },
  {
    name: "plan: the departed leaves usualEaters, and a meal with nobody left falls back to everyone",
    fn: () => {
      const patch = planDepartedWeekScrub(
        week({
          presenceBySlot: {}, awayBySlot: {}, lunchboxes: {},
          usualEaters: { mon: { middag: [A, B], lunch: [B] }, tue: { middag: 3 } },
        }),
        new Set([B]),
        () => "rev-new",
      );
      assertEqual(json(patch?.usualEaters), json({ mon: { middag: [A] }, tue: { middag: 3 } }), "usualEaters");
      assertEqual(json(Object.keys(patch ?? {}).sort()), json(["baseRevId", "revId", "usualEaters"]), "keys");
    },
  },
  {
    name: "trigger: a leaver is taken out of the usual weeks and the epoch raised, a retry and a rejoin change nothing",
    fn: async () => {
      const store = new WeeksStore();
      const hh = `households/${HID}`;
      const usual = {
        weeks: [{ id: "w1", name: "Barnvecka", away: [] }, { id: "w2", name: "Egen vecka", away: [B, C] }],
        people: [B, C], epoch: 4,
      };
      const left = household([A], { usualWeeks: usual, usualWeeksEpoch: 4, updatedAt: "hh-stamp" });
      const before = household([A, B], { usualWeeks: usual, usualWeeksEpoch: 4 });
      store.seed(hh, left);

      await handleHouseholdWritten(store.db, HID, before, left);

      const stored = store.docs.get(hh) as Doc;
      assertEqual(json(stored.usualWeeks), json({
        weeks: [{ id: "w1", name: "Barnvecka", away: [] }, { id: "w2", name: "Egen vecka", away: [C] }],
        people: [C], epoch: 5,
      }), "only the leaver is gone");
      assertEqual(stored.usualWeeksEpoch, 5, "epoch raised");
      assertEqual(stored.updatedAt, "hh-stamp", "updatedAt untouched");

      await handleHouseholdWritten(store.db, HID, before, left);
      assertEqual((store.docs.get(hh) as Doc).usualWeeksEpoch, 5, "the retry does not raise it again");

      store.seed(hh, household([A, B], { usualWeeks: usual, usualWeeksEpoch: 4 }));
      await handleHouseholdWritten(store.db, HID, before, left);
      assertEqual(json((store.docs.get(hh) as Doc).usualWeeks), json(usual), "a member who is back is kept");
    },
  },
  {
    name: "trigger: a late retry keeps the stamp of a leaver who has rejoined, and a gone household is not written",
    fn: async () => {
      const store = new WeeksStore();
      const hh = `households/${HID}`;
      const stale = household([A], { pantryMergedBy: { [B]: "old-stamp" } });
      store.seed(hh, household([A, B], { pantryMergedBy: { [B]: "new-stamp" } }));

      await handleHouseholdWritten(store.db, HID, household([A, B]), stale);

      assertEqual(json((store.docs.get(hh) as Doc).pantryMergedBy), json({ [B]: "new-stamp" }), "rejoined member's stamp kept");
      assertEqual(store.updates.filter((u) => u.path === hh).length, 0, "no write to the household");

      store.docs.delete(hh);
      await handleHouseholdWritten(store.db, HID, household([A, B]), stale);

      assertEqual(store.txReads.filter((p) => p === hh).length, 4, "each of the two scrubs re-read the household both times");
      assertEqual(store.updates.filter((u) => u.path === hh).length, 0, "a gone household is not written");
    },
  },
  {
    name: "trigger: past the scan cap the newest weeks are scrubbed and the oldest left",
    fn: async () => {
      const store = new WeeksStore();
      const extra = 5;
      for (let i = 0; i < WEEK_SCAN_CAP + extra; i++) {
        store.seed(`households/${HID}/weeks/k${String(i).padStart(5, "0")}`, week());
      }

      await handleHouseholdWritten(store.db, HID, household([A, B]), household([A]));

      assertEqual(store.updates.length, WEEK_SCAN_CAP, "one write per week inside the cap");
      const newest = store.docs.get(`households/${HID}/weeks/k${String(WEEK_SCAN_CAP + extra - 1).padStart(5, "0")}`) as Doc;
      assertEqual(json(newest.awayBySlot), json({ tue: { middag: [] } }), "newest week scrubbed");
      const oldest = store.docs.get(`households/${HID}/weeks/k00000`) as Doc;
      assertEqual(json(oldest.awayBySlot), json({ tue: { middag: [B] } }), "oldest week past the cap untouched");
    },
  },
  {
    name: "trigger: a client edit landing between the page read and the transaction is kept",
    fn: async () => {
      const store = new WeeksStore();
      const path = `households/${HID}/weeks/2026-W50`;
      store.seed(path, week());
      store.beforeTx = () => {
        const doc = store.docs.get(path) as Doc;
        (doc.presenceBySlot as Record<string, Doc>).tue = { lunch: [A] };
        doc.revId = "rev-client";
        store.beforeTx = undefined;
      };

      await handleHouseholdWritten(store.db, HID, household([A, B]), household([A]));

      const stored = store.docs.get(path) as Doc;
      assertEqual(json(stored.presenceBySlot), json({ mon: { middag: [A, C], lunch: [] }, tue: { lunch: [A] } }), "client edit kept");
      assertEqual(stored.baseRevId, "rev-client", "baseRevId is the revId the transaction read");
    },
  },
  {
    name: "trigger: a delete that runs after the household was re-created leaves its weeks",
    fn: async () => {
      const store = new WeeksStore();
      store.seed(`households/${HID}`, household([A]));
      store.seed(`households/${HID}/weeks/2026-W50`, week());
      store.seed("conversations/c1", { participantIds: [A, B], householdId: HID });

      await handleHouseholdWritten(store.db, HID, household([A, B], { conversationId: "c1" }), undefined);

      assertEqual(store.docs.has(`households/${HID}/weeks/2026-W50`), true, "the new household's week kept");
      assertEqual((store.docs.get("conversations/c1") as Doc).householdId, HID, "chat link kept");
    },
  },
];

runTests("Hushållet del 1 — onHouseholdWritten", cases);
