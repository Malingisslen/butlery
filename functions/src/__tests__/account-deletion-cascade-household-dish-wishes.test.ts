/**
 * Hushållet del 6: account deletion reaches households' dish wishes
 * (`households/{hid}/dish_wishes/{recipeOwnerId}_{recipeId}`,
 * `account/cascade/household-dish-wishes.ts`).
 *
 * - The planner takes the uid out of `votedInBy` and `contributorUserIds`,
 *   sets a `proposedBy` naming them to null, deletes a wish left without
 *   hearts, deletes every wish of a recipe they own, and writes no
 *   `updatedAt`.
 * - The cascade does that in a household the user is in and one they left,
 *   across pages, and deletes the wishes of their recipes that other members
 *   proposed.
 * - A sole member's household is torn down with its wishes.
 * - A `dish_wishes` collection outside `households` is not touched.
 * - The probe counts what either leg still finds; a failed count is residue.
 * - A failure on one wish reports the step incomplete and the walk goes on.
 * - Both queries have their collection-group index declared.
 *
 * Run with: npx ts-node src/__tests__/account-deletion-cascade-household-dish-wishes.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import { FakeFirestore } from "./_account-deletion-cascade-fake-firestore";
import {
  OTHER,
  THIRD,
  UID,
  asDb,
  check,
  emptyResult,
  finishSuite,
  probeAfter,
  sawResidual,
} from "./_account-deletion-cascade-test-seeds";
import {
  DISH_WISH_PAGE_SIZE,
  isHouseholdDishWishPath,
  planDishWishScrub,
} from "../family/household-dish-wish-scrub";
import {
  eraseUidFromHouseholdDishWishes,
  probeHouseholdDishWishes,
} from "../account/cascade/household-dish-wishes";
import { Collections } from "../shared/collections";

// eslint-disable-next-line @typescript-eslint/no-require-imports
const { deleteFamilyData } = require("../account/account-deletion-cascade");

type Doc = Record<string, unknown>;

/** An Auth with no accounts. */
const noAccounts = {
  getUser: async () => {
    throw Object.assign(new Error("no user"), { code: "auth/user-not-found" });
  },
};

function json(v: unknown): string {
  return JSON.stringify(v);
}

/** A wish in the shape the rules accept, by [proposer] of [owner]'s recipe. */
function wish(owner: string, proposer: string, over: Doc = {}): Doc {
  return {
    recipeId: "r1",
    recipeOwnerId: owner,
    recipeTitle: "Soppa",
    proposedBy: proposer,
    votedInBy: [proposer],
    forProfileIds: [],
    contributorUserIds: [proposer],
    createdAt: "created-stamp",
    updatedAt: "updated-stamp",
    ...over,
  };
}

const gone = new Set([UID]);

function scenario_planner(): void {
  const shared = planDishWishScrub(
    wish(OTHER, UID, {
      votedInBy: [UID, OTHER],
      contributorUserIds: [UID, OTHER],
    }),
    gone,
  );
  check(
    "planner: proposer and heart come off, the wish stays for the others with proposedBy null",
    json(shared) === json({
      kind: "update",
      fields: { votedInBy: [OTHER], contributorUserIds: [OTHER], proposedBy: null },
    }),
    json(shared),
  );
  check(
    "planner: no updatedAt is written",
    shared?.kind === "update" && !("updatedAt" in shared.fields),
  );

  const lastHeart = planDishWishScrub(wish(OTHER, UID), gone);
  check(
    "planner: a wish whose only heart was the uid's is deleted",
    json(lastHeart) === json({ kind: "delete" }),
    json(lastHeart),
  );

  const childHeart = planDishWishScrub(wish(OTHER, UID, {
    votedInBy: [],
    forProfileIds: ["child-1"],
  }), gone);
  check(
    "planner: a child's heart keeps the wish when the adult who gave it goes",
    json(childHeart) === json({
      kind: "update",
      fields: { contributorUserIds: [], proposedBy: null },
    }),
    json(childHeart),
  );

  const heartOnly = planDishWishScrub(wish(OTHER, OTHER, {
    votedInBy: [OTHER, UID],
    contributorUserIds: [OTHER, UID],
  }), gone);
  check(
    "planner: a heart on another's wish comes off, their proposedBy stays",
    json(heartOnly) === json({
      kind: "update",
      fields: { votedInBy: [OTHER], contributorUserIds: [OTHER] },
    }),
    json(heartOnly),
  );

  const owned = planDishWishScrub(wish(UID, OTHER, {
    votedInBy: [OTHER, THIRD],
    contributorUserIds: [OTHER, THIRD],
  }), gone);
  check(
    "planner: a wish of the uid's own recipe is deleted though only others wished it",
    json(owned) === json({ kind: "delete" }),
    json(owned),
  );

  check(
    "planner: a wish that never names the uid is left alone",
    planDishWishScrub(wish(OTHER, OTHER), gone) === null,
  );
  check(
    "planner: no uids to remove, no plan",
    planDishWishScrub(wish(UID, UID), new Set()) === null,
  );
}

function scenario_path(): void {
  check(
    "path: only households/{hid}/dish_wishes/{id} counts",
    isHouseholdDishWishPath("households/h/dish_wishes/o_r") &&
      !isHouseholdDishWishPath("users/u/dish_wishes/o_r") &&
      !isHouseholdDishWishPath("households/h/dish_wishes/o_r/x/y"),
  );
}

async function scenario_cascadeErasesBothLegs(): Promise<void> {
  const db = new FakeFirestore();
  // A household the user is in, and one they left.
  db.set("households/shared", { memberUserIds: [UID, OTHER] });
  db.set("households/left", { memberUserIds: [OTHER] });
  db.set(`households/shared/dish_wishes/${OTHER}_r1`, wish(OTHER, UID, {
    votedInBy: [UID, OTHER],
    contributorUserIds: [UID, OTHER],
  }));
  db.set(`households/shared/dish_wishes/${OTHER}_r2`, wish(OTHER, UID, { recipeId: "r2" }));
  db.set(`households/left/dish_wishes/${OTHER}_r3`, wish(OTHER, OTHER, {
    recipeId: "r3",
    votedInBy: [OTHER, UID],
    contributorUserIds: [OTHER, UID],
  }));
  // The user's own recipe, wished by someone else in a household they left.
  db.set(`households/left/dish_wishes/${UID}_r9`, wish(UID, OTHER, {
    recipeId: "r9",
    votedInBy: [OTHER, THIRD],
    contributorUserIds: [OTHER, THIRD],
  }));
  db.set(`households/shared/dish_wishes/${THIRD}_r5`, wish(THIRD, THIRD, { recipeId: "r5" }));

  const ok = await eraseUidFromHouseholdDishWishes(asDb(db), UID);

  check("cascade: both legs complete", ok === true);
  check(
    "cascade: a wish the user proposed keeps the other heart, without the user",
    json(db.get(`households/shared/dish_wishes/${OTHER}_r1`)) === json(wish(OTHER, UID, {
      proposedBy: null,
      votedInBy: [OTHER],
      contributorUserIds: [OTHER],
    })),
    json(db.get(`households/shared/dish_wishes/${OTHER}_r1`)),
  );
  check(
    "cascade: a wish only the user hearted is deleted",
    !db.has(`households/shared/dish_wishes/${OTHER}_r2`),
  );
  check(
    "cascade: a heart in a household the user left comes off",
    json((db.get(`households/left/dish_wishes/${OTHER}_r3`) as Doc).votedInBy) ===
      json([OTHER]) &&
      json((db.get(`households/left/dish_wishes/${OTHER}_r3`) as Doc).contributorUserIds) ===
        json([OTHER]) &&
      (db.get(`households/left/dish_wishes/${OTHER}_r3`) as Doc).proposedBy === OTHER,
    json(db.get(`households/left/dish_wishes/${OTHER}_r3`)),
  );
  check(
    "cascade: another member's wish of the user's recipe is deleted",
    !db.has(`households/left/dish_wishes/${UID}_r9`),
  );
  check(
    "cascade: a wish not naming the user is untouched",
    json(db.get(`households/shared/dish_wishes/${THIRD}_r5`)) ===
      json(wish(THIRD, THIRD, { recipeId: "r5" })),
  );
  check(
    "probe: nothing left in households after the cascade",
    (await probeHouseholdDishWishes(asDb(db), UID)) === 0,
  );
}

async function scenario_teardownDeletesWishes(): Promise<void> {
  const db = new FakeFirestore();
  db.set("households/solo", {
    name: "Hemma",
    members: [{ userId: UID, permission: "admin" }],
    memberUserIds: [UID],
    createdBy: UID,
  });
  db.set(`households/solo/dish_wishes/${UID}_r1`, wish(UID, UID));
  db.set(`households/solo/dish_wishes/${UID}_r2`, wish(UID, UID, { recipeId: "r2" }));

  const ok = await deleteFamilyData(asDb(db), UID, noAccounts);

  check(
    "teardown: a sole member's household goes with its dish wishes",
    ok === true && !db.has("households/solo") &&
      db.pathsUnder("households/solo/dish_wishes").length === 0,
    `ok=${ok}; wishes left: ${db.pathsUnder("households/solo/dish_wishes").length}`,
  );
}

async function scenario_outsideHouseholdsUntouched(): Promise<void> {
  const db = new FakeFirestore();
  db.set(`users/${OTHER}/dish_wishes/x`, wish(UID, UID));

  const ok = await eraseUidFromHouseholdDishWishes(asDb(db), UID);

  check(
    "cascade: a dish_wishes collection outside households is untouched",
    ok === true && json(db.get(`users/${OTHER}/dish_wishes/x`)) === json(wish(UID, UID)),
  );
}

async function scenario_cascadeWalksEveryPage(): Promise<void> {
  const db = new FakeFirestore();
  const total = DISH_WISH_PAGE_SIZE + 3;
  for (let i = 0; i < total; i++) {
    const id = String(i).padStart(3, "0");
    db.set(`households/h${id}/dish_wishes/${OTHER}_r${id}`, wish(OTHER, OTHER, {
      recipeId: `r${id}`,
      votedInBy: [OTHER, UID],
      contributorUserIds: [OTHER, UID],
    }));
    db.set(`households/h${id}/dish_wishes/${UID}_r${id}`, wish(UID, OTHER, {
      recipeId: `r${id}`,
    }));
  }

  const ok = await eraseUidFromHouseholdDishWishes(asDb(db), UID);

  const left = Array.from({ length: total }, (_, i) =>
    db.pathsUnder(`households/h${String(i).padStart(3, "0")}/dish_wishes`)).flat();
  const naming = left.filter((p) => json(db.get(p)).includes(`"${UID}"`));
  check(
    "pages: every wish past the first page is reached on both legs",
    ok === true && left.length === total && naming.length === 0,
    `ok=${ok}; left ${left.length}; still naming ${naming.slice(0, 3).join(", ")}`,
  );
}

async function scenario_failureReportsIncompleteAndGoesOn(): Promise<void> {
  const db = new FakeFirestore();
  const failing = `households/a/dish_wishes/${OTHER}_r1`;
  const after = `households/b/dish_wishes/${OTHER}_r2`;
  db.set(failing, wish(OTHER, UID, { votedInBy: [UID, OTHER], contributorUserIds: [UID, OTHER] }));
  db.set(after, wish(OTHER, UID, {
    recipeId: "r2",
    votedInBy: [UID, OTHER],
    contributorUserIds: [UID, OTHER],
  }));
  db.readFailures.add(failing);

  const ok = await eraseUidFromHouseholdDishWishes(asDb(db), UID);

  check("failure: the step reports incomplete", ok === false);
  check(
    "failure: the wish whose read failed still names the uid",
    json(db.get(failing)).includes(`"${UID}"`),
  );
  check(
    "failure: the wish after it was still erased",
    !json(db.get(after)).includes(`"${UID}"`),
    json(db.get(after)),
  );
  check(
    "failure: an empty uid erases nothing and reports incomplete",
    (await eraseUidFromHouseholdDishWishes(asDb(db), "")) === false,
  );
}

async function scenario_probe(): Promise<void> {
  const db = new FakeFirestore();
  check(
    "probe: a clean store counts zero",
    (await probeHouseholdDishWishes(asDb(db), UID)) === 0,
  );
  db.set(`households/h/dish_wishes/${OTHER}_r1`, wish(OTHER, OTHER, {
    votedInBy: [OTHER, UID],
    contributorUserIds: [OTHER, UID],
  }));
  check(
    "probe: a wish naming the uid as contributor counts",
    (await probeHouseholdDishWishes(asDb(db), UID)) === 1,
  );
  const owned = new FakeFirestore();
  owned.set(`households/h/dish_wishes/${UID}_r1`, wish(UID, OTHER));
  check(
    "probe: a wish of the uid's recipe counts",
    (await probeHouseholdDishWishes(asDb(owned), UID)) === 1,
  );
  const failing = new FakeFirestore();
  failing.countFailures.add(Collections.householdDishWishes);
  check(
    "probe: a failed count on a clean store counts as residue on each leg",
    (await probeHouseholdDishWishes(asDb(failing), UID)) === 2,
  );
}

async function scenario_residualProbeSeesDishWishes(): Promise<void> {
  // The two stores differ only in who owns the wished recipe, so the dirty
  // flag can come from the dish-wish leg alone.
  const seed = (owner: string): FakeFirestore => {
    const db = new FakeFirestore();
    db.set(`households/x/dish_wishes/${owner}_r1`, wish(owner, OTHER));
    return db;
  };
  const clean = emptyResult();
  await probeAfter(seed(OTHER), clean);
  check(
    "residual probe: a wish not naming the uid leaves the run clean",
    !sawResidual(clean),
    json(clean.failedCollections),
  );
  const dirty = emptyResult();
  await probeAfter(seed(UID), dirty);
  check(
    "residual probe: a wish of the uid's recipe is residual data",
    sawResidual(dirty),
    json(dirty.failedCollections),
  );
}

function scenario_indexesDeclared(): void {
  const indexes = JSON.parse(
    fs.readFileSync(
      path.join(__dirname, "..", "..", "..", "firestore.indexes.json"),
      "utf8",
    ),
  ) as {
    fieldOverrides?: {
      collectionGroup: string;
      fieldPath: string;
      indexes?: { order?: string; arrayConfig?: string; queryScope?: string }[];
    }[];
  };
  const find = (field: string) => (indexes.fieldOverrides ?? []).find(
    (o) => o.collectionGroup === Collections.householdDishWishes && o.fieldPath === field,
  );
  const contributors = find("contributorUserIds");
  check(
    "index: dish_wishes.contributorUserIds has a COLLECTION_GROUP array-contains index",
    (contributors?.indexes ?? []).some(
      (i) => i.queryScope === "COLLECTION_GROUP" && i.arrayConfig === "CONTAINS",
    ),
    json(contributors),
  );
  const owner = find("recipeOwnerId");
  check(
    "index: dish_wishes.recipeOwnerId has a COLLECTION_GROUP ascending index",
    (owner?.indexes ?? []).some(
      (i) => i.queryScope === "COLLECTION_GROUP" && i.order === "ASCENDING",
    ),
    json(owner),
  );
}

async function main(): Promise<void> {
  scenario_planner();
  scenario_path();
  await scenario_cascadeErasesBothLegs();
  await scenario_teardownDeletesWishes();
  await scenario_outsideHouseholdsUntouched();
  await scenario_cascadeWalksEveryPage();
  await scenario_failureReportsIncompleteAndGoesOn();
  await scenario_probe();
  await scenario_residualProbeSeesDishWishes();
  scenario_indexesDeclared();
  finishSuite("Hushållet del 6: household dish wishes in the deletion cascade");
}

main().catch((err) => {
  console.error("Test runner crashed:", err);
  process.exit(1);
});
