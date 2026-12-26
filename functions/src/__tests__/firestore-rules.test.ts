/**
 * BUT-448: Firestore rules tests for the `recipes` and `users` collection
 * groups — the two highest-blast-radius collections in the app.
 *
 * Recipes live at `/users/{userId}/recipes/{recipeId}` (user-scoped).
 * The user document itself is at `/users/{userId}` and the privacy-sensitive
 * preferences live at `/users/{userId}/settings/preferences`.
 *
 * It also pins that the removed `globalRecipeCache` path stays closed
 * (BUT-2244).
 *
 * Each test name states the behavior it proves. Failure => either the rules
 * regressed or the product contract changed; decide which before editing.
 *
 * Prerequisite: Firestore emulator must be running locally
 *   (`firebase emulators:start --only firestore`).
 *
 * Run with: npx ts-node src/__tests__/firestore-rules.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import {
  initializeTestEnvironment,
  RulesTestEnvironment,
  assertFails,
  assertSucceeds,
} from "@firebase/rules-unit-testing";
import { arrayUnion, deleteField, increment, serverTimestamp } from "firebase/firestore";

const PROJECT_ID = "butlery-rules-recipes-users";
const RULES_PATH = path.resolve(__dirname, "../../../firestore.rules");

const OWNER_UID = "owner-uid";
const OTHER_UID = "stranger-uid";
const ADMIN_UID = "admin-uid";

let env: RulesTestEnvironment;

async function setup(): Promise<void> {
  const rules = fs.readFileSync(RULES_PATH, "utf8");
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules, host: "127.0.0.1", port: 8080 },
  });
  // Suites share one long-lived emulator; leftovers from an earlier run
  // turn a create-only write into a denied update.
  await env.clearFirestore();

  // Seed the admin record. The /admins/{uid} collection is rules-locked, so
  // we use the security-rules-disabled context to simulate a server-side
  // grant performed via Firebase Console.
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(`admins/${ADMIN_UID}`).set({
      addedAt: new Date(),
    });
  });
}

async function teardown(): Promise<void> {
  if (env) await env.cleanup();
}

type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
function test(name: string, fn: TestFn): void {
  tests.push({ name, fn });
}

// Convenience: a tagResult shape that satisfies the validator. Keeping it
// minimal — coverage 0..1, no unknown fields, valid TriState map.
function validRecipeBody(extra: Record<string, unknown> = {}): Record<string, unknown> {
  return {
    core: {
      title: "Köttbullar",
      tagResult: {
        tags: [],
        allergenStatus: { gluten: "free" },
        dietaryStatus: { vegan: "contains" },
        coverage: 1.0,
        unknownIngredients: [],
        generatedAt: new Date(),
        generatorVersion: "test",
        isPartial: false,
        schemaVersion: 1,
      },
    },
    ...extra,
  };
}

// Per-run token: prevents emulator-persistence collisions when tests re-run
// against a live emulator that retains documents from previous runs.
// (See knowledge file: 2026-06-03 — EMULATOR PERSISTS DATA ACROSS npm run INVOCATIONS)
const RUN = Date.now().toString(36);

// ============================================================================
// RECIPES
// ============================================================================

// R1: owner can create their own recipe with a valid tagResult.
test(
  "recipes: owner can create a recipe with valid tagResult",
  async () => {
    const ctx = env.authenticatedContext(OWNER_UID);
    await assertSucceeds(
      ctx
        .firestore()
        .doc(`users/${OWNER_UID}/recipes/r1`)
        .set(validRecipeBody())
    );
  }
);

// R2: non-owner cannot create a recipe under another user's tree.
test(
  "recipes: non-owner cannot create a recipe under another user",
  async () => {
    const ctx = env.authenticatedContext(OTHER_UID);
    await assertFails(
      ctx
        .firestore()
        .doc(`users/${OWNER_UID}/recipes/r-stranger`)
        .set(validRecipeBody())
    );
  }
);

// R3: signed-out user cannot read another user's private recipe.
test(
  "recipes: unauthenticated user cannot read a private recipe",
  async () => {
    await env.withSecurityRulesDisabled(async (admin) => {
      await admin
        .firestore()
        .doc(`users/${OWNER_UID}/recipes/r-private`)
        .set(validRecipeBody());
    });
    const anonCtx = env.unauthenticatedContext();
    await assertFails(
      anonCtx.firestore().doc(`users/${OWNER_UID}/recipes/r-private`).get()
    );
  }
);

// R4: non-owner cannot read another user's recipe even when authenticated.
//     (Recipes are user-private; sharing flows through `shared_content`.)
test(
  "recipes: authenticated non-owner cannot read another user's recipe",
  async () => {
    await env.withSecurityRulesDisabled(async (admin) => {
      await admin
        .firestore()
        .doc(`users/${OWNER_UID}/recipes/r-secret`)
        .set(validRecipeBody());
    });
    const otherCtx = env.authenticatedContext(OTHER_UID);
    await assertFails(
      otherCtx.firestore().doc(`users/${OWNER_UID}/recipes/r-secret`).get()
    );
  }
);

// R4b: a tagResult carrying `configRevision` is ACCEPTED.
//
// This is a regression test for a LIVE OUTAGE, not a hypothetical. BUT-1482
// added `configRevision` to TagResult on 2026-07-23 without touching the
// `hasOnly` allowlist in isValidTagResult, so from that day every recipe
// create and update was denied for any user whose tagConfigs load succeeded.
// It reached production and went unnoticed for three weeks because nobody
// saved a recipe in between; it was found on 2026-08-12 by reading the rules
// while planning something else, and confirmed on a real device
// (PERMISSION_DENIED at users/{uid}/recipes/{id}, "Failed to create Recipe").
//
// If this test ever goes red, the rules and the model have drifted again.
test(
  "recipes: owner can create a recipe whose tagResult carries configRevision",
  async () => {
    const ctx = env.authenticatedContext(OWNER_UID);
    await assertSucceeds(
      ctx
        .firestore()
        .doc(`users/${OWNER_UID}/recipes/r-configrev-${RUN}`)
        .set(validRecipeBody({ core: { title: "Köttbullar", tagResult: {
          tags: [],
          allergenStatus: { gluten: "free" },
          dietaryStatus: { vegan: "contains" },
          coverage: 1.0,
          unknownIngredients: [],
          generatedAt: new Date(),
          generatorVersion: "test",
          isPartial: false,
          schemaVersion: 1,
          configRevision: 42,
        } } }))
    );
  }
);

// R4c: configRevision must still be a non-negative int — widening the
// allowlist must not turn the field into free-form client storage.
test(
  "recipes: owner cannot write a non-int configRevision",
  async () => {
    const ctx = env.authenticatedContext(OWNER_UID);
    await assertFails(
      ctx
        .firestore()
        .doc(`users/${OWNER_UID}/recipes/r-configrev-bad-${RUN}`)
        .set({ core: { title: "Bad", tagResult: {
          tags: [],
          allergenStatus: {},
          dietaryStatus: {},
          coverage: 1.0,
          unknownIngredients: [],
          generatedAt: new Date(),
          generatorVersion: "test",
          schemaVersion: 1,
          configRevision: "not-an-int",
        } } })
    );
  }
);

// BUT-2709: which ingredients the tags were made from, and the change that made
// them outdated. Create and update, since the app writes both ways.
for (const [name, value] of [
  ["a time", new Date()],
  ["null", null],
] as const) {
  test(`recipes: ingredientsAt and staleAt as ${name} are accepted`, async () => {
    const ref = env
      .authenticatedContext(OWNER_UID)
      .firestore()
      .doc(`users/${OWNER_UID}/recipes/r-ingredients-at-${name.replace(" ", "")}-${RUN}`);
    const body = validRecipeBody() as {
      core: { tagResult: Record<string, unknown> };
    };
    body.core.tagResult.ingredientsAt = value;
    body.core.tagResult.staleAt = value;
    await assertSucceeds(ref.set(body));
    await assertSucceeds(ref.update({ "core.tagResult": body.core.tagResult }));
  });
}

for (const field of ["ingredientsAt", "staleAt"]) {
  test(`recipes: a ${field} that is no time is refused`, async () => {
    const body = validRecipeBody() as {
      core: { tagResult: Record<string, unknown> };
    };
    body.core.tagResult[field] = "2026-12-26";
    await assertFails(
      env
        .authenticatedContext(OWNER_UID)
        .firestore()
        .doc(`users/${OWNER_UID}/recipes/r-bad-${field}-${RUN}`)
        .set(body)
    );
    const stored = env.authenticatedContext(OWNER_UID).firestore()
      .doc(`users/${OWNER_UID}/recipes/r-bad-update-${field}-${RUN}`);
    await assertSucceeds(stored.set(validRecipeBody()));
    await assertFails(stored.update({ [`core.tagResult.${field}`]: "2026-12-26" }));
    await assertSucceeds(stored.update({ [`core.tagResult.${field}`]: new Date() }));
  });
}

// R4d-R4h: BUT-2483 `lineChoices` (lib/models/tagging/line_choices.dart).
function choiceAlternative(name: string): Record<string, unknown> {
  return { name, allergens: [], diets: [], known: true };
}

function choiceLine(index: number, alternatives = 2): Record<string, unknown> {
  return {
    index,
    hash: "0123456789abcdef",
    alternatives: Array.from({ length: alternatives }, (_, i) =>
      choiceAlternative(`alt${i}`)),
  };
}

function recipeWithChoices(lineChoices: unknown): Record<string, unknown> {
  return validRecipeBody({ core: { title: "Köttbullar", tagResult: {
    tags: [],
    allergenStatus: { mjölk: "contains" },
    dietaryStatus: { vegansk: "contains" },
    coverage: 1.0,
    unknownIngredients: [],
    generatedAt: new Date(),
    generatorVersion: "2.4.3",
    isPartial: false,
    schemaVersion: 2,
    lineChoices,
  } } });
}

async function writeChoices(id: string, lineChoices: unknown): Promise<void> {
  await env
    .authenticatedContext(OWNER_UID)
    .firestore()
    .doc(`users/${OWNER_UID}/recipes/${id}-${RUN}`)
    .set(recipeWithChoices(lineChoices));
}

// BUT-2640: the app names the photos the user removed beside `core`.
test("recipes: the owner's save may name removed photos, on create and update", async () => {
  const ref = env
    .authenticatedContext(OWNER_UID)
    .firestore()
    .doc(`users/${OWNER_UID}/recipes/r-removed-${RUN}`);
  const removed = (link: string) => ({ removedPhotoUrls: arrayUnion(link) });
  await assertSucceeds(ref.set(validRecipeBody(removed("https://a"))));
  await assertSucceeds(ref.update({ ...validRecipeBody(removed("https://b")), rev: increment(1) }));
});

// The shape `LineChoices.toFirestore` writes, margarine's package flag included.
test("recipes: a tagResult with lineChoices as the app writes it is accepted", async () => {
  await assertSucceeds(writeChoices("r-choices", {
    lines: [{
      index: 3,
      hash: "9f2c4e1a7b3d5c60",
      alternatives: [
        { name: "smör", allergens: ["laktos", "mjölk"], diets: ["vegansk"], known: true },
        { name: "margarin", allergens: [], diets: [], known: true, checkPackage: true },
      ],
    }],
    freeAllergens: ["gluten", "ägg"],
    freeDiets: ["vegetarisk"],
  }));
});

test("recipes: lineChoices with 10 lines is accepted, 11 is denied", async () => {
  const lines = (n: number) => Array.from({ length: n }, (_, i) => choiceLine(i));
  await assertSucceeds(writeChoices("r-choices-10",
    { lines: lines(10), freeAllergens: [], freeDiets: [] }));
  await assertFails(writeChoices("r-choices-11",
    { lines: lines(11), freeAllergens: [], freeDiets: [] }));
});

test("recipes: a choice line with 4 alternatives is accepted, 5 is denied", async () => {
  // The long line is LAST of ten, so the check must reach index 9.
  const lines = (alts: number) => [
    ...Array.from({ length: 9 }, (_, i) => choiceLine(i)),
    choiceLine(9, alts),
  ];
  await assertSucceeds(writeChoices("r-choices-alt4",
    { lines: lines(4), freeAllergens: [], freeDiets: [] }));
  await assertFails(writeChoices("r-choices-alt5",
    { lines: lines(5), freeAllergens: [], freeDiets: [] }));
});

// Rules cannot loop, so each index has its own check.
test("recipes: a choice line with 5 alternatives is denied at every index 0..9", async () => {
  for (let at = 0; at < 10; at++) {
    const lines = Array.from({ length: 10 }, (_, i) => choiceLine(i, i === at ? 5 : 2));
    await assertFails(writeChoices(`r-choices-alt5-at${at}`,
      { lines, freeAllergens: [], freeDiets: [] }));
  }
});

// `{}` and a short string both have a size under every cap, so only `is list` refuses them.
test("recipes: free keys or alternatives that are not a list are denied", async () => {
  for (const notList of [{}, "ab"]) {
    const tag = typeof notList === "string" ? "str" : "map";
    await assertFails(writeChoices(`r-choices-allergens-${tag}`,
      { lines: [choiceLine(0)], freeAllergens: notList, freeDiets: [] }));
    await assertFails(writeChoices(`r-choices-diets-${tag}`,
      { lines: [choiceLine(0)], freeAllergens: [], freeDiets: notList }));
    await assertFails(writeChoices(`r-choices-alts-${tag}`,
      { lines: [{ ...choiceLine(0), alternatives: notList }], freeAllergens: [], freeDiets: [] }));
  }
});

// BUT-2483 `household` (lib/models/tagging/household_tag_result.dart): the
// recipe read with the household's own answers. The accepted case carries
// everything the rule checks at its bound, line choices included, since one
// write may evaluate at most 1000 expressions.
const ALLERGEN_KEYS = Array.from({ length: 14 }, (_, i) => `allergen${i}`);
const DIET_KEYS = Array.from({ length: 12 }, (_, i) => `diet${i}`);

function householdBlock(extra: Record<string, unknown> = {}): Record<string, unknown> {
  return {
    answers: Object.fromEntries(Array.from({ length: 50 }, (_, i) =>
      [`${"k".repeat(56)}_${i}`, `${"i".repeat(100)}#0123456789abcdef`])),
    coverage: 0.5,
    allergenStatus: Object.fromEntries(ALLERGEN_KEYS.map((k) => [k, "unknown"])),
    dietaryStatus: Object.fromEntries(DIET_KEYS.map((k) => [k, "unknown"])),
    ...extra,
  };
}

function fullRecipe(household: unknown): Record<string, unknown> {
  const body = recipeWithChoices({
    lines: Array.from({ length: 10 }, (_, i) => choiceLine(i, 4)),
    freeAllergens: Array.from({ length: 50 }, (_, i) => `a${i}`),
    freeDiets: Array.from({ length: 50 }, (_, i) => `d${i}`),
  });
  const core = body.core as { tagResult: Record<string, unknown> };
  core.tagResult.household = household;
  core.tagResult.configRevision = 7;
  core.tagResult.hasDraftIngredients = false;
  core.tagResult.errorReason = "x";
  core.tagResult.ingredientsAt = new Date();
  core.tagResult.staleAt = new Date();
  return body;
}

test("recipes: the largest tagResult, household block and line choices, is accepted on create and update", async () => {
  const ref = env.authenticatedContext(OWNER_UID).firestore()
    .doc(`users/${OWNER_UID}/recipes/r-household-${RUN}`);
  await assertSucceeds(ref.set(fullRecipe(householdBlock())));
  await assertSucceeds(ref.update({
    ...fullRecipe(householdBlock({ coverage: 1 })), rev: increment(1),
  }));
  await assertSucceeds(ref.update({
    "core.tagResult": (fullRecipe(null).core as Record<string, unknown>).tagResult,
  }));
});

test("recipes: a recipe the server marked, at its largest, is put on the profile", async () => {
  const adult = env.authenticatedContext(OWNER_UID, {
    ageCompliant: true, email_verified: true,
    firebase: { sign_in_provider: "password" },
  }).firestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(`users/${OWNER_UID}`).set({ createdAt: new Date(0) });
  });
  const marked = (): Record<string, unknown> => {
    const body = fullRecipe(householdBlock());
    (body.core as { tagResult: Record<string, unknown> }).tagResult.generatorVersion =
      "stale-properties@2.4.24";
    return body;
  };
  const ref = adult.doc(`users/${OWNER_UID}/recipes/r-marked-${RUN}`);
  await assertSucceeds(ref.set(marked()));
  const shown = marked();
  Object.assign(shown.core as Record<string, unknown>, {
    showOnProfile: true, showOnProfileChangedAt: new Date(), cookCount: 1,
  });
  await assertSucceeds(ref.update(shown));
});

test("recipes: a malformed household block is denied", async () => {
  const answers = (n: number) => Object.fromEntries(
    Array.from({ length: n }, (_, i) => [`k${i}`, "lok#0123456789abcdef"]));
  const bad: Record<string, unknown> = {
    list: ["x"],
    text: "x",
    unknownKey: householdBlock({ author: "someone" }),
    noAnswers: householdBlock({ answers: {} }),
    answersList: householdBlock({ answers: ["x"] }),
    tooMany: householdBlock({ answers: answers(51) }),
    longKey: householdBlock({ answers: Object.fromEntries(
      Array.from({ length: 31 }, (_, i) => [`${i}`.padStart(100, "k"), "x"])) }),
    longValue: householdBlock({ answers: { k: "x".repeat(8001) } }),
    coverageHigh: householdBlock({ coverage: 1.1 }),
    coverageText: householdBlock({ coverage: "1" }),
    statusValue: householdBlock({ allergenStatus: { gluten: "maybe" } }),
    dietValue: householdBlock({ dietaryStatus: { vegansk: true } }),
  };
  for (const [name, household] of Object.entries(bad)) {
    await assertFails(env.authenticatedContext(OWNER_UID).firestore()
      .doc(`users/${OWNER_UID}/recipes/r-household-${name}-${RUN}`)
      .set(fullRecipe(household)));
  }
});

test("recipes: a tagResult with lineChoices present as null is accepted", async () => {
  await assertSucceeds(writeChoices("r-choices-null", null));
});

test("recipes: 50 free keys are accepted, 51 are denied", async () => {
  const keys = (n: number) => Array.from({ length: n }, (_, i) => `k${i}`);
  await assertSucceeds(writeChoices("r-choices-keys50",
    { lines: [choiceLine(0)], freeAllergens: keys(50), freeDiets: [] }));
  await assertFails(writeChoices("r-choices-keys51",
    { lines: [choiceLine(0)], freeAllergens: keys(51), freeDiets: [] }));
  await assertFails(writeChoices("r-choices-diets51",
    { lines: [choiceLine(0)], freeAllergens: [], freeDiets: keys(51) }));
});

test("recipes: lineChoices with an unknown key or of the wrong type is denied", async () => {
  await assertFails(writeChoices("r-choices-extra",
    { lines: [choiceLine(0)], freeAllergens: [], freeDiets: [], note: "x" }));
  await assertFails(writeChoices("r-choices-string", "smör eller margarin"));
  await assertFails(writeChoices("r-choices-lines-map",
    { lines: { 0: choiceLine(0) }, freeAllergens: [], freeDiets: [] }));
  // An empty map passes every per-line check, so only `is list` refuses it.
  await assertFails(writeChoices("r-choices-lines-empty-map",
    { lines: {}, freeAllergens: [], freeDiets: [] }));
});

// R5: owner cannot write a recipe with a malformed tagResult (allergen-safety
//     critical — the rules layer is the last line of defence against
//     client-side tampering).
test(
  "recipes: owner cannot write a tagResult with invalid coverage",
  async () => {
    const ctx = env.authenticatedContext(OWNER_UID);
    await assertFails(
      ctx
        .firestore()
        .doc(`users/${OWNER_UID}/recipes/r-bad-coverage`)
        .set({
          core: {
            title: "Bad",
            tagResult: {
              tags: [],
              allergenStatus: {},
              dietaryStatus: {},
              coverage: 5, // out of [0, 1]
              unknownIngredients: [],
              generatedAt: new Date(),
              generatorVersion: "test",
              schemaVersion: 1,
            },
          },
        })
    );
  }
);

test(
  "recipes: cookCount may bump by +1 but not by +5",
  async () => {
    await env.withSecurityRulesDisabled(async (admin) => {
      await admin
        .firestore()
        .doc(`users/${OWNER_UID}/recipes/r-cook`)
        .set({
          core: {
            title: "Cookable",
            cookCount: 3,
          },
        });
    });
    const ctx = env.authenticatedContext(OWNER_UID);
    // Legal: bump by 1
    await assertSucceeds(
      ctx.firestore().doc(`users/${OWNER_UID}/recipes/r-cook`).set({
        core: {
          title: "Cookable",
          cookCount: 4,
        },
      })
    );
    // Illegal: jump by 5
    await assertFails(
      ctx.firestore().doc(`users/${OWNER_UID}/recipes/r-cook`).set({
        core: {
          title: "Cookable",
          cookCount: 9,
        },
      })
    );
  }
);

// Ångra after Klart. The owner may lower cookCount by one only in
// the batch that deletes a cook event of the same recipe, naming that event
// in core.undoneCookEventId. Each deny below differs from the first allow
// test (or from the allow inside its own test) in the variable its name
// states.
const UNDO_COOKED_AT = new Date(Date.now() - 60_000);
const UNDO_EARLIER = new Date(Date.now() - 3 * 86_400_000);

async function seedCookedRecipe(
  recipeId: string,
  eventId: string,
  opts: {
    core?: Record<string, unknown>;
    eventRecipeId?: string;
  } = {}
): Promise<void> {
  await env.withSecurityRulesDisabled(async (admin) => {
    await admin
      .firestore()
      .doc(`users/${OWNER_UID}/recipes/${recipeId}`)
      .set({
        core: {
          title: "Cookable",
          cookCount: 3,
          lastCookedAt: UNDO_COOKED_AT,
          updatedAt: UNDO_COOKED_AT,
          ...opts.core,
        },
      });
    await admin
      .firestore()
      .doc(`recipe_cook_events/${OWNER_UID}/events/${eventId}`)
      .set({
        recipeId: opts.eventRecipeId ?? recipeId,
        cookedAt: UNDO_COOKED_AT,
      });
  });
}

/** The client's undo batch: decrement + restore + name the event, and delete it. */
function undoBatch(
  actorUid: string,
  recipeId: string,
  eventId: string,
  opts: {
    deleteEvent?: boolean;
    recipeUpdate?: Record<string, unknown>;
  } = {}
): Promise<void> {
  const db = env.authenticatedContext(actorUid).firestore();
  const batch = db.batch();
  batch.update(db.doc(`users/${OWNER_UID}/recipes/${recipeId}`), {
    "core.cookCount": increment(-1),
    "core.lastCookedAt": UNDO_EARLIER,
    "core.updatedAt": new Date(),
    "core.undoneCookEventId": eventId,
    ...opts.recipeUpdate,
  });
  if (opts.deleteEvent ?? true) {
    batch.delete(db.doc(`recipe_cook_events/${OWNER_UID}/events/${eventId}`));
  }
  return batch.commit();
}

test("recipes: undo lowers cookCount by one with its cook event deleted in the same batch", async () => {
  const r = `r-undo-ok-${RUN}`;
  const e = `evok${RUN}`;
  await seedCookedRecipe(r, e);
  await assertSucceeds(undoBatch(OWNER_UID, r, e));
  await env.withSecurityRulesDisabled(async (admin) => {
    const snap = await admin.firestore().doc(`users/${OWNER_UID}/recipes/${r}`).get();
    if (snap.get("core.cookCount") !== 2) {
      throw new Error(`expected cookCount 2, got ${snap.get("core.cookCount")}`);
    }
  });
});

// The undo limb runs after everything the tagResult check costs.
test("recipes: a cook and its undo pass on a recipe with the largest tagResult", async () => {
  const r = `r-undo-full-${RUN}`;
  const e = `evfull${RUN}`;
  const { tagResult } = fullRecipe(householdBlock()).core as Record<string, unknown>;
  await seedCookedRecipe(r, e, { core: { tagResult } });
  await assertSucceeds(env.authenticatedContext(OWNER_UID).firestore()
    .doc(`users/${OWNER_UID}/recipes/${r}`)
    .update({ "core.cookCount": increment(1) }));
  await assertSucceeds(undoBatch(OWNER_UID, r, e));
});

// `FirebaseCookEventRepository.updateCookEventDetails`: the stars on the event
// and on the owner's recipe in one batch.
test("recipes: the stars given after a cook are stored on the event and the recipe together", async () => {
  const r = `r-stars-${RUN}`;
  const e = `evstars${RUN}`;
  const { tagResult } = fullRecipe(householdBlock()).core as Record<string, unknown>;
  await seedCookedRecipe(r, e, { core: { tagResult } });
  const stars = (actorUid: string): Promise<void> => {
    const db = env.authenticatedContext(actorUid).firestore();
    const batch = db.batch();
    batch.update(db.doc(`recipe_cook_events/${actorUid}/events/${e}`), { rating: 2, note: "mer lime" });
    batch.update(db.doc(`users/${OWNER_UID}/recipes/${r}`), { "core.ownLatestStars": 2 });
    return batch.commit();
  };
  await assertSucceeds(stars(OWNER_UID));
  await env.withSecurityRulesDisabled((admin) =>
    admin.firestore().doc(`recipe_cook_events/${OTHER_UID}/events/${e}`)
      .set({ recipeId: r, cookedAt: UNDO_COOKED_AT }));
  await assertFails(stars(OTHER_UID));
});

test("recipes: undo may remove lastCookedAt", async () => {
  const r = `r-undo-del-${RUN}`;
  const e = `evdel${RUN}`;
  await seedCookedRecipe(r, e);
  await assertSucceeds(
    undoBatch(OWNER_UID, r, e, {
      recipeUpdate: { "core.lastCookedAt": deleteField() },
    })
  );
});

test("recipes: undo is denied when the batch does not delete the event", async () => {
  const r = `r-undo-nodel-${RUN}`;
  const e = `evnodel${RUN}`;
  await seedCookedRecipe(r, e);
  await assertFails(undoBatch(OWNER_UID, r, e, { deleteEvent: false }));
});

test("recipes: undo is denied when the write does not name the deleted event", async () => {
  const r = `r-undo-noname-${RUN}`;
  const e = `evnoname${RUN}`;
  await seedCookedRecipe(r, e);
  await assertFails(
    undoBatch(OWNER_UID, r, e, {
      recipeUpdate: { "core.undoneCookEventId": deleteField() },
    })
  );
});

test("recipes: undo is denied when cookCount drops by two", async () => {
  const r = `r-undo-minus2-${RUN}`;
  const e = `evminus2${RUN}`;
  await seedCookedRecipe(r, e);
  await assertFails(
    undoBatch(OWNER_UID, r, e, {
      recipeUpdate: { "core.cookCount": increment(-2) },
    })
  );
});

test("recipes: undo is denied when the stored cookCount is 0 or null", async () => {
  const r0 = `r-undo-zero-${RUN}`;
  const e0 = `evzero${RUN}`;
  await seedCookedRecipe(r0, e0, { core: { cookCount: 0 } });
  await assertFails(undoBatch(OWNER_UID, r0, e0));

  const rNull = `r-undo-legacy-${RUN}`;
  const eNull = `evlegacy${RUN}`;
  await seedCookedRecipe(rNull, eNull, { core: { cookCount: null } });
  await assertFails(undoBatch(OWNER_UID, rNull, eNull));

  // Control, same seed shape at 1: the undo reaches 0.
  const r1 = `r-undo-one-${RUN}`;
  const e1 = `evone${RUN}`;
  await seedCookedRecipe(r1, e1, { core: { cookCount: 1 } });
  await assertSucceeds(undoBatch(OWNER_UID, r1, e1));
});

test("recipes: undo of recipe B while deleting a cook event of recipe A is denied", async () => {
  const rB = `r-undo-b-${RUN}`;
  const eA = `evofa${RUN}`;
  await seedCookedRecipe(rB, eA, { eventRecipeId: `r-undo-a-${RUN}` });
  await assertFails(undoBatch(OWNER_UID, rB, eA));
});

test("recipes: another user cannot undo the owner's cook", async () => {
  const r = `r-undo-other-${RUN}`;
  const e = `evother${RUN}`;
  await seedCookedRecipe(r, e);
  await assertFails(undoBatch(OTHER_UID, r, e));
  // Control: the owner, same batch.
  await assertSucceeds(undoBatch(OWNER_UID, r, e));
});

test("recipes: a replayed undo is denied once its event is gone", async () => {
  const r = `r-undo-replay-${RUN}`;
  const e = `evreplay${RUN}`;
  await seedCookedRecipe(r, e);
  await assertSucceeds(undoBatch(OWNER_UID, r, e));
  await assertFails(undoBatch(OWNER_UID, r, e));
});

test("recipes: an undo that also changes the title is denied", async () => {
  const r = `r-undo-title-${RUN}`;
  const e = `evtitle${RUN}`;
  await seedCookedRecipe(r, e);
  await assertFails(
    undoBatch(OWNER_UID, r, e, { recipeUpdate: { "core.title": "Annat" } })
  );
});

test("recipes: an undo may not move lastCookedAt later than it was", async () => {
  const r = `r-undo-later-${RUN}`;
  const e = `evlater${RUN}`;
  await seedCookedRecipe(r, e);
  await assertFails(
    undoBatch(OWNER_UID, r, e, {
      recipeUpdate: {
        "core.lastCookedAt": new Date(UNDO_COOKED_AT.getTime() + 30_000),
      },
    })
  );
});

// The stored time sits in the future here, so the sent time is earlier than
// it and only the not-in-the-future bound can refuse it.
test("recipes: an undo may not move lastCookedAt into the future", async () => {
  const storedAhead = new Date(Date.now() + 2 * 3_600_000);
  const r = `r-undo-future-${RUN}`;
  const e = `evfuture${RUN}`;
  await seedCookedRecipe(r, e, { core: { lastCookedAt: storedAhead } });
  await assertFails(
    undoBatch(OWNER_UID, r, e, {
      recipeUpdate: { "core.lastCookedAt": new Date(Date.now() + 3_600_000) },
    })
  );

  // Control, same seed: a sent time in the past.
  const rOk = `r-undo-future-ok-${RUN}`;
  const eOk = `evfutureok${RUN}`;
  await seedCookedRecipe(rOk, eOk, { core: { lastCookedAt: storedAhead } });
  await assertSucceeds(
    undoBatch(OWNER_UID, rOk, eOk, {
      recipeUpdate: { "core.lastCookedAt": new Date(Date.now() - 3_600_000) },
    })
  );
});

test("recipes: an undo that also changes a key outside core is denied", async () => {
  const r = `r-undo-root-${RUN}`;
  const e = `evroot${RUN}`;
  await seedCookedRecipe(r, e);
  await assertFails(
    undoBatch(OWNER_UID, r, e, {
      recipeUpdate: { socialData: { memberPermissions: {} } },
    })
  );
  // Control, same seed, without the outside key.
  await assertSucceeds(undoBatch(OWNER_UID, r, e));
});

test("recipes: an undo whose updatedAt is not a timestamp is denied", async () => {
  const r = `r-undo-upd-${RUN}`;
  const e = `evupd${RUN}`;
  await seedCookedRecipe(r, e);
  await assertFails(
    undoBatch(OWNER_UID, r, e, { recipeUpdate: { "core.updatedAt": "x" } })
  );
  // Control, same seed, updatedAt a timestamp.
  await assertSucceeds(undoBatch(OWNER_UID, r, e));
});

test("recipes: an undo naming a malformed event id is denied", async () => {
  // "ev-1" is a real event document, deleted in the batch.
  const rDash = `r-undo-dash-${RUN}`;
  await seedCookedRecipe(rDash, "ev-1");
  await assertFails(undoBatch(OWNER_UID, rDash, "ev-1"));

  // "a/b" names a path, while the batch deletes a real event.
  const rSlash = `r-undo-slash-${RUN}`;
  const eSlash = `evslash${RUN}`;
  await seedCookedRecipe(rSlash, eSlash);
  const db = env.authenticatedContext(OWNER_UID).firestore();
  const batch = db.batch();
  batch.update(db.doc(`users/${OWNER_UID}/recipes/${rSlash}`), {
    "core.cookCount": increment(-1),
    "core.updatedAt": new Date(),
    "core.undoneCookEventId": "a/b",
  });
  batch.delete(db.doc(`recipe_cook_events/${OWNER_UID}/events/${eSlash}`));
  await assertFails(batch.commit());

  // Control, same seed as the slash case, naming the deleted event.
  await assertSucceeds(undoBatch(OWNER_UID, rSlash, eSlash));
});

test("recipes: an undo from a stored non-integer cookCount is denied", async () => {
  const r = `r-undo-float-${RUN}`;
  const e = `evfloat${RUN}`;
  await seedCookedRecipe(r, e, { core: { cookCount: 2.5 } });
  await assertFails(undoBatch(OWNER_UID, r, e));

  // Control, same seed shape with an integer.
  const rOk = `r-undo-int-${RUN}`;
  const eOk = `evint${RUN}`;
  await seedCookedRecipe(rOk, eOk, { core: { cookCount: 2 } });
  await assertSucceeds(undoBatch(OWNER_UID, rOk, eOk));
});

test("recipes: an undo on a recipe whose stored tagResult is invalid is denied", async () => {
  const badTag = {
    tags: [],
    allergenStatus: {},
    dietaryStatus: {},
    coverage: 5,
    unknownIngredients: [],
    generatedAt: new Date(),
    generatorVersion: "test",
    schemaVersion: 1,
  };
  const r = `r-undo-badtag-${RUN}`;
  const e = `evbadtag${RUN}`;
  await seedCookedRecipe(r, e, { core: { tagResult: badTag } });
  await assertFails(undoBatch(OWNER_UID, r, e));

  // Control, same shape with a valid tagResult.
  const rOk = `r-undo-goodtag-${RUN}`;
  const eOk = `evgoodtag${RUN}`;
  const goodTag = (validRecipeBody().core as Record<string, unknown>).tagResult;
  await seedCookedRecipe(rOk, eOk, { core: { tagResult: goodTag } });
  await assertSucceeds(undoBatch(OWNER_UID, rOk, eOk));
});

test("recipes: +1 and the legacy null->1 bump still pass beside the undo limb", async () => {
  const r = `r-undo-plus-${RUN}`;
  const e = `evplus${RUN}`;
  await seedCookedRecipe(r, e);
  const db = env.authenticatedContext(OWNER_UID).firestore();
  await assertSucceeds(
    db.doc(`users/${OWNER_UID}/recipes/${r}`).update({
      "core.cookCount": increment(1),
      "core.lastCookedAt": new Date(),
      "core.updatedAt": new Date(),
    })
  );

  const rLegacy = `r-undo-plus-legacy-${RUN}`;
  await env.withSecurityRulesDisabled(async (admin) => {
    await admin
      .firestore()
      .doc(`users/${OWNER_UID}/recipes/${rLegacy}`)
      .set({ core: { title: "Legacy" } });
  });
  await assertSucceeds(
    db.doc(`users/${OWNER_UID}/recipes/${rLegacy}`).update({
      "core.cookCount": increment(1),
      "core.lastCookedAt": new Date(),
      "core.updatedAt": new Date(),
    })
  );
});

// R7: admin moderation override — admin can read + delete a flagged recipe
//     even though they don't own it (moderation pipeline contract).
test(
  "recipes: admin can read and delete a flagged recipe (moderation override)",
  async () => {
    await env.withSecurityRulesDisabled(async (admin) => {
      await admin
        .firestore()
        .doc(`users/${OWNER_UID}/recipes/r-flagged`)
        .set(validRecipeBody());
    });
    const adminCtx = env.authenticatedContext(ADMIN_UID);
    await assertSucceeds(
      adminCtx.firestore().doc(`users/${OWNER_UID}/recipes/r-flagged`).get()
    );
    await assertSucceeds(
      adminCtx.firestore().doc(`users/${OWNER_UID}/recipes/r-flagged`).delete()
    );
  }
);

// R8: non-owner non-admin cannot delete another user's recipe.
test(
  "recipes: non-owner non-admin cannot delete another user's recipe",
  async () => {
    await env.withSecurityRulesDisabled(async (admin) => {
      await admin
        .firestore()
        .doc(`users/${OWNER_UID}/recipes/r-doomed`)
        .set(validRecipeBody());
    });
    const otherCtx = env.authenticatedContext(OTHER_UID);
    await assertFails(
      otherCtx.firestore().doc(`users/${OWNER_UID}/recipes/r-doomed`).delete()
    );
  }
);

// R9: BUT-1249 — owner can CREATE a recipe doc that carries a root-level
//     `schemaVersion: 1` field. BUT-648 added schemaVersion to models; the
//     recipes rule has NO root-level hasOnly() validator, so the field passes
//     through isValidTagResult (which only gates core.tagResult, not the doc
//     root). This test guards against a future top-level validator being added
//     that would silently reject the field and break all recipe creates.
test(
  "recipes: owner can create a recipe with root-level schemaVersion:1 (BUT-1249)",
  async () => {
    const ctx = env.authenticatedContext(OWNER_UID);
    await assertSucceeds(
      ctx
        .firestore()
        .doc(`users/${OWNER_UID}/recipes/r-sv-create-${RUN}`)
        .set(validRecipeBody({ schemaVersion: 1 }))
    );
  }
);

// R10: BUT-1249 — owner can UPDATE (overwrite) a recipe doc and keep the
//      root-level `schemaVersion: 1` field. Exercises the update rule branch
//      separately from create (the two branches are distinct in the rules:
//      `allow create` and `allow update` are written independently).
test(
  "recipes: owner can update a recipe keeping root-level schemaVersion:1 (BUT-1249)",
  async () => {
    // Seed the doc via admin SDK so the update rule is exercised (not create).
    await env.withSecurityRulesDisabled(async (admin) => {
      await admin
        .firestore()
        .doc(`users/${OWNER_UID}/recipes/r-sv-update-${RUN}`)
        .set(validRecipeBody({ schemaVersion: 1 }));
    });
    const ctx = env.authenticatedContext(OWNER_UID);
    // Update: change a title field inside core while keeping schemaVersion at root.
    await assertSucceeds(
      ctx
        .firestore()
        .doc(`users/${OWNER_UID}/recipes/r-sv-update-${RUN}`)
        .set(validRecipeBody({ schemaVersion: 1, updatedAt: new Date() }))
    );
  }
);

// ============================================================================
// USERS (10+ assertions across 7 tests)
// ============================================================================

// U1: owner can write their own root user doc.
test(
  "users: owner can write their own /users/{uid} doc",
  async () => {
    const ctx = env.authenticatedContext(OWNER_UID);
    await assertSucceeds(
      ctx
        .firestore()
        .doc(`users/${OWNER_UID}`)
        .set({ displayName: "Anna" })
    );
  }
);

// U2: non-owner cannot write another user's root doc.
test(
  "users: non-owner cannot write another user's root doc",
  async () => {
    const ctx = env.authenticatedContext(OTHER_UID);
    await assertFails(
      ctx
        .firestore()
        .doc(`users/${OWNER_UID}`)
        .set({ displayName: "Hijack" })
    );
  }
);

// U3: signed-out user cannot read another user's root doc.
test(
  "users: unauthenticated user cannot read /users/{uid}",
  async () => {
    await env.withSecurityRulesDisabled(async (admin) => {
      await admin.firestore().doc(`users/${OWNER_UID}`).set({
        displayName: "Anna",
      });
    });
    const anon = env.unauthenticatedContext();
    await assertFails(anon.firestore().doc(`users/${OWNER_UID}`).get());
  }
);

// U4: non-owner cannot read another user's root doc.
test(
  "users: authenticated non-owner cannot read another user's root doc",
  async () => {
    await env.withSecurityRulesDisabled(async (admin) => {
      await admin.firestore().doc(`users/${OWNER_UID}`).set({
        displayName: "Anna",
      });
    });
    const ctx = env.authenticatedContext(OTHER_UID);
    await assertFails(ctx.firestore().doc(`users/${OWNER_UID}`).get());
  }
);

// U5: owner can create their settings/preferences (smoke check that the
//     settings subcollection is wired to the owner). BUT-1386 (ADR-0002):
//     birthYear is now CF-ONLY-written, so a client create must OMIT it — the
//     full birthYear create-absent / update-unchanged immutability matrix lives
//     in age-gate-rules.test.ts. This test only proves the owner can write the
//     non-birthYear settings.
test(
  "users: owner can create settings/preferences without birthYear",
  async () => {
    const ctx = env.authenticatedContext(OWNER_UID);
    await assertSucceeds(
      ctx
        .firestore()
        .doc(`users/${OWNER_UID}/settings/preferences-${RUN}`)
        .set({
          notificationsEnabled: true,
          hasCompletedOnboarding: true,
        })
    );
  }
);

// U6: non-owner cannot read or write another user's settings/preferences,
//     including birthYear (private setting under GDPR Art 8).
test(
  "users: non-owner cannot read or write another user's settings/preferences",
  async () => {
    await env.withSecurityRulesDisabled(async (admin) => {
      await admin
        .firestore()
        .doc(`users/${OWNER_UID}/settings/preferences`)
        .set({
          notificationsEnabled: true,
          birthYear: new Date().getFullYear() - 30,
        });
    });
    const ctx = env.authenticatedContext(OTHER_UID);
    await assertFails(
      ctx
        .firestore()
        .doc(`users/${OWNER_UID}/settings/preferences`)
        .get()
    );
    await assertFails(
      ctx
        .firestore()
        .doc(`users/${OWNER_UID}/settings/preferences`)
        .set({ notificationsEnabled: false }, { merge: true })
    );
  }
);

// U7: owner can read+write a non-recipe subcollection (pantry) — guards
//     against an accidental scope tightening that breaks owner access.
test(
  "users: owner can read and write their own pantry subcollection",
  async () => {
    const ctx = env.authenticatedContext(OWNER_UID);
    await assertSucceeds(
      ctx
        .firestore()
        .doc(`users/${OWNER_UID}/pantry/item-1`)
        .set({ name: "salt", quantity: 1 })
    );
    await assertSucceeds(
      ctx.firestore().doc(`users/${OWNER_UID}/pantry/item-1`).get()
    );
  }
);

// ============================================================================
// PANTRY PER-FIELD WRITES (P5-U28)
// The app writes only the changed fields plus updatedAt/updatedBy, sends a
// partial tick-off as an increment, and allows a null quantity ("har hemma").
// The pantry is owner-only, so the conflict is one user on two devices.
// ============================================================================

async function seedPantryItem(id: string): Promise<void> {
  await env.withSecurityRulesDisabled(async (admin) => {
    await admin
      .firestore()
      .doc(`users/${OWNER_UID}/pantry/${id}`)
      .set({ ingredientName: "Mjöl", quantity: 6, unit: "dl", location: "pantry" });
  });
}

// P1: a per-field update with the server time and the owner as updatedBy.
test("pantry: owner writes one changed field with updatedAt and updatedBy", async () => {
  await seedPantryItem("p1");
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx.firestore().doc(`users/${OWNER_UID}/pantry/p1`).update({
      note: "öppnad",
      updatedAt: serverTimestamp(),
      updatedBy: OWNER_UID,
    })
  );
});

// P2: a partial tick-off is an increment, not a new total (§ 2.2).
test("pantry: owner decrements quantity with an increment", async () => {
  await seedPantryItem("p2");
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx.firestore().doc(`users/${OWNER_UID}/pantry/p2`).update({
      quantity: increment(-2),
      updatedAt: serverTimestamp(),
      updatedBy: OWNER_UID,
    })
  );
});

// P3: "har hemma" without an amount is a value of its own.
test("pantry: quantity may be null, but not a string", async () => {
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx.firestore().doc(`users/${OWNER_UID}/pantry/p3`).set({
      ingredientName: "Salt",
      quantity: null,
      unit: "st",
      location: "spiceRack",
    })
  );
  await assertFails(
    ctx.firestore().doc(`users/${OWNER_UID}/pantry/p3b`).set({
      ingredientName: "Salt",
      quantity: "mycket",
      unit: "st",
      location: "spiceRack",
    })
  );
});

// P4: updatedBy must name the writer.
test("pantry: updatedBy naming someone else is denied", async () => {
  await seedPantryItem("p4");
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx.firestore().doc(`users/${OWNER_UID}/pantry/p4`).update({
      note: "x",
      updatedAt: serverTimestamp(),
      updatedBy: OTHER_UID,
    })
  );
});

// P5: updatedAt is the server's time, never a device clock.
test("pantry: a client-chosen updatedAt is denied", async () => {
  await seedPantryItem("p5");
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx.firestore().doc(`users/${OWNER_UID}/pantry/p5`).update({
      note: "x",
      updatedAt: new Date(2020, 0, 1),
      updatedBy: OWNER_UID,
    })
  );
});

// P6: writes from app versions without the stamps still go through.
test("pantry: an update without stamps is still allowed", async () => {
  await seedPantryItem("p6");
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx.firestore().doc(`users/${OWNER_UID}/pantry/p6`).update({ quantity: 4 })
  );
});

// P7: still owner-only, stamps or not. Without `updatedBy` (allowed, P6) only
// the owner check stands in the way.
test("pantry: a stranger cannot write the owner's item", async () => {
  await seedPantryItem("p7");
  const ctx = env.authenticatedContext(OTHER_UID);
  const item = ctx.firestore().doc(`users/${OWNER_UID}/pantry/p7`);
  await assertFails(
    item.update({ note: "x", updatedAt: serverTimestamp(), updatedBy: OTHER_UID })
  );
  await assertFails(item.update({ note: "x" }));
  await assertFails(
    ctx.firestore().doc(`users/${OWNER_UID}/pantry/p7-new`).set({
      ingredientName: "Mjöl", quantity: 6, unit: "dl", location: "pantry",
    })
  );
});

// BUT-2690: the owner's delete was refused, because the size checks read
// `request.resource`, which a delete does not have.
for (const [collection, tooBig] of [
  ["personal_tags", { name: "x", rules: Array.from({ length: 21 }, () => ({})) }],
  ["personal_tag_groups", { name: "x".repeat(51) }],
] as const) {
  const path = (id: string) => `users/${OWNER_UID}/${collection}/${id}`;
  const seed = (id: string) =>
    env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc(path(id)).set({ name: "Vardag" });
    });

  test(`${collection}: the owner creates, changes and deletes their own`, async () => {
    const mine = env.authenticatedContext(OWNER_UID).firestore().doc(path("t1"));
    await assertSucceeds(mine.set({ name: "Vardag" }));
    await assertSucceeds(mine.update({ name: "Helg" }));
    await assertSucceeds(mine.delete());
  });

  test(`${collection}: a stranger and a signed-out client cannot write or delete`, async () => {
    await seed("t2");
    for (const ctx of [env.authenticatedContext(OTHER_UID), env.unauthenticatedContext()]) {
      const theirs = ctx.firestore().doc(path("t2"));
      await assertFails(theirs.delete());
      await assertFails(theirs.update({ name: "x" }));
      await assertFails(ctx.firestore().doc(path("t2-new")).set({ name: "x" }));
    }
  });

  test(`${collection}: the size limits still hold on create and update`, async () => {
    await seed("t3");
    const db = env.authenticatedContext(OWNER_UID).firestore();
    for (const body of [tooBig, { name: "x".repeat(51) }]) {
      await assertFails(db.doc(path("t3-new")).set(body));
      await assertFails(db.doc(path("t3")).update(body));
    }
    await assertSucceeds(db.doc(path("t3")).update({ name: "x".repeat(50) }));
  });
}

// P8 (BUT-2140): an edit-sheet save carries the replaced values in
// `previous`, in the same update, with a server-stamped `at`. The pantry
// rules hold no key allowlist, so this pins that the app's real payload,
// with a null marker for a field that was missing, is not refused.
test("pantry: an update carrying the previous version is allowed", async () => {
  await seedPantryItem("p8");
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(
    ctx.firestore().doc(`users/${OWNER_UID}/pantry/p8`).update({
      ingredientName: "Dinkelmjöl",
      note: "öppnad",
      updatedAt: serverTimestamp(),
      updatedBy: OWNER_UID,
      previous: {
        fields: { ingredientName: "Mjöl", note: null },
        at: serverTimestamp(),
      },
    })
  );
});

// ============================================================================
// ONBOARDING PROGRESS (BUT-675) — 5 assertions across 5 tests
// Resume-onboarding state at /users/{uid}/onboarding/{progressDoc}.
// Owner-only read/write. No schema validator on the rule, so tests
// focus purely on identity scoping.
// ============================================================================

// O1: owner can read their own onboarding progress.
test(
  "onboarding: owner can read their own progress doc",
  async () => {
    await env.withSecurityRulesDisabled(async (admin) => {
      await admin
        .firestore()
        .doc(`users/${OWNER_UID}/onboarding/progress`)
        .set({
          step: "allergens",
          completedAt: new Date(),
          completed: false,
        });
    });
    const ctx = env.authenticatedContext(OWNER_UID);
    await assertSucceeds(
      ctx.firestore().doc(`users/${OWNER_UID}/onboarding/progress`).get()
    );
  }
);

// O2: owner can write (create + update) their own onboarding progress.
//     Covers both branches of `write` since there's no separate
//     create/update split in the rule.
test(
  "onboarding: owner can create and update their own progress doc",
  async () => {
    const ctx = env.authenticatedContext(OWNER_UID);
    await assertSucceeds(
      ctx
        .firestore()
        .doc(`users/${OWNER_UID}/onboarding/progress`)
        .set({
          step: "allergens",
          completedAt: new Date(),
          completed: false,
        })
    );
    // Update path — same rule branch, exercised separately so a future
    // tightening that splits write into create-only is caught.
    await assertSucceeds(
      ctx
        .firestore()
        .doc(`users/${OWNER_UID}/onboarding/progress`)
        .set(
          {
            step: "first_recipe",
            completed: true,
          },
          { merge: true }
        )
    );
  }
);

// O3: signed-out user cannot read another user's onboarding progress.
//     Privacy-sensitive: leaks which onboarding stage a user reached.
test(
  "onboarding: signed-out user cannot read someone else's progress",
  async () => {
    await env.withSecurityRulesDisabled(async (admin) => {
      await admin
        .firestore()
        .doc(`users/${OWNER_UID}/onboarding/progress`)
        .set({
          step: "allergens",
          completedAt: new Date(),
          completed: false,
        });
    });
    const ctx = env.unauthenticatedContext();
    await assertFails(
      ctx.firestore().doc(`users/${OWNER_UID}/onboarding/progress`).get()
    );
  }
);

// O4: signed-in stranger cannot read another user's onboarding progress.
//     Catches a wildcard `isAuthenticated()` regression that drops the
//     `request.auth.uid == userId` clause.
test(
  "onboarding: signed-in stranger cannot read another user's progress",
  async () => {
    await env.withSecurityRulesDisabled(async (admin) => {
      await admin
        .firestore()
        .doc(`users/${OWNER_UID}/onboarding/progress`)
        .set({
          step: "allergens",
          completedAt: new Date(),
          completed: false,
        });
    });
    const ctx = env.authenticatedContext(OTHER_UID);
    await assertFails(
      ctx.firestore().doc(`users/${OWNER_UID}/onboarding/progress`).get()
    );
  }
);

// O5: signed-in stranger cannot write another user's onboarding progress.
//     Forging completion state on someone else's account would let a
//     malicious actor short-circuit allergen capture for the victim.
test(
  "onboarding: signed-in stranger cannot write another user's progress",
  async () => {
    const ctx = env.authenticatedContext(OTHER_UID);
    await assertFails(
      ctx
        .firestore()
        .doc(`users/${OWNER_UID}/onboarding/progress`)
        .set({
          step: "first_recipe",
          completedAt: new Date(),
          completed: true,
        })
    );
  }
);

// ============================================================================
// GLOBAL RECIPE CACHE — REMOVED (BUT-2244)
// The `match /globalRecipeCache/{docId}` block is deleted, so the path falls
// through to the terminal `match /{document=**}`. One deny per verb the old
// block granted (read, create, update), sent by a signed-in user, which is
// the actor that block admitted.
// ============================================================================

function cacheEntryBody(extra: Record<string, unknown> = {}): Record<string, unknown> {
  return {
    url: "https://example.com/recept",
    title: "Köttbullar",
    createdBy: OWNER_UID,
    createdAt: new Date(),
    ...extra,
  };
}

async function seedCacheEntry(id: string): Promise<void> {
  await env.withSecurityRulesDisabled(async (admin) => {
    await admin.firestore().doc(`globalRecipeCache/${id}`).set(cacheEntryBody({ accessCount: 1 }));
  });
}

// G0: control: the same signed-in actor can still read a sibling
//     infrastructure collection, so the denies below are not an auth or
//     ruleset-load failure.
test("globalRecipeCache: control: signed-in user can read site_configs", async () => {
  await env.withSecurityRulesDisabled(async (admin) => {
    await admin.firestore().doc("site_configs/example.com").set({ domain: "example.com" });
  });
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(ctx.firestore().doc("site_configs/example.com").get());
});

// G1: signed-in user cannot get a cache entry.
test("globalRecipeCache: signed-in user cannot read a cache entry", async () => {
  await seedCacheEntry(`g1-${RUN}`);
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(ctx.firestore().doc(`globalRecipeCache/g1-${RUN}`).get());
});

// G2: signed-in user cannot list the collection.
test("globalRecipeCache: signed-in user cannot list the collection", async () => {
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(ctx.firestore().collection("globalRecipeCache").get());
});

// G3: signed-in user cannot create an entry in their own name.
test("globalRecipeCache: signed-in user cannot create a cache entry", async () => {
  const id = `g3-${RUN}`;
  await env.withSecurityRulesDisabled(async (admin) => {
    const snap = await admin.firestore().doc(`globalRecipeCache/${id}`).get();
    if (snap.exists) throw new Error(`G3 fixture ${id} already exists; this would test update`);
  });
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(ctx.firestore().doc(`globalRecipeCache/${id}`).set(cacheEntryBody()));
});

// G4: signed-in user cannot bump the access statistics on an entry.
test("globalRecipeCache: signed-in user cannot update access statistics", async () => {
  await seedCacheEntry(`g4-${RUN}`);
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertFails(
    ctx.firestore().doc(`globalRecipeCache/g4-${RUN}`).update({ accessCount: 2, lastAccessedAt: new Date() })
  );
});

async function run(): Promise<void> {
  console.log("BUT-448: recipes + users rules tests\n");
  console.log("====================================\n");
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
