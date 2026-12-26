/**
 * The household's fridge and freezer boxes as the Dart app writes them, sent
 * to `firestore.rules` (BUT-2561). The writes are
 * `fixtures/household-meal-box-writes.json`, which
 * `test/unit/repositories/firebase/household_meal_box_writes_fixture_test.dart`
 * holds equal to what `FirebaseMealBoxRepository.household` and the household
 * week save send: every set, update and delete as sent, `increment`,
 * `serverTimestamp` and `delete` included, grouped by the commit it rides in
 * (a single write, a batch, or a transaction with its reads).
 *
 * Each case is a seed (the boxes stored before) and the commits the app made,
 * replayed in order:
 *  - an adult member's commits all go through;
 *  - at each commit, a non-member's is refused (control: the adult's);
 *  - a teen member's box writes go through (the household's boxes are written
 *    by teens, a decision), and a teen's week save carrying a take is refused
 *    whole (control: the teen's box writes alone).
 *
 * Prerequisite: Firestore emulator on 127.0.0.1:8080.
 * Run with: npm run test:rules:household-meal-boxes-app-writes  (from functions/)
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

const PROJECT_ID = "butlery-rules-household-meal-boxes-app-writes";
const RULES_PATH = path.resolve(__dirname, "../../../firestore.rules");
const FIXTURE_PATH = path.resolve(__dirname, "fixtures/household-meal-box-writes.json");

type Op =
  | { op: "set"; path: string; data: unknown; merge: boolean }
  | { op: "update"; path: string; fields: { field: string[]; value: unknown }[] }
  | { op: "delete"; path: string };
interface Commit {
  kind: "write" | "batch" | "transaction";
  reads?: string[];
  ops: Op[];
}
interface Case {
  seed: { path: string; data: unknown }[];
  commits: Commit[];
}
interface Fixture {
  householdId: string;
  writers: string[];
  cases: Record<string, Case>;
}

const fixture = JSON.parse(fs.readFileSync(FIXTURE_PATH, "utf8")) as Fixture;
const HID = fixture.householdId;

const ADULT_A = "mbw-adult-a";
const ADULT_B = "mbw-adult-b";
const TEEN = "mbw-teen";
const OUTSIDER = "mbw-outsider";
const AGE_OK = { ageCompliant: true };
const YEAR = new Date().getUTCFullYear();

/** The fixture's writer tokens to seeded uids; "adult-a" is the one writing. */
type Uids = Record<string, string>;
const AS_ADULT: Uids = { "adult-a": ADULT_A, "adult-b": ADULT_B };
const AS_OUTSIDER: Uids = { "adult-a": OUTSIDER, "adult-b": ADULT_B };
const AS_TEEN: Uids = { "adult-a": TEEN, "adult-b": ADULT_B };

const EXPECTED_CASES = [
  "add", "adjustCountUp", "adjustCountDown", "setCount", "setStoredOn",
  "addWithSwaps", "delete", "foldTakes", "tidyFold", "tidyDelete", "moveKeepingSource",
  "moveWholeBox", "deleteThenRestore", "restoreOverOwn", "moveThenUndo",
  "moveWholeBoxThenUndo", "weekTake", "weekTakeThenUntake",
];

let env: RulesTestEnvironment;

type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
function test(name: string, fn: TestFn): void {
  tests.push({ name, fn });
}

/** A fixture value back to Firestore values, writer tokens mapped by [uids]. */
function revive(value: unknown, uids: Uids): unknown {
  if (typeof value === "string") return value in uids ? uids[value] : value;
  if (Array.isArray(value)) return value.map((v) => revive(v, uids));
  if (value !== null && typeof value === "object") {
    const obj = value as Record<string, unknown>;
    const keys = Object.keys(obj);
    if (keys.length === 1) {
      if (typeof obj.__timestamp === "string") {
        return firebase.firestore.Timestamp.fromDate(new Date(obj.__timestamp));
      }
      if (obj.__serverTimestamp === true) return firebase.firestore.FieldValue.serverTimestamp();
      if (obj.__delete === true) return firebase.firestore.FieldValue.delete();
      if (typeof obj.__increment === "number") {
        return firebase.firestore.FieldValue.increment(obj.__increment);
      }
    }
    return Object.fromEntries(keys.map((k) => [k, revive(obj[k], uids)]));
  }
  return value;
}

function isWeek(op: Op): boolean {
  return op.path.startsWith(`households/${HID}/weeks/`);
}

function householdBody(members: string[]): Record<string, unknown> {
  return {
    name: "Fixturhushållet",
    members: members.map((userId) => ({
      userId,
      permission: userId === ADULT_B ? "admin" : "view",
      addedAt: new Date(),
    })),
    memberUserIds: members,
    memberPermissions: Object.fromEntries(
      members.map((u) => [u, u === ADULT_B ? "admin" : "view"]),
    ),
    createdBy: ADULT_B,
    createdAt: new Date(),
    updatedAt: new Date(),
    schemaVersion: 1,
  };
}

async function seed(c: Case, uids: Uids): Promise<void> {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await db.doc(`households/${HID}`).set(householdBody([ADULT_A, ADULT_B, TEEN]));
    await db.doc(`users/${ADULT_A}`).set({ birthYear: YEAR - 30, isMinor: false });
    await db.doc(`users/${ADULT_B}`).set({ birthYear: YEAR - 40, isMinor: false });
    await db.doc(`users/${TEEN}`).set({ birthYear: YEAR - 15, isMinor: true });
    await db.doc(`users/${OUTSIDER}`).set({ birthYear: YEAR - 30, isMinor: false });
    for (const s of c.seed) {
      await db.doc(s.path).set(revive(s.data, uids) as Record<string, unknown>);
    }
  });
}

function updateArgs(
  op: Extract<Op, { op: "update" }>,
  uids: Uids,
): [firebase.firestore.FieldPath, unknown, ...unknown[]] {
  const args = op.fields.flatMap((f) => [
    new firebase.firestore.FieldPath(...f.field),
    revive(f.value, uids),
  ]);
  return args as [firebase.firestore.FieldPath, unknown, ...unknown[]];
}

/** Sends [ops] of [commit] as [uid] the way the app sent them. */
function send(commit: Commit, ops: Op[], uid: string, uids: Uids): Promise<unknown> {
  const db = env.authenticatedContext(uid, AGE_OK).firestore();
  const data = (op: Extract<Op, { op: "set" }>) =>
    revive(op.data, uids) as Record<string, unknown>;
  if (commit.kind === "transaction") {
    return db.runTransaction(async (tx) => {
      for (const r of commit.reads ?? []) await tx.get(db.doc(r));
      for (const op of ops) {
        const ref = db.doc(op.path);
        if (op.op === "set") tx.set(ref, data(op), { merge: op.merge });
        else if (op.op === "update") tx.update(ref, ...updateArgs(op, uids));
        else tx.delete(ref);
      }
    });
  }
  if (ops.length === 1 && commit.kind === "write") {
    const op = ops[0];
    const ref = db.doc(op.path);
    if (op.op === "set") return ref.set(data(op), { merge: op.merge });
    if (op.op === "update") return ref.update(...updateArgs(op, uids));
    return ref.delete();
  }
  const batch = db.batch();
  for (const op of ops) {
    const ref = db.doc(op.path);
    if (op.op === "set") batch.set(ref, data(op), { merge: op.merge });
    else if (op.op === "update") batch.update(ref, ...updateArgs(op, uids));
    else batch.delete(ref);
  }
  return batch.commit();
}

function sendAs(commit: Commit, uids: Uids): Promise<unknown> {
  return send(commit, commit.ops, uids["adult-a"], uids);
}

/** Seeds [c] and replays its commits before [index] as the adult. */
async function upTo(c: Case, index: number): Promise<void> {
  await seed(c, AS_ADULT);
  for (const commit of c.commits.slice(0, index)) {
    await assertSucceeds(sendAs(commit, AS_ADULT));
  }
}

test("fixture: every expected case is there, each with a commit, writing a box or the week", async () => {
  const names = Object.keys(fixture.cases);
  if (JSON.stringify(names) !== JSON.stringify(EXPECTED_CASES)) {
    throw new Error(`fixture cases changed: ${names.join(", ")}`);
  }
  for (const [name, c] of Object.entries(fixture.cases)) {
    if (c.commits.length === 0) throw new Error(`${name} has no commit`);
    for (const commit of c.commits) {
      for (const op of commit.ops) {
        if (!op.path.startsWith(`households/${HID}/household_meal_boxes/`) && !isWeek(op)) {
          throw new Error(`${name} writes outside the household's boxes: ${op.path}`);
        }
      }
    }
  }
  const take = fixture.cases.weekTake.commits[0];
  if (take.kind !== "batch" || !take.ops.some(isWeek) || take.ops.every(isWeek)) {
    throw new Error("weekTake is not a week save carrying a box take");
  }
});

for (const [name, c] of Object.entries(fixture.cases)) {
  test(`${name}: an adult member's commits all go through`, async () => {
    await upTo(c, c.commits.length);
  });

  test(`${name}: a non-member is refused at each commit (control: the adult's)`, async () => {
    for (const [i, commit] of c.commits.entries()) {
      await upTo(c, i);
      await assertFails(sendAs(commit, AS_OUTSIDER));
      await assertSucceeds(sendAs(commit, AS_ADULT));
    }
  });

  if (c.commits.some((commit) => commit.ops.some(isWeek))) {
    test(`${name}: a teen's week save with the take is refused whole (control: the teen's box writes alone)`, async () => {
      for (const [i, commit] of c.commits.entries()) {
        await upTo(c, i);
        await assertFails(sendAs(commit, AS_TEEN));
        const boxOps = commit.ops.filter((op) => !isWeek(op));
        await assertSucceeds(send(commit, boxOps, TEEN, AS_TEEN));
      }
    });
  } else {
    test(`${name}: a teen member's commits all go through`, async () => {
      await seed(c, AS_TEEN);
      for (const commit of c.commits) await assertSucceeds(sendAs(commit, AS_TEEN));
    });
  }
}

/** [c] with `swaps` on every stored box and every box the app sets whole. */
function withSwaps(c: Case, swaps: unknown[]): Case {
  const isBox = (p: string) => p.includes("/household_meal_boxes/");
  const add = (data: unknown) => ({ ...(data as Record<string, unknown>), swaps });
  return {
    seed: c.seed.map((s) => (isBox(s.path) ? { ...s, data: add(s.data) } : s)),
    commits: c.commits.map((k) => ({
      ...k,
      ops: k.ops.map((op) => (op.op === "set" && isBox(op.path) ? { ...op, data: add(op.data) } : op)),
    })),
  };
}

// Every write of a box, not only `addWithSwaps`, may carry them (BUT-2488).
test("every case with 12 swaps on its boxes goes through; 13 on the box set are refused", async () => {
  const rows = (n: number) => Array.from({ length: n }, (_, i) => ({
    ingredientIndex: i, lineHash: "0123456789abcdef", chosen: "2 dl havregrädde",
  }));
  for (const c of Object.values(fixture.cases)) {
    const w = withSwaps(c, rows(12));
    await upTo(w, w.commits.length);
  }
  for (const name of ["add", "weekTake"]) {
    const over = withSwaps(fixture.cases[name], rows(13));
    await seed(fixture.cases[name], AS_ADULT);
    await assertFails(sendAs(over.commits[0], AS_ADULT));
  }
});

async function run(): Promise<void> {
  console.log("household meal boxes: the app's writes against the rules\n");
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
