/**
 * The household week as the Dart app serialises it, sent to `firestore.rules`
 * (BUT-2561). The payload is `test/fixtures/household_week/serialized_week.json`,
 * which `household_week_payload_fixture_test.dart` holds equal to what
 * `FirebaseHouseholdWeekPlanRepository.save` writes, so a field the model gains
 * is tried against the rules here, not only against a hand-written body.
 *
 * Prerequisite: Firestore emulator on 127.0.0.1:8080.
 * Run with: npm run test:rules:household-week-dart-payload  (from functions/)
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

const PROJECT_ID = "butlery-rules-household-week-dart-payload";
const RULES_PATH = path.resolve(__dirname, "../../../firestore.rules");
const FIXTURE_PATH = path.resolve(
  __dirname,
  "../../../test/fixtures/household_week/serialized_week.json",
);

interface Fixture {
  householdId: string;
  writer: string;
  weekKey: string;
  data: Record<string, unknown>;
}

const fixture = JSON.parse(fs.readFileSync(FIXTURE_PATH, "utf8")) as Fixture;
const HID = fixture.householdId;
const WRITER = fixture.writer;
const OUTSIDER = "hw-fixture-outsider";
const YEAR = new Date().getUTCFullYear();
const AGE_OK = { ageCompliant: true };

/** `{"__timestamp": iso}` back to a Firestore Timestamp, at any depth. */
function revive(value: unknown): unknown {
  if (Array.isArray(value)) return value.map(revive);
  if (value !== null && typeof value === "object") {
    const obj = value as Record<string, unknown>;
    const iso = obj["__timestamp"];
    if (typeof iso === "string" && Object.keys(obj).length === 1) {
      return firebase.firestore.Timestamp.fromDate(new Date(iso));
    }
    return Object.fromEntries(Object.entries(obj).map(([k, v]) => [k, revive(v)]));
  }
  return value;
}

const payload = revive(fixture.data) as Record<string, unknown>;

let env: RulesTestEnvironment;

type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
function test(name: string, fn: TestFn): void {
  tests.push({ name, fn });
}

async function seed(): Promise<void> {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    const members = [WRITER, "hw-fixture-other"];
    await db.doc(`households/${HID}`).set({
      name: "Fixturhushållet",
      members: members.map((userId) => ({ userId, permission: "view", addedAt: new Date() })),
      memberUserIds: members,
      memberPermissions: Object.fromEntries(members.map((u) => [u, "view"])),
      createdBy: "hw-fixture-other",
      createdAt: new Date(),
      updatedAt: new Date(),
      schemaVersion: 1,
      sourceGroupOwnerId: "hw-fixture-other",
      sourceGroupId: "hw-fixture-group",
    });
    await db.doc(`users/${WRITER}`).set({ birthYear: YEAR - 35 });
    await db.doc(`users/${OUTSIDER}`).set({ birthYear: YEAR - 35 });
  });
}

function weekAs(uid: string) {
  return env.authenticatedContext(uid, AGE_OK).firestore()
    .doc(`households/${HID}/weeks/${fixture.weekKey}`);
}

test("the fixture is a household week written by its writer", async () => {
  if (payload.userId !== HID || payload.householdId !== HID) {
    throw new Error("fixture does not name its household");
  }
  const contributors = payload.contributorUserIds as string[];
  if (!contributors.includes(WRITER)) throw new Error("writer not a contributor");
});

test("create: the app's week is accepted from an adult member (control: refused from a non-member)", async () => {
  await seed();
  // The outsider names themselves as a contributor, so only membership differs.
  const asOutsider = {
    ...payload,
    contributorUserIds: [...(payload.contributorUserIds as string[]), OUTSIDER],
  };
  await assertFails(weekAs(OUTSIDER).set(asOutsider));
  await assertSucceeds(weekAs(WRITER).set(payload));
});

test("the fixture carries the change stamps the app's save writes", async () => {
  const entries = payload.entries as Record<string, unknown>[];
  const stamped = entries.filter((e) => typeof e.changedBy === "string");
  if (stamped.length === 0 || typeof payload.lastChangedBy !== "string") {
    throw new Error("fixture has no change stamps; regenerate it");
  }
  if (!(payload.lastChangedAt instanceof firebase.firestore.Timestamp)) {
    throw new Error("lastChangedAt is not a timestamp");
  }
});

// Documents a decided gap, not a wanted outcome: the rules do not check
// `entries` element by element, so any adult member can write a stamp naming
// someone else (ACCEPTED_DEVIATIONS, BUT-2561 change stamps).
test("update: a forged changedBy and lastChangedBy are accepted (accepted deviation)", async () => {
  await seed();
  await assertSucceeds(weekAs(WRITER).set(payload));
  const entries = (payload.entries as Record<string, unknown>[]).map((e) => ({
    ...e,
    changedBy: "hw-fixture-other",
    changedAt: firebase.firestore.Timestamp.fromDate(new Date("2026-01-31T19:00:00Z")),
  }));
  const forged = {
    ...payload,
    entries,
    lastChangedBy: "hw-fixture-other",
    revId: "rev-fixture-forged",
    baseRevId: payload.revId,
  };
  await assertSucceeds(weekAs(WRITER).set(forged));
});

test("update: a next revision of the app's week is accepted, a stale one refused", async () => {
  await seed();
  await assertSucceeds(weekAs(WRITER).set(payload));
  const next = { ...payload, revId: "rev-fixture-2", baseRevId: payload.revId };
  await assertSucceeds(weekAs(WRITER).set(next));
  const stale = { ...payload, revId: "rev-fixture-3", baseRevId: payload.revId };
  await assertFails(weekAs(WRITER).set(stale));
});

async function run(): Promise<void> {
  console.log("household week Dart payload rules tests\n");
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
