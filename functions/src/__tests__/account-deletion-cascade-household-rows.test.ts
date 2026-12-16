/**
 * Hushållet del 4: account deletion reaches the household's list rows and
 * pantry (`account/cascade/household-shared-rows.ts`, and the teardown in
 * `account/cascade/family.ts`).
 *
 * - The planner removes each uid field naming the user, with its name field,
 *   and nothing else; an empty uid plans nothing.
 * - Teardown of a sole member's household deletes its weeks, list (rows two
 *   levels down included) and pantry before the household, and keeps the
 *   household when something is left.
 * - In a household the user is in, and in one they left, rows naming them
 *   are kept with the user taken off; other members' fields stay. Every page
 *   is walked; a same-named collection outside `households` is not touched,
 *   and a full page of it is passed by cursor.
 * - A failed row reports the run incomplete and leaves that row naming them,
 *   while the rows after it are still erased; an empty uid erases nothing.
 * - The probe counts what the cascade left, and a failed count is residue.
 *
 * Run with: npx ts-node src/__tests__/account-deletion-cascade-household-rows.test.ts
 */

import { FakeFirestore } from "./_account-deletion-cascade-fake-firestore";
import {
  OTHER,
  THIRD,
  UID,
  asDb,
  check,
  finishSuite,
} from "./_account-deletion-cascade-test-seeds";
import {
  HOUSEHOLD_ROW_PAGE_SIZE,
  LIST_ITEM_PERSON_FIELDS,
  PANTRY_PERSON_FIELDS,
  isHouseholdListItemPath,
  isHouseholdPantryPath,
  planHouseholdRowScrub,
  probeHouseholdRows,
} from "../account/cascade/household-shared-rows";
import { Collections } from "../shared/collections";

// eslint-disable-next-line @typescript-eslint/no-require-imports
const {
  deleteFamilyData,
  eraseUidFromHouseholdRows,
  probeResidualData,
} = require("../account/account-deletion-cascade");

type Doc = Record<string, unknown>;

const noAccounts = {
  getUser: async () => {
    throw Object.assign(new Error("no user"), { code: "auth/user-not-found" });
  },
};

function json(v: unknown): string {
  return JSON.stringify(v);
}

function names(doc: Doc | undefined, uid: string): boolean {
  return doc !== undefined && json(doc).includes(`"${uid}"`);
}

function household(members: string[]): Doc {
  return {
    name: "Hemma",
    members: members.map((userId) => ({ userId, permission: "view" })),
    memberUserIds: members,
    memberPermissions: Object.fromEntries(members.map((m) => [m, "view"])),
    createdBy: members[0],
  };
}

/** A list row as `UnifiedShoppingItem.toFirestore` writes it, plus `updatedAt`. */
function item(over: Doc = {}): Doc {
  return {
    id: "i1",
    name: "Gul lök",
    amount: 2,
    unit: "st",
    category: "veg",
    bought: true,
    addedByUserId: UID,
    addedByDisplayName: "Den som raderas",
    addedAt: "added-stamp",
    purchasedByUserId: OTHER,
    purchasedByDisplayName: "Anna",
    purchasedAt: "purchased-stamp",
    lastModifiedByUserId: UID,
    lastModifiedByDisplayName: "Den som raderas",
    lastModifiedAt: "modified-stamp",
    note: null,
    priority: 3,
    assignedToUserId: null,
    assignedToDisplayName: null,
    origins: { entries: [{ recipeId: "r1", recipeName: "Soppa" }] },
    updatedAt: "updated-stamp",
    ...over,
  };
}

/** A pantry row as `PantryItem.toFirestore` writes it, plus the stamps. */
function pantry(over: Doc = {}): Doc {
  return {
    ingredientId: "mjolk",
    ingredientName: "Mjölk",
    quantity: 1,
    unit: "l",
    location: "fridge",
    addedAt: "added-stamp",
    updatedBy: UID,
    updatedAt: "updated-stamp",
    ...over,
  };
}

const itemPath = (hid: string, id: string) =>
  `households/${hid}/lists/main/household_list_items/${id}`;
const pantryPath = (hid: string, id: string) =>
  `households/${hid}/household_pantry/${id}`;

function scenario_planner(): void {
  check(
    "planner: each uid field naming the user goes with its name field, nothing else",
    json(planHouseholdRowScrub(item(), UID, LIST_ITEM_PERSON_FIELDS)) === json([
      "addedByUserId", "addedByDisplayName",
      "lastModifiedByUserId", "lastModifiedByDisplayName",
    ]),
    json(planHouseholdRowScrub(item(), UID, LIST_ITEM_PERSON_FIELDS)),
  );
  check(
    "planner: a purchase by the user is removed with its name",
    json(planHouseholdRowScrub(
      item({ addedByUserId: OTHER, lastModifiedByUserId: OTHER, purchasedByUserId: UID }),
      UID, LIST_ITEM_PERSON_FIELDS,
    )) === json(["purchasedByUserId", "purchasedByDisplayName"]),
  );
  check(
    "planner: a row naming only other people plans nothing",
    planHouseholdRowScrub(
      item({ addedByUserId: OTHER, lastModifiedByUserId: THIRD }),
      UID, LIST_ITEM_PERSON_FIELDS,
    ) === null,
  );
  check(
    "planner: a pantry row stamped by the user loses `updatedBy` only",
    json(planHouseholdRowScrub(pantry(), UID, PANTRY_PERSON_FIELDS)) ===
      json(["updatedBy"]),
  );
  check(
    "planner: an empty uid plans nothing, even on a row with empty uid fields",
    planHouseholdRowScrub(item({ addedByUserId: "", purchasedByUserId: "" }), "",
      LIST_ITEM_PERSON_FIELDS) === null,
  );
}

function scenario_paths(): void {
  check(
    "path: only rows under households/{hid}/lists/{list}/household_list_items count",
    isHouseholdListItemPath("households/h/lists/main/household_list_items/i") &&
      !isHouseholdListItemPath("elsewhere/h/lists/main/household_list_items/i") &&
      !isHouseholdListItemPath("households/h/household_list_items/i"),
  );
  check(
    "path: only rows under households/{hid}/household_pantry count",
    isHouseholdPantryPath("households/h/household_pantry/p") &&
      !isHouseholdPantryPath("users/h/household_pantry/p") &&
      !isHouseholdPantryPath("households/h/household_pantry/p/x/y"),
  );
}

async function scenario_teardownDeletesListAndPantry(): Promise<void> {
  const db = new FakeFirestore();
  db.set("households/solo", household([UID]));
  db.set("households/solo/weeks/2026-W50", { contributorUserIds: [UID] });
  db.set("households/solo/lists/main", { name: "Lista", updatedAt: "t" });
  db.set(itemPath("solo", "i1"), item());
  // A row whose list head is gone is still under `lists`.
  db.set("households/solo/lists/old/household_list_items/i2", item());
  db.set(pantryPath("solo", "p1"), pantry());

  const ok = await deleteFamilyData(asDb(db), UID, noAccounts);

  check(
    "teardown: the household, its weeks, list, rows and pantry are gone",
    ok === true && !db.has("households/solo") &&
      db.pathsUnder("households/solo").length === 0,
    `ok=${ok}; left: ${db.pathsUnder("households/solo").join(", ")}`,
  );
}

async function scenario_rowLeftAfterTeardownKeepsHousehold(): Promise<void> {
  const db = new FakeFirestore();
  db.set("households/solo", household([UID]));
  db.set(itemPath("solo", "i1"), item());
  db.recursiveDeleteSkips.add(itemPath("solo", "i1"));

  const ok = await deleteFamilyData(asDb(db), UID, noAccounts);

  check("teardown: a list row the delete left behind reports the run incomplete",
    ok === false);
  check(
    "teardown: the household stays while a row is left, so the retry finds it",
    db.has("households/solo"),
  );
}

async function scenario_currentAndFormerHouseholds(): Promise<void> {
  const db = new FakeFirestore();
  db.set("households/shared", household([OTHER, UID]));
  db.set(itemPath("shared", "i1"), item());
  db.set(pantryPath("shared", "p1"), pantry());
  db.set(pantryPath("shared", "p2"), pantry({ updatedBy: OTHER }));
  // A household the user left: nothing points at it but the rows.
  db.set("households/left", household([OTHER]));
  db.set(itemPath("left", "i1"), item({ addedByUserId: OTHER, purchasedByUserId: UID }));
  db.set(pantryPath("left", "p1"), pantry());
  // Same collection names outside `households` are not the household's.
  db.set("elsewhere/x/household_pantry/p", { updatedBy: UID });

  const ok = await eraseUidFromHouseholdRows(asDb(db), UID);

  const shared = db.get(itemPath("shared", "i1")) as Doc;
  check(
    "current household: the row stays, the user's fields go, the purchase by another stays",
    ok === true && !names(shared, UID) && !("addedByDisplayName" in shared) &&
      !("lastModifiedByDisplayName" in shared) &&
      shared.purchasedByUserId === OTHER && shared.purchasedByDisplayName === "Anna" &&
      shared.bought === true && shared.name === "Gul lök" &&
      shared.updatedAt === "updated-stamp",
    json(shared),
  );
  check(
    "current household: a pantry row loses `updatedBy`; another member's row is untouched",
    !("updatedBy" in (db.get(pantryPath("shared", "p1")) as Doc)) &&
      (db.get(pantryPath("shared", "p1")) as Doc).ingredientName === "Mjölk" &&
      (db.get(pantryPath("shared", "p2")) as Doc).updatedBy === OTHER,
  );
  const left = db.get(itemPath("left", "i1")) as Doc;
  check(
    "former household: the purchase name goes, the adder stays",
    !names(left, UID) && !("purchasedByDisplayName" in left) &&
      left.addedByUserId === OTHER && left.addedByDisplayName === "Den som raderas",
    json(left),
  );
  check(
    "former household: the pantry row loses `updatedBy`",
    !names(db.get(pantryPath("left", "p1")), UID),
  );
  check(
    "a same-named collection outside households is untouched",
    names(db.get("elsewhere/x/household_pantry/p"), UID),
  );
  check(
    "membership is not this step's: the household still lists the user",
    ((db.get("households/shared") as Doc).memberUserIds as string[]).includes(UID),
  );
}

async function scenario_everyPageIsWalked(): Promise<void> {
  const db = new FakeFirestore();
  const total = HOUSEHOLD_ROW_PAGE_SIZE + 3;
  for (let i = 0; i < total; i++) {
    db.set(pantryPath("big", `p${String(i).padStart(4, "0")}`), pantry());
  }

  const ok = await eraseUidFromHouseholdRows(asDb(db), UID);

  const still = db.pathsUnder("households/big/household_pantry")
    .filter((p) => names(db.get(p), UID));
  check(
    "paging: no row on either page still names the user, and every row stays",
    ok === true && still.length === 0 &&
      db.pathsUnder("households/big/household_pantry").length === total,
    `ok=${ok}; still naming ${still.length}`,
  );
}

/**
 * [db] with every collection-group page read counted, throwing once more
 * than [budget] have been made, so a walk that never moves on fails instead
 * of looping without end.
 */
function withPageBudget(db: FakeFirestore, budget: number): FakeFirestore {
  const real = db.collectionGroup.bind(db);
  let reads = 0;
  const counted = <T>(get: () => Promise<T>) => async (): Promise<T> => {
    if (++reads > budget) throw new Error("page budget spent");
    return get();
  };
  /* eslint-disable @typescript-eslint/no-explicit-any */
  (db as unknown as { collectionGroup: unknown }).collectionGroup = (name: string) => {
    const group = real(name) as any;
    return {
      where: (...args: unknown[]) => {
        const q = group.where(...args);
        return {
          ...q,
          limit: (max: number) => {
            const page = q.limit(max);
            return {
              get: counted(() => page.get()),
              startAfter: (after: unknown) => {
                const next = page.startAfter(after);
                return { get: counted(() => next.get()) };
              },
            };
          },
        };
      },
    };
  };
  /* eslint-enable @typescript-eslint/no-explicit-any */
  return db;
}

async function scenario_skippedPageIsPassedByCursor(): Promise<void> {
  const db = new FakeFirestore();
  // A full page of same-named rows outside `households`, sorting before the
  // household's row: the walk must move past them, not read them again.
  for (let i = 0; i < HOUSEHOLD_ROW_PAGE_SIZE; i++) {
    db.set(`elsewhere/e${String(i).padStart(4, "0")}/household_pantry/p`, { updatedBy: UID });
  }
  db.set(pantryPath("h", "p1"), pantry());

  const ok = await eraseUidFromHouseholdRows(asDb(withPageBudget(db, 20)), UID);

  check(
    "cursor: a full page of skipped rows is passed, the household row after it is erased, and the call returns",
    ok === true && !names(db.get(pantryPath("h", "p1")), UID),
    `ok=${ok}; row=${json(db.get(pantryPath("h", "p1")))}`,
  );
  check(
    "cursor: the skipped rows are untouched",
    names(db.get("elsewhere/e0000/household_pantry/p"), UID),
  );
}

async function scenario_failedRowReportsIncomplete(): Promise<void> {
  const db = new FakeFirestore();
  db.set(pantryPath("h", "p1"), pantry());
  db.set(pantryPath("h", "p2"), pantry());
  db.readFailures.add(pantryPath("h", "p2"));
  db.set(pantryPath("h", "p3"), pantry());
  db.set(itemPath("h", "i1"), item());

  const ok = await eraseUidFromHouseholdRows(asDb(db), UID);

  check("failed row: the run is reported incomplete", ok === false);
  check(
    "failed row: the row before it and the list leg were still erased",
    !names(db.get(pantryPath("h", "p1")), UID) &&
      !names(db.get(itemPath("h", "i1")), UID),
  );
  check(
    "failed row: the row after it on the same leg is still erased",
    !names(db.get(pantryPath("h", "p3")), UID),
    json(db.get(pantryPath("h", "p3"))),
  );
  check(
    "failed row: the row whose read failed still names the user",
    names(db.get(pantryPath("h", "p2")), UID),
  );
}

async function scenario_emptyUidErasesNothing(): Promise<void> {
  const db = new FakeFirestore();
  db.set(pantryPath("h", "p1"), pantry({ updatedBy: "" }));
  db.set(itemPath("h", "i1"), item({ addedByUserId: "", purchasedByUserId: "" }));
  const before = json([db.get(pantryPath("h", "p1")), db.get(itemPath("h", "i1"))]);

  const ok = await eraseUidFromHouseholdRows(asDb(db), "");

  check(
    "empty uid: reported as a failure and nothing is written",
    ok === false &&
      json([db.get(pantryPath("h", "p1")), db.get(itemPath("h", "i1"))]) === before,
  );
}

async function scenario_probe(): Promise<void> {
  const db = new FakeFirestore();
  check("probe: a clean store counts zero",
    (await probeHouseholdRows(asDb(db), UID)) === 0);
  db.set(itemPath("h", "i1"), item({ addedByUserId: OTHER, lastModifiedByUserId: OTHER, purchasedByUserId: UID }));
  check("probe: a list row still naming the user as purchaser counts",
    (await probeHouseholdRows(asDb(db), UID)) === 1);
  db.set(pantryPath("h", "p1"), pantry());
  check("probe: a pantry row still naming the user counts too",
    (await probeHouseholdRows(asDb(db), UID)) === 2);

  const failing = new FakeFirestore();
  failing.countFailures.add(Collections.householdPantry);
  check(
    "probe: a failed count on a clean store counts as residue",
    (await probeHouseholdRows(asDb(failing), UID)) === 1,
  );
}

async function scenario_residualProbeSeesRows(): Promise<void> {
  const emptyResult = () => ({
    deletedCollections: [],
    failedCollections: [] as string[],
    errors: [],
    retained: [],
  });
  // The two stores differ only in whose uid the pantry row's stamp holds.
  const seed = (by: string): FakeFirestore => {
    const db = new FakeFirestore();
    db.set("households/x", household([OTHER]));
    db.set(pantryPath("x", "p1"), pantry({ updatedBy: by }));
    return db;
  };

  const clean = emptyResult();
  await probeResidualData(asDb(seed(OTHER)), UID, clean);
  check(
    "residual probe: a row not naming the user leaves the run clean",
    !clean.failedCollections.includes("residual_data_detected"),
    json(clean.failedCollections),
  );
  const dirty = emptyResult();
  await probeResidualData(asDb(seed(UID)), UID, dirty);
  check(
    "residual probe: a pantry row still naming the user is residual data",
    dirty.failedCollections.includes("residual_data_detected"),
    json(dirty.failedCollections),
  );
}

async function main(): Promise<void> {
  scenario_planner();
  scenario_paths();
  await scenario_teardownDeletesListAndPantry();
  await scenario_rowLeftAfterTeardownKeepsHousehold();
  await scenario_currentAndFormerHouseholds();
  await scenario_everyPageIsWalked();
  await scenario_skippedPageIsPassedByCursor();
  await scenario_failedRowReportsIncomplete();
  await scenario_emptyUidErasesNothing();
  await scenario_probe();
  await scenario_residualProbeSeesRows();
  finishSuite("Hushållet del 4: household list and pantry in the deletion cascade");
}

main().catch((err) => {
  console.error("Test runner crashed:", err);
  process.exit(1);
});
