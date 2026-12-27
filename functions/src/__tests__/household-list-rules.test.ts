/**
 * Firestore rules tests for hushållet del 4 (4a):
 *  - `households/{hid}/lists/main`: the list head, `{name?, updatedAt}` only;
 *    any member writes; only the id `main`; no client delete.
 *  - `households/{hid}/lists/main/household_list_items/{itemId}`: any member,
 *    a teen included, writes and deletes; `addedByUserId` is the creator and
 *    never changes; `purchasedByUserId` and `lastModifiedByUserId` are null,
 *    unchanged or the writer; the claim uid stays null.
 *  - `households/{hid}/household_pantry/{itemId}`: any member writes and
 *    deletes; every write stamps `updatedBy` (the writer) and `updatedAt`.
 *  - `households/{hid}`: `pantryMergedBy` is server-only.
 *
 * The row bodies mirror `UnifiedShoppingItem.toFirestore` and
 * `PantryItem.toFirestore` by hand.
 *
 * Prerequisite: Firestore emulator on 127.0.0.1:8080.
 * Run with: npm run test:rules:household-list  (from functions/)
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

const PROJECT_ID = "butlery-rules-household-list";
const RULES_PATH = path.resolve(__dirname, "../../../firestore.rules");

const RUN = Date.now().toString(36);
const HID = `hl-household-${RUN}`;
const OWNER = "hl-owner";
const ADULT = "hl-adult";
const TEEN = "hl-teen";
// A member whose token has no `ageCompliant` claim.
const UNDERAGE = "hl-underage";
const GUEST = "hl-guest";
const FORMER = "hl-former";
const OUTSIDER = "hl-outsider";

const MEMBERS = [OWNER, ADULT, TEEN, UNDERAGE, GUEST, FORMER];

const AGE_OK = { ageCompliant: true };
const NO_CLAIMS = {};
const GUEST_CLAIMS = {
  ageCompliant: true,
  firebase: { sign_in_provider: "anonymous", identities: {} },
};

const YEAR = new Date().getUTCFullYear();
const LIST = `households/${HID}/lists/main`;
const STORED_ITEM = "item-stored";
const STORED_PANTRY = "pantry-stored";

let env: RulesTestEnvironment;

type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
function test(name: string, fn: TestFn): void {
  tests.push({ name, fn });
}

const serverTime = () => firebase.firestore.FieldValue.serverTimestamp();
const del = () => firebase.firestore.FieldValue.delete();
const ts = (iso: string) => firebase.firestore.Timestamp.fromDate(new Date(iso));

function householdBody(members: string[]): Record<string, unknown> {
  return {
    name: "Vårt hushåll",
    members: members.map((userId) => ({
      userId,
      permission: userId === OWNER ? "admin" : "view",
      addedAt: new Date(),
    })),
    memberUserIds: members,
    memberPermissions: Object.fromEntries(
      members.map((u) => [u, u === OWNER ? "admin" : "view"]),
    ),
    createdBy: OWNER,
    createdAt: new Date(),
    updatedAt: new Date(),
    schemaVersion: 1,
  };
}

/** Every key `UnifiedShoppingItem.toFirestore` writes, plus `updatedAt`. */
function itemBody(
  id: string,
  writer: string,
  extra: Record<string, unknown> = {},
): Record<string, unknown> {
  return {
    id,
    name: "Gul lök",
    amount: 2,
    unit: "st",
    category: "veg",
    bought: false,
    addedByUserId: writer,
    addedByDisplayName: "Anna",
    addedAt: ts("2026-12-14T10:00:00Z"),
    purchasedByUserId: null,
    purchasedByDisplayName: null,
    purchasedAt: null,
    lastModifiedByUserId: null,
    lastModifiedByDisplayName: null,
    lastModifiedAt: null,
    note: null,
    estimatedPrice: null,
    priority: 3,
    assignedToUserId: null,
    assignedToDisplayName: null,
    assignedAt: null,
    previous: null,
    ingredientId: "lok_gul",
    generatedFrom: "menu",
    generatedAs: "gul lök|2|veg|",
    origins: {
      entries: [{ recipeId: "r1", recipeName: "Linssoppa", day: "mon", meal: "middag", amount: 2, unit: "st" }],
      more: 0,
      dishes: 1,
      extraAmounts: [],
      part: 2,
    },
    pantryMark: null,
    updatedAt: serverTime(),
    ...extra,
  };
}

/** Every key `PantryItem.toFirestore` writes, plus the stamps. */
function pantryBody(
  writer: string,
  extra: Record<string, unknown> = {},
): Record<string, unknown> {
  return {
    ingredientId: "mjolk",
    ingredientName: "Mjölk",
    quantity: 1.5,
    unit: "l",
    location: "fridge",
    expiryDate: ts("2026-12-20T00:00:00Z"),
    addedAt: ts("2026-12-14T10:00:00Z"),
    note: "Laktosfri",
    isStaple: true,
    updatedBy: writer,
    updatedAt: serverTime(),
    ...extra,
  };
}

async function seed(opts: { members?: string[] } = {}): Promise<void> {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await db.doc(`households/${HID}`).set(householdBody(opts.members ?? MEMBERS));
    // A teen by both fields, so a write rule that consulted
    // `isAccountAdult()` would refuse them.
    await db.doc(`users/${TEEN}`).set({ birthYear: YEAR - 15, isMinor: true });
    await db.doc(`users/${ADULT}`).set({ birthYear: YEAR - 30, isMinor: false });
    await db.doc(LIST).set({ name: "Hushållets lista", updatedAt: new Date() });
    await db.doc(`${LIST}/household_list_items/${STORED_ITEM}`).set(
      itemBody(STORED_ITEM, OWNER, {
        bought: true,
        purchasedByUserId: OWNER,
        purchasedByDisplayName: "Ägaren",
        purchasedAt: new Date(),
        lastModifiedByUserId: OWNER,
        lastModifiedByDisplayName: "Ägaren",
        lastModifiedAt: new Date(),
        updatedAt: new Date(),
      }),
    );
    await db.doc(`households/${HID}/household_pantry/${STORED_PANTRY}`).set(
      pantryBody(OWNER, { updatedAt: new Date() }),
    );
  });
}

function dbAs(uid: string, claims: Record<string, unknown> = AGE_OK) {
  return env.authenticatedContext(uid, claims).firestore();
}
function headAs(uid: string, listId = "main", claims: Record<string, unknown> = AGE_OK) {
  return dbAs(uid, claims).doc(`households/${HID}/lists/${listId}`);
}
function itemAs(
  uid: string,
  itemId: string,
  claims: Record<string, unknown> = AGE_OK,
  listId = "main",
) {
  return dbAs(uid, claims)
    .doc(`households/${HID}/lists/${listId}/household_list_items/${itemId}`);
}
function pantryAs(uid: string, itemId: string, claims: Record<string, unknown> = AGE_OK) {
  return dbAs(uid, claims).doc(`households/${HID}/household_pantry/${itemId}`);
}

// --- read --------------------------------------------------------------------

test("read: a teen member reads the head, a row and the pantry", async () => {
  await seed();
  await assertSucceeds(headAs(TEEN).get());
  await assertSucceeds(itemAs(TEEN, STORED_ITEM).get());
  await assertSucceeds(pantryAs(TEEN, STORED_PANTRY).get());
});

test("read: a non-member is denied all three (control: a member reads)", async () => {
  await seed();
  await assertSucceeds(headAs(ADULT).get());
  await assertFails(headAs(OUTSIDER).get());
  await assertFails(itemAs(OUTSIDER, STORED_ITEM).get());
  await assertFails(pantryAs(OUTSIDER, STORED_PANTRY).get());
});

// --- list head ---------------------------------------------------------------

test("head: a member creates `main`, a teen updates it", async () => {
  await seed();
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(LIST).delete();
  });
  await assertSucceeds(headAs(ADULT).set({ updatedAt: serverTime() }));
  await assertSucceeds(headAs(TEEN).set({ name: "Veckans", updatedAt: serverTime() }));
});

test("head: a list other than `main` is denied (control: `main`)", async () => {
  await seed();
  const body = { name: "Hushållets lista", updatedAt: serverTime() };
  await assertFails(headAs(ADULT, "w51").set(body));
  await assertFails(headAs(ADULT, "w51").get());
  await assertSucceeds(headAs(ADULT).set(body));
});

test("head: a week, `menuItemIds` or a client time is denied (control: bare head)", async () => {
  await seed();
  await assertFails(headAs(ADULT).set({ updatedAt: serverTime(), generatedForWeek: "2026-W51" }));
  await assertFails(headAs(ADULT).set({ updatedAt: serverTime(), menuItemIds: ["a"] }));
  await assertFails(headAs(ADULT).set({ updatedAt: new Date() }));
  await assertSucceeds(headAs(ADULT).set({ updatedAt: serverTime() }));
});

test("head: no client deletes `main`, the household admin included", async () => {
  await seed();
  await assertFails(headAs(OWNER).delete());
  await assertFails(headAs(ADULT).delete());
  await assertFails(headAs(TEEN).delete());
});

test("head: a guest or under-age member cannot write it (control: same uid, eligible token)", async () => {
  await seed();
  const body = { updatedAt: serverTime() };
  await assertFails(headAs(GUEST, "main", GUEST_CLAIMS).set(body));
  await assertFails(headAs(UNDERAGE, "main", NO_CLAIMS).set(body));
  await assertSucceeds(headAs(GUEST).set(body));
  await assertSucceeds(headAs(UNDERAGE).set(body));
});

test("head: a non-member's write is denied", async () => {
  await seed();
  await assertFails(headAs(OUTSIDER).set({ updatedAt: serverTime() }));
});

test("head: a former member's write is denied", async () => {
  await seed({ members: MEMBERS.filter((u) => u !== FORMER) });
  await assertFails(headAs(FORMER).set({ updatedAt: serverTime() }));
});

test("head: a name over 100 characters is denied", async () => {
  await seed();
  await assertFails(headAs(ADULT).set({ name: "a".repeat(101), updatedAt: serverTime() }));
});

test("head: an empty name is denied", async () => {
  await seed();
  await assertFails(headAs(ADULT).set({ name: "", updatedAt: serverTime() }));
});

test("head: a name that is not a string is denied", async () => {
  await seed();
  await assertFails(headAs(ADULT).set({ name: ["a"], updatedAt: serverTime() }));
});

test("head: a 100-character name is allowed", async () => {
  await seed();
  await assertSucceeds(headAs(ADULT).set({ name: "a".repeat(100), updatedAt: serverTime() }));
});

// --- list rows: who may write ---------------------------------------------------

test("rows: an adult member adds a row", async () => {
  await seed();
  await assertSucceeds(itemAs(ADULT, "new-1").set(itemBody("new-1", ADULT)));
});

test("rows: a teen member adds, ticks and deletes a row", async () => {
  await seed();
  await assertSucceeds(itemAs(TEEN, "new-t").set(itemBody("new-t", TEEN)));
  // The fields `togglePurchased` changes.
  await assertSucceeds(itemAs(TEEN, "new-t").update({
    bought: true,
    purchasedByUserId: TEEN,
    purchasedByDisplayName: "Tonåringen",
    purchasedAt: new Date(),
    lastModifiedByUserId: TEEN,
    lastModifiedByDisplayName: "Tonåringen",
    lastModifiedAt: new Date(),
    updatedAt: serverTime(),
  }));
  await assertSucceeds(itemAs(TEEN, STORED_ITEM).delete());
});

test("rows: a guest member is denied (control: same uid, non-guest token)", async () => {
  await seed();
  await assertFails(itemAs(GUEST, "new-g", GUEST_CLAIMS).set(itemBody("new-g", GUEST)));
  await assertFails(itemAs(GUEST, STORED_ITEM, GUEST_CLAIMS).delete());
  await assertSucceeds(itemAs(GUEST, "new-g").set(itemBody("new-g", GUEST)));
});

test("rows: a member without the age claim is denied (control: same uid with it)", async () => {
  await seed();
  await assertFails(itemAs(UNDERAGE, "new-u", NO_CLAIMS).set(itemBody("new-u", UNDERAGE)));
  await assertFails(itemAs(UNDERAGE, STORED_ITEM, NO_CLAIMS).delete());
  await assertSucceeds(itemAs(UNDERAGE, "new-u").set(itemBody("new-u", UNDERAGE)));
});

test("rows: a non-member is denied writing and deleting", async () => {
  await seed();
  await assertFails(itemAs(OUTSIDER, "new-o").set(itemBody("new-o", OUTSIDER)));
  await assertFails(itemAs(OUTSIDER, STORED_ITEM).update({ note: "x", updatedAt: serverTime() }));
  await assertFails(itemAs(OUTSIDER, STORED_ITEM).delete());
});

test("rows: a former member is denied once removed (control: allowed while a member)", async () => {
  await seed();
  await assertSucceeds(itemAs(FORMER, "new-f").set(itemBody("new-f", FORMER)));
  await seed({ members: MEMBERS.filter((u) => u !== FORMER) });
  await assertFails(itemAs(FORMER, "new-f2").set(itemBody("new-f2", FORMER)));
  await assertFails(itemAs(FORMER, STORED_ITEM).delete());
  await assertFails(itemAs(FORMER, STORED_ITEM).get());
});

test("rows: a row under a list other than `main` is denied (control: under `main`)", async () => {
  await seed();
  await assertFails(itemAs(ADULT, "new-w", AGE_OK, "w51").set(itemBody("new-w", ADULT)));
  await assertSucceeds(itemAs(ADULT, "new-w").set(itemBody("new-w", ADULT)));
});

// --- list rows: attribution ---------------------------------------------------

test("rows: a create naming someone else, or no one, in `addedByUserId` is denied (control: own uid)", async () => {
  await seed();
  await assertFails(itemAs(ADULT, "new-a").set(itemBody("new-a", ADULT, { addedByUserId: OWNER })));
  await assertFails(itemAs(ADULT, "new-a").set(itemBody("new-a", ADULT, { addedByUserId: null })));
  const withoutAddedBy = itemBody("new-a", ADULT);
  delete withoutAddedBy.addedByUserId;
  await assertFails(itemAs(ADULT, "new-a").set(withoutAddedBy));
  await assertSucceeds(itemAs(ADULT, "new-a").set(itemBody("new-a", ADULT)));
});

test("rows: an update that changes or removes `addedByUserId` is denied (control: other field)", async () => {
  await seed();
  await assertFails(itemAs(ADULT, STORED_ITEM).update({ addedByUserId: ADULT }));
  await assertFails(itemAs(ADULT, STORED_ITEM).update({ addedByUserId: null }));
  await assertFails(itemAs(ADULT, STORED_ITEM).update({ addedByUserId: del() }));
  await assertSucceeds(itemAs(ADULT, STORED_ITEM).update({ note: "Två stora", updatedAt: serverTime() }));
});

test("rows: a row whose uids erasure removed can still be edited and ticked", async () => {
  await seed();
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(`${LIST}/household_list_items/${STORED_ITEM}`).update({
      addedByUserId: del(),
      addedByDisplayName: del(),
      purchasedByUserId: del(),
      purchasedByDisplayName: del(),
      lastModifiedByUserId: del(),
      lastModifiedByDisplayName: del(),
    });
  });
  await assertSucceeds(itemAs(ADULT, STORED_ITEM).update({ note: "kvar", updatedAt: serverTime() }));
  await assertSucceeds(itemAs(ADULT, STORED_ITEM).update({
    purchasedByUserId: ADULT, lastModifiedByUserId: ADULT, updatedAt: serverTime(),
  }));
  await assertFails(itemAs(ADULT, STORED_ITEM).update({ addedByUserId: ADULT }));
});

test("rows: setting another person's `lastModifiedByUserId` is denied (control: own, unchanged, null)", async () => {
  await seed();
  // The stored row was last changed by OWNER.
  await assertFails(itemAs(ADULT, STORED_ITEM).update({ lastModifiedByUserId: TEEN }));
  await assertFails(itemAs(ADULT, "new-m").set(itemBody("new-m", ADULT, { lastModifiedByUserId: OWNER })));
  await assertSucceeds(itemAs(ADULT, STORED_ITEM).update({ note: "kvar", updatedAt: serverTime() }));
  await assertSucceeds(itemAs(ADULT, STORED_ITEM).update({ lastModifiedByUserId: ADULT }));
  await assertSucceeds(itemAs(ADULT, STORED_ITEM).update({ lastModifiedByUserId: null }));
  await assertSucceeds(itemAs(ADULT, "new-m").set(itemBody("new-m", ADULT, { lastModifiedByUserId: ADULT })));
});

test("rows: setting another person's `purchasedByUserId` is denied (control: own, untick, unchanged)", async () => {
  await seed();
  // The stored row is ticked by OWNER.
  await assertFails(itemAs(ADULT, STORED_ITEM).update({ purchasedByUserId: TEEN }));
  await assertFails(itemAs(ADULT, "new-p").set(itemBody("new-p", ADULT, {
    bought: true, purchasedByUserId: OWNER,
  })));
  await assertSucceeds(itemAs(ADULT, STORED_ITEM).update({ note: "kvar", updatedAt: serverTime() }));
  await assertSucceeds(itemAs(ADULT, STORED_ITEM).update({
    bought: false, purchasedByUserId: null, purchasedByDisplayName: null, purchasedAt: null,
  }));
  await assertSucceeds(itemAs(ADULT, STORED_ITEM).update({ bought: true, purchasedByUserId: ADULT }));
});

// Ångra after a delete writes the row again as a new document. The app names
// the restorer as creator and drops the buyer and last editor when they are
// someone else; `previous` is not sent.
test("rows: another member's Ångra restores a deleted ticked row without its buyer (control: with the buyer's uid)", async () => {
  await seed();
  const row = itemAs(ADULT, STORED_ITEM);
  await assertSucceeds(row.delete());
  const { previous: _previous, ...restored } = itemBody(STORED_ITEM, ADULT, {
    bought: true,
    purchasedAt: ts("2026-12-15T09:00:00Z"),
  });
  await assertFails(row.set({
    ...restored,
    purchasedByUserId: OWNER,
    purchasedByDisplayName: "Ägaren",
  }));
  await assertSucceeds(row.set(restored));
});

test("rows: a whole-row set that leaves out a stored purchase is an untick, a forged one is denied", async () => {
  await seed();
  await assertFails(itemAs(ADULT, STORED_ITEM).set(itemBody(STORED_ITEM, OWNER, {
    bought: true, purchasedByUserId: TEEN,
  })));
  const unticked = itemBody(STORED_ITEM, OWNER);
  delete unticked.purchasedByUserId;
  await assertSucceeds(itemAs(ADULT, STORED_ITEM).set(unticked));
});

test("rows: a claim is denied, even the writer's own (control: null)", async () => {
  await seed();
  await assertFails(itemAs(ADULT, "new-c").set(itemBody("new-c", ADULT, { assignedToUserId: ADULT })));
  await assertFails(itemAs(ADULT, STORED_ITEM).update({ assignedToDisplayName: "Anna" }));
  await assertSucceeds(itemAs(ADULT, "new-c").set(itemBody("new-c", ADULT)));
});

test("rows: display names over 100 characters are denied (control: 100)", async () => {
  await seed();
  await assertFails(itemAs(ADULT, STORED_ITEM).update({ lastModifiedByDisplayName: "a".repeat(101) }));
  await assertFails(itemAs(ADULT, "new-d").set(itemBody("new-d", ADULT, { addedByDisplayName: "a".repeat(101) })));
  await assertSucceeds(itemAs(ADULT, STORED_ITEM).update({ lastModifiedByDisplayName: "a".repeat(100) }));
  await assertSucceeds(itemAs(ADULT, "new-d").set(itemBody("new-d", ADULT, { addedByDisplayName: "a".repeat(100) })));
});

// --- list rows: shape ---------------------------------------------------------

test("rows: an extra key is denied (control: the toFirestore keys)", async () => {
  await seed();
  await assertFails(itemAs(ADULT, "new-k").set(itemBody("new-k", ADULT, { week: "2026-W51" })));
  await assertFails(itemAs(ADULT, STORED_ITEM).update({ menuItemIds: ["a"] }));
  await assertSucceeds(itemAs(ADULT, "new-k").set(itemBody("new-k", ADULT)));
});

test("rows: a name over 200 characters is denied (control: 200)", async () => {
  await seed();
  await assertFails(itemAs(ADULT, "new-n").set(itemBody("new-n", ADULT, { name: "a".repeat(201) })));
  await assertFails(itemAs(ADULT, "new-n").set(itemBody("new-n", ADULT, { name: "" })));
  await assertSucceeds(itemAs(ADULT, "new-n").set(itemBody("new-n", ADULT, { name: "a".repeat(200) })));
});

test("rows: unit, category and note bounds", async () => {
  await seed();
  await assertFails(itemAs(ADULT, "new-s").set(itemBody("new-s", ADULT, { unit: "u".repeat(41) })));
  await assertFails(itemAs(ADULT, "new-s").set(itemBody("new-s", ADULT, { category: "c".repeat(41) })));
  await assertFails(itemAs(ADULT, "new-s").set(itemBody("new-s", ADULT, { note: "n".repeat(1001) })));
  await assertSucceeds(itemAs(ADULT, "new-s").set(itemBody("new-s", ADULT, {
    unit: "u".repeat(40), category: "c".repeat(40), note: "n".repeat(1000),
  })));
});

test("rows: `amount` is a number or null (control: null)", async () => {
  await seed();
  await assertFails(itemAs(ADULT, "new-q").set(itemBody("new-q", ADULT, { amount: "2" })));
  await assertSucceeds(itemAs(ADULT, "new-q").set(itemBody("new-q", ADULT, { amount: null })));
});

test("rows: a stored `id` other than the document id is denied", async () => {
  await seed();
  await assertFails(itemAs(ADULT, "new-i").set(itemBody("other-id", ADULT)));
  await assertSucceeds(itemAs(ADULT, "new-i").set(itemBody("new-i", ADULT)));
});

test("rows: a client `updatedAt` is denied (control: server time, or left out)", async () => {
  await seed();
  await assertFails(itemAs(ADULT, "new-t").set(itemBody("new-t", ADULT, { updatedAt: new Date() })));
  await assertFails(itemAs(ADULT, STORED_ITEM).update({ note: "x", updatedAt: new Date() }));
  await assertSucceeds(itemAs(ADULT, STORED_ITEM).update({ note: "x" }));
  await assertSucceeds(itemAs(ADULT, "new-t").set(itemBody("new-t", ADULT)));
});

// Each case below differs from `itemBody("new-v", ADULT)`, which an adult
// member may create, in one field only.
function newRowAsAdult(extra: Record<string, unknown>) {
  return itemAs(ADULT, "new-v").set(itemBody("new-v", ADULT, extra));
}

test("rows: a `bought` that is not a bool is denied", async () => {
  await seed();
  await assertFails(newRowAsAdult({ bought: "yes" }));
});

test("rows: a `pantryMark` outside its values is denied", async () => {
  await seed();
  await assertFails(newRowAsAdult({ pantryMark: "gone" }));
});

test("rows: each `pantryMark` value is allowed", async () => {
  await seed();
  await assertSucceeds(newRowAsAdult({ pantryMark: "maybeAtHome" }));
  await assertSucceeds(newRowAsAdult({ pantryMark: "checkDate" }));
});

test("rows: a `priority` that is not an int is denied", async () => {
  await seed();
  await assertFails(newRowAsAdult({ priority: 2.5 }));
});

test("rows: an `estimatedPrice` that is not a number is denied", async () => {
  await seed();
  await assertFails(newRowAsAdult({ estimatedPrice: "12" }));
});

test("rows: an `ingredientId` over 128 characters is denied", async () => {
  await seed();
  await assertFails(newRowAsAdult({ ingredientId: "i".repeat(129) }));
});

test("rows: a `generatedFrom` over 40 characters is denied", async () => {
  await seed();
  await assertFails(newRowAsAdult({ generatedFrom: "g".repeat(41) }));
});

test("rows: a `generatedAs` over 2000 characters is denied", async () => {
  await seed();
  await assertFails(newRowAsAdult({ generatedAs: "g".repeat(2001) }));
});

test("rows: a `previous` that is not a map is denied", async () => {
  await seed();
  await assertFails(newRowAsAdult({ previous: ["x"] }));
});

test("rows: an `origins` that is not a map is denied", async () => {
  await seed();
  await assertFails(newRowAsAdult({ origins: ["x"] }));
});

test("rows: a `purchasedByDisplayName` over 100 characters is denied", async () => {
  await seed();
  await assertFails(newRowAsAdult({ purchasedByDisplayName: "a".repeat(101) }));
});

test("rows: a `name` that is not a string is denied", async () => {
  await seed();
  await assertFails(newRowAsAdult({ name: ["a"] }));
});

test("rows: the length-bounded fields at their bounds are allowed", async () => {
  await seed();
  await assertSucceeds(newRowAsAdult({
    ingredientId: "i".repeat(128),
    generatedFrom: "g".repeat(40),
    generatedAs: "g".repeat(2000),
    purchasedByDisplayName: "a".repeat(100),
  }));
});

test("rows: a create without `updatedAt` is allowed", async () => {
  await seed();
  const withoutUpdatedAt = itemBody("new-v", ADULT);
  delete withoutUpdatedAt.updatedAt;
  await assertSucceeds(itemAs(ADULT, "new-v").set(withoutUpdatedAt));
});

// A merge-set carrying only the generated fields creates the row when it is
// gone, and a create must name its writer in `addedByUserId`.
function generatedOnly(extra: Record<string, unknown> = {}): Record<string, unknown> {
  return {
    id: "new-gen",
    name: "Gul lök",
    amount: 2,
    unit: "st",
    category: "veg",
    ingredientId: "lok_gul",
    generatedFrom: "menu",
    generatedAs: "gul lök|2|veg|",
    origins: { entries: [], more: 0, dishes: 1, extraAmounts: [] },
    updatedAt: serverTime(),
    ...extra,
  };
}

test("rows: a merge-set of only generated fields that creates the row is denied", async () => {
  await seed();
  await assertFails(itemAs(ADULT, "new-gen").set(generatedOnly(), { merge: true }));
});

test("rows: the same merge-set with the writer's `addedByUserId` is allowed", async () => {
  await seed();
  await assertSucceeds(itemAs(ADULT, "new-gen").set(
    generatedOnly({ addedByUserId: ADULT }), { merge: true },
  ));
});

// --- app writes: the maps the app sends ------------------------------------------

// The fixture is written by test/unit/repositories/household_list_row_payload_test.dart
// from the repository's real write path, so these send the app's exact maps
// rather than `itemBody`'s hand copy.
type AppWrite = { payload: Record<string, unknown>; merge: boolean };
type AppCase =
  | "addByAdultA"
  | "editByAdultBOfAdultAsRow"
  | "tickByAdultBOfAdultAsRow"
  | "untickByAdultAOfRowAdultBTicked"
  | "syncCreatesWeekRow"
  | "syncUpdatesWeekRow";

// `uids` maps the fixture's "adult-a"/"adult-b" to seeded members.
function appWrite(
  name: AppCase,
  uids: Record<string, string> = { "adult-a": ADULT, "adult-b": OWNER },
): AppWrite {
  const raw = fs.readFileSync(
    path.resolve(__dirname, "fixtures/household-list-writes.json"),
    "utf8",
  );
  const all = JSON.parse(raw, (_key, value) => {
    if (value && typeof value === "object") {
      if (typeof value.__timestamp === "string") return ts(value.__timestamp);
      if (value.__serverTimestamp === true) return serverTime();
    }
    if (typeof value === "string" && value in uids) return uids[value];
    return value;
  }) as Record<string, AppWrite>;
  const c = all[name];
  if (!c) throw new Error(`fixture case missing: ${name}`);
  return c;
}

function appRowId(name: AppCase): string {
  return appWrite(name).payload.id as string;
}

function sendAs(uid: string, w: AppWrite, extra: Record<string, unknown> = {}) {
  const ref = itemAs(uid, w.payload.id as string);
  const body = { ...w.payload, ...extra };
  return w.merge ? ref.set(body, { merge: true }) : ref.set(body);
}

// Stores a case's payload as the row the next case is written onto.
async function storeAppRow(name: AppCase): Promise<void> {
  const w = appWrite(name);
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore()
      .doc(`${LIST}/household_list_items/${w.payload.id as string}`)
      .set(w.payload);
  });
}

test("app writes: the fixture's row ids are the ids written to", async () => {
  if (appRowId("addByAdultA") !== "row-1" || appRowId("syncCreatesWeekRow") !== "hh-fixture") {
    throw new Error("fixture row ids changed; the cases below assume one id per sequence");
  }
});

test("app writes: an adult adds a row (addByAdultA)", async () => {
  await seed();
  await assertSucceeds(sendAs(ADULT, appWrite("addByAdultA")));
});

test("app writes: another adult edits that row (editByAdultBOfAdultAsRow)", async () => {
  await seed();
  await storeAppRow("addByAdultA");
  await assertSucceeds(sendAs(OWNER, appWrite("editByAdultBOfAdultAsRow")));
});

test("app writes: another adult ticks that row (tickByAdultBOfAdultAsRow)", async () => {
  await seed();
  await storeAppRow("editByAdultBOfAdultAsRow");
  await assertSucceeds(sendAs(OWNER, appWrite("tickByAdultBOfAdultAsRow")));
});

test("app writes: the creator unticks a row the other adult ticked (untickByAdultAOfRowAdultBTicked)", async () => {
  await seed();
  await storeAppRow("tickByAdultBOfAdultAsRow");
  await assertSucceeds(sendAs(ADULT, appWrite("untickByAdultAOfRowAdultBTicked")));
});

test("app writes: the sync creates a week row, another adult's sync merges onto it", async () => {
  await seed();
  await assertSucceeds(sendAs(ADULT, appWrite("syncCreatesWeekRow")));
  await assertSucceeds(sendAs(OWNER, appWrite("syncUpdatesWeekRow")));
});

test("app writes: a non-member's add is denied (control: an adult member's add)", async () => {
  await seed();
  await assertFails(sendAs(OUTSIDER, appWrite("addByAdultA", { "adult-a": OUTSIDER })));
});

test("app writes: an edit that names the writer as `addedByUserId` is denied", async () => {
  await seed();
  await storeAppRow("addByAdultA");
  await assertFails(sendAs(OWNER, appWrite("editByAdultBOfAdultAsRow"), { addedByUserId: OWNER }));
});

test("app writes: a tick naming a member other than the writer as buyer is denied", async () => {
  await seed();
  await storeAppRow("editByAdultBOfAdultAsRow");
  await assertFails(sendAs(OWNER, appWrite("tickByAdultBOfAdultAsRow"), { purchasedByUserId: TEEN }));
});

test("app writes: an add that claims the row for someone is denied", async () => {
  await seed();
  await assertFails(sendAs(ADULT, appWrite("addByAdultA"), { assignedToUserId: ADULT }));
});

test("app writes: a second phone's sync create onto a row another adult created is denied", async () => {
  await seed();
  await assertSucceeds(sendAs(ADULT, appWrite("syncCreatesWeekRow")));
  // The same generated row, built on OWNER's phone before it saw ADULT's: a
  // whole-row set naming OWNER as creator lands on update and is refused.
  await assertFails(sendAs(OWNER, appWrite("syncCreatesWeekRow", { "adult-a": OWNER })));
});

// --- pantry -----------------------------------------------------------------

test("pantry: an adult and a teen member add rows", async () => {
  await seed();
  await assertSucceeds(pantryAs(ADULT, "p-a").set(pantryBody(ADULT)));
  await assertSucceeds(pantryAs(TEEN, "p-t").set(pantryBody(TEEN)));
});

test("pantry: guest, under-age, non-member and former member are denied", async () => {
  await seed();
  await assertFails(pantryAs(GUEST, "p-g", GUEST_CLAIMS).set(pantryBody(GUEST)));
  await assertFails(pantryAs(UNDERAGE, "p-u", NO_CLAIMS).set(pantryBody(UNDERAGE)));
  await assertFails(pantryAs(OUTSIDER, "p-o").set(pantryBody(OUTSIDER)));
  await assertFails(pantryAs(GUEST, STORED_PANTRY, GUEST_CLAIMS).delete());
  await assertFails(pantryAs(UNDERAGE, STORED_PANTRY, NO_CLAIMS).delete());
  await assertFails(pantryAs(OUTSIDER, STORED_PANTRY).delete());
  await assertSucceeds(pantryAs(FORMER, "p-f").set(pantryBody(FORMER)));
  await seed({ members: MEMBERS.filter((u) => u !== FORMER) });
  await assertFails(pantryAs(FORMER, "p-f2").set(pantryBody(FORMER)));
  await assertFails(pantryAs(FORMER, STORED_PANTRY).update({
    quantity: 2, updatedBy: FORMER, updatedAt: serverTime(),
  }));
  await assertFails(pantryAs(FORMER, STORED_PANTRY).delete());
});

// BUT-2491: a check-off, "Har hemma", "Slut" and their Ångra, as
// `PantryPurchase` and `FirebasePantryRepository` build them.
for (const [who, uid] of [["an adult", ADULT], ["a teen", TEEN]] as const) {
  test(`pantry: ${who} member confirms, raises, refills and undoes a row`, async () => {
    await seed();
    const stamp = () => ({ updatedBy: uid, updatedAt: serverTime() });
    const del = firebase.firestore.FieldValue.delete();
    const row = pantryAs(uid, STORED_PANTRY);
    const boughtAt = firebase.firestore.Timestamp.now();
    // Confirmed with a passed date taken off, and raised to the need.
    await assertSucceeds(row.update({
      addedAt: boughtAt,
      quantity: firebase.firestore.FieldValue.increment(2),
      expiryDate: del,
      ...stamp(),
    }));
    // A purchase takes the place of what was there; one without an amount
    // removes it.
    await assertSucceeds(row.update({ addedAt: boughtAt, quantity: 3, expiryDate: del, ...stamp() }));
    await assertSucceeds(row.update({ addedAt: boughtAt, quantity: del, ...stamp() }));
    // Ångra, on a row whose age was unknown and on one with dates.
    await assertSucceeds(row.update({ addedAt: del, quantity: 1, ...stamp() }));
    await assertSucceeds(row.update({ addedAt: boughtAt, expiryDate: boughtAt, unit: "st", ...stamp() }));
    // "Slut", and its Ångra under the same id with the earlier version.
    await assertSucceeds(row.delete());
    await assertSucceeds(row.set(pantryBody(uid, {
      previous: { fields: { quantity: 1 }, at: serverTime() },
    })));
    // Without the writer's stamp the same confirmation is refused.
    await assertFails(row.update({ addedAt: boughtAt, updatedBy: OWNER, updatedAt: serverTime() }));
  });
}

test("pantry: \"Har hemma\" from a guest or someone outside is denied", async () => {
  await seed();
  const confirm = (uid: string) => ({
    addedAt: firebase.firestore.Timestamp.now(), updatedBy: uid, updatedAt: serverTime(),
  });
  await assertFails(pantryAs(GUEST, STORED_PANTRY, GUEST_CLAIMS).update(confirm(GUEST)));
  await assertFails(pantryAs(OUTSIDER, STORED_PANTRY).update(confirm(OUTSIDER)));
});

test("own pantry: the same writes on the person's own row", async () => {
  await seed();
  const row = dbAs(TEEN).doc(`users/${TEEN}/pantry/own`);
  const stamp = () => ({ updatedBy: TEEN, updatedAt: serverTime() });
  const del = firebase.firestore.FieldValue.delete();
  const now = firebase.firestore.Timestamp.now();
  await assertSucceeds(row.set(pantryBody(TEEN)));
  await assertSucceeds(row.update({
    addedAt: now, quantity: firebase.firestore.FieldValue.increment(2), expiryDate: del, ...stamp(),
  }));
  await assertSucceeds(row.update({ addedAt: del, quantity: del, ...stamp() }));
  await assertSucceeds(row.delete());

  // `updatedBy` may be left out, so these fail on who the writer is alone.
  const { updatedBy: _, ...unsigned } = pantryBody(TEEN);
  const asOther = dbAs(ADULT).doc(`users/${TEEN}/pantry/own`);
  await assertFails(asOther.set(unsigned));
  await assertSucceeds(row.set(unsigned));
  await assertFails(asOther.update({ quantity: 9, updatedAt: serverTime() }));
  await assertSucceeds(row.update({ quantity: 9, updatedAt: serverTime() }));
});

test("pantry: a teen member deletes a row", async () => {
  await seed();
  await assertSucceeds(pantryAs(TEEN, STORED_PANTRY).delete());
});

test("pantry: a create without or with another's `updatedBy` is denied (control: own)", async () => {
  await seed();
  const withoutUpdatedBy = pantryBody(ADULT);
  delete withoutUpdatedBy.updatedBy;
  await assertFails(pantryAs(ADULT, "p-b").set(withoutUpdatedBy));
  await assertFails(pantryAs(ADULT, "p-b").set(pantryBody(ADULT, { updatedBy: OWNER })));
  await assertSucceeds(pantryAs(ADULT, "p-b").set(pantryBody(ADULT)));
});

test("pantry: an update that leaves out or forges `updatedBy` is denied (control: own)", async () => {
  await seed();
  // The stored row names OWNER; leaving the field out keeps OWNER.
  await assertFails(pantryAs(ADULT, STORED_PANTRY).update({ quantity: 2, updatedAt: serverTime() }));
  await assertFails(pantryAs(ADULT, STORED_PANTRY).update({
    quantity: 2, updatedBy: TEEN, updatedAt: serverTime(),
  }));
  await assertFails(pantryAs(ADULT, STORED_PANTRY).update({
    quantity: 2, updatedBy: del(), updatedAt: serverTime(),
  }));
  await assertSucceeds(pantryAs(ADULT, STORED_PANTRY).update({
    quantity: 2, updatedBy: ADULT, updatedAt: serverTime(),
  }));
});

test("pantry: an update without a server `updatedAt` is denied (control: with)", async () => {
  await seed();
  await assertFails(pantryAs(ADULT, STORED_PANTRY).update({ quantity: 2, updatedBy: ADULT }));
  await assertFails(pantryAs(ADULT, STORED_PANTRY).update({
    quantity: 2, updatedBy: ADULT, updatedAt: new Date(),
  }));
  await assertSucceeds(pantryAs(ADULT, STORED_PANTRY).update({
    quantity: 2, updatedBy: ADULT, updatedAt: serverTime(),
  }));
});

test("pantry: an increment with the stamps is allowed, as `adjustQuantity` sends it", async () => {
  await seed();
  await assertSucceeds(pantryAs(TEEN, STORED_PANTRY).update({
    quantity: firebase.firestore.FieldValue.increment(-0.5),
    updatedBy: TEEN,
    updatedAt: serverTime(),
  }));
});

test("pantry: an edit-sheet save with `previous` is allowed", async () => {
  await seed();
  await assertSucceeds(pantryAs(ADULT, STORED_PANTRY).update({
    note: del(),
    updatedBy: ADULT,
    updatedAt: serverTime(),
    previous: { fields: { note: "Laktosfri" }, at: serverTime() },
  }));
});

test("pantry: an extra key is denied (control: PantryItem's keys)", async () => {
  await seed();
  await assertFails(pantryAs(ADULT, "p-k").set(pantryBody(ADULT, { userId: ADULT })));
  await assertFails(pantryAs(ADULT, STORED_PANTRY).update({
    householdId: HID, updatedBy: ADULT, updatedAt: serverTime(),
  }));
  await assertSucceeds(pantryAs(ADULT, "p-k").set(pantryBody(ADULT)));
});

test("pantry: name, unit and note bounds (control: at the bound)", async () => {
  await seed();
  await assertFails(pantryAs(ADULT, "p-s").set(pantryBody(ADULT, { ingredientName: "a".repeat(201) })));
  await assertFails(pantryAs(ADULT, "p-s").set(pantryBody(ADULT, { ingredientName: "" })));
  await assertFails(pantryAs(ADULT, "p-s").set(pantryBody(ADULT, { unit: "u".repeat(41) })));
  await assertFails(pantryAs(ADULT, "p-s").set(pantryBody(ADULT, { note: "n".repeat(1001) })));
  await assertSucceeds(pantryAs(ADULT, "p-s").set(pantryBody(ADULT, {
    ingredientName: "a".repeat(200), unit: "u".repeat(40), note: "n".repeat(1000),
  })));
});

test("pantry: `quantity` a number or null, `location` from PantryLocation", async () => {
  await seed();
  await assertFails(pantryAs(ADULT, "p-q").set(pantryBody(ADULT, { quantity: "1" })));
  await assertFails(pantryAs(ADULT, "p-q").set(pantryBody(ADULT, { location: "garage" })));
  await assertSucceeds(pantryAs(ADULT, "p-q").set(pantryBody(ADULT, { quantity: null, location: "spiceRack" })));
});

// Each case below differs from `pantryBody(ADULT)`, which an adult member may
// create, in one field only.
function newPantryAsAdult(extra: Record<string, unknown>) {
  return pantryAs(ADULT, "p-v").set(pantryBody(ADULT, extra));
}

test("pantry: an `ingredientId` over 128 characters is denied", async () => {
  await seed();
  await assertFails(newPantryAsAdult({ ingredientId: "i".repeat(129) }));
});

test("pantry: a 128-character `ingredientId` is allowed", async () => {
  await seed();
  await assertSucceeds(newPantryAsAdult({ ingredientId: "i".repeat(128) }));
});

test("pantry: an `expiryDate` that is not a timestamp is denied", async () => {
  await seed();
  await assertFails(newPantryAsAdult({ expiryDate: "2026-12-20" }));
});

test("pantry: an `addedAt` that is not a timestamp is denied", async () => {
  await seed();
  await assertFails(newPantryAsAdult({ addedAt: "2026-12-14" }));
});

test("pantry: an `isStaple` that is not a bool is denied", async () => {
  await seed();
  await assertFails(newPantryAsAdult({ isStaple: "yes" }));
});

test("pantry: a `previous` that is not a map is denied", async () => {
  await seed();
  await assertFails(newPantryAsAdult({ previous: ["x"] }));
});

// --- households: pantryMergedBy -------------------------------------------------

test("households: a client create carrying `pantryMergedBy` is denied (control: without)", async () => {
  await env.clearFirestore();
  const db = env.authenticatedContext(OWNER, AGE_OK).firestore();
  const solo = householdBody([OWNER]);
  await assertFails(db.doc(`households/hl-new-${RUN}`).set({ ...solo, pantryMergedBy: { [OWNER]: true } }));
  await assertSucceeds(db.doc(`households/hl-new-${RUN}`).set(solo));
});

test("households: an admin cannot set, change or remove `pantryMergedBy` (control: rename)", async () => {
  await seed();
  const doc = env.authenticatedContext(OWNER, AGE_OK).firestore().doc(`households/${HID}`);
  await assertFails(doc.update({ [`pantryMergedBy.${OWNER}`]: true }));
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(`households/${HID}`).update({ pantryMergedBy: { [ADULT]: true } });
  });
  await assertFails(doc.update({ [`pantryMergedBy.${OWNER}`]: true }));
  await assertFails(doc.update({ pantryMergedBy: del() }));
  await assertSucceeds(doc.update({ name: "Nytt namn" }));
});

async function run(): Promise<void> {
  console.log("household list and pantry rules tests\n");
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
