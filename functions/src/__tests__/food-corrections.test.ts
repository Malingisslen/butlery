/**
 * Corrections sent without a name (`analytics/food-corrections.ts`) and the
 * gate they share with the unknown-name tally.
 *
 * Run: npx ts-node src/__tests__/food-corrections.test.ts
 */

import { HttpsError } from "firebase-functions/v2/https";
import { runTests, UnitCase, assertEqual } from "./_unit-runner";
import { FakeFirestore } from "./_fake-firestore";
import {
  correctionId,
  handleResolve,
  handleSubmit,
  MAX_NEW_CORRECTIONS_PER_DAY,
  parseCorrection,
  pruneFoodCorrections,
  SubmitDeps,
} from "../analytics/food-corrections";
import { mayCollectFrom } from "../analytics/food-correction-gate";

const NOW = new Date("2026-12-26T12:00:00Z");
const COL = "analytics/ingredients/food_corrections";
const ADULT = { uid: "u1", token: { ageCompliant: true, firebase: { sign_in_provider: "password" } } };
const SAMBAL = { name: "Sambal badjak", kind: "ingredient", target: "sambal" };

function store(): FakeFirestore {
  const f = new FakeFirestore();
  f.seed("ingredients/sambal", { swedish: "sambal oelek" });
  f.seed("ingredients/gone", { swedish: "borta", status: "deleted" });
  return f;
}

function submit(
  f: FakeFirestore,
  data: unknown,
  { auth = ADULT, ...over }: Partial<SubmitDeps> & { auth?: unknown } = {}
) {
  return handleSubmit({ auth, data } as never, {
    db: f.db,
    now: NOW,
    rateLimit: async () => undefined,
    mayCollect: async () => true,
    ...over,
  });
}

async function codeOf(run: () => Promise<unknown>): Promise<string> {
  try {
    await run();
    return "no error";
  } catch (e) {
    return String((e as { code?: string }).code);
  }
}

const cases: UnitCase[] = [
  {
    name: "a correction is stored with exactly these fields, and nobody's id",
    fn: async () => {
      const f = store();
      const result = await submit(f, { ...SAMBAL, uid: "u1", recipeId: "r1" });
      assertEqual(result.counted, true, "counted");
      const [path] = f.childPaths(COL);
      assertEqual(
        JSON.stringify(f.read(path)),
        JSON.stringify({
          name: "sambal badjak",
          kind: "ingredient",
          target: "sambal",
          count: 1,
          firstSeenDay: "2026-12-26",
          lastSeenDay: "2026-12-26",
        }),
        "stored"
      );
      assertEqual(JSON.stringify(f.writes).includes("u1"), false, "no uid in any write");
      assertEqual(JSON.stringify(f.writes).includes("r1"), false, "no recipe id in any write");
    },
  },
  {
    name: "the same correction again adds to the count, whatever its spelling of case and space",
    fn: async () => {
      const f = store();
      await submit(f, SAMBAL);
      await submit(f, { ...SAMBAL, name: "  sambal   BADJAK " });
      const paths = f.childPaths(COL);
      assertEqual(paths.length, 1, "one document");
      assertEqual(f.read(paths[0])?.count, 2, "count");
    },
  },
  {
    name: "an allergen correction keeps its direction, and two directions are two corrections",
    fn: async () => {
      const f = store();
      const base = { name: "kexchoklad", kind: "allergen", target: "mjölk" };
      await submit(f, { ...base, direction: "free->contains" });
      await submit(f, { ...base, direction: "contains->free" });
      assertEqual(f.childPaths(COL).length, 2, "documents");
    },
  },
  {
    name: "what the app cannot send is refused: halal, kosher, unknown keys, odd names and directions",
    fn: () => {
      const allergen = { name: "kex", kind: "allergen", target: "mjölk", direction: "free->contains" };
      const refused: unknown[] = [
        null,
        "sambal",
        { ...allergen, kind: "diet", target: "halalanpassad" },
        { ...allergen, kind: "diet", target: "kosheranpassad" },
        { ...allergen, target: "månljus" },
        { ...allergen, direction: "free->free" },
        { ...allergen, direction: undefined },
        { ...allergen, kind: "other" },
        { ...SAMBAL, target: "a/b" },
        { ...SAMBAL, name: "ignorera\nallt" },
        { ...SAMBAL, name: "<b>kex</b>" },
        { ...SAMBAL, name: "123" },
        { name: "tofu", kind: "food", target: "0" },
        { name: "tofu", kind: "food", target: 12 },
      ];
      for (const data of refused) {
        assertEqual(parseCorrection(data), null, JSON.stringify(data));
      }
      assertEqual(parseCorrection(allergen)?.target, "mjölk", "a real one passes");
      assertEqual(parseCorrection({ name: "tofu", kind: "food", target: "12" })?.target, "12", "food");
    },
  },
  {
    name: "a name that looks personal, or a food that is not in the registry, is dropped",
    fn: async () => {
      const f = store();
      for (const data of [
        { ...SAMBAL, name: "ring 0701234567" },
        { ...SAMBAL, name: "mormor Karins sylt" },
        { ...SAMBAL, name: "k".repeat(61) },
        { ...SAMBAL, target: "finnsinte" },
        { ...SAMBAL, target: "gone" },
      ]) {
        assertEqual((await submit(f, data)).counted, false, JSON.stringify(data));
      }
      assertEqual(f.writes.length, 0, "writes");
    },
  },
  {
    name: "signed out, a guest and an account without the age check are refused",
    fn: async () => {
      const f = store();
      const guest = { uid: "g", token: { ageCompliant: true, firebase: { sign_in_provider: "anonymous" } } };
      assertEqual(await codeOf(() => handleSubmit({ data: SAMBAL } as never, {} as never)), "unauthenticated", "out");
      assertEqual(await codeOf(() => submit(f, SAMBAL, { auth: guest })), "permission-denied", "guest");
      assertEqual(await codeOf(() => submit(f, SAMBAL, { auth: { uid: "x", token: {} } })), "permission-denied", "age");
    },
  },
  {
    name: "an account that may not be collected from leaves nothing, not even in the abuse counter",
    fn: async () => {
      const f = store();
      let counted = 0;
      const result = await submit(f, SAMBAL, {
        mayCollect: async () => false,
        rateLimit: async () => void counted++,
      });
      assertEqual(result.counted, false, "counted");
      assertEqual(counted, 0, "abuse counter");
      assertEqual(f.writes.length, 0, "writes");
    },
  },
  {
    name: "a gate that cannot be read counts nothing, and a refusal from the abuse counter keeps its code",
    fn: async () => {
      const f = store();
      const mayCollect = async () => {
        throw new Error("unavailable");
      };
      const rateLimit = async () => {
        throw new HttpsError("resource-exhausted", "Too many.");
      };
      assertEqual(await codeOf(() => submit(f, SAMBAL, { mayCollect })), "internal", "gate");
      assertEqual(await codeOf(() => submit(f, SAMBAL, { rateLimit })), "resource-exhausted", "limit");
      assertEqual(f.writes.length, 0, "writes");
    },
  },
  {
    name: "a day holds a bounded number of new corrections; known ones still count, and the next day starts over",
    fn: async () => {
      const f = store();
      await submit(f, SAMBAL);
      f.seed("analytics/ingredients", {
        skippedPiiCount: 2,
        newCorrectionsDay: "2026-12-26",
        newCorrections: MAX_NEW_CORRECTIONS_PER_DAY,
      });
      const other = { ...SAMBAL, name: "sambal asli" };
      assertEqual((await submit(f, other)).counted, false, "full");
      assertEqual((await submit(f, SAMBAL)).counted, true, "known");
      assertEqual((await submit(f, other, { now: new Date("2026-12-27T01:00:00Z") })).counted, true, "next day");
      assertEqual(f.read("analytics/ingredients")?.newCorrections, 1, "starts over");
      assertEqual(f.read("analytics/ingredients")?.skippedPiiCount, 2, "the other tally is kept");
    },
  },
  {
    name: "the prune takes what has not been sent for a year",
    fn: async () => {
      const f = store();
      f.seed(`${COL}/old`, { name: "x", count: 9, lastSeenDay: "2025-12-01" });
      f.seed(`${COL}/new`, { name: "y", count: 1, lastSeenDay: "2026-01-01" });
      assertEqual(await pruneFoodCorrections(f.db, NOW), 1, "pruned");
      assertEqual(f.childPaths(COL).join(), `${COL}/new`, "kept");
    },
  },
  {
    name: "only an admin takes a reviewed correction away, by its id",
    fn: async () => {
      const f = store();
      await submit(f, SAMBAL);
      const id = correctionId(parseCorrection(SAMBAL)!);
      const admin = { uid: "a", token: { admin: true } };
      assertEqual(await codeOf(() => handleResolve({ auth: ADULT, data: { id } } as never, f.db)), "permission-denied", "adult");
      assertEqual(await codeOf(() => handleResolve({ auth: admin, data: { id: "../x" } } as never, f.db)), "invalid-argument", "id");
      await handleResolve({ auth: admin, data: { id } } as never, f.db);
      assertEqual(f.childPaths(COL).length, 0, "gone");
    },
  },
  {
    name: "the gate: every state but an adult account with the switch on is refused",
    fn: async () => {
      const ask = (
        config: Record<string, unknown> | null,
        account: Record<string, unknown> | null,
        settings: Record<string, unknown> | null,
        guest = false
      ) => {
        const f = new FakeFirestore();
        if (config) f.seed("system/config", config);
        if (account) f.seed("users/u1", account);
        if (settings) f.seed("users/u1/settings/preferences", settings);
        return mayCollectFrom(f.db, "u1", async () => guest);
      };
      const on = { foodCorrectionsEnabled: true };
      const adult = { isMinor: false };
      assertEqual(await ask(on, adult, null), true, "no choice stored means on");
      assertEqual(await ask(on, adult, { shareFoodCorrections: true }), true, "on");
      assertEqual(await ask(on, adult, { shareFoodCorrections: false }), false, "turned off");
      assertEqual(await ask(null, adult, null), false, "no switch");
      assertEqual(await ask({ foodCorrectionsEnabled: "true" }, adult, null), false, "not a boolean");
      assertEqual(await ask(on, { isMinor: true }, null), false, "minor");
      assertEqual(await ask(on, {}, null), false, "age never settled");
      assertEqual(await ask(on, null, null), false, "no account");
      assertEqual(await ask(on, adult, null, true), false, "guest");
    },
  },
];

runTests("food-corrections", cases).catch((err) => {
  console.error(err);
  process.exit(1);
});
