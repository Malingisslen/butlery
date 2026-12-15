/**
 * BUT-2490: `setGroupRecurringDayRulesWithDeps`, the core of the callable a
 * group admin saves the group's fixed days through, and `checkFixedDays`.
 *
 * Every assertion on a save reads the STORE (`_fake-firestore.ts` applies
 * writes), so "nothing written" and "only these fields changed" are facts
 * about the document, not about a recorded payload.
 *
 * Run with: npx ts-node src/__tests__/set-group-recurring-day-rules.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import { Timestamp } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";
import { runTests, assertEqual, UnitCase } from "./_unit-runner";
import { FakeFirestore } from "./_fake-firestore";
import { logger } from "firebase-functions/logger";
import { setGroupRecurringDayRulesWithDeps } from "../groups/set-group-recurring-day-rules";
import {
  ALLERGEN_KEYS,
  FIXED_DAY_KEYS,
  MAX_FIXED_DAYS,
  MAX_RECURRING_DAY_RULES,
  checkFixedDays,
} from "../groups/recurring-day-rules";
import { RATE_LIMIT_CONFIGS } from "../middleware/rate_limiter";

if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-set-group-recurring-day-rules" });
}

const EARLIER = Timestamp.fromMillis(1_500_000_000_000);

function seedGroup(fake: FakeFirestore, id: string, members: string[], admins: string[]): void {
  fake.seed(`chat_groups/${id}`, {
    name: "Familjen",
    memberIds: members,
    adminIds: admins,
    memberAddedBy: Object.fromEntries(members.map((u) => [u, members[0]])),
    conversationId: `c-${id}`,
    createdBy: members[0],
    createdAt: EARLIER,
    updatedAt: EARLIER,
  });
}

function fixture(): FakeFirestore {
  const fake = new FakeFirestore();
  seedGroup(fake, "g1", ["admin", "member"], ["admin"]);
  seedGroup(fake, "g2", ["other", "admin2"], ["other", "admin2"]);
  return fake;
}

const allowRateLimit = { rateLimit: async () => undefined };

/** A canonical row, as `RecurringDayRule.toFirestore` writes it. */
function row(
  weekday: number,
  meal: string,
  kind: string,
  value: string,
  extra: Record<string, unknown> = {},
): Record<string, unknown> {
  return {
    id: `${weekday}-${meal}`,
    weekday,
    meal,
    kind,
    value,
    quick: kind === "quick",
    paused: false,
    ...extra,
  };
}

const FISH_MONDAY = row(1, "middag", "proteinCategory", "fish");
const TACO_FRIDAY = row(5, "middag", "tag", "taco");

async function captureError(
  fn: () => Promise<unknown>,
): Promise<{ code: string; reason: unknown }> {
  try {
    await fn();
    return { code: "(no error thrown)", reason: undefined };
  } catch (e) {
    const err = e as { code?: string; details?: { reason?: unknown } };
    return { code: err.code ?? String(e), reason: err.details?.reason };
  }
}

async function capture(fn: () => Promise<unknown>): Promise<string> {
  return (await captureError(fn)).code;
}

function stored(fake: FakeFirestore, id = "g1"): unknown {
  return fake.read(`chat_groups/${id}`)?.recurringDayRules;
}

function storedDays(fake: FakeFirestore, id = "g1"): unknown {
  return fake.read(`chat_groups/${id}`)?.fixedDays;
}

/** A cell as `RecurringDayRule.toFirestore` writes it. */
function cell(
  text: string,
  extra: Record<string, unknown> = {},
): Record<string, unknown> {
  return { text, paused: false, ...extra };
}

const FISH_MONDAY_CELL = cell("Fisk");
const NEED_FRIDAY_CELL = cell("Tacos, anpassad kost", { need: ["gluten"] });

function fullDays(): Record<string, unknown> {
  return Object.fromEntries(FIXED_DAY_KEYS.map((k) => [k, cell("Soppa")]));
}

/** Refused with [reason] and nothing written, for a `fixedDays` request. */
function expectDaysRefused(fixedDays: unknown, reason: string): Promise<void> {
  return expectRefused({ groupId: "g1", fixedDays }, "invalid-argument", "admin", reason);
}

function changedKeys(
  before: Record<string, unknown>,
  after: Record<string, unknown>,
): string[] {
  return [...new Set([...Object.keys(before), ...Object.keys(after)])]
    .filter((k) => JSON.stringify(before[k]) !== JSON.stringify(after[k]))
    .sort();
}

function save(
  fake: FakeFirestore,
  caller: string | undefined,
  data: unknown,
): Promise<unknown> {
  return setGroupRecurringDayRulesWithDeps(fake.db, caller, data, allowRateLimit);
}

/** Every refusal must leave the store exactly as seeded. */
async function expectRefused(
  data: unknown,
  code: string,
  caller: string | undefined = "admin",
  reason?: string,
): Promise<void> {
  const fake = fixture();
  const before = JSON.stringify([...fake.docs.entries()]);
  const err = await captureError(() => save(fake, caller, data));
  assertEqual(err.code, code, "error code");
  if (reason !== undefined) assertEqual(err.reason, reason, "refusal reason");
  assertEqual(fake.writes.length, 0, "no write applied");
  assertEqual(JSON.stringify([...fake.docs.entries()]), before, "store unchanged");
}

function fullWeek(): Record<string, unknown>[] {
  const rows: Record<string, unknown>[] = [];
  for (let day = 1; day <= 7; day++) {
    rows.push(row(day, "lunch", "tag", "soppa"));
    rows.push(row(day, "middag", "quick", ""));
  }
  return rows;
}

const cases: UnitCase[] = [
  // --- fixedDays (v2) ---------------------------------------------------------
  {
    name: "fixedDays: an admin saves two cells; the stored map is the canonical map",
    fn: async () => {
      const fake = fixture();
      await save(fake, "admin", {
        groupId: "g1",
        fixedDays: { "1-middag": FISH_MONDAY_CELL, "5-middag": NEED_FRIDAY_CELL },
      });
      assertEqual(
        JSON.stringify(storedDays(fake)),
        JSON.stringify({ "1-middag": FISH_MONDAY_CELL, "5-middag": NEED_FRIDAY_CELL }),
        "stored fixedDays",
      );
    },
  },
  {
    name: "fixedDays: the save deletes the v1 list in the same update",
    fn: async () => {
      const fake = fixture();
      fake.seed("chat_groups/g1", {
        ...fake.read("chat_groups/g1"),
        recurringDayRules: [FISH_MONDAY],
      });
      const before = fake.read("chat_groups/g1") ?? {};
      await save(fake, "admin", { groupId: "g1", fixedDays: { "1-middag": FISH_MONDAY_CELL } });
      const after = fake.read("chat_groups/g1") ?? {};
      assertEqual("recurringDayRules" in after, false, "v1 list removed");
      assertEqual(
        JSON.stringify(changedKeys(before, after)),
        JSON.stringify(["fixedDays", "recurringDayRules"]),
        "changed keys",
      );
      assertEqual(fake.writes.length, 1, "one write");
      assertEqual(fake.writes[0].path, "chat_groups/g1", "the group document only");
      assertEqual(stored(fake, "g2"), undefined, "the other group is untouched");
      assertEqual(storedDays(fake, "g2"), undefined, "the other group has no fixedDays");
    },
  },
  {
    // Absent paused is written false, need is sorted, and the key order is
    // FIXED_DAY_KEYS, not the request's.
    name: "fixedDays: the stored map is the rebuild, not the request's object",
    fn: async () => {
      const fake = fixture();
      await save(fake, "admin", {
        groupId: "g1",
        fixedDays: {
          "5-middag": { need: ["mjölk", "gluten"], text: "Tacos, anpassad kost" },
          "1-lunch": { text: "Soppa" },
        },
      });
      assertEqual(
        JSON.stringify(storedDays(fake)),
        JSON.stringify({
          "1-lunch": { text: "Soppa", paused: false },
          "5-middag": { text: "Tacos, anpassad kost", paused: false, need: ["gluten", "mjölk"] },
        }),
        "canonical cells",
      );
    },
  },
  {
    name: "fixedDays: an empty map is saved (the admin removed every cell)",
    fn: async () => {
      const fake = fixture();
      fake.seed("chat_groups/g1", {
        ...fake.read("chat_groups/g1"),
        fixedDays: { "1-middag": FISH_MONDAY_CELL },
      });
      await save(fake, "admin", { groupId: "g1", fixedDays: {} });
      assertEqual(JSON.stringify(storedDays(fake)), "{}", "stored fixedDays");
    },
  },
  {
    name: "fixedDays: twenty-one cells are saved",
    fn: async () => {
      const fake = fixture();
      assertEqual(MAX_FIXED_DAYS, 21, "the bound is 21");
      assertEqual(FIXED_DAY_KEYS.length, MAX_FIXED_DAYS, "one key per cell");
      await save(fake, "admin", { groupId: "g1", fixedDays: fullDays() });
      assertEqual(Object.keys(storedDays(fake) as object).length, 21, "stored count");
    },
  },
  {
    name: "fixedDays: a 22nd key is refused by the count",
    fn: () => expectDaysRefused({ ...fullDays(), "8-middag": cell("Soppa") }, "too many cells"),
  },
  {
    name: "fixedDays: a key outside day 1-7 x lunch, middag, ovrigt is refused",
    fn: async () => {
      for (const key of ["8-middag", "0-lunch", "1-frukost", "1-Middag", "1-middag ", "middag"]) {
        await expectDaysRefused({ [key]: cell("Soppa") }, "unknown cell key");
      }
    },
  },
  {
    name: "fixedDays: a value that is not a map is refused",
    fn: async () => {
      for (const fixedDays of [null, "{}", [FISH_MONDAY_CELL], 3]) {
        await expectDaysRefused(fixedDays, "not a map");
      }
    },
  },
  {
    name: "fixedDays: a cell that is not a plain object is refused",
    fn: async () => {
      for (const bad of [null, "Fisk", 3, [FISH_MONDAY_CELL]]) {
        await expectDaysRefused({ "1-middag": bad }, "cell 1-middag: not an object");
      }
    },
  },
  {
    name: "fixedDays: an extra key in a cell is refused (author, uid, timestamp or anything else)",
    fn: async () => {
      for (const key of ["createdBy", "uid", "updatedAt", "note", "id"]) {
        await expectDaysRefused(
          { "1-middag": { ...FISH_MONDAY_CELL, [key]: "x" } },
          "cell 1-middag: unknown key",
        );
      }
    },
  },
  {
    name: "fixedDays: 80 characters are saved and 81 are refused",
    fn: async () => {
      const fake = fixture();
      await save(fake, "admin", { groupId: "g1", fixedDays: { "1-middag": cell("a".repeat(80)) } });
      assertEqual(
        ((storedDays(fake) as Record<string, { text: string }>)["1-middag"]).text.length,
        80,
        "80 stored",
      );
      await expectDaysRefused({ "1-middag": cell("a".repeat(81)) }, "cell 1-middag: text");
    },
  },
  {
    name: "fixedDays: a text outside the app's characters, or dotted like an address, is refused",
    fn: async () => {
      for (const text of [
        "",
        "a\u030Angbåt", // NFD å: a + combining ring
        "fisk\u202E", // right-to-left override
        "www.x.se",
        "x.se",
        "fisk: lax",
        "a@b",
        "crème",
        "fisk\n",
        "\u00A0fisk",
      ]) {
        await expectDaysRefused({ "1-middag": cell(text) }, "cell 1-middag: text");
      }
      for (const text of [undefined, 3, ["Fisk"]]) {
        await expectDaysRefused({ "1-middag": { text, paused: false } }, "cell 1-middag: text");
      }
    },
  },
  {
    name: "fixedDays: a text in the app's characters is saved",
    fn: async () => {
      const fake = fixture();
      const text = "Ärtsoppa, pannkakor 1/2 och café-Ü 3.5 dl.";
      await save(fake, "admin", { groupId: "g1", fixedDays: { "4-middag": cell(text) } });
      assertEqual(
        ((storedDays(fake) as Record<string, { text: string }>)["4-middag"]).text,
        text,
        "stored text",
      );
    },
  },
  {
    name: "fixedDays: a non-boolean paused is refused; a paused cell is saved",
    fn: async () => {
      for (const paused of ["x", "false", 1, null]) {
        await expectDaysRefused({ "1-middag": cell("Fisk", { paused }) }, "cell 1-middag: paused");
      }
      const fake = fixture();
      await save(fake, "admin", { groupId: "g1", fixedDays: { "2-lunch": cell("Fisk", { paused: true }) } });
      assertEqual(
        JSON.stringify(storedDays(fake)),
        JSON.stringify({ "2-lunch": { text: "Fisk", paused: true } }),
        "paused stored",
      );
    },
  },

  // --- fixedDays: the allergen demand (`need`) --------------------------------
  {
    name: "need: every allergen key is accepted with the phrase",
    fn: async () => {
      for (const key of ALLERGEN_KEYS) {
        const fake = fixture();
        await save(fake, "admin", {
          groupId: "g1",
          fixedDays: { "1-middag": cell("Anpassad kost", { need: [key] }) },
        });
        assertEqual(
          JSON.stringify((storedDays(fake) as Record<string, { need: string[] }>)["1-middag"].need),
          JSON.stringify([key]),
          `need ${key}`,
        );
      }
    },
  },
  {
    name: "need: an unknown key or free text is refused",
    fn: async () => {
      for (const need of [["pizza"], ["nötallergi"], ["Gluten"], ["gluten", "glutenfritt"], [""], [3]]) {
        await expectDaysRefused(
          { "1-middag": cell("Fisk, anpassad kost", { need }) },
          "cell 1-middag: need",
        );
      }
    },
  },
  {
    name: "need: a repeated key, an empty list or a non-list is refused",
    fn: async () => {
      for (const need of [["gluten", "gluten"], [], "gluten", { 0: "gluten" }, null]) {
        await expectDaysRefused(
          { "1-middag": cell("Fisk, anpassad kost", { need }) },
          "cell 1-middag: need",
        );
      }
    },
  },
  {
    name: "need: need without the phrase is refused",
    fn: () =>
      expectDaysRefused(
        { "1-middag": cell("Fisk", { need: ["gluten"] }) },
        "cell 1-middag: need without phrase",
      ),
  },
  {
    name: "need: the phrase without need is refused",
    fn: async () => {
      for (const text of ["Anpassad kost", "Fisk, anpassad kost", "fisk ANPASSAD  KOST"]) {
        await expectDaysRefused({ "1-middag": cell(text) }, "cell 1-middag: phrase without need");
      }
    },
  },
  {
    // "anpassad kost" inside a longer word is not the phrase.
    name: "need: the phrase counts as whole words only",
    fn: async () => {
      const fake = fixture();
      await save(fake, "admin", {
        groupId: "g1",
        fixedDays: { "1-middag": cell("Oanpassad kostym") },
      });
      assertEqual(
        JSON.stringify(storedDays(fake)),
        JSON.stringify({ "1-middag": { text: "Oanpassad kostym", paused: false } }),
        "no phrase, no need",
      );
    },
  },
  {
    name: "group text: an allergen-free word from the code lexicon is refused, in any case",
    fn: async () => {
      for (const text of ["Glutenfritt", "Pasta, glutenfria", "LAKTOSFRI", "fisk/nötfri", "Tacos, mjolkfritt"]) {
        await expectDaysRefused({ "1-middag": cell(text) }, "cell 1-middag: allergen word");
      }
      await expectDaysRefused(
        { "1-middag": cell("Glutenfritt, anpassad kost", { need: ["gluten"] }) },
        "cell 1-middag: allergen word",
      );
    },
  },
  {
    // Whole words, not substrings: "Nötkött" holds "nöt", and
    // "Köttfrikadeller" holds "köttfri".
    name: "group text: Nötkött, Köttfrikadeller and Fisk are saved",
    fn: async () => {
      const fake = fixture();
      await save(fake, "admin", {
        groupId: "g1",
        fixedDays: {
          "1-middag": cell("Nötkött"),
          "2-middag": cell("Fisk, anpassad kost", { need: ["fisk"] }),
          "3-middag": cell("Köttfrikadeller"),
        },
      });
      assertEqual(
        JSON.stringify(storedDays(fake)),
        JSON.stringify({
          "1-middag": { text: "Nötkött", paused: false },
          "2-middag": { text: "Fisk, anpassad kost", paused: false, need: ["fisk"] },
          "3-middag": { text: "Köttfrikadeller", paused: false },
        }),
        "stored",
      );
    },
  },
  {
    // Personal cells are checked by firestore.rules, not here; the exported
    // check keeps their shape exact for any server caller.
    name: "checkFixedDays personal mode: exactly text and paused, no word list",
    fn: () => {
      const personal = { group: false };
      const ok = checkFixedDays({ "1-middag": cell("Glutenfritt") }, personal);
      assertEqual(ok.ok, true, "a personal text may name an allergen");
      const withNeed = checkFixedDays(
        { "1-middag": cell("Fisk, anpassad kost", { need: ["gluten"] }) },
        personal,
      );
      assertEqual(
        withNeed.ok ? "ok" : withNeed.problem,
        "cell 1-middag: unknown key",
        "a personal cell carries no need",
      );
    },
  },

  // --- fixedDays: who may save, and the request shape --------------------------
  {
    name: "fixedDays: an ordinary member, a non-member and an admin of another group are refused",
    fn: async () => {
      for (const caller of ["member", "stranger", "admin2"]) {
        await expectRefused(
          { groupId: "g1", fixedDays: { "1-middag": FISH_MONDAY_CELL } },
          "permission-denied",
          caller,
        );
      }
    },
  },
  {
    name: "fixedDays: a refused cell is refused before the group is read",
    fn: async () => {
      // A missing group with a bad map answers invalid-argument, as a v1 save does.
      await expectRefused(
        { groupId: "nope", fixedDays: { "1-middag": cell("www.x.se") } },
        "invalid-argument",
        "admin",
      );
    },
  },
  {
    name: "a request with both fixedDays and rules is refused",
    fn: () =>
      expectRefused(
        { groupId: "g1", fixedDays: {}, rules: [] },
        "invalid-argument",
        "admin",
        "both fixedDays and rules",
      ),
  },
  {
    // An older app saving after a newer one: only the v1 field changes, and
    // newer apps keep reading fixedDays.
    name: "v1 rules after a fixedDays save write only the v1 field",
    fn: async () => {
      const fake = fixture();
      await save(fake, "admin", { groupId: "g1", fixedDays: { "1-middag": FISH_MONDAY_CELL } });
      const before = fake.read("chat_groups/g1") ?? {};
      await save(fake, "admin", { groupId: "g1", rules: [TACO_FRIDAY] });
      const after = fake.read("chat_groups/g1") ?? {};
      assertEqual(
        JSON.stringify(changedKeys(before, after)),
        JSON.stringify(["recurringDayRules"]),
        "changed keys",
      );
      assertEqual(
        JSON.stringify(storedDays(fake)),
        JSON.stringify({ "1-middag": FISH_MONDAY_CELL }),
        "fixedDays untouched",
      );
    },
  },
  {
    name: "the log carries counts, never a cell's key, text or need",
    fn: async () => {
      const fake = fixture();
      const logged: unknown[][] = [];
      const original = logger.info;
      logger.info = (...args: unknown[]) => void logged.push(args);
      try {
        await save(fake, "admin", {
          groupId: "g1",
          fixedDays: { "1-middag": FISH_MONDAY_CELL, "5-middag": NEED_FRIDAY_CELL },
        });
      } finally {
        logger.info = original;
      }
      assertEqual(logged.length, 1, "one log line");
      assertEqual(
        JSON.stringify(logged[0][1]),
        JSON.stringify({ groupId: "g1", ruleCount: 2 }),
        "log payload",
      );
      const line = JSON.stringify(logged);
      for (const secret of ["Fisk", "Tacos", "anpassad", "gluten", "1-middag", "5-middag"]) {
        assertEqual(line.includes(secret), false, `log names ${secret}`);
      }
    },
  },

  // --- rules (v1, an app from before fixedDays) ------------------------------
  {
    name: "an admin saves two rows; the stored rows equal the canonical rows",
    fn: async () => {
      const fake = fixture();
      await save(fake, "admin", { groupId: "g1", rules: [FISH_MONDAY, TACO_FRIDAY] });
      assertEqual(
        JSON.stringify(stored(fake)),
        JSON.stringify([FISH_MONDAY, TACO_FRIDAY]),
        "stored rules",
      );
    },
  },
  {
    // The stored row is rebuilt from the checked fields, never the raw input.
    // Absent flags are written as false, and the key order is the server's.
    name: "the stored row is the rebuild, not the request's object",
    fn: async () => {
      const fake = fixture();
      const sparse = {
        paused: false,
        value: "fish",
        kind: "proteinCategory",
        meal: "middag",
        weekday: 1,
        id: "1-middag",
      };
      await save(fake, "admin", { groupId: "g1", rules: [sparse] });
      assertEqual(
        JSON.stringify(stored(fake)),
        JSON.stringify([FISH_MONDAY]),
        "stored as the canonical seven keys",
      );
    },
  },
  {
    name: "an empty list is saved (the admin removed every rule)",
    fn: async () => {
      const fake = fixture();
      fake.seed("chat_groups/g1", { ...fake.read("chat_groups/g1"), recurringDayRules: [FISH_MONDAY] });
      await save(fake, "admin", { groupId: "g1", rules: [] });
      assertEqual(JSON.stringify(stored(fake)), "[]", "stored rules");
    },
  },
  {
    name: "fourteen rows are saved",
    fn: async () => {
      const fake = fixture();
      const rules = fullWeek();
      assertEqual(rules.length, MAX_RECURRING_DAY_RULES, "premise: a full week");
      assertEqual(MAX_RECURRING_DAY_RULES, 14, "the bound is 14");
      await save(fake, "admin", { groupId: "g1", rules });
      assertEqual((stored(fake) as unknown[]).length, 14, "stored count");
    },
  },
  {
    name: "fifteen rows are refused by the count",
    fn: async () => {
      // Fourteen ids exist, so a fifteenth row always repeats one and the
      // duplicate check would refuse it too. The reason is asserted so the
      // count check itself is what this case measures.
      const rules = [...fullWeek(), row(1, "middag", "tag", "taco")];
      await expectRefused({ groupId: "g1", rules }, "invalid-argument", "admin", "too many rules");
    },
  },
  {
    name: "v1: only recurringDayRules changes on the group document",
    fn: async () => {
      const fake = fixture();
      const before = fake.read("chat_groups/g1") ?? {};
      await save(fake, "admin", { groupId: "g1", rules: [TACO_FRIDAY] });
      const after = fake.read("chat_groups/g1") ?? {};
      const changed = [...new Set([...Object.keys(before), ...Object.keys(after)])]
        .filter((k) => JSON.stringify(before[k]) !== JSON.stringify(after[k]))
        .sort();
      assertEqual(JSON.stringify(changed), JSON.stringify(["recurringDayRules"]), "changed keys");
      assertEqual(fake.writes.length, 1, "one write");
      assertEqual(fake.writes[0].path, "chat_groups/g1", "the group document only");
      assertEqual(
        JSON.stringify(Object.keys(fake.writes[0].data ?? {})),
        JSON.stringify(["recurringDayRules"]),
        "the update names one field (no updatedAt)",
      );
      assertEqual(stored(fake, "g2"), undefined, "the other group is untouched");
    },
  },

  // --- who may save: one indistinguishable refusal ------------------------
  {
    name: "an ordinary member is refused",
    fn: () => expectRefused({ groupId: "g1", rules: [FISH_MONDAY] }, "permission-denied", "member"),
  },
  {
    name: "a non-member is refused",
    fn: () => expectRefused({ groupId: "g1", rules: [FISH_MONDAY] }, "permission-denied", "stranger"),
  },
  {
    name: "an admin of ANOTHER group is refused",
    fn: () => expectRefused({ groupId: "g1", rules: [FISH_MONDAY] }, "permission-denied", "admin2"),
  },
  {
    name: "a missing group is refused with the same code",
    fn: () => expectRefused({ groupId: "nope", rules: [FISH_MONDAY] }, "permission-denied", "admin"),
  },
  {
    // An id left in adminIds after its owner left the member list.
    name: "an admin id that is no longer a member is refused",
    fn: async () => {
      const fake = new FakeFirestore();
      seedGroup(fake, "g1", ["member"], ["gone"]);
      assertEqual(
        await capture(() => save(fake, "gone", { groupId: "g1", rules: [FISH_MONDAY] })),
        "permission-denied",
        "error code",
      );
      assertEqual(fake.writes.length, 0, "no write applied");
    },
  },
  {
    name: "a signed-out caller is refused before the rate limit",
    fn: async () => {
      const fake = fixture();
      let spent = 0;
      const err = await capture(() =>
        setGroupRecurringDayRulesWithDeps(
          fake.db,
          undefined,
          { groupId: "g1", rules: [] },
          { rateLimit: async () => void spent++ },
        ),
      );
      assertEqual(err, "unauthenticated", "error code");
      assertEqual(spent, 0, "no bucket spent");
      assertEqual(fake.writes.length, 0, "no write applied");
    },
  },
  {
    name: "a refused rate limit stops the call",
    fn: async () => {
      const fake = fixture();
      const err = await capture(() =>
        setGroupRecurringDayRulesWithDeps(
          fake.db,
          "admin",
          { groupId: "g1", rules: [FISH_MONDAY] },
          {
            rateLimit: async () => {
              throw Object.assign(new Error("limited"), { code: "resource-exhausted" });
            },
          },
        ),
      );
      assertEqual(err, "resource-exhausted", "error code");
      assertEqual(stored(fake), undefined, "nothing stored");
    },
  },
  {
    name: "a malformed groupId is refused",
    fn: async () => {
      for (const groupId of ["", "a/b", 42, undefined]) {
        await expectRefused({ groupId, rules: [] }, "invalid-argument");
      }
    },
  },
  {
    name: "no request body at all is refused",
    fn: () => expectRefused(undefined, "invalid-argument"),
  },

  // --- row validation -------------------------------------------------------
  {
    name: "rules that are not a list are refused",
    fn: async () => {
      for (const rules of [undefined, null, "[]", { 0: FISH_MONDAY }]) {
        await expectRefused({ groupId: "g1", rules }, "invalid-argument", "admin", "not a list");
      }
    },
  },
  {
    name: "a row that is not a plain object is refused",
    fn: async () => {
      for (const bad of [null, "1-middag", 3, [FISH_MONDAY]]) {
        await expectRefused({ groupId: "g1", rules: [bad] }, "invalid-argument", "admin", "row 0: not an object");
      }
    },
  },
  {
    name: "an extra key is refused (author, uid, timestamp or anything else)",
    fn: async () => {
      for (const key of ["createdBy", "uid", "updatedAt", "note"]) {
        await expectRefused(
          { groupId: "g1", rules: [{ ...FISH_MONDAY, [key]: "x" }] },
          "invalid-argument",
          "admin",
          "row 0: unknown key",
        );
      }
    },
  },
  {
    name: "weekday 0, 8, 1.5 and '1' are refused",
    fn: async () => {
      for (const weekday of [0, 8, 1.5, "1"]) {
        await expectRefused(
          { groupId: "g1", rules: [{ ...FISH_MONDAY, weekday, id: `${weekday}-middag` }] },
          "invalid-argument",
          "admin",
          "row 0: weekday",
        );
      }
    },
  },
  {
    name: "meal 'ovrigt' is refused",
    fn: () =>
      expectRefused(
        { groupId: "g1", rules: [row(1, "ovrigt", "proteinCategory", "fish")] },
        "invalid-argument",
        "admin",
        "row 0: meal",
      ),
  },
  {
    name: "an unknown kind is refused",
    fn: () =>
      expectRefused(
        { groupId: "g1", rules: [row(1, "middag", "ingredient", "fish")] },
        "invalid-argument",
        "admin",
        "row 0: kind",
      ),
  },
  {
    name: "a value outside the table, or under the wrong kind, is refused",
    fn: async () => {
      for (const [kind, value] of [
        ["tag", "pizza"],
        ["tag", "fish"],
        ["proteinCategory", "taco"],
        ["dietary", "poultry"],
        ["tag", ""],
      ]) {
        await expectRefused(
          { groupId: "g1", rules: [row(1, "middag", kind, value)] },
          "invalid-argument",
          "admin",
          "row 0: value",
        );
      }
    },
  },
  {
    name: "a quick rule with a value, or without quick: true, is refused",
    fn: async () => {
      await expectRefused(
        { groupId: "g1", rules: [row(1, "middag", "quick", "fish")] },
        "invalid-argument",
        "admin",
        "row 0: quick rule",
      );
      await expectRefused(
        { groupId: "g1", rules: [row(1, "middag", "quick", "", { quick: false })] },
        "invalid-argument",
        "admin",
        "row 0: quick rule",
      );
    },
  },
  {
    name: "a non-boolean paused or quick is refused",
    fn: async () => {
      await expectRefused(
        { groupId: "g1", rules: [{ ...FISH_MONDAY, paused: "false" }] },
        "invalid-argument",
        "admin",
        "row 0: flag",
      );
      await expectRefused(
        { groupId: "g1", rules: [{ ...FISH_MONDAY, quick: 1 }] },
        "invalid-argument",
        "admin",
        "row 0: flag",
      );
    },
  },
  {
    name: "an id that does not match weekday and meal is refused",
    fn: async () => {
      for (const id of ["2-middag", "1-lunch", "fish", undefined]) {
        await expectRefused(
          { groupId: "g1", rules: [{ ...FISH_MONDAY, id }] },
          "invalid-argument",
          "admin",
          "row 0: id",
        );
      }
    },
  },
  {
    name: "a duplicate id is refused",
    fn: () =>
      expectRefused(
        { groupId: "g1", rules: [FISH_MONDAY, row(1, "middag", "tag", "taco")] },
        "invalid-argument",
        "admin",
        "row 1: duplicate id",
      ),
  },
  {
    name: "a 10 kB value string is refused",
    fn: () =>
      expectRefused(
        { groupId: "g1", rules: [row(1, "middag", "tag", "x".repeat(10_000))] },
        "invalid-argument",
        "admin",
        "row 0: value",
      ),
  },
  {
    name: "a paused food rule and a quick food rule are accepted as stored",
    fn: async () => {
      const fake = fixture();
      const rules = [
        row(2, "lunch", "dietary", "vegetarisk", { paused: true }),
        row(3, "middag", "tag", "pasta-dish", { quick: true }),
      ];
      await save(fake, "admin", { groupId: "g1", rules });
      assertEqual(JSON.stringify(stored(fake)), JSON.stringify(rules), "stored rules");
    },
  },

  {
    name: "the callable spends its own rate-limit bucket",
    fn: () => {
      const src = fs.readFileSync(
        path.join(__dirname, "../groups/set-group-recurring-day-rules.ts"),
        "utf8",
      );
      assertEqual(
        /enforceRateLimit\(uid, "setGroupRecurringDayRules"\)/.test(src),
        true,
        "literal key",
      );
    },
  },
  {
    name: "RATE_LIMIT_CONFIGS defines a setGroupRecurringDayRules bucket",
    fn: () => {
      const cfg = RATE_LIMIT_CONFIGS.setGroupRecurringDayRules;
      assertEqual(typeof cfg?.maxTokens, "number", "maxTokens");
      assertEqual(typeof cfg?.refillRate, "number", "refillRate");
    },
  },
];

void runTests("setGroupRecurringDayRules — BUT-2490", cases);
