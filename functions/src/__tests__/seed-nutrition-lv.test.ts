/**
 * Admin view, tab Näring: the Livsmedelsverket seed. Every value here is
 * invented; the real weights never enter the repository. The script must
 * refuse a secret it cannot fully trust, name no value in its error, and
 * count the stored document after writing it.
 *
 * Run with: npx ts-node src/__tests__/seed-nutrition-lv.test.ts
 */

import type { Firestore } from "firebase-admin/firestore";
import { LV_DOC_PATH, LvSeedError, parseLvRefs, reportCode, seedLvRefs } from "../admin/seed-nutrition-lv";
import { FakeFirestore } from "./_fake-firestore";
import { assertEqual, runTests, UnitCase } from "./_unit-runner";

function row(i: number, over: Record<string, unknown> = {}) {
  return {
    ingredient_id: `fake-food-${i}`,
    source: "lv",
    source_id: `lv${900 + i}`,
    source_name: `Påhittad, rå, ${i}`,
    approx: i % 2 ? "1" : "",
    unit: i % 3 ? "dl" : "st",
    grams: `${10 + i}.0`,
    variant: "",
    ...over,
  };
}

const rows = (n: number) => Array.from({ length: n }, (_, i) => row(i));
const b64 = (value: unknown) => Buffer.from(JSON.stringify(value), "utf8").toString("base64");

function refusal(raw: string | undefined, expected = 3): string {
  try {
    parseLvRefs(raw, expected);
  } catch (err) {
    if (!(err instanceof LvSeedError)) throw new Error(`not an LvSeedError: ${String(err)}`);
    return err.message;
  }
  throw new Error("accepted a secret it should refuse");
}

const cases: UnitCase[] = [
  {
    name: "a well-formed secret becomes one ref per ingredient",
    fn: () => {
      const refs = parseLvRefs(b64(rows(3)), 3);
      assertEqual(Object.keys(refs).join(","), "fake-food-0,fake-food-1,fake-food-2", "keys");
      assertEqual(JSON.stringify(refs["fake-food-1"]), JSON.stringify({
        name: "Påhittad, rå, 1", sourceId: "lv901", unit: "dl", grams: 11, approx: true,
      }), "ref");
      assertEqual(refs["fake-food-0"].unit, "st", "st unit");
      assertEqual(refs["fake-food-0"].approx, false, "empty approx is exact");
    },
  },
  {
    name: "an id with spaces and Swedish letters is kept as written",
    fn: () => {
      const refs = parseLvRefs(b64([row(0), row(1), row(2, { ingredient_id: "namn-påhittad lök" })]), 3);
      assertEqual(refs["namn-påhittad lök"]?.sourceId, "lv902", "id kept");
    },
  },
  {
    name: "the default count is 103",
    fn: () => {
      assertEqual(Object.keys(parseLvRefs(b64(rows(103)))).length, 103, "103 accepted");
      assertEqual(refusal(b64(rows(102)), 103), "count-102", "102 refused");
    },
  },
  {
    name: "a missing, empty or non-JSON secret is refused",
    fn: () => {
      assertEqual(refusal(undefined), "missing-secret", "undefined");
      assertEqual(refusal(""), "missing-secret", "empty");
      assertEqual(refusal("ingredient_id,source\nx,lv"), "not-base64", "csv");
      assertEqual(refusal(JSON.stringify(rows(3))), "not-base64", "plain JSON");
      assertEqual(refusal(Buffer.from("[{oops").toString("base64")), "not-json", "broken JSON");
      assertEqual(refusal(b64({})), "not-a-list", "object");
    },
  },
  {
    name: "each malformed column is refused by its own code",
    fn: () => {
      const bad = (over: Record<string, unknown>) => b64([row(0), row(1), row(2, over)]);
      assertEqual(refusal(bad({ ingredient_id: "a/b" })), "row-2-ingredient_id", "slash in id");
      assertEqual(refusal(bad({ ingredient_id: " lök" })), "row-2-ingredient_id", "leading space");
      assertEqual(refusal(bad({ ingredient_id: "lök " })), "row-2-ingredient_id", "trailing space");
      assertEqual(refusal(bad({ ingredient_id: "__name__" })), "row-2-ingredient_id", "reserved id");
      assertEqual(refusal(bad({ ingredient_id: 7 })), "row-2-ingredient_id", "number id");
      assertEqual(refusal(bad({ source_id: "mvt12" })), "row-2-source_id", "source id");
      assertEqual(refusal(bad({ source_name: " " })), "row-2-source_name", "blank name");
      assertEqual(refusal(bad({ unit: "g" })), "row-2-unit", "unit");
      assertEqual(refusal(bad({ grams: "0" })), "row-2-grams", "zero grams");
      assertEqual(refusal(bad({ grams: "abc" })), "row-2-grams", "text grams");
      assertEqual(refusal(bad({ grams: null })), "row-2-grams", "null grams");
      assertEqual(refusal(bad({ approx: "yes" })), "row-2-approx", "approx");
      assertEqual(refusal(bad({ ingredient_id: "fake-food-0" })), "row-2-duplicate", "duplicate");
      assertEqual(refusal(b64([row(0), row(1), "x"])), "row-2-not-object", "not object");
    },
  },
  {
    name: "a refusal names no value from the secret",
    fn: () => {
      const secret = b64([row(0), row(1), row(2, { unit: "Hemligt namn 42" })]);
      const code = refusal(secret);
      assertEqual(code.includes("Hemligt") || code.includes("42"), false, "value echoed");
    },
  },
  {
    name: "a failure prints our code, the project refusal, or nothing from the message",
    fn: () => {
      assertEqual(reportCode(new LvSeedError("count-7")), "count-7", "own code");
      assertEqual(reportCode(new Error("Hemligt namn 42 in refs.x.grams")), "write-failed", "foreign message hidden");
      assertEqual(reportCode("Hemligt namn 42"), "write-failed", "non-error hidden");
      assertEqual(reportCode(new Error("REFUSED: --project is missing")), "REFUSED: --project is missing", "guard kept");
    },
  },
  {
    name: "the seed writes the whole document and counts it back",
    fn: async () => {
      const db = new FakeFirestore();
      db.seed(LV_DOC_PATH, { refs: { old: {} }, count: 1 });
      const refs = parseLvRefs(b64(rows(3)), 3);
      const n = await seedLvRefs(db as unknown as Firestore, refs, 3);
      assertEqual(n, 3, "count");
      const stored = db.read(LV_DOC_PATH) as { refs: Record<string, unknown>; count: number };
      assertEqual(Object.keys(stored.refs).join(","), "fake-food-0,fake-food-1,fake-food-2", "old ref replaced");
      assertEqual(stored.count, 3, "stored count");
    },
  },
  {
    name: "a short read-back fails the run",
    fn: async () => {
      const db = new FakeFirestore();
      const refs = parseLvRefs(b64(rows(3)), 3);
      let code = "";
      try {
        await seedLvRefs(db as unknown as Firestore, refs, 4);
      } catch (err) {
        code = err instanceof LvSeedError ? err.message : "other";
      }
      assertEqual(code, "readback-3", "read-back refusal");
    },
  },
];

void runTests("seed-nutrition-lv", cases);
