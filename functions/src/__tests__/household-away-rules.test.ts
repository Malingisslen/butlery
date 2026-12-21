/**
 * Firestore rules tests for hushållet del 5b (bortrest):
 *  - `households/{hid}/household_away/{uid}`: every member reads; only the
 *    person writes and deletes their own trip, a teen included (signed in,
 *    not a guest, age-compliant, member); keys exactly `uid, from, to,
 *    updatedAt`, `uid` the document id, `from`/`to` calendar days with
 *    `to >= from` and at most 28 days counting both; `updatedAt` the
 *    server's time; `from` not before yesterday (UTC) on create or when it
 *    changes, so an ongoing trip can be extended.
 *
 * Every refusal has a control that differs in one variable.
 *
 * Prerequisite: Firestore emulator on 127.0.0.1:8080.
 * Run with: npm run test:rules:household-away  (from functions/)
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

const PROJECT_ID = "butlery-rules-household-away";
const RULES_PATH = path.resolve(__dirname, "../../../firestore.rules");

const RUN = Date.now().toString(36);
const HID = `away-household-${RUN}`;
const OWNER = "away-owner";
const ADULT = "away-adult";
const TEEN = "away-teen";
const UNDERAGE = "away-underage";
const GUEST = "away-guest";
const OUTSIDER = "away-outsider";
const MEMBERS = [OWNER, ADULT, TEEN, UNDERAGE, GUEST];

const AGE_OK = { ageCompliant: true };
const NO_CLAIMS = {};
const GUEST_CLAIMS = {
  ageCompliant: true,
  firebase: { sign_in_provider: "anonymous", identities: {} },
};

const YEAR = new Date().getUTCFullYear();
const DAY = 24 * 60 * 60 * 1000;
const STAMP = new Date("2026-12-14T10:00:00Z");

/** The UTC calendar day [offset] days from now, as the rules read today. */
function day(offset: number): string {
  return new Date(Date.now() + offset * DAY).toISOString().slice(0, 10);
}

let env: RulesTestEnvironment;

type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
function test(name: string, fn: TestFn): void {
  tests.push({ name, fn });
}

const serverTime = () => firebase.firestore.FieldValue.serverTimestamp();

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

/** A trip as the app is to write it. */
function trip(
  uid: string,
  from = day(1),
  to = day(3),
  extra: Record<string, unknown> = {},
): Record<string, unknown> {
  return { uid, from, to, updatedAt: serverTime(), ...extra };
}

/**
 * Seeds the household and the members' accounts; [storedFor] gets a trip
 * stored with [stored] over a default that started five days ago.
 */
async function seed(
  opts: {
    members?: string[];
    storedFor?: string;
    stored?: Record<string, unknown>;
  } = {},
): Promise<void> {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await db.doc(`households/${HID}`).set(householdBody(opts.members ?? MEMBERS));
    await db.doc(`users/${TEEN}`).set({ birthYear: YEAR - 15, isMinor: true });
    for (const u of [OWNER, ADULT, GUEST, UNDERAGE, OUTSIDER]) {
      await db.doc(`users/${u}`).set({ birthYear: YEAR - 30, isMinor: false });
    }
    if (opts.storedFor !== undefined) {
      await db.doc(`households/${HID}/household_away/${opts.storedFor}`).set({
        uid: opts.storedFor,
        from: day(-5),
        to: day(2),
        updatedAt: STAMP,
        ...opts.stored,
      });
    }
  });
}

function dbAs(uid: string, claims: Record<string, unknown> = AGE_OK) {
  return env.authenticatedContext(uid, claims).firestore();
}
function awayAs(uid: string, docId: string, claims: Record<string, unknown> = AGE_OK) {
  return dbAs(uid, claims).doc(`households/${HID}/household_away/${docId}`);
}

// --- read --------------------------------------------------------------------

test("read: a teen and an adult read a trip and the list; a non-member is denied", async () => {
  await seed({ storedFor: ADULT });
  await assertSucceeds(awayAs(TEEN, ADULT).get());
  await assertSucceeds(dbAs(OWNER).collection(`households/${HID}/household_away`).get());
  await assertFails(awayAs(OUTSIDER, ADULT).get());
  await assertFails(dbAs(OUTSIDER).collection(`households/${HID}/household_away`).get());
});

test("read: the outsider reads once seated (control for the non-member deny)", async () => {
  await seed({ storedFor: ADULT, members: [...MEMBERS, OUTSIDER] });
  await assertSucceeds(awayAs(OUTSIDER, ADULT).get());
});

// --- create ------------------------------------------------------------------

test("create: an adult and a teen create their own trip", async () => {
  await seed();
  await assertSucceeds(awayAs(ADULT, ADULT).set(trip(ADULT)));
  await assertSucceeds(awayAs(TEEN, TEEN).set(trip(TEEN)));
});

test("create: a trip under another person's uid is denied (control: that person)", async () => {
  await seed();
  await assertFails(awayAs(ADULT, TEEN).set(trip(TEEN)));
  await assertSucceeds(awayAs(TEEN, TEEN).set(trip(TEEN)));
});

test("create: a uid field other than the document id is denied (control: the document id)", async () => {
  await seed();
  await assertFails(awayAs(ADULT, ADULT).set(trip(TEEN)));
  await assertSucceeds(awayAs(ADULT, ADULT).set(trip(ADULT)));
});

test("create: 29 days is denied, 28 days is allowed", async () => {
  await seed();
  await assertFails(awayAs(ADULT, ADULT).set(trip(ADULT, day(1), day(29))));
  await assertSucceeds(awayAs(ADULT, ADULT).set(trip(ADULT, day(1), day(28))));
});

test("create: 28 days across a month and year end is allowed, 29 denied", async () => {
  // Fixed dates far ahead, so the floor is not what decides.
  await seed();
  await assertFails(awayAs(ADULT, ADULT).set(trip(ADULT, "2099-12-20", "2100-01-17")));
  await assertSucceeds(awayAs(ADULT, ADULT).set(trip(ADULT, "2099-12-20", "2100-01-16")));
});

test("create: to before from is denied (control: one day, to equal to from)", async () => {
  await seed();
  await assertFails(awayAs(ADULT, ADULT).set(trip(ADULT, day(3), day(2))));
  await assertSucceeds(awayAs(ADULT, ADULT).set(trip(ADULT, day(3), day(3))));
});

test("create: from two days ago is denied, yesterday is allowed", async () => {
  await seed();
  await assertFails(awayAs(ADULT, ADULT).set(trip(ADULT, day(-2), day(2))));
  await assertSucceeds(awayAs(ADULT, ADULT).set(trip(ADULT, day(-1), day(2))));
});

test("create: an unknown key is denied (control: the four keys)", async () => {
  await seed();
  await assertFails(awayAs(ADULT, ADULT).set(trip(ADULT, day(1), day(3), { note: "Göteborg" })));
  await assertSucceeds(awayAs(ADULT, ADULT).set(trip(ADULT)));
});

test("create: a client updatedAt is denied (control: the server's time)", async () => {
  await seed();
  await assertFails(awayAs(ADULT, ADULT).set(trip(ADULT, day(1), day(3), { updatedAt: STAMP })));
  await assertSucceeds(awayAs(ADULT, ADULT).set(trip(ADULT)));
});

test("create: a malformed or impossible day is denied (control: a well-formed day)", async () => {
  await seed();
  const y = day(30).slice(0, 4);
  const next = String(Number(y) + 1);
  await assertFails(awayAs(ADULT, ADULT).set(trip(ADULT, `${next}-1-05`, `${next}-01-06`)));
  await assertFails(awayAs(ADULT, ADULT).set(trip(ADULT, `${next}-13-01`, `${next}-13-02`)));
  await assertFails(awayAs(ADULT, ADULT).set(trip(ADULT, `${next}-02-30`, `${next}-03-05`)));
  await assertFails(awayAs(ADULT, ADULT).set(trip(ADULT, `${next}-01-05T00`, `${next}-01-06`)));
  await assertFails(awayAs(ADULT, ADULT).set({ ...trip(ADULT), from: new Date(Date.now() + DAY) }));
  // Reads as a valid day by its first ten characters; only the pattern refuses it.
  await assertFails(awayAs(ADULT, ADULT).set(trip(ADULT, `${next}-01-05`, `${next}-01-06Z`)));
  await assertSucceeds(awayAs(ADULT, ADULT).set(trip(ADULT, `${next}-01-05`, `${next}-01-06`)));
});

test("create: a missing key is denied (control: the four keys)", async () => {
  await seed();
  await assertFails(awayAs(ADULT, ADULT).set({ uid: ADULT, from: day(1), updatedAt: serverTime() }));
  await assertSucceeds(awayAs(ADULT, ADULT).set(trip(ADULT)));
});

test("create: a guest and an under-age token are denied (control: same uid, ordinary token)", async () => {
  await seed();
  await assertFails(awayAs(GUEST, GUEST, GUEST_CLAIMS).set(trip(GUEST)));
  await assertFails(awayAs(UNDERAGE, UNDERAGE, NO_CLAIMS).set(trip(UNDERAGE)));
  await assertSucceeds(awayAs(GUEST, GUEST).set(trip(GUEST)));
  await assertSucceeds(awayAs(UNDERAGE, UNDERAGE).set(trip(UNDERAGE)));
});

test("create: a non-member is denied (control: same uid once seated)", async () => {
  await seed();
  await assertFails(awayAs(OUTSIDER, OUTSIDER).set(trip(OUTSIDER)));
  await seed({ members: [...MEMBERS, OUTSIDER] });
  await assertSucceeds(awayAs(OUTSIDER, OUTSIDER).set(trip(OUTSIDER)));
});

// --- update ------------------------------------------------------------------

test("update: an ongoing trip is extended keeping its old from (teen and adult)", async () => {
  await seed({ storedFor: TEEN });
  await assertSucceeds(awayAs(TEEN, TEEN).set(trip(TEEN, day(-5), day(6))));
  await seed({ storedFor: ADULT });
  await assertSucceeds(awayAs(ADULT, ADULT).update({ to: day(6), updatedAt: serverTime() }));
});

test("update: moving from to another old day is denied (control: from moved to today)", async () => {
  await seed({ storedFor: ADULT });
  await assertFails(awayAs(ADULT, ADULT).set(trip(ADULT, day(-4), day(6))));
  await assertSucceeds(awayAs(ADULT, ADULT).set(trip(ADULT, day(0), day(6))));
});

test("update: keeping from, more than 28 days is denied (control: exactly 28)", async () => {
  await seed({ storedFor: ADULT });
  await assertFails(awayAs(ADULT, ADULT).set(trip(ADULT, day(-5), day(23))));
  await assertSucceeds(awayAs(ADULT, ADULT).set(trip(ADULT, day(-5), day(22))));
});

test("update: another person's trip is denied (control: their own)", async () => {
  await seed({ storedFor: TEEN });
  await assertFails(awayAs(ADULT, TEEN).set(trip(TEEN, day(-5), day(6))));
  await assertFails(awayAs(OWNER, TEEN).update({ to: day(6), updatedAt: serverTime() }));
  await assertSucceeds(awayAs(TEEN, TEEN).update({ to: day(6), updatedAt: serverTime() }));
});

test("update: an unknown key or a client updatedAt is denied (control: to only)", async () => {
  await seed({ storedFor: ADULT });
  await assertFails(awayAs(ADULT, ADULT).update({ to: day(6), updatedAt: serverTime(), note: "x" }));
  await assertFails(awayAs(ADULT, ADULT).update({ to: day(6), updatedAt: STAMP }));
  await assertSucceeds(awayAs(ADULT, ADULT).update({ to: day(6), updatedAt: serverTime() }));
});

test("update: a guest is denied (control: same uid, ordinary token)", async () => {
  await seed({ storedFor: GUEST });
  await assertFails(awayAs(GUEST, GUEST, GUEST_CLAIMS).update({ to: day(6), updatedAt: serverTime() }));
  await assertSucceeds(awayAs(GUEST, GUEST).update({ to: day(6), updatedAt: serverTime() }));
});

// --- delete ------------------------------------------------------------------

test("delete: a teen and an adult delete their own trip", async () => {
  await seed({ storedFor: TEEN });
  await assertSucceeds(awayAs(TEEN, TEEN).delete());
  await seed({ storedFor: ADULT });
  await assertSucceeds(awayAs(ADULT, ADULT).delete());
});

test("delete: another person's trip is denied, an admin's included (control: its owner)", async () => {
  await seed({ storedFor: TEEN });
  await assertFails(awayAs(ADULT, TEEN).delete());
  await assertFails(awayAs(OWNER, TEEN).delete());
  await assertSucceeds(awayAs(TEEN, TEEN).delete());
});

test("delete: a guest is denied (control: same uid, ordinary token)", async () => {
  await seed({ storedFor: GUEST });
  await assertFails(awayAs(GUEST, GUEST, GUEST_CLAIMS).delete());
  await assertSucceeds(awayAs(GUEST, GUEST).delete());
});

test("delete: a person no longer a member is denied (control: same uid seated)", async () => {
  await seed({ storedFor: OUTSIDER });
  await assertFails(awayAs(OUTSIDER, OUTSIDER).delete());
  await seed({ storedFor: OUTSIDER, members: [...MEMBERS, OUTSIDER] });
  await assertSucceeds(awayAs(OUTSIDER, OUTSIDER).delete());
});

async function run(): Promise<void> {
  console.log("household away rules tests\n");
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
      console.log(`  FAIL  ${t.name}\n        ${String(err)}`);
    }
  }
  await env.cleanup();
  console.log(`\n${tests.length - failed}/${tests.length} passed`);
  if (failed > 0) process.exit(1);
  process.exit(0);
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
