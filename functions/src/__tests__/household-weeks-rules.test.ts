/**
 * Firestore rules tests for hushållet del 1, part 1a-i:
 *  - `households/{hid}/weeks/{YYYY-Www}`: every member reads; only an adult,
 *    non-guest, age-compliant member writes; `revId` required and chained
 *    through `baseRevId`; `contributorUserIds` holds the writer, only grows,
 *    at most 200; `userId`/`householdId` pinned; no delete.
 *  - `households/{hid}`: no client delete; `conversationId`, `householdWeekStartedAt` server-only.
 *  - `conversations/{cid}`: `householdId` is server-only.
 *
 * The week body mirrors `weeklyMenuPlanToFirestore`'s keys by hand.
 *
 * Prerequisite: Firestore emulator on 127.0.0.1:8080.
 * Run with: npm run test:rules:household-weeks  (from functions/)
 */

import * as fs from "fs";
import * as path from "path";
import {
  initializeTestEnvironment,
  RulesTestEnvironment,
  assertFails,
  assertSucceeds,
} from "@firebase/rules-unit-testing";
import firebase from "firebase/compat/app";
import { BAD_PARTIES, PARTY_NEED_KEYS } from "./_party-cases";

const PROJECT_ID = "butlery-rules-household-weeks";
const RULES_PATH = path.resolve(__dirname, "../../../firestore.rules");

const RUN = Date.now().toString(36);
const HID = `hw-household-${RUN}`;
const OWNER = "hw-owner";
const ADULT = "hw-adult";
// Adult by `isMinor == false` alone, no birth year.
const ADULT_BY_FLAG = "hw-adult-flag";
// Born 18 years before this year: adult since 1 January.
const JUST_ADULT = "hw-just-adult";
// Born 17 years before this year.
const TEEN_BY_YEAR = "hw-teen-year";
// `isMinor == true`, no birth year.
const TEEN_BY_FLAG = "hw-teen-flag";
// A `users` doc with neither field.
const NO_AGE = "hw-no-age";
// No `users` doc at all.
const NO_USER_DOC = "hw-no-user-doc";
const OUTSIDER = "hw-outsider";
const FORMER = "hw-former";
const GUEST = "hw-guest";

const MEMBERS = [OWNER, ADULT, ADULT_BY_FLAG, JUST_ADULT, TEEN_BY_YEAR,
  TEEN_BY_FLAG, NO_AGE, NO_USER_DOC, FORMER, GUEST];

const AGE_OK = { ageCompliant: true };
const GUEST_CLAIMS = {
  ageCompliant: true,
  firebase: { sign_in_provider: "anonymous", identities: {} },
};

const YEAR = new Date().getUTCFullYear();

let env: RulesTestEnvironment;

type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
function test(name: string, fn: TestFn): void {
  tests.push({ name, fn });
}

const ts = (iso: string) => firebase.firestore.Timestamp.fromDate(new Date(iso));

function householdBody(
  members: string[],
  extra: Record<string, unknown> = {},
): Record<string, unknown> {
  return {
    name: "Vårt hushåll",
    members: members.map((userId) => ({
      userId,
      permission: userId === OWNER ? "admin" : "view",
      addedAt: new Date(),
    })),
    memberUserIds: members,
    // Everyone who joins through a group is `view`; the week does not look.
    memberPermissions: Object.fromEntries(
      members.map((u) => [u, u === OWNER ? "admin" : "view"]),
    ),
    createdBy: OWNER,
    createdAt: new Date(),
    updatedAt: new Date(),
    schemaVersion: 1,
    sourceGroupOwnerId: OWNER,
    sourceGroupId: "hw-group",
    ...extra,
  };
}

/** The keys `weeklyMenuPlanToFirestore` writes, plus the household fields. */
function weekBody(
  writer: string,
  extra: Record<string, unknown> = {},
): Record<string, unknown> {
  return {
    userId: HID,
    householdId: HID,
    weekStartDate: ts("2026-12-07T00:00:00Z"),
    entries: [{
      id: "e1",
      day: "mon",
      slot: "middag",
      recipeId: "r1",
      recipeTitle: "Linssoppa",
      proposedBy: writer,
      votedInBy: [writer],
    }],
    createdAt: ts("2026-12-01T10:00:00Z"),
    updatedAt: ts("2026-12-01T10:00:00Z"),
    schemaVersion: 1,
    revId: `rev-${writer}-${Math.random().toString(36).slice(2)}`,
    presenceBySlot: { mon: { middag: [writer, TEEN_BY_YEAR] } },
    awayBySlot: { tue: { lunch: [TEEN_BY_YEAR] } },
    lunchboxes: {
      tue: { source: "leftover", fromDay: "mon", portions: 2, takerIds: [writer] },
      wed_middag: { source: "recipe", recipeId: "r2", recipeTitle: "Gryta", portions: 1, takerIds: [] },
    },
    eaterCounts: { mon: { middag: 3 } },
    contributorUserIds: [writer],
    ...extra,
  };
}

const STORED_REV = "rev-stored";

async function seed(
  opts: { members?: string[]; week?: string | null } = {},
): Promise<void> {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await db.doc(`households/${HID}`).set(householdBody(opts.members ?? MEMBERS));
    await db.doc(`users/${ADULT}`).set({ birthYear: YEAR - 30 });
    await db.doc(`users/${OWNER}`).set({ birthYear: YEAR - 40, isMinor: false });
    await db.doc(`users/${ADULT_BY_FLAG}`).set({ isMinor: false });
    await db.doc(`users/${JUST_ADULT}`).set({ birthYear: YEAR - 18 });
    // A birth year decides over the flag: this one is a teen.
    await db.doc(`users/${TEEN_BY_YEAR}`).set({ birthYear: YEAR - 17, isMinor: false });
    await db.doc(`users/${TEEN_BY_FLAG}`).set({ isMinor: true });
    await db.doc(`users/${NO_AGE}`).set({ displayName: "Ingen ålder" });
    await db.doc(`users/${OUTSIDER}`).set({ birthYear: YEAR - 30 });
    await db.doc(`users/${FORMER}`).set({ birthYear: YEAR - 30 });
    await db.doc(`users/${GUEST}`).set({ birthYear: YEAR - 30 });
    const weekKey = opts.week === undefined ? "2026-W50" : opts.week;
    if (weekKey !== null) {
      await db.doc(`households/${HID}/weeks/${weekKey}`).set(
        weekBody(OWNER, { revId: STORED_REV, contributorUserIds: [OWNER, ADULT] }),
      );
    }
  });
}

function weekAs(uid: string, key = "2026-W50", claims: Record<string, unknown> = AGE_OK) {
  return env.authenticatedContext(uid, claims).firestore()
    .doc(`households/${HID}/weeks/${key}`);
}

/** A save built on the stored week, as the app would send it. */
function update(writer: string, extra: Record<string, unknown> = {}) {
  return weekBody(writer, {
    baseRevId: STORED_REV,
    contributorUserIds: [OWNER, ADULT, writer],
    ...extra,
  });
}

// --- read ------------------------------------------------------------------

test("read: a teen member reads the week", async () => {
  await seed();
  await assertSucceeds(weekAs(TEEN_BY_FLAG).get());
});

test("read: a non-member cannot read the week (control: an adult member can)", async () => {
  await seed();
  await assertSucceeds(weekAs(ADULT).get());
  await assertFails(weekAs(OUTSIDER).get());
});

// --- who may write ---------------------------------------------------------

test("create: an adult member creates a week (view permission)", async () => {
  await seed({ week: null });
  await assertSucceeds(weekAs(ADULT).set(weekBody(ADULT)));
});

test("update: an adult member saves on the stored revId", async () => {
  await seed();
  await assertSucceeds(weekAs(ADULT).set(update(ADULT)));
});

test("update: adult by `isMinor == false` alone may save", async () => {
  await seed();
  await assertSucceeds(weekAs(ADULT_BY_FLAG).set(update(ADULT_BY_FLAG)));
});

test("update: born 18 years before this year may save; 17 may not", async () => {
  await seed();
  await assertSucceeds(weekAs(JUST_ADULT).set(update(JUST_ADULT)));
  await seed();
  await assertFails(weekAs(TEEN_BY_YEAR).set(update(TEEN_BY_YEAR)));
});

test("update: a teen by `isMinor` only is denied (control: adult by flag)", async () => {
  await seed();
  await assertFails(weekAs(TEEN_BY_FLAG).set(update(TEEN_BY_FLAG)));
});

test("create: a teen by birth year is denied (control: just adult)", async () => {
  await seed({ week: null });
  await assertFails(weekAs(TEEN_BY_YEAR).set(weekBody(TEEN_BY_YEAR)));
  await assertSucceeds(weekAs(JUST_ADULT).set(weekBody(JUST_ADULT)));
});

test("update: no age data on the users doc is denied (fail closed)", async () => {
  await seed();
  await assertFails(weekAs(NO_AGE).set(update(NO_AGE)));
});

test("update: no users doc at all is denied (fail closed)", async () => {
  await seed();
  await assertFails(weekAs(NO_USER_DOC).set(update(NO_USER_DOC)));
});

test("update: a non-member adult is denied (control: member adult)", async () => {
  await seed();
  await assertFails(weekAs(OUTSIDER).set(update(OUTSIDER)));
});

test("update: a former member is denied once the household no longer lists them", async () => {
  await seed();
  await assertSucceeds(weekAs(FORMER).set(update(FORMER)));
  await seed({ members: MEMBERS.filter((u) => u !== FORMER) });
  await assertFails(weekAs(FORMER).set(update(FORMER)));
  await assertFails(weekAs(FORMER).get());
});

test("update: a guest adult member is denied (control: same uid, not anonymous)", async () => {
  await seed();
  await assertFails(weekAs(GUEST, "2026-W50", GUEST_CLAIMS).set(update(GUEST)));
  await assertSucceeds(weekAs(GUEST).set(update(GUEST)));
});

test("update: no `ageCompliant` claim is denied (control: with the claim)", async () => {
  await seed();
  await assertFails(weekAs(ADULT, "2026-W50", {}).set(update(ADULT)));
  await assertSucceeds(weekAs(ADULT).set(update(ADULT)));
});

test("create: a week under a missing household is denied (control: household present)", async () => {
  await seed({ week: null });
  const db = env.authenticatedContext(ADULT, AGE_OK).firestore();
  await assertFails(db.doc(`households/hw-missing-${RUN}/weeks/2026-W50`).set(
    weekBody(ADULT, { userId: `hw-missing-${RUN}`, householdId: `hw-missing-${RUN}` }),
  ));
  await assertSucceeds(weekAs(ADULT).set(weekBody(ADULT)));
});

// --- revision chain --------------------------------------------------------

test("update: a stale baseRevId is denied (control: the stored revId)", async () => {
  await seed();
  await assertFails(weekAs(ADULT).set(update(ADULT, { baseRevId: "rev-from-another-device" })));
  await assertSucceeds(weekAs(ADULT).set(update(ADULT)));
});

test("update: no baseRevId is denied when the stored week has a revId", async () => {
  await seed();
  const body = update(ADULT);
  delete body.baseRevId;
  await assertFails(weekAs(ADULT).set(body));
});

test("update: a missing revId is denied (control: with one)", async () => {
  await seed();
  const body = update(ADULT);
  delete body.revId;
  await assertFails(weekAs(ADULT).set(body));
  await assertSucceeds(weekAs(ADULT).set(update(ADULT)));
});

test("update: re-sending the stored revId is denied", async () => {
  await seed();
  await assertFails(weekAs(ADULT).set(update(ADULT, { revId: STORED_REV })));
});

test("create: a missing or empty revId is denied (control: with one)", async () => {
  await seed({ week: null });
  const body = weekBody(ADULT);
  delete body.revId;
  await assertFails(weekAs(ADULT).set(body));
  await assertFails(weekAs(ADULT).set(weekBody(ADULT, { revId: "" })));
  await assertSucceeds(weekAs(ADULT).set(weekBody(ADULT)));
});

// --- contributorUserIds ----------------------------------------------------

test("update: dropping or swapping a stored contributor is denied (controls: kept, reordered)", async () => {
  await seed();
  await assertFails(weekAs(ADULT).set(update(ADULT, { contributorUserIds: [ADULT] })));
  await assertFails(weekAs(ADULT).set(update(ADULT, { contributorUserIds: [ADULT, "hw-stranger"] })));
  await assertSucceeds(weekAs(ADULT).set(update(ADULT, { contributorUserIds: [ADULT, OWNER] })));
  await seed();
  await assertSucceeds(weekAs(ADULT).set(update(ADULT, { contributorUserIds: [OWNER, ADULT] })));
});

test("create: contributors without the writer are denied (control: with the writer)", async () => {
  await seed({ week: null });
  await assertFails(weekAs(ADULT).set(weekBody(ADULT, { contributorUserIds: [OWNER] })));
  await assertSucceeds(weekAs(ADULT).set(weekBody(ADULT, { contributorUserIds: [OWNER, ADULT] })));
});

test("create: 201 contributors are denied, 200 allowed", async () => {
  const many = (n: number) => [ADULT, ...Array.from({ length: n - 1 }, (_, i) => `c-${i}`)];
  await seed({ week: null });
  await assertFails(weekAs(ADULT).set(weekBody(ADULT, { contributorUserIds: many(201) })));
  await assertSucceeds(weekAs(ADULT).set(weekBody(ADULT, { contributorUserIds: many(200) })));
});

test("create: contributorUserIds missing is denied", async () => {
  await seed({ week: null });
  const body = weekBody(ADULT);
  delete body.contributorUserIds;
  await assertFails(weekAs(ADULT).set(body));
});

// --- shape -----------------------------------------------------------------

test("create: userId other than the household is denied (control: household id)", async () => {
  await seed({ week: null });
  await assertFails(weekAs(ADULT).set(weekBody(ADULT, { userId: ADULT })));
  await assertSucceeds(weekAs(ADULT).set(weekBody(ADULT)));
});

test("create: householdId other than the path is denied", async () => {
  await seed({ week: null });
  await assertFails(weekAs(ADULT).set(weekBody(ADULT, { householdId: "another" })));
});

test("update: changing createdAt is denied (control: unchanged)", async () => {
  await seed();
  await assertFails(weekAs(ADULT).set(update(ADULT, { createdAt: ts("2026-12-02T10:00:00Z") })));
  await assertSucceeds(weekAs(ADULT).set(update(ADULT)));
});

// The row the app writes (`EntryVariant.toFirestore`). On a household week a
// row names no person and its `reasonKey` is an allergen or diet key
// (H-56/H-57, `householdWeekVariantsOk`).
const APP_ROW = {
  entryId: "e1",
  ingredientIndex: 0,
  lineHash: "0123456789abcdef",
  chosen: "havremjölk",
  kind: "choice",
  reasonKey: "mjölk",
  auto: true,
  personId: null,
};
const APP_VARIANTS = [APP_ROW];
const row = (extra: Record<string, unknown>) => [{ ...APP_ROW, ...extra }];

test("create: an app-shaped `variants` list is allowed", async () => {
  await seed({ week: null });
  await assertSucceeds(weekAs(ADULT).set(weekBody(ADULT, { variants: APP_VARIANTS })));
});

test("update: an app-shaped `variants` list is allowed", async () => {
  await seed();
  await assertSucceeds(weekAs(ADULT).set(update(ADULT, { variants: APP_VARIANTS })));
});

test("create: a row without `personId` is denied, since the app always writes the key (control: null)", async () => {
  await seed({ week: null });
  const { personId: _omit, ...noPerson } = APP_ROW;
  void _omit;
  await assertFails(weekAs(ADULT).set(weekBody(ADULT, { variants: [noPerson] })));
  await assertSucceeds(weekAs(ADULT).set(weekBody(ADULT, { variants: row({ personId: null }) })));
});

test("create: a row naming a person is denied", async () => {
  await seed({ week: null });
  await assertFails(weekAs(ADULT).set(weekBody(ADULT, { variants: row({ personId: ADULT }) })));
});

test("update: a row naming a person is denied", async () => {
  await seed();
  await assertFails(weekAs(ADULT).set(update(ADULT, { variants: row({ personId: "elsa" }) })));
});

test("create: a `reasonKey` outside the allergen and diet keys is denied", async () => {
  await seed({ week: null });
  await assertFails(weekAs(ADULT).set(weekBody(ADULT, { variants: row({ reasonKey: "elsa" }) })));
});

test("create: a diet `reasonKey` is allowed", async () => {
  await seed({ week: null });
  await assertSucceeds(weekAs(ADULT).set(weekBody(ADULT, { variants: row({ reasonKey: "vegansk" }) })));
});

test("create: a missing `reasonKey` is denied", async () => {
  await seed({ week: null });
  const { reasonKey: _omit, ...noReason } = APP_ROW;
  void _omit;
  await assertFails(weekAs(ADULT).set(weekBody(ADULT, { variants: [noReason] })));
});

test("create: a null `reasonKey` is denied", async () => {
  await seed({ week: null });
  await assertFails(weekAs(ADULT).set(weekBody(ADULT, { variants: row({ reasonKey: null }) })));
});

test("create: a row with a key outside the eight is denied", async () => {
  await seed({ week: null });
  await assertFails(weekAs(ADULT).set(weekBody(ADULT, { variants: row({ personName: "Elsa" }) })));
});

test("create: a 61-character `chosen` is denied (control: 60 allowed)", async () => {
  await seed({ week: null });
  await assertFails(weekAs(ADULT).set(weekBody(ADULT, { variants: row({ chosen: "x".repeat(61) }) })));
  await assertSucceeds(weekAs(ADULT).set(weekBody(ADULT, { variants: row({ chosen: "x".repeat(60) }) })));
});

test("create: a list as `chosen` is denied", async () => {
  await seed({ week: null });
  await assertFails(weekAs(ADULT).set(weekBody(ADULT, { variants: row({ chosen: ["havremjölk"] }) })));
});

test("create: a row that is not a map is denied", async () => {
  await seed({ week: null });
  await assertFails(weekAs(ADULT).set(weekBody(ADULT, { variants: ["havremjölk"] })));
});

test("create: a `variants` map instead of a list is denied", async () => {
  await seed({ week: null });
  await assertFails(weekAs(ADULT).set(weekBody(ADULT, { variants: {} })));
});

test("create: 11 rows are denied (control: 10 allowed)", async () => {
  await seed({ week: null });
  const rows = (n: number) =>
    Array.from({ length: n }, (_, i) => ({ ...APP_ROW, entryId: `e${i}`, ingredientIndex: i }));
  await assertFails(weekAs(ADULT).set(weekBody(ADULT, { variants: rows(11) })));
  await assertSucceeds(weekAs(ADULT).set(weekBody(ADULT, { variants: rows(10) })));
});

test("update: 11 rows are denied (control: 10 allowed, the update limb costs most)", async () => {
  await seed();
  const rows = (n: number) =>
    Array.from({ length: n }, (_, i) => ({ ...APP_ROW, entryId: `e${i}`, ingredientIndex: i }));
  await assertFails(weekAs(ADULT).set(update(ADULT, { variants: rows(11) })));
  await assertSucceeds(weekAs(ADULT).set(update(ADULT, { variants: rows(10) })));
});

test("update: dishes with `cookId` (a member and a child) and 10 variant rows save", async () => {
  await seed();
  const rows = Array.from({ length: 10 }, (_, i) => ({ ...APP_ROW, entryId: `e${i}`, ingredientIndex: i }));
  const body = update(ADULT, { variants: rows });
  const dish = (body.entries as Record<string, unknown>[])[0];
  body.entries = [
    { ...dish, cookId: ADULT },
    { ...dish, id: "e2", day: "tue", cookId: "diner-elsa" },
  ];
  await assertSucceeds(weekAs(ADULT).set(body));
});

// BUT-2488: a swap is no choice. `chosen` is the whole row as cooked, and it may
// name no reason; everything else a choice row is held to still binds it.
const SWAP_ROW = {
  ...APP_ROW,
  chosen: "2 dl havregrädde",
  kind: "swap",
  reasonKey: null,
  auto: false,
};
const swap = (extra: Record<string, unknown> = {}) => [{ ...SWAP_ROW, ...extra }];
const without = (r: Record<string, unknown>, key: string) =>
  Object.fromEntries(Object.entries(r).filter(([k]) => k !== key));

test("create + update: a swap row with a null `reasonKey` is allowed, and denied with the key absent", async () => {
  await seed({ week: null });
  await assertSucceeds(weekAs(ADULT).set(weekBody(ADULT, { variants: swap() })));
  await seed();
  await assertSucceeds(weekAs(ADULT).set(update(ADULT, { variants: swap() })));
  await seed();
  await assertFails(weekAs(ADULT).set(update(ADULT, { variants: [without(SWAP_ROW, "reasonKey")] })));
});

test("create + update: a portion swap needs a reason (BUT-2488)", async () => {
  const portion = (extra: Record<string, unknown> = {}) =>
    swap({ kind: "portionSwap", reasonKey: "vegetarisk", ...extra });
  await seed({ week: null });
  await assertFails(weekAs(ADULT).set(weekBody(ADULT, { variants: portion({ reasonKey: null }) })));
  await assertSucceeds(weekAs(ADULT).set(weekBody(ADULT, { variants: portion() })));
  await seed();
  await assertFails(weekAs(ADULT).set(update(ADULT, { variants: portion({ reasonKey: null }) })));
  await assertFails(weekAs(ADULT).set(update(ADULT, { variants: portion({ personId: "elsa" }) })));
  await assertSucceeds(weekAs(ADULT).set(update(ADULT, { variants: portion() })));
});

test("create + update: a swap row with an allergen `reasonKey` is allowed", async () => {
  await seed({ week: null });
  await assertSucceeds(weekAs(ADULT).set(weekBody(ADULT, { variants: swap({ reasonKey: "mjölk" }) })));
  await seed();
  await assertSucceeds(weekAs(ADULT).set(update(ADULT, { variants: swap({ reasonKey: "mjölk" }) })));
});

test("create + update: a choice without a reason is denied, `kind` stated or absent (control: a swap)", async () => {
  const noReason = { ...APP_ROW, reasonKey: null };
  for (const bad of [
    noReason,
    without(APP_ROW, "reasonKey"),
    without(noReason, "kind"),
    without(without(APP_ROW, "kind"), "reasonKey"),
  ]) {
    await seed({ week: null });
    await assertFails(weekAs(ADULT).set(weekBody(ADULT, { variants: [bad] })));
    await seed();
    await assertFails(weekAs(ADULT).set(update(ADULT, { variants: [bad] })));
  }
  await assertSucceeds(weekAs(ADULT).set(update(ADULT, { variants: swap() })));
});

test("create + update: a swap with a free-text or non-string `reasonKey` is denied", async () => {
  for (const reasonKey of ["elsa", "", "Elsa tål inte mjölk", 5, ["mjölk"]]) {
    await seed({ week: null });
    await assertFails(weekAs(ADULT).set(weekBody(ADULT, { variants: swap({ reasonKey }) })));
    await seed();
    await assertFails(weekAs(ADULT).set(update(ADULT, { variants: swap({ reasonKey }) })));
  }
});

test("create + update: a swap naming a person is denied (control: `personId` null)", async () => {
  await seed({ week: null });
  await assertFails(weekAs(ADULT).set(weekBody(ADULT, { variants: swap({ personId: ADULT }) })));
  await assertFails(weekAs(ADULT).set(weekBody(ADULT, { variants: [without(SWAP_ROW, "personId")] })));
  await assertSucceeds(weekAs(ADULT).set(weekBody(ADULT, { variants: swap({ personId: null }) })));
  await seed();
  await assertFails(weekAs(ADULT).set(update(ADULT, { variants: swap({ personId: "elsa" }) })));
});

test("create + update: a swap with a 61-character `chosen` is denied (control: 60 allowed)", async () => {
  await seed({ week: null });
  await assertFails(weekAs(ADULT).set(weekBody(ADULT, { variants: swap({ chosen: "x".repeat(61) }) })));
  await assertSucceeds(weekAs(ADULT).set(weekBody(ADULT, { variants: swap({ chosen: "x".repeat(60) }) })));
  await seed();
  await assertFails(weekAs(ADULT).set(update(ADULT, { variants: swap({ chosen: "x".repeat(61) }) })));
  await assertSucceeds(weekAs(ADULT).set(update(ADULT, { variants: swap({ chosen: "x".repeat(60) }) })));
});

// `chosen` is bounded by one `matches`: its type, its length and its presence.
const CHOSEN_CASES: [string, unknown, boolean][] = [
  ["empty", "", true],
  ["60 characters", "x".repeat(60), true],
  ["61 characters", "x".repeat(61), false],
  ["60 of å, ä and ö", "åäö".repeat(20), true],
  ["61 of å, ä and ö", "åäö".repeat(20) + "å", false],
  ["a newline inside", "2 dl\nhavregrädde", true],
  ["60 characters with a newline inside", `${"x".repeat(30)}\n${"x".repeat(29)}`, true],
  ["61 characters with a newline inside", `${"x".repeat(30)}\n${"x".repeat(30)}`, false],
  ["60 characters and a closing newline", `${"x".repeat(60)}\n`, false],
  ["a one-item list", ["havregrädde"], false],
  ["an empty list", [], false],
  ["a map", { a: "havregrädde" }, false],
  ["a number", 5, false],
  ["a boolean", true, false],
  ["null", null, false],
  ["missing", undefined, false],
];
test("create + update: `chosen` is a string of at most 60 characters, on a swap and on a choice", async () => {
  for (const [what, chosen, allowed] of CHOSEN_CASES) {
    for (const base of [SWAP_ROW, APP_ROW]) {
      const variants = [chosen === undefined ? without(base, "chosen") : { ...base, chosen }];
      const verdict = allowed ? assertSucceeds : assertFails;
      try {
        await seed({ week: null });
        await verdict(weekAs(ADULT).set(weekBody(ADULT, { variants })));
        await seed();
        await verdict(weekAs(ADULT).set(update(ADULT, { variants })));
      } catch (err) {
        throw new Error(`${base.kind}, ${what}: expected ${allowed ? "allow" : "deny"} (${err})`);
      }
    }
  }
});

test("create: a bad row beside a swap is denied at every index 0..9", async () => {
  await seed({ week: null });
  for (let at = 0; at < 10; at++) {
    const variants = Array.from({ length: 10 }, (_, i) =>
      i === at ? { ...APP_ROW, reasonKey: null } : { ...SWAP_ROW, ingredientIndex: i });
    await assertFails(weekAs(ADULT).set(weekBody(ADULT, { variants })));
  }
});

test("create + update: a teen, a guest and an outsider cannot write a swap (control: an adult)", async () => {
  for (const [uid, claims] of [
    [TEEN_BY_YEAR, AGE_OK], [TEEN_BY_FLAG, AGE_OK], [OUTSIDER, AGE_OK], [GUEST, GUEST_CLAIMS],
  ] as [string, Record<string, unknown>][]) {
    await seed({ week: null });
    await assertFails(weekAs(uid, "2026-W50", claims).set(weekBody(uid, { variants: swap() })));
    await seed();
    await assertFails(weekAs(uid, "2026-W50", claims).set(update(uid, { variants: swap() })));
  }
  await assertSucceeds(weekAs(ADULT).set(update(ADULT, { variants: swap() })));
});

// --- parties (BUT-2546) ----------------------------------------------------

const NEEDS = PARTY_NEED_KEYS.join(",");
const DAY_NAMES = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"];
/** Seven parties, each with every need there is: the longest text allowed. */
const FULL_PARTIES = {
  parties: DAY_NAMES.map((d) => `${d};`).join(""),
  partyNeeds: DAY_NAMES.map((d) => `${d}:${NEEDS};`).join(""),
};

test("create + update: a party with needs, and all seven with every need", async () => {
  for (const party of [{ parties: "" }, { parties: "sat;", partyNeeds: "sat:nötter,laktos;" }, FULL_PARTIES]) {
    await seed({ week: null });
    await assertSucceeds(weekAs(ADULT).set(weekBody(ADULT, party)));
    await seed();
    await assertSucceeds(weekAs(ADULT).set(update(ADULT, party)));
  }
});

test("create + update: anything but days and known needs is denied", async () => {
  for (const [what, bad] of BAD_PARTIES) {
    try {
      await seed({ week: null });
      await assertFails(weekAs(ADULT).set(weekBody(ADULT, { parties: "sat;", ...bad })));
      await seed();
      await assertFails(weekAs(ADULT).set(update(ADULT, { parties: "sat;", ...bad })));
    } catch (err) {
      throw new Error(`${what}: expected deny (${err})`);
    }
  }
});

test("update: a save that has lost `parties` is denied, with or without needs (control: an empty one)", async () => {
  const stored = async () => {
    await seed();
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc(`households/${HID}/weeks/2026-W50`)
        .update({ parties: "sat;", partyNeeds: "sat:nötter;" });
    });
  };
  await stored();
  await assertFails(weekAs(ADULT).set(update(ADULT)));
  await assertFails(weekAs(ADULT).set(update(ADULT, { partyNeeds: "sat:nötter;" })));
  await assertSucceeds(weekAs(ADULT).set(update(ADULT, { parties: "" })));
});

test("update: a teen marks a party's dish cooked but cannot change the party", async () => {
  await seed();
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(`households/${HID}/weeks/2026-W50`)
      .update({ parties: "sat;", partyNeeds: "sat:nötter;" });
  });
  const now = firebase.firestore.FieldValue.serverTimestamp();
  const step = { revId: "rev-teen", baseRevId: STORED_REV, updatedAt: now };
  await assertFails(weekAs(TEEN_BY_YEAR).update({ ...step, partyNeeds: "sat:ägg;" }));
  await assertFails(weekAs(TEEN_BY_YEAR).update({ ...step, parties: "" }));
  await assertSucceeds(weekAs(TEEN_BY_YEAR).update({ ...step, cooked: { e1: now } }));
});

// The update limb runs closest to the 1000-expression cap: the row sets below
// are saved on a week carrying everything it can hold (21 lunchbox keys, 200
// contributors, 20 stored cooked marks plus a new one, a review taken back in
// the same save, a cook on every dish, seven parties with every need).
const ROW_SETS: [string, (i: number) => Record<string, unknown>][] = [
  ["10 swaps with a null reason", () => SWAP_ROW],
  ["10 portion swaps", () => ({ ...SWAP_ROW, kind: "portionSwap", reasonKey: "aip-vänlig" })],
  ["10 swaps with a reason", () => ({ ...SWAP_ROW, reasonKey: "aip-vänlig" })],
  ["10 choices", () => ({ ...APP_ROW, reasonKey: "aip-vänlig" })],
  ["5 swaps and 5 choices", (i) => (i % 2 === 0 ? SWAP_ROW : APP_ROW)],
];
for (const [what, rowAt] of ROW_SETS) {
  test(`update: ${what} save on dishes with \`cookId\`, and on a full week`, async () => {
    const variants = Array.from({ length: 10 }, (_, i) =>
      ({ ...rowAt(i), entryId: `e${i}`, ingredientIndex: i }));
    await seed();
    const body = update(ADULT, { variants });
    const dish = (body.entries as Record<string, unknown>[])[0];
    body.entries = [
      { ...dish, cookId: ADULT },
      { ...dish, id: "e2", day: "tue", cookId: "diner-elsa" },
    ];
    await assertSucceeds(weekAs(ADULT).set(body));

    const days = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"];
    const at = ts("2026-12-14T08:00:00Z");
    const contributorUserIds =
      [OWNER, ADULT, ...Array.from({ length: 198 }, (_, i) => `c-${i}`)];
    const marks = (n: number) =>
      Object.fromEntries(Array.from({ length: n }, (_, i) => [`k${i}`, at]));
    const full = {
      variants,
      contributorUserIds,
      entries: Array.from({ length: 21 }, (_, i) => ({
        ...dish, id: `e${i}`, day: days[i % 7],
        slot: ["middag", "lunch", "ovrigt"][Math.floor(i / 7)],
        cookId: ADULT, changedBy: ADULT, changedAt: at,
      })),
      lunchboxes: Object.fromEntries(days.flatMap((d) =>
        [d, `${d}_middag`, `${d}_ovrigt`].map((k) =>
          [k, { source: "leftover", portions: 1, takerIds: [] }]))),
      ...FULL_PARTIES,
    };
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc(`households/${HID}/weeks/2026-W50`).set(weekBody(OWNER, {
        ...full, revId: STORED_REV, cooked: marks(20), review: { at, auto: true },
      }));
    });
    await assertSucceeds(weekAs(ADULT).set(update(ADULT, {
      ...full, cooked: marks(21), review: { at, auto: true, undone: true },
    })));

    await seed({ week: null });
    await assertSucceeds(weekAs(ADULT).set(weekBody(ADULT, full)));
  });
}

test("create: a key that is not an ISO week is denied (controls: W51, W53)", async () => {
  await seed({ week: null });
  const bad = ["2026-W5", "2026-51", "2026-W00", "2026-W54", "1999-W10", `${HID}_2026-W51`];
  for (const key of bad) await assertFails(weekAs(ADULT, key).set(weekBody(ADULT)));
  await assertSucceeds(weekAs(ADULT, "2026-W51").set(weekBody(ADULT)));
  await assertSucceeds(weekAs(ADULT, "2099-W53").set(weekBody(ADULT)));
});

test("create: a lunchbox outside the 21 meal keys is denied", async () => {
  await seed({ week: null });
  await assertFails(weekAs(ADULT).set(weekBody(ADULT, {
    lunchboxes: { monday: { source: "leftover", portions: 1, takerIds: [] } },
  })));
});

test("delete: an adult member cannot delete a week", async () => {
  await seed();
  await assertFails(weekAs(ADULT).delete());
  await assertFails(weekAs(OWNER).delete());
});

// --- households ------------------------------------------------------------

test("households: the sole admin member cannot delete the household (control: may rename it)", async () => {
  await seed({ members: [OWNER], week: null });
  const doc = env.authenticatedContext(OWNER, AGE_OK).firestore().doc(`households/${HID}`);
  await assertFails(doc.delete());
  await assertSucceeds(doc.update({ name: "Nytt namn" }));
});

test("households: a client create carrying a server-only field is denied (control: without)", async () => {
  await env.clearFirestore();
  const db = env.authenticatedContext(OWNER, AGE_OK).firestore();
  const solo = {
    name: "Vårt hushåll",
    members: [{ userId: OWNER, permission: "admin", addedAt: new Date() }],
    memberUserIds: [OWNER],
    memberPermissions: { [OWNER]: "admin" },
    createdBy: OWNER,
    createdAt: new Date(),
    updatedAt: new Date(),
    schemaVersion: 1,
  };
  await assertFails(db.doc(`households/hw-new-${RUN}`).set({ ...solo, conversationId: "c1" }));
  await assertFails(db.doc(`households/hw-new-${RUN}`).set({ ...solo, householdWeekStartedAt: new Date() }));
  await assertSucceeds(db.doc(`households/hw-new-${RUN}`).set(solo));
});

test("households: an admin cannot set, change or remove a server-only field (control: rename)", async () => {
  for (const [field, first, second] of [
    ["conversationId", "c1", "c2"],
    ["householdWeekStartedAt", ts("2026-12-07T10:00:00Z"), ts("2026-12-08T10:00:00Z")],
  ] as const) {
    await seed({ week: null });
    const doc = env.authenticatedContext(OWNER, AGE_OK).firestore().doc(`households/${HID}`);
    await assertFails(doc.update({ [field]: first }));
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc(`households/${HID}`).update({ [field]: first });
    });
    await assertFails(doc.update({ [field]: second }));
    await assertFails(doc.update({ [field]: firebase.firestore.FieldValue.delete() }));
    await assertSucceeds(doc.update({ name: "Nytt namn" }));
  }
});

// --- conversations ---------------------------------------------------------

function createConversation(uid: string, other: string, extra: Record<string, unknown>) {
  const db = env.authenticatedContext(uid).firestore();
  const id = `direct_${uid}_${other}`;
  const batch = db.batch();
  batch.set(db.doc(`conversations/${id}`), {
    participantIds: [uid, other],
    createdAt: new Date(),
    metadata: { creatorId: uid },
    ...extra,
  });
  batch.set(
    db.doc(`users/${uid}/rate_limits/conversations`),
    {
      lastWrite: firebase.firestore.FieldValue.serverTimestamp(),
      expireAt: new Date(Date.now() + 2 * 24 * 60 * 60 * 1000),
      lastDocId: id,
    },
    { merge: true },
  );
  return batch.commit();
}

test("conversations: a client create carrying householdId is denied (control: without)", async () => {
  await env.clearFirestore();
  const peer = `hw-peer-${RUN}`;
  await assertFails(createConversation(ADULT, peer, { householdId: HID }));
  await assertSucceeds(createConversation(ADULT, peer, {}));
});

test("conversations: a participant cannot set, change or remove householdId (control: rename)", async () => {
  await env.clearFirestore();
  const id = `hw-group-convo-${RUN}`;
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(`conversations/${id}`).set({
      participantIds: [OWNER, ADULT],
      createdAt: new Date(),
      groupId: id,
      memberSince: {},
      metadata: { creatorId: OWNER },
    });
  });
  const doc = env.authenticatedContext(ADULT, AGE_OK).firestore().doc(`conversations/${id}`);
  await assertFails(doc.update({ householdId: HID }));
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(`conversations/${id}`).update({ householdId: HID });
  });
  await assertFails(doc.update({ householdId: "another" }));
  await assertFails(doc.update({ householdId: firebase.firestore.FieldValue.delete() }));
  await assertSucceeds(doc.update({ title: "Familjen" }));
});

async function run(): Promise<void> {
  console.log("household weeks, household link and delete rules tests\n");
  const rules = fs.readFileSync(RULES_PATH, "utf8");
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules, host: "127.0.0.1", port: 8080 },
  });
  await env.clearFirestore();
  let failed = 0;
  for (const t of tests) {
    try {
      await t.fn();
      console.log(`  PASS  ${t.name}`);
    } catch (err) {
      failed++;
      console.log(`  FAIL  ${t.name}`);
      console.log(err);
    }
  }
  await env.cleanup();
  console.log(
    `\n${tests.length - failed}/${tests.length} passed` +
      (failed ? `, ${failed} failed` : ""),
  );
  if (failed > 0) process.exit(1);
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
