/**
 * Hushållet del 4: the server's port of the app's ingredient identity, the
 * merge's choice of household row, the row it writes, and the active
 * household pick.
 *
 * `fixtures/pantry-identity-vectors.json` holds the keys and units the Dart
 * `IngredientIdentity.nameKey`, `ProductMarks` and `UnitDefinitions.canonical` produced for
 * its inputs; the pairs below are `ingredient_identity_test.dart`'s.
 *
 * Run: npx ts-node src/__tests__/pantry-identity.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import { FieldValue, Timestamp } from "firebase-admin/firestore";
import { runTests, UnitCase, assertEqual } from "./_unit-runner";
import { LISTS, canonicalUnit, nameKey, productMarks, sameItem } from "../family/pantry-identity";
import { assertGuardTriggersCoverItsDartInputs } from "./_dart-guard-triggers";
import {
  PantryRowView,
  clipText,
  householdRowFrom,
  householdUpdateFor,
  pickMergeTarget,
  viewOf,
} from "../family/pantry-merge-plan";
import { pickActiveHousehold } from "../family/active-household";

const vectors = JSON.parse(fs.readFileSync(
  path.join(__dirname, "fixtures", "pantry-identity-vectors.json"), "utf8",
)) as { nameKeys: [string, string][]; productMarks: [string, string][]; units: [string, string][] };

/** The keys `householdPantryItemValid()` allows (firestore.rules). */
const RULE_KEYS = new Set(["ingredientId", "ingredientName", "quantity", "unit",
  "location", "expiryDate", "addedAt", "note", "isStaple", "previous",
  "updatedAt", "updatedBy"]);

const SAME: [string, string][] = [
  ["hackad lök", "lök"], ["tomater", "tomat"], ["Lök", "lok"],
  ["gul lök (ca 1 st)", "gul lök"], ["finhackad persilja", "persilja"],
  ["stora potatisar", "potatis"], ["Arla mellanmjölk", "mellanmjölk"],
  ["krossade tomater Mutti", "krossade tomater"], ["ICA Basic gul lök", "lök"],
  ["Zeta kapris", "kapris"], ["röd lök", "rödlök"], ["röda lökar", "rödlök"],
  ["gullök", "lök"], ["gula lökar", "lök"], ["matlök", "lök"],
  ["svarta bönor", "svart böna"], ["gul stor lök", "lök"], ["svart peppar", "peppar"],
  ["laktosbefriad grädde", "grädde (laktosfri)"], ["Oatly havredryck", "havredryck"],
  ["Planti yoghurt", "yoghurt (Planti)"],
];
const DIFFERENT: [string, string][] = [
  ["mjölk", "mjöl"], ["ägg", "äggula"], ["socker", "sock"], ["rökt lax", "lax"],
  ["soltorkade tomater", "tomater"], ["torkade tomater", "tomater"],
  ["krossade tomater", "tomat"], ["Felix ketchup", "Felix"], ["röd lök", "lök"],
  ["rödlök", "lök"], ["rödlök", "gul lök"], ["svarta bönor", "vita bönor"],
  ["röd paprika", "grön paprika"], ["mörk choklad", "ljus choklad"],
  ["vit lök", "vitlök"], ["vitpeppar", "peppar"],
  ["mjölk (laktosfri)", "mjölk"], ["Alpro yoghurt", "yoghurt"], ["pasta (glutenfri)", "pasta"],
  ["glass (mjölk- och äggfri)", "glass (äggfri)"],
  ["kaka (nöt- och glutenfri)", "kaka (glutenfri)"],
  ["glass (utan mjölk och ägg)", "glass (mjölkfri)"],
  ["glass (fri från mjölk och ägg)", "glass (mjölkfri)"],
  ["kaka (utan gluten, ägg)", "kaka (glutenfri)"],
  ["mjölk (ej laktosfri)", "laktosfri mjölk"],
  ["färs (vegofärs)", "färs"],
  ["färs (quorn)", "färs"],
  ["mjölk (ärtdryck)", "mjölk"],
  ["grädde (Planti)", "grädde"],
  ["Planti yoghurt", "yoghurt"], ["Violife ost", "ost"], ["Naturli smör", "smör"],
  ["Oatly grädde", "grädde"], ["laktosreducerad mjölk", "mjölk"],
  ["laktosreducerad mjölk", "laktosfri mjölk"], ["låglaktos mjölk", "mjölk"],
  ["grädde laktosbefriad", "grädde"],
  ["grädde (L)", "grädde"], ["sojasås (G)", "sojasås"], ["pasta, L", "pasta"],
  ["mjölk (l)", "laktosfri mjölk"], ["mjölk (L)", "laktosfri mjölk"], ["mjöl (g)", "glutenfritt mjöl"],
  ["sojasås g", "glutenfri sojasås"], ["glass (m)", "mjölkfri glass"], ["glass M", "mjölkfri glass"],
  ["pasta (mg)", "glutenfri mjölkfri pasta"], ["mjölk (L)", "lmjölk"], ["grädde (L)", "grädde (ej L)"],
  ["korv (V)", "vegansk korv"], ["korv (V)", "vegetarisk korv"], ["glass (DF)", "glass"],
  ["Lfri mjölk", "mjölk"], ["mjölk (Lfri)", "mjölk"], ["Lfritt smör", "laktosfritt smör"],
  ["pasta MG", "pasta"], ["MG pasta", "pasta"], ["(L) mjölk", "mjölk"],
  ["mjölk (LF)", "laktosfri mjölk"], ["mjölk (LF)", "mjölk"], ["choklad (NF)", "nötfri choklad"],
  ["choklad NF", "choklad"], ["glass (MF)", "mjölkfri glass"], ["glass (MF)", "glass"],
];

const ROOT = path.resolve(__dirname, "..", "..", "..");
const DART = {
  identity: path.join(ROOT, "lib/services/ingredients/ingredient_identity.dart"),
  marks: path.join(ROOT, "lib/services/ingredients/free_from_marks.dart"),
  productMarks: path.join(ROOT, "lib/services/ingredients/product_marks.dart"),
  preparation: path.join(ROOT, "lib/constants/preparation_words.dart"),
  brands: path.join(ROOT, "lib/constants/grocery_brands.dart"),
  plurals: path.join(ROOT, "lib/utils/text/swedish_pluralization.dart"),
  units: path.join(ROOT, "lib/utils/text/unit_definitions.dart"),
};

/**
 * The body of the Dart constant [name] in [file], line comments removed.
 * Assumes no string in the file holds `//` before the constant's end.
 */
function dartBody(file: string, name: string): string {
  const src = fs.readFileSync(file, "utf8").replace(/\r\n/g, "\n").replace(/\/\/[^\n]*/g, "");
  const decl = new RegExp(`static (?:const|final)[^=;]*\\b${name}\\s*=\\s*([[{])`).exec(src);
  if (decl === null) throw new Error(`${name} not found in ${file}`);
  const open = decl[1];
  const close = open === "{" ? "}" : "]";
  const start = decl.index + decl[0].length - 1;
  let depth = 0;
  for (let i = start; i < src.length; i++) {
    if (src[i] === open) depth++;
    else if (src[i] === close && --depth === 0) return src.slice(start + 1, i);
  }
  throw new Error(`${name} in ${file} is not closed`);
}

/** The string literals of a Dart set, list or map, in source order. */
function dartStrings(file: string, name: string): string[] {
  return [...dartBody(file, name).matchAll(/'([^'\\]*)'|"([^"\\]*)"/g)]
    .map((m) => m[1] ?? m[2]);
}

const flat = (m: ReadonlyMap<string, string> | ReadonlyArray<[string, string]>) =>
  [...m].flatMap(([k, v]) => [k, v]);

const row = (id: string, name: string, unit: string, quantity: number | null,
  ingredientId: string | null = null): PantryRowView =>
  ({ id, name, unit, quantity, ingredientId });

const NOW = Timestamp.fromMillis(Date.UTC(2026, 11, 16));

const cases: UnitCase[] = [
  {
    name: "nameKey gives the Dart key for every fixture input",
    fn: () => {
      if (vectors.nameKeys.length < 200) throw new Error("fixture shrank");
      const wrong = vectors.nameKeys.filter(([input, key]) => nameKey(input) !== key);
      assertEqual(JSON.stringify(wrong.slice(0, 5)), "[]", "mismatches");
    },
  },
  {
    name: "productMarks gives the Dart marks for every fixture input",
    fn: () => {
      if (vectors.productMarks.length < 80) throw new Error("fixture shrank");
      const wrong = vectors.productMarks.map(([input, marks]) => [input, marks, productMarks(input)])
        .filter(([, dart, ts]) => dart !== ts);
      assertEqual(JSON.stringify(wrong), "[]", "mismatches");
    },
  },
  {
    name: "canonicalUnit gives the Dart unit for every fixture input",
    fn: () => {
      const wrong = vectors.units.filter(([input, unit]) => canonicalUnit(input) !== unit);
      assertEqual(JSON.stringify(wrong), "[]", "mismatches");
    },
  },
  {
    name: "parity: each word list here matches the Dart one it ports, entry for entry and in order",
    fn: () => {
      const pairs: [string, string[], string[]][] = [
        ["_productStates", dartStrings(DART.identity, "_productStates"), [...LISTS.PRODUCT_STATES]],
        ["_colourStems", dartStrings(DART.identity, "_colourStems"), flat(LISTS.COLOUR_STEMS)],
        ["_sameProduct", dartStrings(DART.identity, "_sameProduct"), flat(LISTS.SAME_PRODUCT)],
        ["_notJoined", dartStrings(DART.identity, "_notJoined"), [...LISTS.NOT_JOINED]],
        ["_markWords", dartStrings(DART.marks, "_markWords"), flat(LISTS.MARK_WORDS)],
        ["_letterFreeFrom", dartStrings(DART.marks, "_letterFreeFrom"), flat(LISTS.LETTER_FREE_FROM)],
        ["_notLetterCodes", dartStrings(DART.marks, "_notLetterCodes"), [...LISTS.NOT_LETTER_CODES]],
        ["_joinedFoods", dartStrings(DART.marks, "_joinedFoods"), [...LISTS.JOINED_FOODS]],
        ["_saidAfterM", dartStrings(DART.marks, "_saidAfterM"), [...LISTS.SAID_AFTER_M]],
        ["_plantBrand", dartStrings(DART.marks, "_plantBrand"), [...LISTS.PLANT_BRANDS]],
        ["_anySort", dartStrings(DART.marks, "_anySort"), [...LISTS.ANY_SORT]],
        ["_purpose", dartStrings(DART.marks, "_purpose"), [...LISTS.PURPOSE]],
        ["_saysWhich", dartStrings(DART.marks, "_saysWhich"), [...LISTS.SAYS_WHICH]],
        ["_swedish", dartStrings(DART.marks, "_swedish"), flat(LISTS.ENGLISH_FREE_OF)],
        ["_brands", dartStrings(DART.brands, "_brands"), [...LISTS.BRANDS]],
        ["irregularPlurals", dartStrings(DART.plurals, "irregularPlurals"), flat(LISTS.IRREGULAR_PLURALS)],
        ["_shortForms", dartStrings(DART.units, "_shortForms"), flat(LISTS.UNIT_SHORT_FORMS)],
      ];
      for (const [name, dart, ts] of pairs) {
        assertEqual(JSON.stringify(ts), JSON.stringify(dart), name);
      }
    },
  },
  {
    name: "parity: the removable words are PreparationWords.all, the five sets it joins, in order",
    fn: () => {
      const parts = [...dartBody(DART.preparation, "all").matchAll(/\.\.\.(\w+)/g)].map((m) => m[1]);
      assertEqual(JSON.stringify(parts), JSON.stringify([
        "preparationStates", "sizeDescriptors", "typeDescriptors",
        "colorDescriptors", "alternativeConjunctions",
      ]), "the sets `all` joins");
      assertEqual(
        dartBody(DART.preparation, "all").replace(/\s+/g, "").replace(/,$/, ""),
        parts.map((p) => `...${p}`).join(","),
        "`all` holds nothing but those spreads",
      );
      const dart = [...new Set(parts.flatMap((p) => dartStrings(DART.preparation, p)))];
      assertEqual(JSON.stringify([...LISTS.REMOVABLE_WORDS]), JSON.stringify(dart), "REMOVABLE_WORDS");
    },
  },
  {
    name: "parity: CI re-runs this suite when one of the Dart files it reads changes",
    fn: () => {
      const misses: string[] = [];
      assertGuardTriggersCoverItsDartInputs(ROOT, Object.values(DART),
        (name, ok, reason) => {
          if (!ok) misses.push(`${name}: ${reason ?? ""}`);
        });
      assertEqual(JSON.stringify(misses), "[]", "trigger misses");
    },
  },
  {
    name: "the app's same-ingredient pairs are one item, its different pairs are not",
    fn: () => {
      for (const [a, b] of SAME) assertEqual(sameItem(a, null, b, null), true, `${a} / ${b}`);
      for (const [a, b] of DIFFERENT) assertEqual(sameItem(a, null, b, null), false, `${a} / ${b}`);
    },
  },
  {
    name: "sameItem: the same id joins different names; an id on one side only does not",
    fn: () => {
      assertEqual(sameItem("rödlök", "onion", "lök", "onion"), true, "same id");
      assertEqual(sameItem("rödlök", "onion", "lök", null), false, "one id");
      assertEqual(sameItem("bringa", "beef-brisket", "bringa", "lamb-brisket"), true,
        "different ids, same name");
      assertEqual(sameItem("mjölk (laktosfri)", "milk", "mjölk", "milk"), false,
        "same id, but one is lactose-free");
      assertEqual(sameItem("veganmajonnäs", "mayonnaise", "majonnäs", "mayonnaise"), false,
        "same id, but one is vegan in a joined word");
      assertEqual(sameItem("Alpro yoghurt med mandel", "yoghurt", "yoghurt", "yoghurt"), false,
        "same id, but one is a plant brand");
      for (const [marked, other] of [
        ["grädde L, vispad", "grädde"], ["sojasås G, mörk", "sojasås"],
        ["grädde L; ekologisk", "grädde"], ["pasta L G", "pasta G"], ["pasta L & G", "pasta G"],
        ["pasta L, G", "pasta G"], ["pasta L/G", "pasta G"], ["pasta L och G", "pasta (G)"],
        ["pasta M.G.", "pasta G"], ["ost L riven", "ost"], ["ost M riven", "ost"],
        ["grädde laktosfri,vispad", "grädde"], ["ost GF,riven", "ost"], ["ägg L, G", "ägg"],
        ["Lgrädde", "grädde"], ["Lgrädde", "laktosfri grädde"], ["lmjölk", "laktosfri mjölk"],
        ["Gmajsmjöl", "majsmjöl"], ["glass M ekologisk", "glass"], ["pasta (MG)", "pasta"],
        ["pasta (MG)", "pasta (G)"], ["glass m ekologisk, mörk choklad", "mjölkfri glass"],
        ["glass m ekologisk och mörk choklad", "mjölkfri glass"],
        ["yoghurt m svensk, flytande honung", "mjölkfri yoghurt"],
        ["yoghurt m naturell, rostad müsli", "mjölkfri yoghurt"],
        ["glass m mörk choklad", "mjölkfri glass"],
        ["mjölk (l)", "laktosfri mjölk"], ["mjölk (l)", "mjölk"], ["mjöl (g)", "glutenfritt mjöl"],
        ["Lfri mjölk", "mjölk"], ["mjölk (Lfri)", "mjölk"], ["Lfri mjölk", "laktosfri mjölk"],
        ["Lfri mjölk", "mjölk (L)"], ["Lfree milk", "laktosfri milk"], ["Gfri pasta", "pasta"],
        ["Mfri glass", "glass"], ["pasta MG", "pasta"], ["400 g MG pasta", "pasta"],
        ["LF mjölk", "laktosfri mjölk"], ["LF mjölk", "mjölk"], ["mjölk (LF)", "mjölk (ej LF)"],
        ["choklad (N.F.)", "choklad"], ["NF choklad", "nötfri choklad"], ["glass MF", "mjölkfri glass"],
        ["pasta (ej GF)", "glutenfri pasta"], ["ej NF-choklad", "choklad"],
        ["2 dl M glass", "glass"], ["1 förp M glass", "mjölkfri glass"],
        ["L-grädde", "grädde"], ["L-grädde", "laktosfri grädde"], ["pasta (mg)", "glutenfri mjölkfri pasta"],
      ]) assertEqual(sameItem(marked, "x", other, "x"), false, `same id: ${marked} / ${other}`);
      for (const [name, plain] of [
        ["mjölk 1 l, kall", "mjölk"], ["räkor strl L, skalade", "räkor"], ["räkor strl M/L", "räkor"],
        ["ägg L, kokta", "ägg"], ["L-ägg, kokta", "ägg"], ["lax m skinn", "lax"],
        ["glass m ekologisk, mörk choklad", "glass"], ["salt (200 mg)", "salt"],
        ["2 dl glass m nötter", "2 dl glass"],
      ]) assertEqual(sameItem(name, "x", plain, "x"), true, `same id: ${name} / ${plain}`);
      assertEqual(sameItem("benfri kyckling", "chicken", "benfri kycklingfilé", "chicken"), true,
        "same id, same cut");
    },
  },
  {
    name: "pick: same product and unit with an amount adds; a different unit makes a new row",
    fn: () => {
      const rows = [row("a", "Mjölk", "liter", 1)];
      const add = pickMergeTarget(row("o", "mjölk", "l", 2), rows);
      assertEqual(add.kind, "add", "same unit");
      assertEqual(add.kind !== "create" ? add.row.id : "", "a", "target");
      assertEqual(pickMergeTarget(row("o", "mjölk", "dl", 2), rows).kind, "create", "other unit");
    },
  },
  {
    name: "pick: null + known keeps the known amount; null + null keeps the row",
    fn: () => {
      assertEqual(pickMergeTarget(row("o", "salt", "g", null), [row("a", "salt", "g", 500)]).kind,
        "keep", "own null, household known");
      assertEqual(pickMergeTarget(row("o", "salt", "g", null), [row("a", "salt", "g", null)]).kind,
        "keep", "both null");
    },
  },
  {
    name: "pick: an own amount of zero or below is not added to a known amount; the row is kept",
    fn: () => {
      const rows = [row("a", "mjölk", "l", 2)];
      for (const q of [0, -1]) {
        const t = pickMergeTarget(row("o", "mjölk", "l", q), rows);
        assertEqual(t.kind, "keep", `own ${q}`);
        assertEqual(t.kind === "keep" ? t.row.id : "", "a", `own ${q}: target`);
      }
    },
  },
  {
    name: "pick: a household row without an amount takes the own amount, in any unit",
    fn: () => {
      const t = pickMergeTarget(row("o", "ris", "kg", 2), [row("a", "ris", "", null)]);
      assertEqual(t.kind, "fill", "fill");
      assertEqual(pickMergeTarget(row("o", "ris", "kg", 0), [row("a", "ris", "", null)]).kind,
        "keep", "zero adds nothing");
    },
  },
  {
    name: "pick: the first same-unit row in id order wins, with or without an amount, as in the check-off",
    fn: () => {
      const rows = [row("a", "lök", "st", null), row("b", "gul lök", "st", 2), row("c", "lök", "st", 5)];
      const t = pickMergeTarget(row("o", "hackad lök", "st", 1), rows);
      assertEqual(t.kind, "fill", "kind");
      assertEqual(t.kind === "fill" ? t.row.id : "", "a", "target");
      const known = pickMergeTarget(row("o", "hackad lök", "st", 1), rows.slice(1));
      assertEqual(known.kind === "add" ? known.row.id : "", "b", "first with an amount");
    },
  },
  {
    name: "viewOf: no name is unmovable; a non-number amount reads as unknown",
    fn: () => {
      assertEqual(viewOf("x", { quantity: 1 }), null, "missing name");
      assertEqual(viewOf("x", { ingredientName: "" }), null, "empty name");
      assertEqual(viewOf("x", { ingredientName: "a", quantity: "3" })?.quantity, null, "string");
      assertEqual(viewOf("x", { ingredientName: "a", quantity: NaN })?.quantity, null, "NaN");
      assertEqual(viewOf("x", { ingredientName: "a".repeat(5000) })?.name.length, 200, "clipped");
    },
  },
  {
    name: "a new household row carries only rule keys, clipped to the rule's bounds",
    fn: () => {
      const data = {
        ingredientName: "ö".repeat(300), ingredientId: "x".repeat(129), quantity: 2,
        unit: "u".repeat(50), location: "garage", expiryDate: "2027-01-01",
        addedAt: NOW, note: "n".repeat(1200), isStaple: true,
        previous: { fields: {} }, updatedBy: "someone", extra: "dropped",
      };
      const view = viewOf("o", data) as PantryRowView;
      const out = householdRowFrom(data, view, "me");
      for (const k of Object.keys(out)) {
        if (!RULE_KEYS.has(k)) throw new Error(`key ${k} is not allowed by the rule`);
      }
      assertEqual((out.ingredientName as string).length, 200, "name");
      assertEqual("ingredientId" in out, false, "over-long id dropped");
      assertEqual((out.unit as string).length, 40, "unit");
      assertEqual(out.location, "pantry", "unknown location");
      assertEqual(out.addedAt, NOW, "addedAt carried over");
      assertEqual("expiryDate" in out, false, "non-timestamp expiry dropped");
      assertEqual((out.note as string).length, 1000, "note");
      assertEqual(out.isStaple, true, "staple");
      assertEqual("previous" in out, false, "previous left out");
      assertEqual(out.updatedBy, "me", "stamped by the caller");
      assertEqual(out.updatedAt instanceof FieldValue, true, "server time");
    },
  },
  {
    name: "a new row from a row without an amount writes quantity null, and one without a date gets none",
    fn: () => {
      for (const data of [
        { ingredientName: "salt" },
        { ingredientName: "salt", addedAt: null },
        { ingredientName: "salt", addedAt: "2026-12-01" },
      ]) {
        const out = householdRowFrom(data, viewOf("o", data) as PantryRowView, "me");
        assertEqual(out.quantity, null, "quantity");
        assertEqual("addedAt" in out, false, "unknown age stays unknown");
        assertEqual(out.unit, "", "unit");
      }
    },
  },
  {
    name: "a fill sets the own amount and unit; an add is an increment",
    fn: () => {
      const own = row("o", "ris", "kg", 2);
      const fill = householdUpdateFor({ kind: "fill" }, own, "me");
      assertEqual(fill.quantity, 2, "fill quantity");
      assertEqual(fill.unit, "kg", "fill unit");
      const add = householdUpdateFor({ kind: "add" }, own, "me");
      assertEqual(add.quantity instanceof FieldValue, true, "add is a sentinel");
      assertEqual("unit" in add, false, "add keeps the unit");
    },
  },
  {
    name: "clipText never ends inside a surrogate pair",
    fn: () => {
      assertEqual(clipText("a😀b", 2), "a", "pair dropped whole");
      assertEqual(clipText("ab", 5), "ab", "short kept");
    },
  },
  {
    name: "pickActiveHousehold: own linked group first, then joined linked, then unlinked; then oldest, then id",
    fn: () => {
      const member = (uid: string) => [{ userId: uid, permission: "view" }];
      const at = (ms: number) => Timestamp.fromMillis(ms);
      const hs = [
        { id: "unlinked", data: { members: member("u"), createdBy: "u", createdAt: at(1) } },
        { id: "joined", data: { members: member("u"), createdBy: "o", sourceGroupId: "g",
          sourceGroupOwnerId: "o", createdAt: at(2) } },
        { id: "own", data: { members: member("u"), createdBy: "u", sourceGroupId: "g",
          sourceGroupOwnerId: "u", createdAt: at(3) } },
        { id: "notMember", data: { members: member("x"), createdBy: "u", sourceGroupId: "g",
          sourceGroupOwnerId: "u", createdAt: at(0) } },
      ];
      assertEqual(pickActiveHousehold(hs, "u")?.id, "own", "own linked");
      assertEqual(pickActiveHousehold(hs.filter((h) => h.id !== "own"), "u")?.id, "joined", "joined");
      const ties = [
        { id: "b", data: { members: member("u"), createdBy: "u", createdAt: at(5) } },
        { id: "a", data: { members: member("u"), createdBy: "u", createdAt: at(5) } },
        { id: "c", data: { members: member("u"), createdBy: "u", createdAt: at(9) } },
      ];
      assertEqual(pickActiveHousehold(ties, "u")?.id, "a", "oldest, then lowest id");
      assertEqual(pickActiveHousehold(hs, "nobody"), null, "member of none");
    },
  },
  {
    name: "pickActiveHousehold: a group link whose owner is not the creator does not count",
    fn: () => {
      const member = [{ userId: "u", permission: "view" }];
      const hs = [
        { id: "borrowed", data: { members: member, createdBy: "x", sourceGroupId: "g",
          sourceGroupOwnerId: "o", createdAt: Timestamp.fromMillis(1) } },
        { id: "plain", data: { members: member, createdBy: "u", createdAt: Timestamp.fromMillis(0) } },
      ];
      assertEqual(pickActiveHousehold(hs, "u")?.id, "plain", "unlinked, older");
    },
  },
];

runTests("Hushållet del 4: pantry identity and merge plan", cases).catch((err) => {
  console.error(err);
  process.exit(1);
});
