/**
 * Hushållet del 4: the server's port of the app's ingredient identity, the
 * merge's choice of household row, the row it writes, and the active
 * household pick.
 *
 * `fixtures/pantry-identity-vectors.json` holds the keys and units the Dart
 * `IngredientIdentity.nameKey` and `UnitDefinitions.canonical` produced for
 * its inputs; the pairs below are `ingredient_identity_test.dart`'s.
 *
 * Run: npx ts-node src/__tests__/pantry-identity.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import { FieldValue, Timestamp } from "firebase-admin/firestore";
import { runTests, UnitCase, assertEqual } from "./_unit-runner";
import { canonicalUnit, nameKey, sameItem } from "../family/pantry-identity";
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
)) as { nameKeys: [string, string][]; units: [string, string][] };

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
];
const DIFFERENT: [string, string][] = [
  ["mjölk", "mjöl"], ["ägg", "äggula"], ["socker", "sock"], ["rökt lax", "lax"],
  ["soltorkade tomater", "tomater"], ["torkade tomater", "tomater"],
  ["krossade tomater", "tomat"], ["Felix ketchup", "Felix"], ["röd lök", "lök"],
  ["rödlök", "lök"], ["rödlök", "gul lök"], ["svarta bönor", "vita bönor"],
  ["röd paprika", "grön paprika"], ["mörk choklad", "ljus choklad"],
  ["vit lök", "vitlök"], ["vitpeppar", "peppar"],
];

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
    name: "canonicalUnit gives the Dart unit for every fixture input",
    fn: () => {
      const wrong = vectors.units.filter(([input, unit]) => canonicalUnit(input) !== unit);
      assertEqual(JSON.stringify(wrong), "[]", "mismatches");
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
      const out = householdRowFrom(data, view, "me", NOW);
      for (const k of Object.keys(out)) {
        if (!RULE_KEYS.has(k)) throw new Error(`key ${k} is not allowed by the rule`);
      }
      assertEqual((out.ingredientName as string).length, 200, "name");
      assertEqual("ingredientId" in out, false, "over-long id dropped");
      assertEqual((out.unit as string).length, 40, "unit");
      assertEqual(out.location, "pantry", "unknown location");
      assertEqual("expiryDate" in out, false, "non-timestamp expiry dropped");
      assertEqual((out.note as string).length, 1000, "note");
      assertEqual(out.isStaple, true, "staple");
      assertEqual("previous" in out, false, "previous left out");
      assertEqual(out.updatedBy, "me", "stamped by the caller");
      assertEqual(out.updatedAt instanceof FieldValue, true, "server time");
    },
  },
  {
    name: "a new row from a row without an amount writes quantity null, and addedAt now when missing",
    fn: () => {
      const data = { ingredientName: "salt" };
      const out = householdRowFrom(data, viewOf("o", data) as PantryRowView, "me", NOW);
      assertEqual(out.quantity, null, "quantity");
      assertEqual(out.addedAt, NOW, "addedAt");
      assertEqual(out.unit, "", "unit");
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
