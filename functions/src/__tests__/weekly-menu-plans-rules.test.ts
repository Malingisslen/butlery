/**
 * Firestore rules tests for `/weekly_menu_plans/{planId}` and
 * `/group_weekly_menu_plans/{planId}` (BUT-1961 follow-up).
 *
 * Why this file exists, measured 2026-08-27: neither collection had a rules
 * test. Both update rules refuse a changed `createdAt`, and nothing checked it.
 *
 * That deny is what keeps a stale-read save from landing on a stored week: a
 * plan built from `WeeklyMenuPlan.empty` or `GroupWeeklyMenuPlan.empty` carries
 * a FRESH `createdAt` (both stamp `clock.now()`), `copyWith` preserves it, and
 * both repositories' `save()` writes the whole document with a non-merge `.set`.
 *
 * The protection therefore has two halves, and this file pins ONE of them.
 * W2 and G1 pin the RULE half — they build their bodies from a literal, not
 * from `empty()`, so a change to the constructor leaves them green.
 *
 * The constructor half is pinned in Dart, once per constructor:
 * `weekly_menu_plan_test.dart`'s "empty starts on a Monday with no entries
 * (clock-pinned)" and `group_weekly_menu_plan_test.dart`'s "stamps a FRESH
 * createdAt from the clock". The group one was added 2026-08-27 — until then
 * that half was unguarded, and G1 would have kept passing while pinning a
 * hazard that no longer existed.
 *
 * Mutation-probed 2026-08-27: dropping `createdAt` from either collection's
 * `cannotModify` reddens exactly that collection's test and nothing else.
 *
 * Prerequisite: Firestore emulator running locally
 * (`firebase emulators:start --only firestore --project demo-test`).
 *
 * Run with: npx ts-node src/__tests__/weekly-menu-plans-rules.test.ts
 */

import * as fs from "fs";
import {
  MAX_TRAIL_ROWS,
  MAX_CONTRIBUTOR_UIDS,
} from "../groups/remove-chat-group-member";
import * as path from "path";
import firebase from "firebase/compat/app";
import "firebase/compat/firestore";
import {
  initializeTestEnvironment,
  RulesTestEnvironment,
  assertFails,
  assertSucceeds,
} from "@firebase/rules-unit-testing";

// MUTATION-PROBE SEAM (same contract as writer-payload-rules.test.ts).
import { BAD_PARTIES, PARTY_NEED_KEYS } from "./_party-cases";
const PROJECT_ID =
  process.env.PROBE_PROJECT_ID ?? "butlery-rules-weekly-menu-plans";
const RULES_PATH =
  process.env.PROBE_RULES_PATH ??
  path.resolve(__dirname, "../../../firestore.rules");

const OWNER_UID = "wmp-owner-uid";
const STRANGER_UID = "wmp-stranger-uid";
// A uid that is a plain string prefix of OWNER_UID. The delete/read rule is
// `planId.matches('^' + uid + '_.*')`, so the separator is the only thing
// keeping this actor out of the owner's documents.
const PREFIX_UID = "wmp-owner";

/** Doc ids are `{uid}_{YYYY-Www}` — the rule matches on that prefix. */
const OWNED_ID = `${OWNER_UID}_2026-W18`;
// Its own id so the delete cases below cannot pull the document out from under
// the update/read cases above, whatever order anyone reorders them into.
const OWNED_DELETE_ID = `${OWNER_UID}_2026-W20`;

const GROUP_ID = "wmp-group";
const GROUP_PLAN_ID = `${GROUP_ID}_2026-W18`;

const CREATED_AT = new Date("2026-04-01T10:00:00Z");
const LATER = new Date("2026-04-28T10:00:00Z");

let env: RulesTestEnvironment;

async function setup(): Promise<void> {
  const rules = fs.readFileSync(RULES_PATH, "utf8");
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules, host: "127.0.0.1", port: 8080 },
  });
  // Without this a second local run against a warm emulator turns W1's CREATE
  // into an UPDATE, which the rule also allows — the test keeps its name and
  // stops testing it.
  await env.clearFirestore();
}

async function teardown(): Promise<void> {
  if (env) await env.cleanup();
}

type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
function test(name: string, fn: TestFn): void {
  tests.push({ name, fn });
}

function planBody(
  uid: string,
  extra: Record<string, unknown> = {}
): Record<string, unknown> {
  return {
    userId: uid,
    weekStartDate: new Date("2026-04-27T00:00:00Z"),
    entries: [],
    createdAt: CREATED_AT,
    updatedAt: CREATED_AT,
    schemaVersion: 1,
    ...extra,
  };
}

async function seed(id: string, body: Record<string, unknown>): Promise<void> {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(`weekly_menu_plans/${id}`).set(body);
  });
}

// W1: a week with no document yet is a CREATE, and it is allowed. This is the
// case BUT-1961 restored offline — planning a week that does not exist.
test("a week with no document can be created by its owner", async () => {
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`weekly_menu_plans/${OWNER_UID}_2026-W19`)
      .set(planBody(OWNER_UID))
  );
});

// W2: the load-bearing one. A plan built from `WeeklyMenuPlan.empty` carries a
// FRESH createdAt, so writing it over an existing week is an update with a
// changed createdAt, and the rule refuses it.
test("an empty plan with a fresh createdAt cannot overwrite a real week", async () => {
  await seed(
    OWNED_ID,
    planBody(OWNER_UID, { entries: [{ recipeId: "r1", day: "mon" }] })
  );
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`weekly_menu_plans/${OWNED_ID}`)
      .set(planBody(OWNER_UID, { createdAt: LATER, updatedAt: LATER }))
  );
});

// W3: the counterpart, so W2 is not passing because ALL writes fail. A genuine
// edit keeps createdAt and is allowed.
test("an edit that preserves createdAt is allowed", async () => {
  await seed(OWNED_ID, planBody(OWNER_UID));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`weekly_menu_plans/${OWNED_ID}`)
      .set(
        planBody(OWNER_UID, {
          entries: [{ recipeId: "r2", day: "tue" }],
          updatedAt: LATER,
        })
      )
  );
});

// R1-R8 (BUT-2215): `weekSaveBuiltOnStored` on the update limb. Each body is
// built from `planBody`, so it keeps createdAt and userId and only the
// lineage fields can decide. Which conjunct each test pins:
//   R2, R8 (deny) — `baseRevId == stored revId` (the queued chain; a scrub
//        built on a stale read);
//   R3 (deny) — `revId is string`;
//   R4 (deny) — `revId != stored revId`;
//   R5 (allow) — the `!('revId' in …)` compat disjunct: without it the
//        missing field makes the rule error, which denies;
//   R6 (deny, then allow) — a null stored revId compares with the base.
// R1, R6's second write and R7 are the allow controls, so the denies are not
// passing because every write fails.
// R1
test("a week save built on the stored revision is allowed", async () => {
  await seed(OWNED_ID, planBody(OWNER_UID, { revId: "rev-a" }));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`weekly_menu_plans/${OWNED_ID}`)
      .set(
        planBody(OWNER_UID, {
          revId: "rev-b",
          baseRevId: "rev-a",
          updatedAt: LATER,
        })
      )
  );
});

// R2
test("a queued save built on a copy that never landed is denied", async () => {
  // Device A queued rev-a1 then rev-a2 (built on rev-a1) on top of rev-0;
  // device B landed rev-b1 first. rev-a1 is refused (base rev-0), and rev-a2
  // must be refused too: its base rev-a1 is not what is stored.
  await seed(OWNED_ID, planBody(OWNER_UID, { revId: "rev-b1", baseRevId: "rev-0" }));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`weekly_menu_plans/${OWNED_ID}`)
      .set(
        planBody(OWNER_UID, {
          revId: "rev-a2",
          baseRevId: "rev-a1",
          updatedAt: LATER,
        })
      )
  );
});

// R3
test("a week save whose revId is not a string is denied", async () => {
  await seed(OWNED_ID, planBody(OWNER_UID, { revId: "rev-a" }));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`weekly_menu_plans/${OWNED_ID}`)
      .set(planBody(OWNER_UID, { revId: 7, baseRevId: "rev-a", updatedAt: LATER }))
  );
});

// R4
test("a week save that reuses the stored revId is denied", async () => {
  await seed(OWNED_ID, planBody(OWNER_UID, { revId: "rev-a" }));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`weekly_menu_plans/${OWNED_ID}`)
      .set(
        planBody(OWNER_UID, {
          revId: "rev-a",
          baseRevId: "rev-a",
          updatedAt: LATER,
        })
      )
  );
});

// R5
test("a save without revId from an older app is allowed", async () => {
  await seed(OWNED_ID, planBody(OWNER_UID, { revId: "rev-a" }));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`weekly_menu_plans/${OWNED_ID}`)
      .set(planBody(OWNER_UID, { updatedAt: LATER }))
  );
});

// R6
test("the first save on a week without revId names no base", async () => {
  await seed(OWNED_ID, planBody(OWNER_UID));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`weekly_menu_plans/${OWNED_ID}`)
      .set(
        planBody(OWNER_UID, {
          revId: "rev-b",
          baseRevId: "rev-x",
          updatedAt: LATER,
        })
      )
  );
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`weekly_menu_plans/${OWNED_ID}`)
      .set(planBody(OWNER_UID, { revId: "rev-b", updatedAt: LATER }))
  );
});

// R7
test("a recipe scrub built on the stored revision is allowed", async () => {
  await seed(
    OWNED_ID,
    planBody(OWNER_UID, {
      revId: "rev-a",
      entries: [{ recipeId: "r1", day: "mon" }],
    })
  );
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`weekly_menu_plans/${OWNED_ID}`)
      .update({ entries: [], revId: "rev-scrub", baseRevId: "rev-a" })
  );
});

// R8
test("a recipe scrub built on a stale read is denied", async () => {
  await seed(
    OWNED_ID,
    planBody(OWNER_UID, {
      revId: "rev-b",
      baseRevId: "rev-a",
      entries: [{ recipeId: "r1", day: "mon" }],
    })
  );
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`weekly_menu_plans/${OWNED_ID}`)
      .update({ entries: [], revId: "rev-scrub", baseRevId: "rev-a" })
  );
});

// L1–L5 (BUT-2486): a week's `lunchboxes` is a map keyed by weekday name.
const LUNCHBOX = {
  source: "leftovers",
  fromDay: "mon",
  portions: 2,
  takerIds: ["diner-1"],
};

test("a week with lunchboxes keyed by weekday is allowed", async () => {
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`weekly_menu_plans/${OWNER_UID}_2026-W30`)
      .set(planBody(OWNER_UID, { lunchboxes: { tue: LUNCHBOX } }))
  );
});

test("lunchboxes that are not a map are denied", async () => {
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`weekly_menu_plans/${OWNER_UID}_2026-W31`)
      .set(planBody(OWNER_UID, { lunchboxes: [LUNCHBOX] }))
  );
});

test("a lunchbox under a key that is not a weekday is denied", async () => {
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`weekly_menu_plans/${OWNER_UID}_2026-W32`)
      .set(planBody(OWNER_UID, { lunchboxes: { tue: LUNCHBOX, mon2: LUNCHBOX } }))
  );
});

test("an update adding a lunchbox under a non-weekday key is denied", async () => {
  await seed(OWNED_ID, planBody(OWNER_UID, { revId: "rev-l" }));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`weekly_menu_plans/${OWNED_ID}`)
      .update({
        lunchboxes: { day8: LUNCHBOX },
        revId: "rev-l2",
        baseRevId: "rev-l",
      })
  );
});

// The recipe scrub's partial update, which writes `lunchboxes` beside
// `entries` and the lineage fields.
test("a recipe scrub that also rewrites lunchboxes is allowed", async () => {
  await seed(
    OWNED_ID,
    planBody(OWNER_UID, {
      revId: "rev-s",
      entries: [{ recipeId: "r1", day: "mon" }],
      lunchboxes: { tue: LUNCHBOX, wed: { ...LUNCHBOX, source: "prepDay" } },
    })
  );
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`weekly_menu_plans/${OWNED_ID}`)
      .update({
        entries: [],
        lunchboxes: { tue: LUNCHBOX },
        revId: "rev-s2",
        baseRevId: "rev-s",
      })
  );
});

// L6: the allow twin of the non-weekday update deny above. Same seed, verb and
// lineage; only the key differs. A week without lunchboxes gaining its first.
test("an update adding a lunchbox under a weekday key is allowed", async () => {
  await seed(OWNED_ID, planBody(OWNER_UID, { revId: "rev-l" }));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`weekly_menu_plans/${OWNED_ID}`)
      .update({
        lunchboxes: { tue: LUNCHBOX },
        revId: "rev-l2",
        baseRevId: "rev-l",
      })
  );
});

// L7: the deny twin of the scrub allow above. Same seed; the written map gains a
// non-weekday key. The stored lunchboxes are valid, so a check that read the
// stored map instead of the written one would let this through.
test("an update to stored lunchboxes adding a non-weekday key is denied", async () => {
  await seed(
    OWNED_ID,
    planBody(OWNER_UID, {
      revId: "rev-s",
      entries: [{ recipeId: "r1", day: "mon" }],
      lunchboxes: { tue: LUNCHBOX, wed: { ...LUNCHBOX, source: "prepDay" } },
    })
  );
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`weekly_menu_plans/${OWNED_ID}`)
      .update({
        entries: [],
        lunchboxes: { tue: LUNCHBOX, day8: LUNCHBOX },
        revId: "rev-s2",
        baseRevId: "rev-s",
      })
  );
});

// L8–L12 (meny-inkop, 2026-11-30): a box may also be a day's middag or övrigt,
// keyed `<day>_middag` / `<day>_ovrigt` (`MealSlot.name`); lunch stays bare.
const DAYS = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"];
const ALL_BOX_KEYS = [
  ...DAYS,
  ...DAYS.map((d) => `${d}_middag`),
  ...DAYS.map((d) => `${d}_ovrigt`),
];

test("a week with a box at every day and meal is allowed", async () => {
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`weekly_menu_plans/${OWNER_UID}_2026-W33`)
      .set(
        planBody(OWNER_UID, {
          lunchboxes: Object.fromEntries(ALL_BOX_KEYS.map((k) => [k, LUNCHBOX])),
        })
      )
  );
});

for (const bad of ["mon_lunch", "mon_frukost", "mon_", "x_middag", "mon_Middag"]) {
  test(`a box under the key ${bad} is denied`, async () => {
    const ctx = env.authenticatedContext(OWNER_UID);
    await assertFails(
      ctx
        .firestore()
        .doc(`weekly_menu_plans/${OWNER_UID}_2026-W34`)
        .set(planBody(OWNER_UID, { lunchboxes: { tue_middag: LUNCHBOX, [bad]: LUNCHBOX } }))
    );
  });
}

// The allow and deny twins on update: same seed and lineage.
test("an update moving a box to middag is allowed", async () => {
  await seed(
    OWNED_ID,
    planBody(OWNER_UID, { revId: "rev-m", lunchboxes: { tue: LUNCHBOX } })
  );
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`weekly_menu_plans/${OWNED_ID}`)
      .update({
        lunchboxes: { wed_middag: LUNCHBOX, thu_ovrigt: LUNCHBOX },
        revId: "rev-m2",
        baseRevId: "rev-m",
      })
  );
});

test("an update moving a box to a lunch-suffixed key is denied", async () => {
  await seed(
    OWNED_ID,
    planBody(OWNER_UID, { revId: "rev-m", lunchboxes: { tue: LUNCHBOX } })
  );
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`weekly_menu_plans/${OWNED_ID}`)
      .update({
        lunchboxes: { wed_lunch: LUNCHBOX },
        revId: "rev-m2",
        baseRevId: "rev-m",
      })
  );
});

// The recipe scrub's partial update over a week that holds a middag box.
test("a recipe scrub that keeps a middag box is allowed", async () => {
  await seed(
    OWNED_ID,
    planBody(OWNER_UID, {
      revId: "rev-s",
      entries: [{ recipeId: "r1", day: "mon" }],
      lunchboxes: { tue: LUNCHBOX, wed_middag: { ...LUNCHBOX, source: "prepDay" } },
    })
  );
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`weekly_menu_plans/${OWNED_ID}`)
      .update({
        entries: [],
        lunchboxes: { wed_middag: { ...LUNCHBOX, source: "prepDay" } },
        revId: "rev-s2",
        baseRevId: "rev-s",
      })
  );
});

// W4: a userId change is denied. Over-determined on purpose (BUT-1967): the two
// `request.auth.uid == …userId` conjuncts deny it on their own, so `'userId'`
// in `cannotModify` is a backstop that cannot be told apart from them here.
test("an edit that changes userId is denied", async () => {
  await seed(OWNED_ID, planBody(OWNER_UID));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`weekly_menu_plans/${OWNED_ID}`)
      .set(planBody(STRANGER_UID))
  );
});

// W4b (BUT-1969, M10): the update limb's own doc-id prefix conjunct. A stored
// document whose id names ANOTHER uid but whose `userId` is the caller passes
// every `uid == …userId` conjunct, so only the prefix can deny. The client
// cannot create such a document; the Admin SDK can. Control: W3, the same
// caller on an id carrying their own prefix.
test("an owner cannot update a document whose id names another uid", async () => {
  const foreignId = `${STRANGER_UID}_2026-W22`;
  await seed(foreignId, planBody(OWNER_UID));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`weekly_menu_plans/${foreignId}`)
      .set(planBody(OWNER_UID, { updatedAt: LATER }))
  );
});

// W4c: the pre-state half of the same backstop. An own-prefix document whose
// stored `userId` names someone else (Admin SDK only) rewritten by the prefix
// owner: the pre-state `uid == resource.data.userId` conjunct and
// `'userId'` in `cannotModify` both deny it, so only dropping both turns it
// red.
test("an owner cannot take over a document stored under another userId", async () => {
  await seed(OWNED_ID, planBody(STRANGER_UID));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx.firestore().doc(`weekly_menu_plans/${OWNED_ID}`).set(planBody(OWNER_UID))
  );
});

// W5: the doc id's `{uid}_` prefix is its own ownership conjunct. Isolated by
// making this a CREATE at an unwritten id whose body names the STRANGER, so
// every `uid == …userId` conjunct is satisfied and only the prefix can deny.
// The earlier shape sent the OWNER's body and was denied by those conjuncts
// instead — it passed with the prefix check removed.
test("a stranger cannot create a plan under another user's id prefix", async () => {
  const ctx = env.authenticatedContext(STRANGER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`weekly_menu_plans/${OWNER_UID}_2026-W21`)
      .set(planBody(STRANGER_UID))
  );
});

// W6: the ALLOW control for W7. Without it the read rule could be `if false`
// and this file would stay fully green (probed).
test("an owner can read their own plan", async () => {
  await seed(OWNED_ID, planBody(OWNER_UID));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx.firestore().doc(`weekly_menu_plans/${OWNED_ID}`).get()
  );
});

// W7: and a stranger cannot.
test("a stranger cannot read another user's plan", async () => {
  await seed(OWNED_ID, planBody(OWNER_UID));
  const ctx = env.authenticatedContext(STRANGER_UID);
  await assertFails(
    ctx.firestore().doc(`weekly_menu_plans/${OWNED_ID}`).get()
  );
});

// W8 (BUT-1968): the DELETE limb, which had no test in either direction. Note
// what it gates on — the doc ID, not `resource.data.userId` — so `resource` is
// never dereferenced and a delete of a week that does not exist is allowed too.
test("an owner can delete their own plan", async () => {
  await seed(OWNED_DELETE_ID, planBody(OWNER_UID));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx.firestore().doc(`weekly_menu_plans/${OWNED_DELETE_ID}`).delete()
  );
});

// W9: the deny half. Single-variable against W8 — same document, same verb,
// only the actor differs.
test("a stranger cannot delete another user's plan", async () => {
  await seed(OWNED_DELETE_ID, planBody(OWNER_UID));
  const ctx = env.authenticatedContext(STRANGER_UID);
  await assertFails(
    ctx.firestore().doc(`weekly_menu_plans/${OWNED_DELETE_ID}`).delete()
  );
});

// W10: the `_` in the pattern is the whole boundary between two uids where one
// is a prefix of the other. Measured on the emulator 2026-09-03: with the
// separator, `wmp-owner` is denied `wmp-owner-uid`'s plan; drop it and the same
// actor is allowed. W9's stranger uid shares no prefix, so it cannot see that.
test("a uid that is a string prefix of the owner's cannot delete their plan", async () => {
  await seed(OWNED_DELETE_ID, planBody(OWNER_UID));
  const ctx = env.authenticatedContext(PREFIX_UID);
  await assertFails(
    ctx.firestore().doc(`weekly_menu_plans/${OWNED_DELETE_ID}`).delete()
  );
});

function groupPlanBody(
  extra: Record<string, unknown> = {}
): Record<string, unknown> {
  return {
    groupId: GROUP_ID,
    weekStartDate: new Date("2026-04-27T00:00:00Z"),
    entries: [],
    participants: [{ userId: OWNER_UID, permission: "admin" }],
    participantUserIds: [OWNER_UID],
    memberPermissions: { [OWNER_UID]: "admin" },
    createdAt: CREATED_AT,
    lastModifiedAt: CREATED_AT,
    ...extra,
  };
}

/**
 * The `group_weekly_menu_plans` match block, comments stripped.
 *
 * Slicing matters: several literals in this file are shared with
 * `unified_shared_shopping_lists`, so a whole-file search can be satisfied by
 * the wrong collection's copy.
 */
function groupPlanRulesBlock(): string {
  const text = fs
    .readFileSync(RULES_PATH, "utf8")
    .replace(/\/\*[\s\S]*?\*\//g, "")
    .replace(/(^|[^:])\/\/.*$/gm, (_m, keep: string) => keep);
  const start = text.indexOf("match /group_weekly_menu_plans");
  if (start === -1) {
    throw new Error("group_weekly_menu_plans block not found in firestore.rules");
  }
  const next = text.indexOf("match /", start + 1);
  return next === -1 ? text.slice(start) : text.slice(start, next);
}

async function seedGroup(body: Record<string, unknown>): Promise<void> {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`)
      .set(body);
  });
}

// G1: the group collection carries the same shape — `GroupWeeklyMenuPlan.empty`
// also stamps a fresh createdAt, and the update rule also refuses a changed one.
// `GroupWeeklyMenuPlanService.readOrBuildWeek` exists for the same reason
// `readWeek` does, so the same protection needs the same proof.
test("a group plan with a fresh createdAt cannot overwrite a real week", async () => {
  await seedGroup(
    groupPlanBody({ entries: [{ recipeId: "r1", day: "mon" }] })
  );
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`)
      .set(groupPlanBody({ createdAt: LATER, lastModifiedAt: LATER }))
  );
});

// G2: the counterpart, so G1 is not passing because all group writes fail.
test("a group edit that preserves createdAt is allowed", async () => {
  await seedGroup(groupPlanBody());
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`)
      .set(
        groupPlanBody({
          entries: [{ recipeId: "r2", day: "tue" }],
          lastModifiedAt: LATER,
        })
      )
  );
});

// G3: a member with only `view` cannot write at all.
test("a view-only member cannot write a group plan", async () => {
  await seedGroup(
    groupPlanBody({
      participantUserIds: [OWNER_UID, STRANGER_UID],
      memberPermissions: { [OWNER_UID]: "admin", [STRANGER_UID]: "view" },
    })
  );
  const ctx = env.authenticatedContext(STRANGER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`)
      .set(
        groupPlanBody({
          participantUserIds: [OWNER_UID, STRANGER_UID],
          memberPermissions: { [OWNER_UID]: "admin", [STRANGER_UID]: "view" },
          entries: [{ recipeId: "r3", day: "wed" }],
          lastModifiedAt: LATER,
        })
      )
  );
});

// G4: the single-variable ALLOW control for G3 — the SAME stranger, promoted
// to `edit`. Without it the rule could be narrowed to admin-only and G3 would
// still pass (probed), leaving the collaborative grant unguarded.
test("an edit member can write a group plan", async () => {
  const body = groupPlanBody({
    participantUserIds: [OWNER_UID, STRANGER_UID],
    memberPermissions: { [OWNER_UID]: "admin", [STRANGER_UID]: "edit" },
  });
  await seedGroup(body);
  const ctx = env.authenticatedContext(STRANGER_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`)
      .set({
        ...body,
        entries: [{ recipeId: "r4", day: "thu" }],
        lastModifiedAt: LATER,
      })
  );
});

// G4b (BUT-1969, M11): a user absent from `memberPermissions` entirely. G3
// is a `view` MEMBER, not a stranger. G4 is the ALLOW control: the same kind
// of write, from an actor who is on the map. Today the refusal comes from TWO places: `uid in memberPermissions`
// and the map lookup beside it, which errors for a missing key (an error
// evaluates as DENY). Removing the `in` conjunct alone therefore stays green —
// measured; only loosening the lookup as well (e.g. `.get(uid, 'edit')`) turns
// this red, and that is the rewrite this test exists to catch.
test("a user who is not on the permission map cannot write a group plan", async () => {
  await seedGroup(groupPlanBody());
  const ctx = env.authenticatedContext(STRANGER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`)
      .set(
        groupPlanBody({
          entries: [{ recipeId: "r4", day: "thu" }],
          lastModifiedAt: LATER,
        })
      )
  );
});

// G5/G6: the read pair, as an ALLOW/DENY couple for the same reason as W6/W7.
test("a group member can read the group plan", async () => {
  await seedGroup(groupPlanBody());
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx.firestore().doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`).get()
  );
});

test("a non-member cannot read the group plan", async () => {
  await seedGroup(groupPlanBody());
  const ctx = env.authenticatedContext(STRANGER_UID);
  await assertFails(
    ctx.firestore().doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`).get()
  );
});

// G7: the ABSENT document. `resource` is null for a document that does not
// exist, and dereferencing it errors, which Firestore evaluates as a deny — so
// before the null arm every unplanned week was refused (BUT-1971).
//
// Measured, so the pair is not read as wider than it is: dropping the null arm
// reddens THIS test alone; dropping the membership arm reddens G5; and widening
// the membership arm to `true` reddens G6 while this stays green. G6 is
// therefore already the control against the arm buying more than existence — a
// second copy of it here added no kill and was removed.
//
// What the arm accepts, stated in the direction it actually runs: an ALLOW here
// means the week is unplanned, so a DENY means a plan EXISTS.
// The actor is a STRANGER on purpose: the outcome is actor-independent (with
// `resource` null the membership arm errors whoever asks), and this is the
// residual the rule accepts, so the test should be the one that demonstrates it.
test("any signed-in user can read a group week that has no plan yet", async () => {
  const ctx = env.authenticatedContext(STRANGER_UID);
  await assertSucceeds(
    ctx.firestore().doc(`group_weekly_menu_plans/${GROUP_ID}_2099-W01`).get()
  );
});

// The edit trail's 50-row cap (BUT-1971).
//
// The cap sits on BOTH limbs. A cap on `update` alone would be evaded by
// seeding an oversized trail on the CREATE write, because create requires no
// `editTrail` and rejects no extra fields.
//
// `.size()` is polymorphic over list, map and string, so a 50-key MAP is
// ALLOWED here — measured per type on the emulator. The cap bounds row count,
// not type and not bytes. The type gap is left open here and absorbed
// downstream: the export's redaction helper fails closed on a non-list trail. An explicit `null` DENIES, because
// `.get()`'s default covers an ABSENT field, not a present-null one — safe only
// while `GroupWeeklyMenuPlan.toFirestore` omits the field when empty.
function trailRows(n: number): Record<string, unknown>[] {
  return Array.from({ length: n }, (_, i) => ({
    actorId: OWNER_UID,
    at: CREATED_AT,
    action: "removed",
    entryId: `e${i}`,
  }));
}

test("a create carrying more than 50 trail rows is denied", async () => {
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_ID}_2030-W02`)
      .set(groupPlanBody({ editTrail: trailRows(51) }))
  );
});

test("an update carrying more than 50 trail rows is denied", async () => {
  await seedGroup(groupPlanBody());
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`)
      .set(groupPlanBody({ editTrail: trailRows(51) }))
  );
});

// The create denial's own ALLOW control. Without it a rule that denied EVERY group create
// would keep the 51-row create test green and the cap could vanish unnoticed.
test("a create at exactly 50 trail rows is allowed", async () => {
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_ID}_2030-W03`)
      .set(groupPlanBody({ editTrail: trailRows(50) }))
  );
});

// The production writer is an EDIT member, not the admin every other trail test
// uses. The deny below is what measures the conjunct's placement; this is its
// allow control.
test("a non-admin editor may write a trail within the cap", async () => {
  await seedGroup(
    groupPlanBody({
      participants: [
        { userId: OWNER_UID, permission: "admin" },
        { userId: STRANGER_UID, permission: "edit" },
      ],
      participantUserIds: [OWNER_UID, STRANGER_UID],
      memberPermissions: { [OWNER_UID]: "admin", [STRANGER_UID]: "edit" },
    })
  );
  const ctx = env.authenticatedContext(STRANGER_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`)
      .update({ editTrail: trailRows(50) })
  );
});

// The production writer is an EDIT member, and an ALLOW cannot prove the cap
// binds them: a mutant scoping the cap to admins survived the entire suite,
// because every over-cap denial was sent by the admin. This is the one that
// measures the conjunct's placement relative to the admin gate.
test("a non-admin editor is also bound by the cap", async () => {
  await seedGroup(
    groupPlanBody({
      participants: [
        { userId: OWNER_UID, permission: "admin" },
        { userId: STRANGER_UID, permission: "edit" },
      ],
      participantUserIds: [OWNER_UID, STRANGER_UID],
      memberPermissions: { [OWNER_UID]: "admin", [STRANGER_UID]: "edit" },
    })
  );
  const ctx = env.authenticatedContext(STRANGER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`)
      .update({ editTrail: trailRows(51) })
  );
});

// A present `null` is not an absent field: `.get()`'s default does not cover it
// and the whole save is refused. Pinned because it is one `toFirestore` change
// away from denying every group-menu write — the same shape as the read-rule
// bug this collection already shipped once.
test("an explicit null trail is denied", async () => {
  await seedGroup(groupPlanBody());
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`)
      .update({ editTrail: null })
  );
});

test("a trail at exactly 50 rows is allowed", async () => {
  await seedGroup(groupPlanBody());
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`)
      .set(groupPlanBody({ editTrail: trailRows(50) }))
  );
});

// Pins `.get('editTrail', [])` rather than a bare dereference: a document
// written before the field existed carries no `editTrail`, and under a bare
// dereference the null errors, which Firestore evaluates as a DENY — refusing
// every ordinary save on this collection. The account of why that shape is
// dangerous here lives at the read rule in `firestore.rules`; this comment
// makes no claim of its own about it.
test("a save that carries no trail at all is allowed", async () => {
  await seedGroup(groupPlanBody());
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`)
      .set(groupPlanBody({ entries: [{ recipeId: "r9", day: "tue" }] }))
  );
});


// ---------------------------------------------------------------------------
// BUT-1971 follow-up: `contributorUserIds`, the append-only erasure handle.
//
// Its whole job is to survive a departure, so the rule that matters is the one
// refusing a client write that SHRINKS it: a remaining member could otherwise
// strip a departed member's uid and hide their name from erasure forever.
// ---------------------------------------------------------------------------

function contributors(n: number): string[] {
  return Array.from({ length: n }, (_, i) => `contributor-${i}`);
}

test("an update that keeps every contributor is allowed", async () => {
  // The control. Without it, every deny below could be passing because group
  // updates fail for some unrelated reason.
  await seedGroup(groupPlanBody({ contributorUserIds: ["a", "b"] }));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`)
      .update({ contributorUserIds: ["a", "b", "c"] })
  );
});

test("an update that DROPS a contributor is denied", async () => {
  await seedGroup(groupPlanBody({ contributorUserIds: ["a", "b"] }));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`)
      .update({ contributorUserIds: ["a"] })
  );
});

test("an update that CLEARS the array is denied", async () => {
  // The shape a hand-rolled client would actually send — not a subtle drop but
  // the whole trail at once.
  await seedGroup(groupPlanBody({ contributorUserIds: ["a", "b"] }));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`)
      .update({ contributorUserIds: [] })
  );
});

test("an update to a document that never had the field is allowed", async () => {
  // Back-compat, and the reason both sides read `.get(..., [])`. Every plan
  // written before this field existed must stay savable; a raw dereference
  // would deny them all, which is the defect this collection's READ rule
  // already shipped once.
  await seedGroup(groupPlanBody());
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`)
      .update({ lastModifiedAt: new Date("2026-05-01T00:00:00Z") })
  );
});

test("a non-admin editor is bound by the contributor rule too", async () => {
  // The production writer is an EDIT member. An admin-only deny would leave the
  // rule unenforced for exactly the people who write these documents — the same
  // hole the trail-cap tests above were extended to close.
  await seedGroup(
    groupPlanBody({
      participants: [
        { userId: OWNER_UID, permission: "admin" },
        { userId: STRANGER_UID, permission: "edit" },
      ],
      participantUserIds: [OWNER_UID, STRANGER_UID],
      memberPermissions: { [OWNER_UID]: "admin", [STRANGER_UID]: "edit" },
      contributorUserIds: ["a", "b"],
    })
  );
  const ctx = env.authenticatedContext(STRANGER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`)
      .update({ contributorUserIds: ["a"] })
  );
});

test("a create above the contributor cap is denied", async () => {
  // On CREATE as well as update. A cap on update alone lets a hand-rolled
  // client seed an oversized array on the create write, before the update limb
  // ever runs — the same hole `groupMenuTrailWithinCap` exists to close, and
  // the shopping-list precedent splits its rule the same way.
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_ID}_2030-W04`)
      .set(groupPlanBody({ contributorUserIds: contributors(201) }))
  );
});

test("a create at exactly the contributor cap is allowed", async () => {
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_ID}_2030-W05`)
      .set(groupPlanBody({ contributorUserIds: contributors(200) }))
  );
});

test("an update above the contributor cap is denied", async () => {
  await seedGroup(groupPlanBody({ contributorUserIds: contributors(200) }));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`)
      .update({ contributorUserIds: contributors(201) })
  );
});


// ---------------------------------------------------------------------------
// Can a CLIENT read by `contributorUserIds` at all? Rules are not filters: a
// list query is denied unless the rule can prove EVERY document the query could
// return is readable. The read rule here tests `memberPermissions`, and no
// implication exists between that and `contributorUserIds` — so the expected
// answer is "denied for everybody, always", not "denied only for a leaver".
//
// The whole shape of the Art. 15 gap note depends on which of those it is, so
// it is measured here rather than reasoned about.
// ---------------------------------------------------------------------------

test("MEASUREMENT: a contributor query is denied even to a CURRENT member", async () => {
  await seedGroup(groupPlanBody({ contributorUserIds: [OWNER_UID] }));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx
      .firestore()
      .collection("group_weekly_menu_plans")
      .where("contributorUserIds", "array-contains", OWNER_UID)
      .limit(1)
      .get()
  );
});

test("MEASUREMENT: the same query by memberPermissions IS allowed", async () => {
  // The control. Without it the deny above could be "list queries fail here",
  // which would say nothing about the contributor field.
  await seedGroup(groupPlanBody({ contributorUserIds: [OWNER_UID] }));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .collection("group_weekly_menu_plans")
      .where(`memberPermissions.${OWNER_UID}`, "!=", null)
      .limit(1)
      .get()
  );
});

test("a whole-document set() that OMITS the field is denied", async () => {
  // The production verb. `FirebaseGroupWeeklyMenuPlanRepository.save` is a
  // non-merge `set()` on the deterministic id, which evaluates the UPDATE limb,
  // so a client build whose `toFirestore` lacks the field would silently drop
  // the whole trail on every save. `hasAll` against `.get(..., [])` denies it,
  // and this is the case that pins that: a mutant defaulting the request side
  // to the STORED value — the obvious "let older clients through" fix — passed
  // the entire suite without it.
  await seedGroup(groupPlanBody({ contributorUserIds: ["a", "b"] }));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`)
      .set(groupPlanBody())
  );
});

test("…and the same set() PRESERVING the field is allowed", async () => {
  // The control for the deny above: without it that test could be passing
  // because a whole-document `set()` fails here for some unrelated reason.
  await seedGroup(groupPlanBody({ contributorUserIds: ["a", "b"] }));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`)
      .set(groupPlanBody({ contributorUserIds: ["a", "b", "c"] }))
  );
});

test("a SAME-SIZE substitution is denied", async () => {
  // The Art. 17 evasion the rule exists to stop, and the one a size comparison
  // would let through: swap a departed member's uid for another and the array
  // is the same length while erasure has lost that handle on them. A mutant
  // replacing `hasAll` with `size() >= size()` survived the whole suite until
  // this case existed.
  await seedGroup(groupPlanBody({ contributorUserIds: ["a", "b"] }));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`)
      .update({ contributorUserIds: ["a", "z"] })
  );
});

test("a reorder of the same set is allowed", async () => {
  // Production shape, not a kill: the client builds this array from a Dart
  // `Set`, whose iteration order is not stable between saves. A rule that
  // compared sequences rather than membership would deny an ordinary save.
  await seedGroup(groupPlanBody({ contributorUserIds: ["a", "b", "c"] }));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`)
      .update({ contributorUserIds: ["c", "a", "b"] })
  );
});

test("a document already OVER the cap is frozen, even for an unrelated edit", async () => {
  // A documented consequence rather than a guard: nothing prunes this array
  // client-side, so a plan that somehow exceeds the cap — the Admin SDK
  // bypasses rules and can write one — can never be saved by a client again,
  // not even to touch a timestamp. Stated here so it is found in a test rather
  // than in production.
  await seedGroup(groupPlanBody({ contributorUserIds: contributors(205) }));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`)
      .update({ lastModifiedAt: new Date("2026-05-01T00:00:00Z") })
  );
});

test("the Cloud Function's copies of both caps match the rules literals", async () => {
  // A THIRD language holds each of these numbers, and the Dart-vs-rules drift
  // guard cannot see a TypeScript literal — so without this a drift in the CF
  // copy alone is invisible.
  //
  // SLICED to this collection's block, and the occurrence count asserted. The
  // contributor needle is NOT unique in the file: `unified_shared_shopping_lists`
  // carries the same literal at the same cap, so an unanchored search stays
  // green when the GROUP cap moves — matching the shopping list's copy instead,
  // forever, which is the one drift this test exists to catch. The trail needle
  // happens to be unique today; anchoring by luck is not anchoring.
  //
  // Comments are stripped first: the raw text is searched, so a commented-out
  // cap would satisfy the match while enforcing nothing. Same reason the Dart
  // guard strips them.
  const block = groupPlanRulesBlock();
  for (const [field, cap] of [
    ["editTrail", MAX_TRAIL_ROWS],
    ["contributorUserIds", MAX_CONTRIBUTOR_UIDS],
  ] as const) {
    const needle = `.get('${field}', []).size() <= ${cap}`;
    const hits = block.split(needle).length - 1;
    if (hits !== 1) {
      throw new Error(
        `expected exactly one \`${needle}\` in the group_weekly_menu_plans ` +
          `block, found ${hits}. Either remove-chat-group-member.ts and ` +
          "firestore.rules disagree about this cap, or the rule was reshaped " +
          "and this guard can no longer read it. Both need a human.",
      );
    }
  }
});

test("a MAP-shaped editTrail with 50 keys is ALLOWED by the cap", async () => {
  // `.size()` is polymorphic over list, map and string, so the row cap does not
  // bound TYPE. Several comments elsewhere cite that as measured on the
  // emulator; before this case, none was committed. The gap is
  // absorbed downstream: the Art. 15 redaction and the deletion cascade both
  // fail CLOSED on a non-list, and each has its own test.
  const trailMap: Record<string, unknown> = {};
  for (let i = 0; i < 50; i++) trailMap[`k${i}`] = { actorId: OWNER_UID };
  await seedGroup(groupPlanBody());
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`)
      .update({ editTrail: trailMap })
  );
});

// ---------------------------------------------------------------------------
// BUT-1968: the group DELETE limb, and the admin arm of the update rule.
//
// `allow delete` is admin-only and had no test in any direction. The update
// rule's `|| memberPermissions[uid] == 'admin'` arm had none either: admin was
// incidental fixture data in every seed above, so no case turned on it.
// ---------------------------------------------------------------------------

// A member who exists in neither role — what an admin ADDS in GU1/GU2 below.
const THIRD_UID = "wmp-third-uid";

/** OWNER as admin, STRANGER at the given level. */
function twoRoleBody(
  strangerRole: string,
  extra: Record<string, unknown> = {}
): Record<string, unknown> {
  return groupPlanBody({
    participants: [
      { userId: OWNER_UID, permission: "admin" },
      { userId: STRANGER_UID, permission: strangerRole },
    ],
    participantUserIds: [OWNER_UID, STRANGER_UID],
    memberPermissions: { [OWNER_UID]: "admin", [STRANGER_UID]: strangerRole },
    ...extra,
  });
}

/** The membership change the update rule reserves for admins. */
const SEATS_A_THIRD_MEMBER = {
  memberPermissions: {
    [OWNER_UID]: "admin",
    [STRANGER_UID]: "edit",
    [THIRD_UID]: "view",
  },
};

// GU1: DENY — an `edit` member changes `memberPermissions`.
test("an edit member cannot change the permission map", async () => {
  await seedGroup(twoRoleBody("edit"));
  const ctx = env.authenticatedContext(STRANGER_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`)
      .update(SEATS_A_THIRD_MEMBER)
  );
});

// GU2: ALLOW — the single-variable control for GU1. Same document, same
// payload; only the actor's role differs, so the admin arm is what decides it.
test("an admin can change the permission map", async () => {
  await seedGroup(twoRoleBody("edit"));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`)
      .update(SEATS_A_THIRD_MEMBER)
  );
});

// GD1: ALLOW — admin-only delete, the allow half.
test("an admin can delete a group plan", async () => {
  await seedGroup(twoRoleBody("edit"));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx.firestore().doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`).delete()
  );
});

// GD2: DENY — an `edit` member. Single-variable against GD1: this is the same
// document and the same verb, and `edit` is the level that may write everything
// else on it.
test("an edit member cannot delete a group plan", async () => {
  await seedGroup(twoRoleBody("edit"));
  const ctx = env.authenticatedContext(STRANGER_UID);
  await assertFails(
    ctx.firestore().doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`).delete()
  );
});

// GD3: DENY — a `view` member.
test("a view-only member cannot delete a group plan", async () => {
  await seedGroup(twoRoleBody("view"));
  const ctx = env.authenticatedContext(STRANGER_UID);
  await assertFails(
    ctx.firestore().doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`).delete()
  );
});

// GD4: DENY — someone absent from `memberPermissions` entirely. Over-determined
// against GD2/GD3 by design: it is the `uid in resource.data.memberPermissions`
// conjunct that keeps the map lookup beside it from erroring.
test("a non-member cannot delete a group plan", async () => {
  await seedGroup(groupPlanBody());
  const ctx = env.authenticatedContext(STRANGER_UID);
  await assertFails(
    ctx.firestore().doc(`group_weekly_menu_plans/${GROUP_PLAN_ID}`).delete()
  );
});

// V1-V9 (BUT-2483): a person's own week stores the alternatives chosen on its
// dishes as a top-level `variants` list (`EntryVariant` in
// lib/models/menu/entry_variant.dart).
function variantRow(over: Record<string, unknown> = {}): Record<string, unknown> {
  return {
    entryId: "6f1c2b8e-4d1a-4c5e-9b7a-2f3e4d5c6b7a",
    ingredientIndex: 3,
    lineHash: "9f2c4e1a7b3d5c60",
    chosen: "margarin",
    kind: "choice",
    reasonKey: "mjölk",
    auto: true,
    personId: null,
    ...over,
  };
}

let variantDoc = 0;
async function writeVariants(variants: unknown): Promise<void> {
  variantDoc++;
  await env
    .authenticatedContext(OWNER_UID)
    .firestore()
    .doc(`weekly_menu_plans/${OWNER_UID}_2026-W40-v${variantDoc}`)
    .set(planBody(OWNER_UID, { variants }));
}

test("V1: a week with variants as the app writes them is allowed", async () => {
  await assertSucceeds(writeVariants([variantRow()]));
  await assertSucceeds(writeVariants([
    variantRow({ kind: "swap", reasonKey: null, auto: false, personId: "diner-1" }),
  ]));
});

// The full list must fit under the rules' expression limit on both limbs;
// the update limb evaluates more conjuncts.
test("V2: 12 variants are allowed on create and update, 13 are denied", async () => {
  const rows = (n: number) => Array.from({ length: n }, () => variantRow());
  await assertSucceeds(writeVariants(rows(12)));
  await assertFails(writeVariants(rows(13)));
  const id = `${OWNER_UID}_2026-W44`;
  await seed(id, planBody(OWNER_UID, { revId: "rev-1" }));
  const save = (n: number) => env.authenticatedContext(OWNER_UID).firestore()
    .doc(`weekly_menu_plans/${id}`)
    .set(planBody(OWNER_UID, {
      updatedAt: LATER,
      revId: "rev-2",
      baseRevId: "rev-1",
      variants: rows(n),
    }));
  await assertFails(save(13));
  await assertSucceeds(save(12));
});

// Rules cannot loop, so each index has its own check.
test("V3: a bad row is denied at every index 0..11", async () => {
  for (let at = 0; at < 12; at++) {
    const rows = Array.from({ length: 12 }, (_, i) =>
      variantRow(i === at ? { note: "x" } : {}));
    await assertFails(writeVariants(rows));
  }
});

test("V3b: a row with an over-long chosen is denied at every index 0..11", async () => {
  for (let at = 0; at < 12; at++) {
    const rows = Array.from({ length: 12 }, (_, i) =>
      variantRow(i === at ? { chosen: "m".repeat(61) } : {}));
    await assertFails(writeVariants(rows));
  }
});

test("V4: variants that are not a list are denied", async () => {
  await assertFails(writeVariants({ 0: variantRow() }));
  await assertFails(writeVariants({}));
  await assertFails(writeVariants("ab"));
  await assertFails(writeVariants(["margarin"]));
});

test("V5: a row with a key outside the shape is denied", async () => {
  await assertFails(writeVariants([variantRow({ reason: "mjölk" })]));
});

// The rule checks a row's keys and `chosen`; every other field is left to
// the model reader (`EntryVariant.fromFirestore`), which drops a bad row. The
// allow cases below pin that decision.
const FIELD_CASES: [string, Record<string, unknown>, boolean][] = [
  ["chosen missing", { chosen: undefined }, false],
  ["chosen 60 chars", { chosen: "m".repeat(60) }, true],
  ["chosen 61 chars", { chosen: "m".repeat(61) }, false],
  ["chosen a list", { chosen: ["margarin"] }, false],
  ["chosen a number", { chosen: 7 }, false],
  ["a nullable key missing", { personId: undefined }, true],
  ["ingredientIndex a string", { ingredientIndex: "3" }, true],
  ["kind other", { kind: "other" }, true],
];

test("V6: a row's chosen is bounded, the other fields are the model's", async () => {
  for (const [name, over, allowed] of FIELD_CASES) {
    const row = variantRow(over);
    for (const k of Object.keys(over)) if (over[k] === undefined) delete row[k];
    try {
      await (allowed ? assertSucceeds : assertFails)(writeVariants([row]));
    } catch (err) {
      throw new Error(`${name}: expected ${allowed ? "allow" : "deny"} — ${err}`);
    }
  }
});

test("V7: an update adding variants is checked like a create", async () => {
  const id = `${OWNER_UID}_2026-W41`;
  await seed(id, planBody(OWNER_UID));
  const doc = env.authenticatedContext(OWNER_UID).firestore()
    .doc(`weekly_menu_plans/${id}`);
  await assertFails(doc.set(planBody(OWNER_UID, {
    updatedAt: LATER,
    variants: [variantRow({ chosen: "m".repeat(61) })],
  })));
  await assertSucceeds(doc.set(planBody(OWNER_UID, {
    updatedAt: LATER,
    variants: [variantRow()],
  })));
});

test("V8: a week without variants is still allowed", async () => {
  await assertSucceeds(
    env.authenticatedContext(OWNER_UID).firestore()
      .doc(`weekly_menu_plans/${OWNER_UID}_2026-W42`)
      .set(planBody(OWNER_UID)),
  );
});

// BUT-2488: `chosen` is the whole row as cooked.
test("V8b: swap rows are allowed on an own week, with 12 of them; 13 are denied", async () => {
  const swapRow = variantRow({
    chosen: "2 dl havregrädde", kind: "swap", reasonKey: null, auto: false,
  });
  const rows = (n: number) => Array.from({ length: n }, () => swapRow);
  await assertSucceeds(writeVariants([swapRow]));
  await assertFails(writeVariants(rows(13)));
  await assertSucceeds(writeVariants(rows(12)));
  const id = `${OWNER_UID}_2026-W45`;
  await seed(id, planBody(OWNER_UID, { revId: "rev-1" }));
  const save = (variants: unknown) => env.authenticatedContext(OWNER_UID).firestore()
    .doc(`weekly_menu_plans/${id}`)
    .set(planBody(OWNER_UID, {
      updatedAt: LATER, revId: "rev-2", baseRevId: "rev-1", variants,
    }));
  await assertFails(save(rows(13)));
  await assertFails(save([{ ...swapRow, chosen: "x".repeat(61) }]));
  await assertSucceeds(save(rows(12)));
});

test("V9: someone else cannot write variants on a person's week", async () => {
  await assertFails(
    env.authenticatedContext(STRANGER_UID).firestore()
      .doc(`weekly_menu_plans/${OWNER_UID}_2026-W43`)
      .set(planBody(OWNER_UID, { variants: [variantRow()] })),
  );
});

// P1-P4 (BUT-2546): a person's own week holds its parties like a household's.
const PARTY_DAYS = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"];
const ALL_PARTIES = {
  parties: PARTY_DAYS.map((d) => `${d};`).join(""),
  partyNeeds: PARTY_DAYS.map((d) => `${d}:${PARTY_NEED_KEYS.join(",")};`).join(""),
};
let partyDoc = 0;
function partyWeek() {
  partyDoc++;
  const id = `${OWNER_UID}_2026-W46-p${partyDoc}`;
  return {
    id,
    doc: env.authenticatedContext(OWNER_UID).firestore().doc(`weekly_menu_plans/${id}`),
  };
}
const nextSave = (extra: Record<string, unknown>) => planBody(OWNER_UID, {
  updatedAt: LATER, revId: "rev-2", baseRevId: "rev-1", ...extra,
});

test("P1: parties and needs are allowed, all seven with every need on a full week too", async () => {
  const variants = Array.from({ length: 12 }, () => variantRow());
  const lunchboxes = Object.fromEntries(PARTY_DAYS.flatMap((d) =>
    [d, `${d}_middag`, `${d}_ovrigt`].map((k) =>
      [k, { source: "leftover", portions: 1, takerIds: [] }])));
  for (const party of [
    { parties: "" },
    { parties: "sat;", partyNeeds: "sat:nötter,laktos;" },
    { ...ALL_PARTIES, variants, lunchboxes },
  ]) {
    const { id, doc } = partyWeek();
    await assertSucceeds(doc.set(planBody(OWNER_UID, party)));
    await seed(id, planBody(OWNER_UID, { ...party, revId: "rev-1" }));
    await assertSucceeds(doc.set(nextSave(party)));
  }
});

test("P2: anything but days and known needs is denied on create and update", async () => {
  for (const [what, bad] of BAD_PARTIES) {
    try {
      const { id, doc } = partyWeek();
      await assertFails(doc.set(planBody(OWNER_UID, { parties: "sat;", ...bad })));
      await seed(id, planBody(OWNER_UID, { revId: "rev-1" }));
      await assertFails(doc.set(nextSave({ parties: "sat;", ...bad })));
    } catch (err) {
      throw new Error(`${what}: expected deny (${err})`);
    }
  }
});

test("P3: a save that has lost `parties` is denied, also one without `revId`", async () => {
  const { id, doc } = partyWeek();
  await seed(id, planBody(OWNER_UID, {
    revId: "rev-1", parties: "sat;", partyNeeds: "sat:nötter;",
  }));
  await assertFails(doc.set(nextSave({})));
  await assertFails(doc.set(planBody(OWNER_UID, { updatedAt: LATER })));
  await assertSucceeds(doc.set(planBody(OWNER_UID, { updatedAt: LATER, parties: "" })));
});

test("P4: someone else can neither write nor read a party", async () => {
  const { id } = partyWeek();
  await seed(id, planBody(OWNER_UID, { parties: "sat;", partyNeeds: "sat:nötter;" }));
  const doc = env.authenticatedContext(STRANGER_UID).firestore().doc(`weekly_menu_plans/${id}`);
  await assertFails(doc.set(nextSave({ parties: "" })));
  await assertFails(doc.get());
});

// ---------------------------------------------------------------------------
// BUT-2581: the Art. 15 export (`exportAllByUser`), the recipe scrub
// (`removeRecipeFromAllPlans`) and `deleteAllByUser` list a person's weeks with
// `where('userId', '==', uid)`. The list rule pins that field; `get` stays on
// the id so a week with no document can still be read.
// ---------------------------------------------------------------------------

const LIST_OWN_ID = `${OWNER_UID}_2026-W40`;
const LIST_OTHER_ID = `${STRANGER_UID}_2026-W40`;

async function seedListWeeks(): Promise<void> {
  await seed(LIST_OWN_ID, planBody(OWNER_UID));
  await seed(LIST_OTHER_ID, planBody(STRANGER_UID));
}

test("LQ1: the owner lists their own weeks by userId, as the export does", async () => {
  await seedListWeeks();
  const snap = await assertSucceeds(
    env
      .authenticatedContext(OWNER_UID)
      .firestore()
      .collection("weekly_menu_plans")
      .where("userId", "==", OWNER_UID)
      .limit(260)
      .get()
  );
  const ids = snap.docs.map((d: { id: string }) => d.id);
  if (!ids.includes(LIST_OWN_ID)) throw new Error(`own week missing: ${ids}`);
  if (ids.includes(LIST_OTHER_ID)) throw new Error(`other's week listed: ${ids}`);
});

test("LQ2: the owner lists their own weeks by userId with no limit, as the recipe scrub does", async () => {
  await seedListWeeks();
  await assertSucceeds(
    env
      .authenticatedContext(OWNER_UID)
      .firestore()
      .collection("weekly_menu_plans")
      .where("userId", "==", OWNER_UID)
      .get()
  );
});

test("LQ3: someone else cannot list the owner's weeks by userId", async () => {
  await seedListWeeks();
  await assertFails(
    env
      .authenticatedContext(STRANGER_UID)
      .firestore()
      .collection("weekly_menu_plans")
      .where("userId", "==", OWNER_UID)
      .get()
  );
});

test("LQ4: an unfiltered list is refused even to an owner", async () => {
  await seedListWeeks();
  await assertFails(
    env
      .authenticatedContext(OWNER_UID)
      .firestore()
      .collection("weekly_menu_plans")
      .limit(10)
      .get()
  );
});

test("LQ5: a signed-out list by userId is refused", async () => {
  await seedListWeeks();
  await assertFails(
    env
      .unauthenticatedContext()
      .firestore()
      .collection("weekly_menu_plans")
      .where("userId", "==", OWNER_UID)
      .get()
  );
});

// LQ6: the reason `get` stays on the id. The week is deleted first so its
// absence does not depend on which tests ran before.
test("LQ6: the owner reads a week with no document by id; someone else cannot", async () => {
  const missing = `${OWNER_UID}_2099-W01`;
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(`weekly_menu_plans/${missing}`).delete();
  });
  const snap = await assertSucceeds(
    env.authenticatedContext(OWNER_UID).firestore()
      .doc(`weekly_menu_plans/${missing}`).get()
  );
  if (snap.exists) throw new Error("week should be absent");
  await assertFails(
    env.authenticatedContext(STRANGER_UID).firestore()
      .doc(`weekly_menu_plans/${missing}`).get()
  );
});

// ---------------------------------------------------------------------------
// Hushållet del 5a-ii: "Dina egna veckor" reads the owner's coming weeks one
// document at a time (`fetchOwnUpcomingWeeks`). Measured here.
// ---------------------------------------------------------------------------

test("MEASUREMENT: an id-range list query is refused even to the owner", async () => {
  await env.withSecurityRulesDisabled(async (admin) => {
    await admin
      .firestore()
      .doc(`weekly_menu_plans/${OWNER_UID}_2026-W52`)
      .set(planBody(OWNER_UID));
  });
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx
      .firestore()
      .collection("weekly_menu_plans")
      .where(firebase.firestore.FieldPath.documentId(), ">=", `${OWNER_UID}_2026-W52`)
      .where(firebase.firestore.FieldPath.documentId(), "<", `${OWNER_UID}_\uf8ff`)
      .limit(12)
      .get()
  );
});

test("the owner reads a coming week by id, and a missing one too", async () => {
  const ctx = env.authenticatedContext(OWNER_UID);
  const db = ctx.firestore();
  const found = await assertSucceeds(
    db.doc(`weekly_menu_plans/${OWNER_UID}_2026-W52`).get()
  );
  if (!found.exists) throw new Error("seeded week not found");
  await assertSucceeds(db.doc(`weekly_menu_plans/${OWNER_UID}_2027-W01`).get());
});

test("someone else cannot read the owner's coming week by id", async () => {
  const ctx = env.authenticatedContext(STRANGER_UID);
  await assertFails(
    ctx.firestore().doc(`weekly_menu_plans/${OWNER_UID}_2026-W52`).get()
  );
});

async function run(): Promise<void> {
  console.log("weekly_menu_plans + group_weekly_menu_plans rules tests");
  console.log("==================================================\n");
  await setup();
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
  await teardown();
  console.log(
    `\n${tests.length - failed}/${tests.length} passed` +
      (failed ? `, ${failed} failed` : "")
  );
  if (failed > 0) process.exit(1);
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
