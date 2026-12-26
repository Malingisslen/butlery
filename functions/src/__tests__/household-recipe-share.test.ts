/**
 * Hushållet del 3b — the pure half of shared recipe collections, and the
 * recipe trigger's household index step.
 *
 * - The index row's key list is locked, and each key is one the app's recipe
 *   serialiser writes, so a rename on either side reddens here.
 * - A row is the `core` sub-map with those keys only; a baked-in part keeps
 *   its status only.
 * - The cap keeps the most recently updated recipes and says it truncated.
 * - Readers are the adult members other than the owner; a teen or a member
 *   of unknown age is not one.
 * - The share basis: given only while the owner shares, never passed on to
 *   a new week after sharing stops, and an `owner` basis still wins.
 * - The recipe trigger marks the index before its public-copy returns, a
 *   mark that fails never throws, and a write that leaves the row as it was
 *   writes nothing.
 *
 * Run with: npx ts-node src/__tests__/household-recipe-share.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import { FieldPath, Firestore, Timestamp } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";
import { runTests, assertEqual, UnitCase } from "./_unit-runner";

if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-household-recipe-share" });
}

/* eslint-disable @typescript-eslint/no-require-imports */
const share = require("../family/household-recipe-share") as typeof import("../family/household-recipe-share");
const access = require("../family/household-recipe-access") as typeof import("../family/household-recipe-access");
const indexStore = require("../family/household-recipe-index-store") as typeof import("../family/household-recipe-index-store");
const shareStore = require("../family/household-recipe-share-store") as typeof import("../family/household-recipe-share-store");
const grantStore = require("../family/household-recipe-access-store") as typeof import("../family/household-recipe-access-store");
const sync = require("../recipes/sync-public-recipe") as typeof import("../recipes/sync-public-recipe");
/* eslint-enable @typescript-eslint/no-require-imports */

const REPO = path.resolve(__dirname, "../../..");
const json = (v: unknown) => JSON.stringify(v);
const NOW = new Date(Date.UTC(2026, 11, 9, 12));
const DAY = 24 * 60 * 60 * 1000;

function recipe(extra: Record<string, unknown> = {}, updatedAtMs = 0): Record<string, unknown> {
  return {
    core: {
      title: "Kycklinggryta",
      ingredients: ["2 dl grädde"],
      instructions: ["Koka"],
      description: "Privat anteckning",
      mealType: "Middag",
      tagResult: { generatorVersion: "2.4.6", allergenStatus: {}, lineChoices: { lines: [] } },
      updatedAt: Timestamp.fromMillis(updatedAtMs),
      ...extra,
    },
    socialData: { memberPermissions: { someone: "view" } },
  };
}

/** A db whose share update records its call or fails with [code]. */
function markDb(code?: number) {
  const calls: unknown[][] = [];
  const db = {
    collection: (name: string) => ({
      doc: (id: string) => ({
        update: async (...args: unknown[]) => {
          calls.push([`${name}/${id}`, ...args]);
          if (code !== undefined) throw Object.assign(new Error("x"), { code });
        },
      }),
    }),
  } as unknown as Firestore;
  return { db, calls };
}

/** A db for the erasure: two listed households, the first failing its update with [code]. */
function eraseDb(code: number) {
  const updated: string[] = [];
  const empty = { docs: [], size: 0 };
  const listed = ["gone", "kept"].map((id, i) => ({
    ref: {
      update: async () => {
        if (i === 0) throw Object.assign(new Error("x"), { code });
        updated.push(id);
      },
    },
  }));
  const query = { orderBy: () => query, limit: () => query, startAfter: () => query, get: async () => empty };
  const db = {
    collection: (name: string) => ({
      doc: (id: string) => ({ path: `${name}/${id}` }),
      where: () => (name === "households" ? { get: async () => ({ docs: listed, size: listed.length }) } : query),
    }),
    batch: () => ({ delete: () => undefined, commit: async () => undefined }),
  } as unknown as Firestore;
  return { db, updated };
}

const cases: UnitCase[] = [
  {
    name: "index row: the locked key list",
    fn: () => {
      assertEqual(json(share.INDEX_ROW_CORE_KEYS), json([
        "title", "ingredients", "mealType", "timeMinutes", "imageUrls", "thumbnailUrl",
        "tagResult", "tagOverrides", "embeddedParts", "ratingPoolKey", "rating",
        "ratingCount", "familyAverage", "familyRatingCount", "familyLowest",
        "lastCookedAt", "isFavorite",
      ]), "keys");
    },
  },
  {
    name: "index row: a low rating is a mark only, whoever gave it, and absent otherwise",
    fn: () => {
      const lowest = (extra: Record<string, unknown>) => {
        const core = (share.indexRowOf(recipe(extra)) as { core: Record<string, unknown> }).core;
        assertEqual("ownLatestStars" in core, false, "the owner's own stars never leave");
        return core.familyLowest;
      };
      assertEqual(json([
        lowest({ familyLowest: 1 }), lowest({ ownLatestStars: 1 }), lowest({ familyLowest: 2, ownLatestStars: 5 }),
      ]), json([2, 2, 2]), "under three is always the same mark");
      for (const extra of [{}, { familyLowest: 3 }, { familyLowest: null, ownLatestStars: 5 }, { familyLowest: "1" }]) {
        assertEqual(lowest(extra), undefined, `no mark for ${json(extra)}`);
      }
    },
  },
  {
    name: "index row: every key is one RecipeCore.toFirestore writes",
    fn: () => {
      const dart = fs.readFileSync(path.join(REPO, "lib/models/recipe_unified.dart"), "utf8");
      const start = dart.indexOf("Map<String, dynamic> _sharedContentFields()");
      const end = dart.indexOf("static const _legacyOwnerCopySuffix");
      if (start < 0 || end < start) throw new Error("serialiser not found");
      const body = dart.slice(start, end);
      const missing = share.INDEX_ROW_CORE_KEYS.filter((k) => !body.includes(`'${k}':`));
      assertEqual(json(missing), "[]", "keys the serialiser does not write");
    },
  },
  {
    name: "index row: the core keys only, parts keep their status, a flat recipe nests",
    fn: () => {
      const row = share.indexRowOf(recipe({
        embeddedParts: [{ heading: "Sås", status: "ready", sourceIngredients: ["x"] }, "junk"],
      }));
      assertEqual(json(Object.keys(row ?? {})), json(["core"]), "only core");
      const core = (row as { core: Record<string, unknown> }).core;
      assertEqual("description" in core || "instructions" in core || "updatedAt" in core, false,
        "no field outside the list");
      assertEqual(json(core.embeddedParts), json([{ status: "ready" }, null]), "status only");
      assertEqual(json(core.ingredients), json(["2 dl grädde"]), "ingredients kept");
      const flat = share.indexRowOf({ title: "Platt", description: "x" });
      assertEqual(json(flat), json({ core: { title: "Platt" } }), "flat recipe");
      assertEqual(share.indexRowOf(null), null, "no recipe, no row");
    },
  },
  {
    name: "index row: the household's own reading stays out, the ordinary tags stay",
    fn: () => {
      const tagResult = {
        coverage: 0.5,
        allergenStatus: { "mjölk": "unknown" },
        household: { answers: { zhoug: "koriander#0" }, allergenStatus: { "mjölk": "free" } },
      };
      for (const doc of [recipe({ tagResult }), { title: "Platt", tagResult }]) {
        const core = (share.indexRowOf(doc) as { core: Record<string, unknown> }).core;
        assertEqual(json(core.tagResult),
          json({ coverage: 0.5, allergenStatus: { "mjölk": "unknown" } }), "tagResult");
      }
      assertEqual("household" in tagResult, true, "the recipe itself is untouched");
    },
  },
  {
    name: "cap: the most recently updated first, ties on id, truncated past the cap",
    fn: () => {
      const candidates = Array.from({ length: share.INDEX_RECIPE_CAP + 2 }, (_, i) => ({
        id: `r${String(i).padStart(4, "0")}`,
        row: { core: { title: "t" } },
        updatedAtMs: i === 5 ? 1 : 1000,
        tagVersion: null,
      }));
      const out = share.selectIndex(candidates);
      assertEqual(out.count, share.INDEX_RECIPE_CAP, "count at the cap");
      assertEqual(out.truncated, true, "truncated");
      assertEqual("r0005" in out.recipes, false, "the oldest is left out");
      assertEqual("r0000" in out.recipes, true, "ties keep the lowest ids");
      const small = share.selectIndex(candidates.slice(0, 3));
      assertEqual(small.truncated, false, "under the cap is not truncated");
    },
  },
  {
    name: "cap: the byte budget truncates too",
    fn: () => {
      const big = "x".repeat(100_000);
      const candidates = Array.from({ length: 10 }, (_, i) => ({
        id: `r${i}`, row: { core: { title: big } }, updatedAtMs: i, tagVersion: null,
      }));
      const out = share.selectIndex(candidates);
      assertEqual(out.count, 6, "six 100 kB rows fit in 700 kB");
      assertEqual(out.truncated, true, "truncated");
      assertEqual("r9" in out.recipes && !("r0" in out.recipes), true, "newest kept");
    },
  },
  {
    name: "versions: numeric compare, newest wins, null is oldest",
    fn: () => {
      assertEqual(share.compareVersions("2.4.10", "2.4.9"), 1, "numeric");
      assertEqual(share.compareVersions("2.4", "2.4.0"), 0, "missing part is 0");
      assertEqual(share.newerVersion(null, "2.4.6"), "2.4.6", "null older");
      assertEqual(share.tagVersionOf(recipe({ tagResult: { generatorVersion: "outdated" } })), null,
        "a marker is not a version");
    },
  },
  {
    name: "readers: adults other than the owner, in households the owner is in",
    fn: () => {
      const households = new Map([
        ["h1", { memberUserIds: ["owner", "adult", "teen", "unknown"] }],
        ["h2", { memberUserIds: ["adult", "flagged"] }],
        ["h3", { memberUserIds: ["owner", "flagged"] }],
      ]);
      const users = new Map<string, Record<string, unknown> | undefined>([
        ["adult", { birthYear: 1990 }],
        ["teen", { birthYear: 2011, isMinor: false }],
        ["unknown", undefined],
        ["flagged", { isMinor: false }],
      ]);
      const out = share.shareReaders("owner", households, users, NOW);
      assertEqual(json(out.householdIds), json(["h1", "h3"]), "h2 dropped: owner not a member");
      assertEqual(json(out.readers), json({ h1: ["adult"], h3: ["flagged"] }), "per household");
      assertEqual(json(out.readerIds), json(["adult", "flagged"]), "union");
    },
  },
  {
    name: "share basis: another member's dish opens only while the owner shares",
    fn: () => {
      const change = {
        householdId: "h1", weekKey: "2026-W51", ownerId: "o", members: ["o", "a"],
        inLiveWeek: true, addedByOwner: false,
      };
      const off = access.applyWeekChange({}, change, NOW.getTime());
      assertEqual(json(off), "{}", "not sharing: no basis");
      const on = access.applyWeekChange({}, { ...change, ownerShares: true }, NOW.getTime());
      assertEqual(on.h1?.weeks["2026-W51"], "share", "sharing: share basis");
      const notMember = access.applyWeekChange({}, { ...change, members: ["a"], ownerShares: true }, NOW.getTime());
      assertEqual(json(notMember), "{}", "an owner outside the household gives nothing");
    },
  },
  {
    name: "share basis: owner wins when inherited, and share is not passed on after sharing stops",
    fn: () => {
      const stored = { h1: { weeks: { "2026-W50": "owner" as const, "2026-W51": "share" as const }, readers: ["a"] } };
      const base = {
        householdId: "h1", weekKey: "2026-W52", ownerId: "o", members: ["o", "a"],
        inLiveWeek: true, addedByOwner: false,
      };
      const sharing = access.applyWeekChange(stored, { ...base, ownerShares: true }, NOW.getTime());
      assertEqual(sharing.h1.weeks["2026-W52"], "owner", "owner inherited over share");
      const onlyShare = { h1: { weeks: { "2026-W51": "share" as const }, readers: ["a"] } };
      const stopped = access.applyWeekChange(onlyShare, { ...base, ownerShares: false }, NOW.getTime());
      assertEqual(stopped.h1.weeks["2026-W52"], undefined, "share not inherited once off");
      const still = access.applyWeekChange(onlyShare, { ...base, ownerShares: true }, NOW.getTime());
      assertEqual(still.h1.weeks["2026-W52"], "share", "share inherited while on");
    },
  },
  {
    name: "turned off: a week's recorded share basis survives the week being saved again",
    fn: () => {
      const stored = { h1: { weeks: { "2026-W51": "share" as const }, readers: ["a"] } };
      const resaved = access.applyWeekChange(stored, {
        householdId: "h1", weekKey: "2026-W51", ownerId: "o", members: ["o", "a"],
        inLiveWeek: true, addedByOwner: false, ownerShares: false,
      }, NOW.getTime());
      assertEqual(resaved.h1?.weeks["2026-W51"], "share", "recorded basis kept");
      assertEqual(json(resaved.h1?.readers), json(["a"]), "readers kept");
    },
  },
  {
    name: "turning off: only share weeks further ahead than the window are dropped",
    fn: () => {
      const monday = access.mondayOf("2026-W50");
      const stored = {
        h1: { weeks: { "2026-W51": "share" as const, "2027-W10": "share" as const, "2027-W11": "owner" as const }, readers: ["a"] },
        h2: { weeks: { "2027-W10": "share" as const }, readers: ["a"] },
      };
      const out = access.withoutPendingShareWeeks(stored, "h1", monday);
      assertEqual(json(Object.keys(out.h1.weeks).sort()), json(["2026-W51", "2027-W11"]), "h1");
      assertEqual(json(out.h2), json(stored.h2), "another household untouched");
      const only = access.withoutPendingShareWeeks({ h1: { weeks: { "2027-W10": "share" }, readers: [] } }, "h1", monday);
      assertEqual(json(only), "{}", "an emptied household goes");
    },
  },
  {
    name: "trigger: a private recipe's write marks the index and never reaches the public sync",
    fn: async () => {
      const order: string[] = [];
      const after = recipe({ title: "Ny" });
      const photoArgs: unknown[] = [];
      await sync.handleRecipeWritten({
        markHouseholdIndex: async () => {
          order.push("mark");
          return "marked";
        },
        deleteRemovedPhotos: async (...args) => {
          order.push("photos");
          photoArgs.push(...args);
        },
        syncPublicCopy: async () => void order.push("sync"),
        syncMemberCopy: async () => undefined,
        syncInvitedCopies: async () => "none" as const,
        endLink: async () => undefined,
        endInvitedSeats: async () => undefined,
        recountSaves: async () => undefined,
      }, "o", "r1", recipe(), after);
      assertEqual(json(order), json(["mark", "photos"]), "marked, photos handled, no sync");
      assertEqual(photoArgs.slice(0, 2).join(), "o,r1", "the owner's recipe");
      assertEqual(photoArgs[2] === after, true, "the photo step gets the recipe as written");
    },
  },
  {
    name: "trigger: the mark comes first, the photos last, and a failed photo delete does not hide the public sync's error",
    fn: async () => {
      const order: string[] = [];
      const shown = recipe({ showOnProfile: true });
      let thrown = "";
      try {
        await sync.handleRecipeWritten({
          markHouseholdIndex: async () => {
            order.push("mark");
            return "marked";
          },
          deleteRemovedPhotos: async () => {
            order.push("photos");
            throw new Error("photos down");
          },
          syncPublicCopy: async () => {
            order.push("sync");
            throw new Error("storage down");
          },
          syncMemberCopy: async () => undefined,
          syncInvitedCopies: async () => "none" as const,
          endLink: async () => undefined,
          endInvitedSeats: async () => undefined,
          recountSaves: async () => undefined,
        }, "o", "r1", null, shown);
      } catch (err) {
        thrown = (err as Error).message;
      }
      assertEqual(json(order), json(["mark", "sync", "photos"]), "order");
      assertEqual(thrown, "storage down", "the sync's failure still reaches the retry");
    },
  },
  {
    name: "trigger: a failed or throwing mark runs the public step, then rejects for redelivery",
    fn: async () => {
      const shown = recipe({ showOnProfile: true });
      const run = async (mark: () => Promise<import("../family/household-recipe-index-store").MarkResult>) => {
        const order: string[] = [];
        let error: unknown = null;
        try {
          await sync.handleRecipeWritten({
            markHouseholdIndex: mark,
            deleteRemovedPhotos: async () => undefined,
            syncPublicCopy: async () => void order.push("sync"),
            syncMemberCopy: async () => undefined,
            syncInvitedCopies: async () => "none" as const,
            endLink: async () => undefined,
            endInvitedSeats: async () => undefined,
            recountSaves: async () => undefined,
          }, "o", "r1", null, shown);
        } catch (err) {
          error = err;
        }
        return { order, error };
      };
      const failed = await run(async () => "failed");
      assertEqual(json(failed.order), json(["sync"]), "failed: public step ran");
      assertEqual(failed.error instanceof sync.HouseholdIndexMarkFailedError, true, "failed: rejects");
      const threw = await run(async () => {
        throw new Error("boom");
      });
      assertEqual(json(threw.order), json(["sync"]), "throwing mark: public step ran");
      assertEqual(threw.error instanceof sync.HouseholdIndexMarkFailedError, true, "throwing mark: rejects");
      for (const result of ["not-sharing", "unchanged", "marked"] as const) {
        const ok = await run(async () => result);
        assertEqual(`${json(ok.order)} ${ok.error}`, `${json(["sync"])} null`, `${result}: resolves`);
      }
    },
  },
  {
    name: "mark: a failing share update never throws into the public sync",
    fn: async () => {
      const notFound = markDb(5);
      assertEqual(await indexStore.markHouseholdIndexDirty(notFound.db, "o", "r1", null, recipe()), "not-sharing",
        "NOT_FOUND: not a sharer");
      for (const code of [10, 4, 13, 14]) {
        const other = markDb(code);
        assertEqual(await indexStore.markHouseholdIndexDirty(other.db, "o", "r1", null, recipe()), "failed",
          `code ${code} is a failure`);
      }
      const thrower = {
        collection: () => {
          throw new Error("sync throw");
        },
      } as unknown as Firestore;
      assertEqual(await indexStore.markHouseholdIndexDirty(thrower, "o", "r1", null, recipe()), "failed",
        "a synchronous throw is a failure");
    },
  },
  {
    name: "mark: one field update on the share, without a read; an unchanged row writes nothing",
    fn: async () => {
      const ok = markDb();
      assertEqual(await indexStore.markHouseholdIndexDirty(ok.db, "o", "r.1", recipe(), recipe({ title: "Ny" })), "marked",
        "marked");
      const [docPath, field, , flag, flagValue] = ok.calls[0];
      assertEqual(docPath, "recipe_household_share/o", "the share document");
      assertEqual(field instanceof FieldPath && (field as FieldPath).isEqual(new FieldPath("dirty", "r.1")), true,
        "a dotted id is one key");
      assertEqual(`${flag}=${flagValue}`, "hasDirty=true", "flag");
      const quiet = markDb();
      assertEqual(await indexStore.markHouseholdIndexDirty(quiet.db, "o", "r1",
        recipe({ description: "a" }, 1), recipe({ description: "b" }, 2)), "unchanged", "unchanged");
      assertEqual(quiet.calls.length, 0, "a change outside the row writes nothing");
      const deleted = markDb();
      await indexStore.markHouseholdIndexDirty(deleted.db, "o", "r1", recipe(), null);
      assertEqual(deleted.calls.length, 1, "a deletion marks");
    },
  },
  {
    name: "erasure: a household deleted meanwhile does not fail the step; another error does",
    fn: async () => {
      const gone = eraseDb(5);
      const out = await shareStore.eraseUidFromRecipeShares(gone.db, "u");
      assertEqual(json(gone.updated), json(["kept"]), "the next household is still updated");
      assertEqual(out.households, 2, "both counted as listed");
      const down = eraseDb(14);
      let rejected = false;
      try {
        await shareStore.eraseUidFromRecipeShares(down.db, "u");
      } catch {
        rejected = true;
      }
      assertEqual(rejected, true, "UNAVAILABLE fails the step");
    },
  },
  {
    name: "Monday pass: both budgets fit its timeout with room for a page",
    fn: () => {
      // eslint-disable-next-line @typescript-eslint/no-require-imports
      const { activateHouseholdRecipeAccessTask } = require("../scheduled/scheduled-task-subscribers");
      const timeout = activateHouseholdRecipeAccessTask.__endpoint?.timeoutSeconds;
      const used = grantStore.ACTIVATE_BUDGET_MS + shareStore.SHARE_RECONCILE_BUDGET_MS;
      assertEqual(typeof timeout === "number" && timeout * 1000 - used >= 30_000, true,
        `timeout ${timeout}s vs ${used} ms`);
    },
  },
  {
    name: "minute pass: its budget fits drainAggregations' timeout, and a build needs less than all of it",
    fn: () => {
      // eslint-disable-next-line @typescript-eslint/no-require-imports
      const { drainAggregationsTask } = require("../scheduled/scheduled-task-subscribers");
      const timeout = drainAggregationsTask.__endpoint?.timeoutSeconds;
      assertEqual(typeof timeout === "number" && timeout * 1000 - indexStore.REFRESH_BUDGET_MS >= 30_000, true,
        `timeout ${timeout}s`);
      assertEqual(indexStore.REBUILD_RESERVE_MS < indexStore.REFRESH_BUDGET_MS, true, "reserve under the budget");
    },
  },
  {
    name: "minute pass: drainAggregations runs it among its settled drains",
    fn: () => {
      const src = fs.readFileSync(path.join(REPO, "functions/src/scheduled/maintenance-dispatchers.ts"), "utf8");
      const start = src.search(/export\s+async\s+function\s+drainAggregationsJob\(/);
      const end = start < 0 ? -1 : src.indexOf("\n}\n", start);
      const body = end < 0 ? "" : src.slice(start, end);
      const settled = /Promise\.allSettled\(\[([\s\S]*?)\]\);/.exec(body)?.[1] ?? "";
      assertEqual(/refreshDirtyIndexes\(\s*getFirestore\(\)\s*,\s*new Date\(\)\s*\)/.test(settled), true,
        "refreshDirtyIndexes(getFirestore(), new Date()) inside drainAggregations' Promise.allSettled");
    },
  },
  {
    name: "a member who came of age: the year count, not the old flag",
    fn: () => {
      const users = new Map([["a", { birthYear: 2008, isMinor: true }]]);
      const out = share.shareReaders("o", new Map([["h", { memberUserIds: ["o", "a"] }]]), users,
        new Date(NOW.getTime() + 30 * DAY));
      assertEqual(json(out.readerIds), json(["a"]), "2026 - 2008 = 18");
    },
  },
];

runTests("Hushållet del 3b: shared recipe collections (pure)", cases);
