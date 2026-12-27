/**
 * H-84 — `onHouseholdAllergenShareWritten`
 * (`family/on-household-allergen-share-written.ts`).
 *
 * The store double is local: it models only the verbs the trigger calls and
 * counts reads. It has no isolation.
 *
 * Run with: npx ts-node src/__tests__/on-household-allergen-share-written.test.ts
 */

import { FieldValue, Firestore } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";
import { runTests, assertEqual, UnitCase } from "./_unit-runner";
import {
  RENEWAL_WAIT_MS,
  handleHouseholdAllergenShareWritten,
  onHouseholdAllergenShareWritten,
} from "../family/on-household-allergen-share-written";
import { WEEK_PAGE_SIZE } from "../family/on-household-written";

if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-on-household-allergen-share-written" });
}

type Doc = Record<string, unknown>;
const HID = "hh-1";
const WEEK = `households/${HID}/weeks/2026-W52`;
const clone = <T>(v: T): T => JSON.parse(JSON.stringify(v)) as T;

function share(allergens: string[], diets: string[] = [], over: Doc = {}): Doc {
  return {
    householdId: HID, userId: "a", trackedAllergens: allergens,
    trackedDietary: diets, consentVersion: "v3", ...over,
  };
}
/** A row in the shape `EntryVariant.toFirestore` writes. */
const choice = (reasonKey: string, entryId = "e1") => ({
  entryId, ingredientIndex: 0, lineHash: "0123456789abcdef", chosen: "margarin",
  kind: "choice", reasonKey, auto: true, personId: null,
});
function week(...keys: string[]): Doc {
  return {
    revId: "rev-old", baseRevId: "rev-older", updatedAt: "u", changedBy: "x",
    entries: [
      { id: "e1", recipeTitle: "Kaka", recipeId: "r1", recipeOwnerId: "b", cookId: "a" },
      { id: "e2", recipeTitle: "Gryta", recipeId: "r2", recipeOwnerId: "b" },
    ],
    ...(keys.length > 0 ? { variants: keys.map((k) => choice(k)) } : {}),
  };
}
/** "smör eller margarin": butter carries mjolk, laktos and breaks vegansk. */
function cake(over: Doc = {}): Doc {
  return {
    core: {
      tagResult: {
        lineChoices: {
          lines: [{
            index: 0, hash: "0123456789abcdef",
            alternatives: [
              { name: "smör", allergens: ["laktos", "mjolk"], diets: ["vegansk"], known: true },
              { name: "margarin", allergens: ["soja"], diets: [], known: true },
            ],
          }],
          freeAllergens: ["laktos", "mjolk", "soja", "notter"], freeDiets: ["vegansk"],
          ...over,
        },
      },
    },
  };
}
const RECIPE = "users/b/recipes/r1";

class Store {
  readonly docs = new Map<string, Doc>([
    [`households/${HID}`, { memberUserIds: ["a", "b", "c"] }],
  ]);
  readonly readPaths: string[] = [];
  reads = 0;
  writes = 0;
  failOn: string | undefined;
  beforeTx: (() => void) | undefined;

  private snap(path: string) {
    const stored = this.docs.get(path);
    const data = stored === undefined ? undefined : clone(stored);
    return { id: path.split("/").pop(), ref: { path }, exists: data !== undefined, data: () => data };
  }

  collection(path: string): any { // eslint-disable-line @typescript-eslint/no-explicit-any
    const depth = path.split("/").length + 1;
    const query = (
      keep: (d: Doc) => boolean, desc: boolean, after: string | null, limit: number,
    ): unknown => ({
      where: (f: string, _op: string, v: unknown) => query((d) => d[f] === v, desc, after, limit),
      orderBy: (_f: unknown, dir: string) => query(keep, dir === "desc", after, limit),
      startAfter: (s: { ref: { path: string } }) => query(keep, desc, s.ref.path, limit),
      limit: (n: number) => query(keep, desc, after, n),
      get: async () => {
        if (this.failOn === path) throw new Error("read failed");
        let paths = [...this.docs.keys()]
          .filter((p) => p.startsWith(`${path}/`) && p.split("/").length === depth)
          .filter((p) => keep(this.docs.get(p) as Doc)).sort();
        if (desc) paths.reverse();
        if (after !== null) paths = paths.filter((p) => (desc ? p < after : p > after));
        paths = paths.slice(0, limit);
        this.reads += Math.max(1, paths.length);
        return { size: paths.length, docs: paths.map((p) => this.snap(p)) };
      },
    });
    return {
      doc: (id: string) => ({
        path: `${path}/${id}`,
        get: async () => {
          this.reads++;
          return this.snap(`${path}/${id}`);
        },
        collection: (name: string) => this.collection(`${path}/${id}/${name}`),
      }),
      ...(query(() => true, false, null, Infinity) as object),
    };
  }

  async runTransaction<T>(fn: (tx: unknown) => Promise<T>): Promise<T> {
    this.beforeTx?.();
    return fn({
      get: async (ref: { path: string }) => {
        this.reads++;
        this.readPaths.push(ref.path);
        return this.snap(ref.path);
      },
      update: (ref: { path: string }, data: Doc) => {
        const doc = this.docs.get(ref.path) as Doc;
        for (const [k, v] of Object.entries(data)) {
          if (v instanceof FieldValue) delete doc[k];
          else doc[k] = clone(v);
        }
        this.writes++;
      },
    });
  }

  keys(path = WEEK): string {
    const rows = this.docs.get(path)?.variants as { reasonKey: string }[] | undefined;
    return rows === undefined ? "(no field)" : rows.map((v) => v.reasonKey).join(",");
  }
}

async function run(
  store: Store, before: Doc | undefined, after: Doc | undefined, onWait: () => void = () => undefined,
  now?: Date,
): Promise<number[]> {
  const waits: number[] = [];
  await handleHouseholdAllergenShareWritten(
    store as unknown as Firestore, before, after,
    async (ms) => { waits.push(ms); onWait(); },
    now,
  );
  return waits;
}

const cases: UnitCase[] = [
  {
    name: "a deleted share takes its allergen and diet choices off the week, and nothing else",
    fn: async () => {
      const s = new Store();
      s.docs.set(WEEK, week("mjolk", "vegansk", "gluten"));
      s.docs.set("diner_profiles/kid", { householdId: HID, allergenPreferences: { trackedAllergens: ["gluten"] } });
      const waits = await run(s, share(["mjolk"], ["vegansk"]), undefined);
      assertEqual(s.keys(), "gluten", "left");
      assertEqual(waits.join(), String(RENEWAL_WAIT_MS), "waited for a renewal");
      const doc = s.docs.get(WEEK) as Doc;
      assertEqual(doc.baseRevId as string, "rev-old", "built on the stored revision");
      assertEqual(doc.revId !== "rev-old", true, "new revision");
      assertEqual(doc.updatedAt as string, "u", "updatedAt untouched");
      const expected = week("gluten");
      assertEqual(JSON.stringify(doc.entries), JSON.stringify(expected.entries), "dishes as stored");
      assertEqual(JSON.stringify(doc.variants), JSON.stringify(expected.variants), "the other row as stored");
    },
  },
  {
    name: "a key another share holds stays, whatever its consent version",
    fn: async () => {
      const s = new Store();
      s.docs.set(WEEK, week("mjolk"));
      s.docs.set(`household_allergen_shares/${HID}_b`, share(["mjolk"], [], { userId: "b", consentVersion: "v1" }));
      await run(s, share(["mjolk"]), undefined);
      assertEqual(s.keys(), "mjolk", "kept");
      assertEqual(s.writes, 0, "no write");
    },
  },
  {
    name: "a leftover share of someone no longer a member does not keep the choice",
    fn: async () => {
      const s = new Store();
      s.docs.set(WEEK, week("mjolk"));
      s.docs.set(`household_allergen_shares/${HID}_z`, share(["mjolk"], [], { userId: "z" }));
      await run(s, share(["mjolk"]), undefined);
      assertEqual(s.keys(), "(no field)", "removed");
    },
  },
  {
    name: "a choice that also serves another person's key stays under that key",
    fn: async () => {
      for (const [allergens, diets, want] of [
        [["mjolk"], [], "mjolk"], [[], ["vegansk"], "vegansk"], [["mjolk"], ["vegansk"], "mjolk"],
        // Margarine is not free of soy, and nuts are not on the line at all.
        [["soja"], [], "(no field)"], [["notter"], [], "(no field)"],
      ] as [string[], string[], string][]) {
        const s = new Store();
        s.docs.set(WEEK, week("laktos"));
        s.docs.set(RECIPE, cake());
        s.docs.set(`household_allergen_shares/${HID}_b`, share(allergens, diets, { userId: "b" }));
        await run(s, share(["laktos"]), undefined);
        assertEqual(s.keys(), want, `${allergens}/${diets}`);
      }
    },
  },
  {
    name: "a choice is not kept when the rest of the recipe carries the other key, or the line changed",
    fn: async () => {
      for (const recipe of [cake({ freeAllergens: [] }), cake({ lines: [] }), {}]) {
        const s = new Store();
        s.docs.set(WEEK, week("laktos"));
        s.docs.set(RECIPE, recipe);
        s.docs.set(`household_allergen_shares/${HID}_b`, share(["mjolk"], [], { userId: "b" }));
        await run(s, share(["laktos"]), undefined);
        assertEqual(s.keys(), "(no field)", "removed");
      }
    },
  },
  {
    name: "a recipe whose stated owner is not a member is never read",
    fn: async () => {
      const s = new Store();
      const w = week("laktos");
      (w.entries as Doc[])[0].recipeOwnerId = "stranger";
      s.docs.set(WEEK, w);
      s.docs.set("users/stranger/recipes/r1", cake());
      s.docs.set(`household_allergen_shares/${HID}_b`, share(["mjolk"], [], { userId: "b" }));
      await run(s, share(["laktos"]), undefined);
      assertEqual(s.readPaths.join(), WEEK, "transaction reads");
      assertEqual(s.keys(), "(no field)", "removed");
    },
  },
  {
    name: "a swap, or a row of an unknown kind, stays and only loses the gone key",
    fn: async () => {
      // The recipe's owner is no member, so a choice on this dish is removed.
      for (const kind of ["swap", "later-kind"]) {
        const s = new Store();
        const w = week();
        (w.entries as Doc[])[0].recipeOwnerId = "stranger";
        const kept: Doc = { ...choice("laktos"), chosen: "2 dl havregrädde", kind, auto: false };
        const other = { ...choice("gluten"), kind: "swap" };
        w.variants = [choice("laktos"), kept, other, { ...kept, reasonKey: null }];
        s.docs.set(WEEK, clone(w));
        s.docs.set("users/stranger/recipes/r1", cake());
        s.docs.set("diner_profiles/kid", {
          householdId: HID, allergenPreferences: { trackedAllergens: ["gluten", "mjolk"] },
        });
        await run(s, share(["laktos"]), undefined);
        const bare = { ...kept, reasonKey: null };
        const doc = s.docs.get(WEEK) as Doc;
        assertEqual(JSON.stringify(doc.variants), JSON.stringify([bare, other, bare]), `${kind}: rows`);
        assertEqual(doc.baseRevId as string, "rev-old", `${kind}: built on the stored revision`);
        assertEqual(s.readPaths.join(), WEEK, `${kind}: no recipe read`);
        // The key is gone, so a retry finds nothing to do.
        await run(s, share(["laktos"]), undefined);
        assertEqual(s.writes, 1, `${kind}: a second run writes nothing`);
      }
    },
  },
  {
    name: "a row without a kind is judged as a choice: removed, or renamed to the key still held",
    fn: async () => {
      const bare = (reasonKey: string): Doc => {
        const { kind: _kind, ...rest } = choice(reasonKey);
        void _kind;
        return rest;
      };
      for (const [held, want] of [[[], undefined], [["mjolk"], [bare("mjolk")]]] as [string[], Doc[] | undefined][]) {
        const s = new Store();
        const w = week();
        w.variants = [bare("laktos")];
        s.docs.set(WEEK, w);
        s.docs.set(RECIPE, cake());
        s.docs.set(`household_allergen_shares/${HID}_b`, share(held, [], { userId: "b" }));
        await run(s, share(["laktos"]), undefined);
        assertEqual(JSON.stringify((s.docs.get(WEEK) as Doc).variants), JSON.stringify(want), `held: ${held}`);
      }
    },
  },
  {
    name: "a swap loses its key where a choice on the same dish is renamed to the key still held",
    fn: async () => {
      const s = new Store();
      const w = week("laktos");
      const swapped = { ...choice("laktos"), chosen: "2 dl havregrädde", kind: "swap" };
      w.variants = [...(w.variants as Doc[]), swapped];
      s.docs.set(WEEK, w);
      s.docs.set(RECIPE, cake());
      s.docs.set(`household_allergen_shares/${HID}_b`, share(["mjolk"], [], { userId: "b" }));
      await run(s, share(["laktos"]), undefined);
      assertEqual(JSON.stringify((s.docs.get(WEEK) as Doc).variants),
        JSON.stringify([choice("mjolk"), { ...swapped, reasonKey: null }]), "rows");
    },
  },
  {
    name: "a week whose only row is a swap keeps its `variants`, and a key still held stays on it",
    fn: async () => {
      const s = new Store();
      const w = week();
      w.variants = [{ ...choice("mjolk"), kind: "swap" }];
      s.docs.set(WEEK, w);
      s.docs.set(`household_allergen_shares/${HID}_b`, share(["mjolk"], [], { userId: "b" }));
      await run(s, share(["mjolk"]), undefined);
      assertEqual(s.keys(), "mjolk", "still held");
      s.docs.delete(`household_allergen_shares/${HID}_b`);
      await run(s, share(["mjolk"]), undefined);
      assertEqual(JSON.stringify((s.docs.get(WEEK) as Doc).variants),
        JSON.stringify([{ ...choice("mjolk"), kind: "swap", reasonKey: null }]), "kept without the key");
    },
  },
  {
    name: "a swap on one person's portion goes with its key, while one whose key is still held stays",
    fn: async () => {
      const s = new Store();
      const w = week("laktos");
      const portion = (key: string): Doc => ({
        ...choice(key), chosen: "2 dl havregrädde", kind: "portionSwap",
      });
      w.variants = [portion("laktos"), portion("mjolk")];
      s.docs.set(WEEK, w);
      s.docs.set(`household_allergen_shares/${HID}_b`, share(["mjolk"], [], { userId: "b" }));
      await run(s, share(["laktos", "mjolk"]), undefined);
      assertEqual(JSON.stringify((s.docs.get(WEEK) as Doc).variants),
        JSON.stringify([portion("mjolk")]), "rows");
    },
  },
  {
    name: "on a dish with a swap, a choice someone still needs stays though the recipe as written carries the key",
    fn: async () => {
      for (const kind of ["swap", "portionSwap"]) {
        const s = new Store();
        const w = week("laktos");
        const swapped = {
          ...choice("mjolk"), ingredientIndex: 1, chosen: "2 dl havregrädde", kind,
          reasonKey: kind === "swap" ? null : "mjolk",
        };
        w.variants = [...(w.variants as Doc[]), swapped];
        s.docs.set(WEEK, w);
        // The cream on the other row is why the recipe is not free of milk.
        s.docs.set(RECIPE, cake({ freeAllergens: [], freeDiets: [] }));
        s.docs.set(`household_allergen_shares/${HID}_b`, share(["mjolk"], [], { userId: "b" }));
        await run(s, share(["laktos"]), undefined);
        assertEqual(JSON.stringify((s.docs.get(WEEK) as Doc).variants),
          JSON.stringify([choice("mjolk"), swapped]), kind);
      }
    },
  },
  {
    name: "what a party's guests need stays on that day's middag, until the day is over",
    fn: async () => {
      const portion = { ...choice("laktos", "e2"), chosen: "2 dl havregrädde", kind: "portionSwap" };
      const start = (entry: Doc, partyNeeds: string): Store => {
        const s = new Store();
        const w = week("laktos");
        w.entries = (w.entries as Doc[]).map((e) => ({ ...e, day: "fri", slot: "middag", ...entry }));
        w.variants = [choice("laktos"), portion];
        w.partyNeeds = partyNeeds;
        s.docs.set(WEEK, w);
        s.docs.set(RECIPE, cake());
        return s;
      };
      const rows = (s: Store) => JSON.stringify((s.docs.get(WEEK) as Doc).variants);
      const before = new Date("2026-12-24T12:00:00Z");
      const kept = start({}, "thu:gluten;fri:gluten,laktos;");
      await run(kept, share(["laktos"]), undefined, undefined, before);
      assertEqual(rows(kept), JSON.stringify([choice("laktos"), portion]), "both stay for the guests");
      assertEqual(kept.writes, 0, "no write");
      const dessert = start({ slot: "ovrigt", course: "dessert" }, "fri:laktos;");
      await run(dessert, share(["laktos"]), undefined, undefined, before);
      assertEqual(dessert.writes, 0, "a party's other dishes are eaten at the middag");
      for (const slot of ["lunch", "ovrigt"]) {
        const sameDay = start({ slot }, "fri:laktos;");
        await run(sameDay, share(["laktos"]), undefined, undefined, before);
        assertEqual(sameDay.writes, 0, `the guests' needs hold for the ${slot} that day too`);
      }
      // The guests avoid milk, and the margarine helps them too.
      const renamed = start({}, "fri:mjolk;");
      await run(renamed, share(["laktos"]), undefined, undefined, before);
      assertEqual(rows(renamed), JSON.stringify([choice("mjolk")]), "the choice stays under the guests' need");
      for (const [label, s, now] of [
        ["another day's party", start({}, "sat:laktos;"), before],
        ["the lunch of another day's party", start({ slot: "lunch" }, "sat:laktos;"), before],
        ["a party that is over", start({}, "fri:laktos;"), new Date("2026-12-26T12:00:00Z")],
      ] as [string, Store, Date][]) {
        await run(s, share(["laktos"]), undefined, undefined, now);
        assertEqual(s.keys(), "(no field)", label);
      }
    },
  },
  {
    // `EntryChoiceWriter` on the phone tries them in the same order.
    name: "a need at home names the choice before a guest's, whose is over with the day",
    fn: async () => {
      const friday = new Date("2026-12-24T12:00:00Z");
      for (const [reason, home, guests, want] of [
        // The guests' key sorts first, but only they have it.
        ["notter", [["mjolk"], []], "laktos", "mjolk"],
        ["notter", [[], ["vegansk"]], "mjolk", "vegansk"],
        ["laktos", [["mjolk"], []], "laktos", "mjolk"],
        // The margarine does nothing for soy.
        ["laktos", [["soja"], []], "laktos", "laktos"],
      ] as [string, [string[], string[]], string, string][]) {
        const s = new Store();
        const w = week(reason);
        w.entries = (w.entries as Doc[]).map((e) => ({ ...e, day: "fri", slot: "middag" }));
        w.partyNeeds = `fri:${guests};`;
        s.docs.set(WEEK, w);
        s.docs.set(RECIPE, cake());
        s.docs.set(`household_allergen_shares/${HID}_b`, share(...home, { userId: "b" }));
        await run(s, share([reason]), undefined, undefined, friday);
        assertEqual(s.keys(), want, `${reason}, home ${home}, guests ${guests}`);
        const { writes } = s;
        await run(s, share([reason]), undefined, undefined, friday);
        assertEqual(s.writes, writes, "a second delivery writes nothing");
      }
    },
  },
  {
    name: "a week that always fails does not stop the older ones, and the run still fails",
    fn: async () => {
      const s = new Store();
      const older = `households/${HID}/weeks/2026-W40`;
      s.docs.set(WEEK, week("mjolk"));
      s.docs.set(older, week("mjolk"));
      let attempts = 0;
      s.beforeTx = () => {
        // The newest week comes first.
        if (attempts++ === 0) throw Object.assign(new Error(`refused at ${WEEK}`), { code: 9 });
      };
      const failure = await run(s, share(["mjolk"]), undefined).then(() => "", (err: Error) => err.message);
      assertEqual(s.keys(older), "(no field)", "the older week");
      assertEqual(s.keys(), "mjolk", "the one that failed");
      assertEqual(failure, "reasons in household weeks did not finish (code 9)", "the error");
    },
  },
  {
    name: "no log row and no error holds the key, an id or a path",
    fn: async () => {
      let out = "";
      const streams = [process.stdout, process.stderr];
      const real = streams.map((x) => x.write);
      streams.forEach((x) => { x.write = ((c: unknown) => { out += String(c); return true; }) as typeof x.write; });
      try {
        const ok = new Store();
        ok.docs.set(WEEK, week("laktos"));
        await run(ok, share(["laktos"]), undefined);
        const bad = new Store();
        bad.failOn = "diner_profiles";
        await run(bad, share(["laktos"]), undefined).catch((err: Error) => { out += `${err.message}${err.stack}`; });
      } finally {
        streams.forEach((x, i) => { x.write = real[i]; });
      }
      assertEqual(out.includes("did not finish"), true, out);
      for (const word of ["laktos", HID, "diner_profiles/", "users/"]) {
        assertEqual(out.includes(word), false, `${word}: ${out}`);
      }
    },
  },
  {
    name: "another household's share or diner does not keep the choice",
    fn: async () => {
      const s = new Store();
      s.docs.set(WEEK, week("mjolk"));
      s.docs.set("household_allergen_shares/hh-2_b", share(["mjolk"], [], { householdId: "hh-2" }));
      s.docs.set("diner_profiles/k", { householdId: "hh-2", allergenPreferences: { trackedAllergens: ["mjolk"] } });
      await run(s, share(["mjolk"]), undefined);
      assertEqual(s.keys(), "(no field)", "removed");
    },
  },
  {
    name: "a renewed consent (delete, then create) keeps the choice",
    fn: async () => {
      const s = new Store();
      s.docs.set(WEEK, week("mjolk"));
      await run(s, share(["mjolk"]), undefined, () => {
        s.docs.set(`household_allergen_shares/${HID}_a`, share(["mjolk"]));
      });
      assertEqual(s.keys(), "mjolk", "kept");
    },
  },
  {
    name: "one allergen taken off a share removes only that choice, without waiting",
    fn: async () => {
      const s = new Store();
      s.docs.set(WEEK, week("mjolk", "gluten"));
      s.docs.set(`household_allergen_shares/${HID}_a`, share(["gluten"]));
      const waits = await run(s, share(["mjolk", "gluten"]), share(["gluten"]));
      assertEqual(s.keys(), "gluten", "left");
      assertEqual(waits.length, 0, "no wait");
    },
  },
  {
    name: "a new share, an added key, an unchanged share and an empty one read nothing",
    fn: async () => {
      const s = new Store();
      s.docs.set(WEEK, week("mjolk"));
      await run(s, undefined, share(["mjolk"]));
      await run(s, share(["mjolk"]), share(["mjolk", "gluten"]));
      await run(s, share(["mjolk"]), share(["mjolk"], [], { consentVersion: "v2" }));
      const waits = await run(s, share([]), undefined);
      assertEqual(s.reads, 0, "reads");
      assertEqual(waits.length, 0, "waits");
    },
  },
  {
    name: "a second run writes nothing",
    fn: async () => {
      const s = new Store();
      s.docs.set(WEEK, week("mjolk"));
      await run(s, share(["mjolk"]), undefined);
      await run(s, share(["mjolk"]), undefined);
      assertEqual(s.writes, 1, "writes");
    },
  },
  {
    name: "a failed read of the diner profiles throws and removes nothing",
    fn: async () => {
      const s = new Store();
      s.docs.set(WEEK, week("mjolk"));
      s.failOn = "diner_profiles";
      let threw = false;
      await run(s, share(["mjolk"]), undefined).catch(() => { threw = true; });
      assertEqual(threw, true, "threw");
      assertEqual(s.keys(), "mjolk", "kept");
    },
  },
  {
    name: "an edit between the page read and the transaction is kept",
    fn: async () => {
      const s = new Store();
      s.docs.set(WEEK, week("mjolk"));
      s.beforeTx = () => {
        const doc = s.docs.get(WEEK) as Doc;
        (doc.entries as Doc[]).push({ id: "e3", recipeTitle: "Paj" });
        doc.revId = "rev-client";
      };
      await run(s, share(["mjolk"]), undefined);
      const doc = s.docs.get(WEEK) as Doc;
      assertEqual((doc.entries as Doc[]).length, 3, "the new dish");
      assertEqual(doc.baseRevId as string, "rev-client", "built on the client's revision");
      assertEqual(s.keys(), "(no field)", "removed");
    },
  },
  {
    name: "weeks past the first page are cleaned, others are not written",
    fn: async () => {
      const s = new Store();
      const path = (i: number) => `households/${HID}/weeks/w${String(i).padStart(3, "0")}`;
      for (let i = 0; i < WEEK_PAGE_SIZE + 5; i++) s.docs.set(path(i), week(i === 0 ? "mjolk" : "gluten"));
      await run(s, share(["mjolk"]), undefined);
      assertEqual(s.keys(path(0)), "(no field)", "oldest week");
      assertEqual(s.writes, 1, "writes");
    },
  },
  {
    name: "a household with no weeks left (deleted) is done without a write",
    fn: async () => {
      const s = new Store();
      await run(s, share(["mjolk"]), undefined);
      assertEqual(s.writes, 0, "writes");
    },
  },
  {
    name: "the trigger listens to the shares and is retried",
    fn: () => {
      const endpoint = (onHouseholdAllergenShareWritten as unknown as {
        __endpoint: { eventTrigger: { retry: boolean; eventFilterPathPatterns: { document: string } } };
      }).__endpoint;
      assertEqual(endpoint.eventTrigger.eventFilterPathPatterns.document,
        "household_allergen_shares/{shareId}", "path");
      assertEqual(endpoint.eventTrigger.retry, true, "retry");
    },
  },
];

void runTests("onHouseholdAllergenShareWritten (H-84)", cases);
