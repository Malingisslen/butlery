/**
 * BUT-2748: the reasons in the weeks have been left behind more than once, each
 * time because something else than the code that clears them had changed. This
 * fails when that happens again:
 *
 * - new server code that can end somebody's place at the table, until someone
 *   has said how the reasons go;
 * - a new source of what people avoid, without a trigger for when it shrinks;
 * - a new field stored on a week, until someone has said whether it can name a
 *   need.
 *
 * It reads source text. A new way out inside a file already listed is not
 * noticed here; it meets the same triggers, which
 * `week-reason-departures.integration.test.ts` runs.
 *
 * Run: npm run test:week-reason-wiring
 */

import * as fs from "fs";
import * as path from "path";
import { getApps, initializeApp } from "firebase-admin/app";
import { UnitCase, assertEqual, runTests } from "./_unit-runner";
import { assertGuardTriggersCoverItsDartInputs } from "./_dart-guard-triggers";
import { withoutPassedNeeds } from "../family/party-need-days";
import { NEED_SOURCES, ownRowsWithoutReasons } from "../family/week-reason-scrub";

if (!getApps().length) initializeApp({ projectId: "butlery-test-week-reason-wiring" });

const SRC = path.resolve(__dirname, "..");
const REPO = path.resolve(SRC, "../..");
const text = (file: string): string => fs.readFileSync(file, "utf8");

/** Every production source file, relative to `functions/src`. */
function sources(dir = SRC): string[] {
  return fs.readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const at = path.join(dir, entry.name);
    if (entry.isDirectory()) return entry.name === "__tests__" ? [] : sources(at);
    return entry.name.endsWith(".ts") ? [path.relative(SRC, at).split(path.sep).join("/")] : [];
  });
}

const PEOPLE = /householdAllergenShares|dinerProfiles|household_allergen_shares|diner_profiles|memberUserIds|NEED_SOURCES/;
const WRITES = /\.(set|update|delete|create|commit|recursiveDelete)\(/;

/**
 * Each file that both names who a household's people are or what they avoid and
 * writes something. "Way out" is a case in the integration test; anything else
 * says why nobody's need ends there.
 */
const JUDGED: Record<string, string> = {
  "account/cascade/family.ts": "way out: an erased account leaves its households",
  "account/cascade/former-household-rows.ts": "gives a former member's rows a new owner; every diner stays",
  "account/cascade/group-handover.ts": "gives an erased owner's group to a member; family.ts takes the owner out",
  "account/cascade/own-account-data.ts": "way out: an erased account's shares are deleted",
  "account/request-account-deletion.ts": "runs family.ts and own-account-data.ts",
  "family/children-without-adult.ts": "way out: the children's profiles are deleted when no adult is left",
  "family/dormant-household-warning.ts": "writes a notice to the members, nothing about who they are",
  "family/family-card-averages.ts": "writes rating averages for the members",
  "family/group-household.ts": "way out: deletes the shares of those who leave a group's household",
  "family/household-chat-link.ts": "links the household to its chat; membership is only read",
  "family/household-recipe-access.ts": "writes who may read a recipe; membership is only read",
  "family/household-week-handover.ts": "copies weeks to a leaver, without any reason",
  "family/join-group-household.ts": "adds a member",
  "family/on-household-group-written.ts": "way out: whoever has left the group leaves its household",
  "family/on-household-written.ts": "clears the leaver's own weeks",
  "family/own-weeks-people-scrub.ts": "clears the own weeks",
  "family/purge-dormant-family-data.ts": "way out: a dormant household's diners are deleted",
  "family/set-home-household.ts": "chooses which household counts; nobody leaves one",
  "family/strip-adult-diner-health-data.ts": "deletes needs from profiles that stay; onDinerProfileUpdated clears the weeks, as for a withdrawn consent",
  "family/week-reason-scrub.ts": "clears the household's weeks, and says who has a need",
  "groups/hand-over-group.ts": "way out: the owner leaves by handing the group over",
};

const DART = {
  week: "lib/models/menu/weekly_menu_plan_serialization.dart",
  variant: "lib/models/menu/entry_variant.dart",
  box: "lib/models/menu/lunchbox_plan.dart",
  swaps: "lib/models/menu/box_swaps.dart",
  parties: "lib/models/menu/week_parties.dart",
};
const dart = (file: string): string => text(path.join(REPO, file));

/** The body of the function or getter that [head] opens, by its indentation. */
function bodyOf(source: string, head: string): string {
  const at = source.indexOf(head);
  if (at < 0) throw new Error(`"${head}" is not in the Dart file any more`);
  const indent = /[^\n]*$/.exec(source.slice(0, at))?.[0] ?? "";
  const end = source.slice(at).search(new RegExp(`\\n${indent}[}\\]];?\\n`));
  if (end < 0) throw new Error(`"${head}" does not end`);
  return source.slice(at, at + end);
}

/** The keys a Dart map in [body] stores; constants are looked up in [source]. */
function storedKeys(source: string, body: string): string[] {
  const constants = new Map([...source.matchAll(/const (_[A-Za-z]+) = '([A-Za-z]+)'/g)]
    .map((m) => [m[1], m[2]]));
  return [
    ...[...body.matchAll(/'([A-Za-z]+)':/g)].map((m) => m[1]),
    ...[...constants].filter(([name]) => new RegExp(`\\b${name}\\b`).test(body)).map(([, key]) => key),
  ];
}

/** need: names an allergy or diet. person: names somebody. plain: neither. */
type Meaning = "need" | "person" | "plain" | "nested";
const FIELDS: Record<string, Record<string, Meaning>> = {
  "a week": {
    userId: "person", weekStartDate: "plain", entries: "nested", createdAt: "plain",
    updatedAt: "plain", schemaVersion: "plain", revId: "plain", baseRevId: "plain",
    presenceBySlot: "person", awayBySlot: "person", lunchboxes: "nested",
    eaterCounts: "plain", usualEaters: "person", variants: "nested",
    review: "plain", cooked: "plain", householdId: "plain",
    contributorUserIds: "person", lastChangedBy: "person", lastChangedAt: "plain",
    parties: "plain", partyNeeds: "need",
  },
  "a dish": {
    id: "plain", day: "plain", slot: "plain", recipeId: "plain", recipeTitle: "plain",
    recipeImageUrl: "plain", proposedBy: "person", recipeOwnerId: "person",
    votedInBy: "person", previousRecipeId: "plain", previousRecipeTitle: "plain",
    course: "plain", changedBy: "person", changedAt: "plain", cookId: "person",
  },
  "a row of `variants`": {
    entryId: "plain", ingredientIndex: "plain", lineHash: "plain", chosen: "plain",
    kind: "plain", reasonKey: "need", auto: "plain", personId: "person",
  },
  "a lunchbox": {
    source: "plain", recipeId: "plain", recipeTitle: "plain", fromDay: "plain",
    fromPreviousWeek: "plain", portions: "plain", takerIds: "person", mealBoxId: "plain",
    mealBoxLocation: "plain", mealBoxStoredOn: "plain", swaps: "nested", dinner: "plain",
  },
  "a swap on a lunchbox": { ingredientIndex: "plain", lineHash: "plain", chosen: "plain" },
};

function storedFields(): Record<string, string[]> {
  const from = (file: string, head: string): string[] => {
    const source = dart(file);
    return storedKeys(source, bodyOf(source, head));
  };
  return {
    "a week": [
      ...from(DART.week, "Map<String, dynamic> weeklyMenuPlanToFirestore("),
      ...from(DART.parties, "Map<String, dynamic> weekPartiesToFirestore("),
    ],
    "a dish": from(DART.week, "Map<String, dynamic> weeklyMenuPlanEntryToMap("),
    "a row of `variants`": [
      ...from(DART.variant, "Map<String, dynamic> toFirestore(String entryId)"),
      ...from(DART.variant, "Map<String, dynamic> get _fields"),
    ],
    "a lunchbox": from(DART.box, "Map<String, dynamic> toMap()"),
    "a swap on a lunchbox": from(DART.swaps, "static List<Map<String, dynamic>> toList("),
  };
}

const sorted = (all: Iterable<string>): string => [...new Set(all)].sort().join("\n");

interface Trigger { document: string; type: string; retry: boolean }
/** The Firestore triggers `index.ts` exports from `family/`. */
function familyTriggers(): Trigger[] {
  const exported = [...text(path.join(SRC, "index.ts"))
    .matchAll(/export \{([^}]+)\} from "\.\/(family\/[^"]+)"/g)];
  return exported.flatMap(([, names, file]) => names.split(",").map((n) => n.trim())
    .filter((n) => n !== "").flatMap((name) => {
      // eslint-disable-next-line @typescript-eslint/no-require-imports
      const event = require(path.join(SRC, file))[name]?.__endpoint?.eventTrigger;
      const document = event?.eventFilterPathPatterns?.document ?? event?.eventFilters?.document;
      return typeof document !== "string" ? [] :
        [{ document, type: String(event.eventType).split(".").pop() ?? "", retry: event.retry === true }];
    }));
}

const cases: UnitCase[] = [
  {
    name: "every file that can end somebody's place at the table is judged",
    fn: () => {
      const now = sources().filter((file) => {
        const source = text(path.join(SRC, file));
        return PEOPLE.test(source) && WRITES.test(source);
      });
      assertEqual(sorted(now), sorted(Object.keys(JUDGED)),
        "a file is new or gone: say in JUDGED how the reasons in the weeks go, and add its way out to " +
        "week-reason-departures.integration.test.ts");
    },
  },
  {
    name: "each source of what people avoid has a retried trigger for when it goes and when it shrinks",
    fn: () => {
      const triggers = familyTriggers();
      for (const source of [...Object.values(NEED_SOURCES), "households"]) {
        const mine = triggers.filter((t) => t.retry && new RegExp(`^${source}/\\{[^/]+\\}$`).test(t.document));
        const covers = (type: string) => mine.some((t) => t.type === "written" || t.type === type);
        assertEqual(covers("deleted") && covers("updated"), true, source);
      }
    },
  },
  {
    name: "every field the app stores on a week is known to name a need, a person or neither",
    fn: () => {
      const stored = storedFields();
      for (const [where, meanings] of Object.entries(FIELDS)) {
        assertEqual(sorted(stored[where]), sorted(Object.keys(meanings)),
          `${where}: a field is new or gone. If it can name a need, it must leave with it`);
      }
      const rules = text(path.join(REPO, "firestore.rules"));
      const allowed = /function _weekVariantOk[\s\S]*?hasOnly\(\[([^\]]+)\]/.exec(rules)?.[1] ?? "";
      assertEqual(sorted([...allowed.matchAll(/'([A-Za-z]+)'/g)].map((m) => m[1])),
        sorted(Object.keys(FIELDS["a row of `variants`"])), "the rules take the same fields on a row");
    },
  },
  {
    name: "each field that names a need is cleared by the code that clears it",
    fn: () => {
      const needs = Object.entries(FIELDS).flatMap(([where, fields]) =>
        Object.keys(fields).filter((f) => fields[f] === "need").map((f) => `${where}: ${f}`));
      assertEqual(needs.join("; "), "a week: partyNeeds; a row of `variants`: reasonKey", "the fields");
      for (const kind of ["choice", "swap", "portionSwap"]) {
        const rows = ownRowsWithoutReasons(
          { variants: [{ kind, reasonKey: "the-need" }] }, "u_2024-W01", new Set(["the-need"]), new Date());
        assertEqual(rows !== null && !JSON.stringify(rows).includes("the-need"), true, kind);
      }
      assertEqual(withoutPassedNeeds("mon:the-need;", 0, "2024-01-01"), "", "partyNeeds");
    },
  },
  {
    name: "a change to a Dart file read here runs this test",
    fn: () => {
      const wrong: string[] = [];
      assertGuardTriggersCoverItsDartInputs(
        REPO, Object.values(DART).map((file) => path.join(REPO, file)),
        (name, ok, reason) => { if (!ok) wrong.push(`${name}: ${reason}`); });
      assertEqual(wrong.join("\n"), "", "the workflow's paths");
    },
  },
];

void runTests("week-reason-wiring", cases);
