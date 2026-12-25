/**
 * The unknown-ingredient tally (`analytics/track-unmatched-ingredients.ts`):
 * names only, no link to a recipe or a user.
 *
 * Run: npx ts-node src/__tests__/track-unmatched-ingredients.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import { Timestamp } from "firebase-admin/firestore";
import { runTests, UnitCase, assertEqual } from "./_unit-runner";
import { FakeFirestore } from "./_fake-firestore";
import {
  handleRecipeWrite,
  looksPersonal,
  newlyUnknown,
  pruneUnmatchedIngredients,
  UNMATCHED_SHOWN_MIN_COUNT,
} from "../analytics/track-unmatched-ingredients";

const NOW = new Date("2026-10-31T12:00:00Z");
const YES = async () => true;
const COL = "analytics/ingredients/unmatched";

function recipe(unknowns: string[]): Record<string, unknown> {
  return { core: { title: "Kanelbullar", tagResult: { unknownIngredients: unknowns } } };
}

const cases: UnitCase[] = [
  {
    name: "a new recipe counts each of its unknown names once",
    fn: async () => {
      const f = new FakeFirestore();
      await handleRecipeWrite(f.db, undefined, recipe(["kardemummakärnor", "pärlsocker"]), NOW, YES);
      assertEqual(f.read(`${COL}/kardemummakarnor`)?.count, 1, "kardemumma");
      assertEqual(f.read(`${COL}/parlsocker`)?.count, 1, "pärlsocker");
    },
  },
  {
    name: "only the four fields are stored, with no recipe or user id",
    fn: async () => {
      const f = new FakeFirestore();
      await handleRecipeWrite(f.db, undefined, recipe(["pärlsocker"]), NOW, YES);
      const doc = f.read(`${COL}/parlsocker`)!;
      assertEqual(
        JSON.stringify(Object.keys(doc).sort()),
        JSON.stringify(["count", "firstSeenDay", "lastSeenDay", "name"]),
        "keys",
      );
      assertEqual(doc.firstSeenDay, "2026-10-31", "day precision");
    },
  },
  {
    name: "an unchanged unknown list counts nothing",
    fn: async () => {
      const f = new FakeFirestore();
      await handleRecipeWrite(f.db, recipe(["pärlsocker"]), recipe(["pärlsocker"]), NOW, YES);
      assertEqual(f.writes.length, 0, "writes");
    },
  },
  {
    name: "a retag counts only the names that are new to this recipe",
    fn: async () => {
      const f = new FakeFirestore();
      f.seed(`${COL}/parlsocker`, { name: "pärlsocker", count: 4, firstSeenDay: "2026-01-01", lastSeenDay: "2026-01-01" });
      await handleRecipeWrite(f.db, recipe(["pärlsocker"]), recipe(["pärlsocker", "mandelmassa"]), NOW, YES);
      assertEqual(f.read(`${COL}/parlsocker`)?.count, 4, "kept");
      assertEqual(f.read(`${COL}/mandelmassa`)?.count, 1, "new");
    },
  },
  {
    name: "a name that leaves and comes back is counted again (accepted: count is a ranking signal)",
    fn: () => {
      assertEqual(newlyUnknown(recipe([]), recipe(["pärlsocker"])).join(), "pärlsocker", "re-entry");
    },
  },
  {
    name: "whole recipe rows are not counted: a lookup that failed, and rows that hold an amount",
    fn: async () => {
      const f = new FakeFirestore();
      for (const generatorVersion of ["lookup_timeout", "lookup_error"]) {
        const tagResult = { generatorVersion, unknownIngredients: ["mjölk", "salt"] };
        await handleRecipeWrite(f.db, undefined, { core: { tagResult } }, NOW, YES);
      }
      await handleRecipeWrite(f.db, undefined, recipe(["2 dl mjölk 3 ägg", "½ dl zhoug"]), NOW, YES);
      assertEqual(f.childPaths(COL).length, 0, "names");
      const tagResult = { generatorVersion: "2.4.20", unknownIngredients: ["zhoug"] };
      await handleRecipeWrite(f.db, undefined, { core: { tagResult } }, NOW, YES);
      assertEqual(f.childPaths(COL).length, 1, "an ordinary result still counts");
    },
  },
  {
    name: "a deleted recipe writes nothing",
    fn: async () => {
      const f = new FakeFirestore();
      await handleRecipeWrite(f.db, recipe(["pärlsocker"]), undefined, NOW, YES);
      assertEqual(f.writes.length, 0, "writes");
    },
  },
  {
    name: "an existing name keeps its first day and display name, and loses any recipe ids",
    fn: async () => {
      const f = new FakeFirestore();
      f.seed(`${COL}/parlsocker`, {
        name: "Pärlsocker",
        count: 2,
        firstSeenDay: "2026-01-01",
        lastSeenDay: "2026-01-01",
        exampleRecipes: ["r1", "r2"],
      });
      await handleRecipeWrite(f.db, undefined, recipe(["pärlsocker"]), NOW, YES);
      const doc = f.read(`${COL}/parlsocker`)!;
      assertEqual(doc.count, 3, "count");
      assertEqual(doc.firstSeenDay, "2026-01-01", "first day");
      assertEqual(doc.lastSeenDay, "2026-10-31", "last day");
      assertEqual(doc.name, "Pärlsocker", "display name");
      assertEqual("exampleRecipes" in doc, false, "recipe ids removed");
    },
  },
  {
    name: "names that look personal are skipped and only counted in aggregate",
    fn: async () => {
      const f = new FakeFirestore();
      await handleRecipeWrite(
        f.db,
        undefined,
        recipe(["anna@example.com", "ring 0701234567", "https://example.com/x", "pärlsocker"]),
        NOW, YES,
      );
      assertEqual(f.childPaths(COL).join(), `${COL}/parlsocker`, "only the ingredient");
      assertEqual(f.read("analytics/ingredients")?.skippedPiiCount, 3, "skipped tally");
    },
  },
  {
    name: "looksPersonal: email, phone, personnummer, url, long digits and long text",
    fn: () => {
      for (const s of ["a@b.se", "070-123 45 67", "19900101-1234", "www.x.se", "123456", "x".repeat(61)]) {
        assertEqual(looksPersonal(s), true, s);
      }
      for (const s of ["pärlsocker", "2 dl mjölk", "vetemjöl special"]) {
        assertEqual(looksPersonal(s), false, s);
      }
    },
  },
  {
    name: "an account that may not be collected from adds nothing",
    fn: async () => {
      const f = new FakeFirestore();
      await handleRecipeWrite(f.db, undefined, recipe(["pärlsocker"]), NOW, async () => false);
      assertEqual(f.writes.length, 0, "writes");
    },
  },
  {
    name: "whether an account may be collected from is only asked when there is a new name",
    fn: async () => {
      const f = new FakeFirestore();
      let asked = 0;
      const ask = async () => {
        asked++;
        return true;
      };
      await handleRecipeWrite(f.db, recipe(["pärlsocker"]), recipe(["pärlsocker"]), NOW, ask);
      assertEqual(asked, 0, "asked");
    },
  },
  {
    name: "the weekly prune removes every name unseen for a year, common or rare",
    fn: async () => {
      const f = new FakeFirestore();
      f.seed(`${COL}/old-rare`, { name: "x", count: 1, lastSeenDay: "2025-06-01" });
      f.seed(`${COL}/old-common`, { name: "y", count: UNMATCHED_SHOWN_MIN_COUNT, lastSeenDay: "2025-06-01" });
      f.seed(`${COL}/new-rare`, { name: "z", count: 1, lastSeenDay: "2026-10-01" });
      assertEqual(await pruneUnmatchedIngredients(f.db, NOW), 2, "pruned");
      assertEqual(f.childPaths(COL).join(), `${COL}/new-rare`, "kept");
    },
  },
  {
    name: "an older document is judged by the timestamp it carries",
    fn: async () => {
      const f = new FakeFirestore();
      f.seed(`${COL}/legacy-new`, { name: "x", count: 5, lastSeen: Timestamp.fromDate(new Date("2026-09-01")) });
      f.seed(`${COL}/legacy-old`, { name: "y", count: 5, lastSeen: Timestamp.fromDate(new Date("2025-09-01")) });
      assertEqual(await pruneUnmatchedIngredients(f.db, NOW), 1, "pruned");
      assertEqual(f.childPaths(COL).join(), `${COL}/legacy-new`, "kept");
    },
  },
  {
    // The onDocumentWritten path cannot be reached without the emulator; the
    // old trigger listened on a path no recipe lives at.
    name: "the trigger listens on users/{uid}/recipes/{recipeId} for every write",
    fn: () => {
      const src = fs.readFileSync(path.resolve(__dirname, "../analytics/track-unmatched-ingredients.ts"), "utf8");
      assertEqual(/onDocumentWritten\(\s*"users\/\{uid\}\/recipes\/\{recipeId\}"/.test(src), true, "path");
    },
  },
  {
    name: "the admin list shows only names seen at least the threshold",
    fn: () => {
      const src = fs.readFileSync(path.resolve(__dirname, "../analytics/track-unmatched-ingredients.ts"), "utf8");
      assertEqual(/\.where\("count", ">=", UNMATCHED_SHOWN_MIN_COUNT\)/.test(src), true, "threshold");
    },
  },
];

runTests("track-unmatched-ingredients", cases).catch((err) => {
  console.error(err);
  process.exit(1);
});
