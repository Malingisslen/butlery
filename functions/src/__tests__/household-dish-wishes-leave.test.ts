/**
 * Hushållet del 6 — a member who leaves a household is taken off its dish
 * wishes (`scrubDepartedFromDishWishes`, `family/household-dish-wish-scrub.ts`).
 *
 * - The leaver comes off `votedInBy` and `contributorUserIds`, a
 *   `proposedBy` naming them becomes null, and other members stay.
 * - A wish whose only heart was the leaver's is deleted; a child's heart
 *   keeps it.
 * - A wish of the leaver's own recipe is deleted, whoever wished it.
 * - Every page is walked, a retry writes nothing, `updatedAt` is never
 *   written, and another household's wishes are untouched.
 * - No departed member, no read.
 * - The transaction plans from its own read, so a heart added after the page
 *   read is kept.
 *
 * The store double below is local: it models only the verbs the helper calls.
 *
 * Run with: npx ts-node src/__tests__/household-dish-wishes-leave.test.ts
 */

import { Firestore } from "firebase-admin/firestore";
import { runTests, assertEqual, UnitCase } from "./_unit-runner";
import {
  DISH_WISH_PAGE_SIZE,
  scrubDepartedFromDishWishes,
} from "../family/household-dish-wish-scrub";

type Doc = Record<string, unknown>;

function json(v: unknown): string {
  return JSON.stringify(v);
}

const HID = "hh-1";
const A = "adult-a";
const B = "leaver-b";
const C = "teen-c";

function wish(owner: string, proposer: string, over: Doc = {}): Doc {
  return {
    recipeId: "r1",
    recipeOwnerId: owner,
    recipeTitle: "Soppa",
    proposedBy: proposer,
    votedInBy: [proposer],
    forProfileIds: [],
    contributorUserIds: [proposer],
    createdAt: "created-stamp",
    updatedAt: "updated-stamp",
    ...over,
  };
}

class WishStore {
  readonly docs = new Map<string, Doc>();
  reads = 0;
  writes = 0;
  /** Runs as a transaction starts: a client write that lands after the page read. */
  beforeTx: (() => void) | undefined;

  seed(path: string, data: Doc): void {
    this.docs.set(path, JSON.parse(JSON.stringify(data)));
  }

  private snap(path: string) {
    const stored = this.docs.get(path);
    const data = stored === undefined ? undefined : (JSON.parse(JSON.stringify(stored)) as Doc);
    return {
      id: path.split("/").pop() as string,
      exists: data !== undefined,
      ref: { path },
      data: () => data,
    };
  }

  collection(path: string): any { // eslint-disable-line @typescript-eslint/no-explicit-any
    const children = () =>
      [...this.docs.keys()]
        .filter((p) => p.startsWith(`${path}/`) && p.split("/").length === path.split("/").length + 1)
        .sort();
    const query = (limit: number | null, after: string | null): unknown => ({
      limit: (n: number) => query(n, after),
      startAfter: (s: { ref: { path: string } }) => query(limit, s.ref.path),
      get: async () => {
        let paths = children();
        if (after !== null) paths = paths.filter((p) => p > after);
        if (limit !== null) paths = paths.slice(0, limit);
        this.reads += Math.max(1, paths.length);
        const docs = paths.map((p) => this.snap(p));
        return { size: docs.length, empty: docs.length === 0, docs };
      },
    });
    return {
      doc: (id: string) => ({ collection: (name: string) => this.collection(`${path}/${id}/${name}`) }),
      orderBy: () => query(null, null),
    };
  }

  async runTransaction<T>(fn: (tx: unknown) => Promise<T>): Promise<T> {
    const pending: (() => void)[] = [];
    const tx = {
      get: async (ref: { path: string }) => {
        this.reads++;
        return this.snap(ref.path);
      },
      update: (ref: { path: string }, data: Doc) => void pending.push(() => {
        const current = this.docs.get(ref.path);
        if (current === undefined) throw new Error(`update on missing ${ref.path}`);
        this.docs.set(ref.path, { ...current, ...JSON.parse(JSON.stringify(data)) });
      }),
      delete: (ref: { path: string }) => void pending.push(() => {
        this.docs.delete(ref.path);
      }),
    };
    this.beforeTx?.();
    const result = await fn(tx);
    for (const w of pending) {
      w();
      this.writes++;
    }
    return result;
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

const base = `households/${HID}/dish_wishes`;

const cases: UnitCase[] = [
  {
    name: "leave: the leaver comes off hearts and contributors, proposedBy becomes null, others stay",
    fn: async () => {
      const store = new WishStore();
      store.seed(`${base}/${A}_r1`, wish(A, B, { votedInBy: [B, A], contributorUserIds: [B, A] }));
      store.seed(`${base}/${C}_r2`, wish(C, C, { recipeId: "r2", votedInBy: [C, B], contributorUserIds: [C, B] }));

      await scrubDepartedFromDishWishes(store.db, HID, [B]);

      assertEqual(
        json(store.docs.get(`${base}/${A}_r1`)),
        json(wish(A, B, { proposedBy: null, votedInBy: [A], contributorUserIds: [A] })),
        "the leaver's proposal stays for A, without B; updatedAt as stored",
      );
      assertEqual(
        json(store.docs.get(`${base}/${C}_r2`)),
        json(wish(C, C, { recipeId: "r2", votedInBy: [C], contributorUserIds: [C] })),
        "B's heart on C's wish comes off; C stays the proposer",
      );
    },
  },
  {
    name: "leave: a wish with no heart left is deleted, a child's heart keeps one",
    fn: async () => {
      const store = new WishStore();
      store.seed(`${base}/${A}_r1`, wish(A, B));
      store.seed(`${base}/${A}_r2`, wish(A, B, { recipeId: "r2", votedInBy: [], forProfileIds: ["child-1"] }));

      const counts = await scrubDepartedFromDishWishes(store.db, HID, [B]);

      assertEqual(store.docs.has(`${base}/${A}_r1`), false, "B's sole heart: deleted");
      assertEqual(
        json(store.docs.get(`${base}/${A}_r2`)),
        json(wish(A, B, { recipeId: "r2", votedInBy: [], forProfileIds: ["child-1"], proposedBy: null, contributorUserIds: [] })),
        "a child's heart keeps the wish",
      );
      assertEqual(json(counts), json({ scanned: 2, updated: 1, deleted: 1 }), "counts");
    },
  },
  {
    name: "leave: a wish of the leaver's recipe is deleted, whoever wished it",
    fn: async () => {
      const store = new WishStore();
      store.seed(`${base}/${B}_r1`, wish(B, A, { votedInBy: [A, C], contributorUserIds: [A, C] }));

      await scrubDepartedFromDishWishes(store.db, HID, [B]);

      assertEqual(store.docs.has(`${base}/${B}_r1`), false, "deleted");
    },
  },
  {
    name: "leave: every page is walked, a retry writes nothing, another household is untouched",
    fn: async () => {
      const store = new WishStore();
      const total = DISH_WISH_PAGE_SIZE + 4;
      for (let i = 0; i < total; i++) {
        const id = String(i).padStart(3, "0");
        store.seed(`${base}/${A}_r${id}`, wish(A, A, { recipeId: `r${id}`, votedInBy: [A, B], contributorUserIds: [A, B] }));
      }
      store.seed(`households/other/dish_wishes/${A}_r1`, wish(A, B));

      await scrubDepartedFromDishWishes(store.db, HID, [B]);

      const naming = [...store.docs.entries()]
        .filter(([p, d]) => p.startsWith(`${base}/`) && json(d).includes(`"${B}"`));
      assertEqual(naming.length, 0, "no wish on any page names B");
      assertEqual(store.writes, total, "one write per wish");
      assertEqual(
        json(store.docs.get(`households/other/dish_wishes/${A}_r1`)),
        json(wish(A, B)),
        "another household's wish untouched",
      );

      await scrubDepartedFromDishWishes(store.db, HID, [B]);
      assertEqual(store.writes, total, "a retry writes nothing");
    },
  },
  {
    name: "leave: no departed member reads nothing",
    fn: async () => {
      assertEqual(
        json(await scrubDepartedFromDishWishes(untouchable, HID, [])),
        json({ scanned: 0, updated: 0, deleted: 0 }),
        "nothing read",
      );
    },
  },
  {
    name: "leave: a heart added after the page read is kept",
    fn: async () => {
      const store = new WishStore();
      const p = `${base}/${A}_r1`;
      store.seed(p, wish(A, B));
      store.beforeTx = () => {
        store.seed(p, wish(A, B, { votedInBy: [B, C], contributorUserIds: [B, C] }));
      };

      await scrubDepartedFromDishWishes(store.db, HID, [B]);

      assertEqual(
        json(store.docs.get(p)),
        json(wish(A, B, { proposedBy: null, votedInBy: [C], contributorUserIds: [C] })),
        "planned from the transaction's read: kept for C rather than deleted",
      );
    },
  },
];

runTests("Hushållet del 6 — dish wishes when a member leaves", cases);
