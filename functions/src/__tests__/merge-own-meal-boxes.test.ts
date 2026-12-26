/**
 * Emulator test for `mergeOwnMealBoxesIntoHousehold` (Hushållet del 4,
 * matlådorna): the server switch, who may call it, boxes moved under the
 * same id with count and takes in one transaction, a box with the same id
 * already in the household joined, boxes outside the rule's bounds left, the
 * cap refused before the first move, a stopped run and a failed run run
 * again, 250 boxes over two calls, the stamp only when done and still a
 * member, a write to an own box while it moves, `updatedAt` carried over,
 * logs with counts only, and that every box it writes passes the household
 * rule.
 *
 * Run: FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 \
 *   ts-node src/__tests__/merge-own-meal-boxes.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import { getApps, initializeApp } from "firebase-admin/app";
import { FieldValue, Firestore, Timestamp, getFirestore } from "firebase-admin/firestore";
import {
  initializeTestEnvironment,
  RulesTestEnvironment,
  assertSucceeds,
} from "@firebase/rules-unit-testing";
import firebase from "firebase/compat/app";

process.env.FIRESTORE_EMULATOR_HOST =
  process.env.FIRESTORE_EMULATOR_HOST ?? "127.0.0.1:8080";
const PROJECT_ID = "butlery-merge-own-meal-boxes";
if (!getApps().length) initializeApp({ projectId: PROJECT_ID });
const db: Firestore = getFirestore();

// eslint-disable-next-line @typescript-eslint/no-require-imports
const {
  mergeOwnMealBoxesWithDeps,
  mergeOwnMealBoxesIntoHousehold,
} = require("../family/merge-own-meal-boxes");
// eslint-disable-next-line @typescript-eslint/no-require-imports
const { MERGE_GATE_COLLECTION, MERGE_GATE_DOC, MERGE_GATE_FIELD } = require("../family/merge-own-pantry");
// eslint-disable-next-line @typescript-eslint/no-require-imports
const { logger } = require("firebase-functions/logger");

const RUN = Date.now().toString(36);
const RULES_PATH = path.resolve(__dirname, "../../../firestore.rules");

/** The keys `householdMealBoxValid()` allows (firestore.rules). */
const RULE_KEYS = new Set(["recipeId", "recipeTitle", "location", "storedOn",
  "count", "takes", "swaps", "updatedAt", "updatedBy"]);

let failed = 0;
function assert(cond: boolean, msg: string): void {
  console.log(`  ${cond ? "PASS" : "FAIL"}  ${msg}`);
  if (!cond) failed++;
}

type Row = Record<string, unknown>;
type Result = { status: string; moved: number; merged: number; remaining: number; skipped: number };

const gateRef = () => db.collection(MERGE_GATE_COLLECTION).doc(MERGE_GATE_DOC);
const ownCol = (uid: string) => db.collection("users").doc(uid).collection("meal_boxes");
const hhBoxes = (hid: string) => db.collection("households").doc(hid).collection("household_meal_boxes");
const hhDoc = (hid: string) => db.collection("households").doc(hid);

const STORED_ON = Timestamp.fromMillis(Date.UTC(2026, 11, 1));
const OLD = Timestamp.fromMillis(Date.UTC(2026, 0, 10));
const OLDER = Timestamp.fromMillis(Date.UTC(2025, 11, 1));

async function setGate(value: unknown): Promise<void> {
  if (value === undefined) await gateRef().delete();
  else await gateRef().set({ [MERGE_GATE_FIELD]: value });
}

async function seedHousehold(hid: string, members: string[]): Promise<void> {
  await hhDoc(hid).set({
    name: "Vårt hushåll",
    members: members.map((userId) => ({ userId, permission: "admin" })),
    memberUserIds: members,
    memberPermissions: Object.fromEntries(members.map((m) => [m, "admin"])),
    createdBy: members[0],
    createdAt: Timestamp.fromMillis(1),
    updatedAt: Timestamp.fromMillis(1),
  });
}

const box = (title: string, extra: Row = {}): Row => ({
  recipeId: `recipe-${title}`,
  recipeTitle: title,
  location: "freezer",
  storedOn: STORED_ON,
  count: 2,
  takes: {},
  updatedAt: OLD,
  ...extra,
});

async function seedBoxes(col: FirebaseFirestore.CollectionReference, boxes: [string, Row][]): Promise<void> {
  for (let i = 0; i < boxes.length; i += 400) {
    const batch = db.batch();
    for (const [id, b] of boxes.slice(i, i + 400)) batch.set(col.doc(id), b);
    await batch.commit();
  }
}

async function rowsOf(col: FirebaseFirestore.CollectionReference): Promise<Map<string, Row>> {
  return new Map((await col.get()).docs.map((d) => [d.id, d.data()]));
}

/** Total boxes and total takes per date over a set of boxes. */
function totals(rows: Map<string, Row>): string {
  let count = 0;
  const takes: Record<string, number> = {};
  for (const r of rows.values()) {
    count += (r.count as number | undefined) ?? 0;
    for (const [k, v] of Object.entries((r.takes as Record<string, number>) ?? {})) {
      takes[k] = (takes[k] ?? 0) + v;
    }
  }
  return JSON.stringify({ count, takes: Object.entries(takes).sort(), ids: [...rows.keys()].sort() });
}

async function mergeUntilDone(uid: string, options: Row = {}): Promise<{ calls: number; last: Result }> {
  let calls = 0;
  let last = {} as Result;
  do {
    last = await mergeOwnMealBoxesWithDeps(db, uid, options);
    calls++;
  } while (last.remaining > 0 && calls < 20);
  return { calls, last };
}

async function rejects(p: Promise<unknown>): Promise<{ code?: string; message?: string } | null> {
  try {
    await p;
    return null;
  } catch (e) {
    return e as { code?: string; message?: string };
  }
}

/** Every logger call made while [fn] runs, by level. */
async function captureLogs<T>(fn: () => Promise<T>): Promise<{ result: T | null; error: unknown; logs: unknown[][] }> {
  const logs: unknown[][] = [];
  const real = { info: logger.info, warn: logger.warn, error: logger.error };
  logger.info = (...a: unknown[]) => void logs.push(["info", ...a]);
  logger.warn = (...a: unknown[]) => void logs.push(["warn", ...a]);
  logger.error = (...a: unknown[]) => void logs.push(["error", ...a]);
  try {
    return { result: await fn(), error: null, logs };
  } catch (e) {
    return { result: null, error: e, logs };
  } finally {
    Object.assign(logger, real);
  }
}

/** The own boxes the basic, stopped and failed runs start from. */
const OWN_SEED: [string, Row][] = [
  ["dup", box("Linssoppa", { count: 3, takes: { "2026-12-21": 2, "2026-12-22": 1 }, updatedAt: OLD })],
  ["a", box("Köttbullar", { count: 4, takes: { "2026-12-23": 1 } })],
  ["b", box("Pannkakor", { location: "fridge", count: 1 })],
  ["c", box("Gryta", { count: undefined, recipeId: undefined, takes: { "2026-12-24": 1 } })],
  ["no-title", box("", {})],
  ["bad-place", box("Soppa", { location: "pantry" })],
  ["bad-count", box("Soppa", { count: 150 })],
];
const HOUSEHOLD_SEED: [string, Row][] = [
  ["dup", box("Hushållets linssoppa", {
    location: "fridge", count: 2, takes: { "2026-12-21": 1, "2026-12-25": 1 }, updatedAt: OLDER, updatedBy: "someone",
  })],
  ["theirs", box("Lasagne", { updatedBy: "someone" })],
];
const forSeed = (rows: [string, Row][]) =>
  rows.map(([id, r]) => [id, Object.fromEntries(Object.entries(r).filter(([, v]) => v !== undefined))] as [string, Row]);

async function main(): Promise<void> {
  const env: RulesTestEnvironment = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules: fs.readFileSync(RULES_PATH, "utf8"), host: "127.0.0.1", port: 8080 },
  });
  await env.clearFirestore();

  // Switch off, missing or not exactly true: nothing moves.
  {
    const uid = `off-${RUN}`;
    const hid = `hh-off-${RUN}`;
    await seedHousehold(hid, [uid]);
    await seedBoxes(ownCol(uid), forSeed([["x", box("Soppa")]]));
    for (const gate of [undefined, false, "true"]) {
      await setGate(gate);
      const res = await mergeOwnMealBoxesWithDeps(db, uid);
      assert(res.status === "disabled" && res.moved === 0,
        `switch ${JSON.stringify(gate)}: answers disabled`);
    }
    assert((await ownCol(uid).get()).size === 1, "switch off: the own box stays");
    assert((await hhBoxes(hid).get()).size === 0, "switch off: the household's boxes are untouched");
    assert((await hhDoc(hid).get()).data()?.mealBoxesMergedBy === undefined, "switch off: no mealBoxesMergedBy");
  }
  await setGate(true);

  // Who may call: no household, a household they are not in, guest, no age claim, signed out.
  {
    const loner = `loner-${RUN}`;
    await seedBoxes(ownCol(loner), forSeed([["x", box("Soppa")]]));
    const err = await rejects(mergeOwnMealBoxesWithDeps(db, loner));
    assert(err?.code === "permission-denied" && err?.message === "no-household", "no household: refused");
    await seedHousehold(`hh-not-theirs-${RUN}`, [`someone-${RUN}`]);
    const notTheirs = await rejects(mergeOwnMealBoxesWithDeps(db, loner));
    assert(notTheirs?.message === "no-household", "a household they are not in is not theirs");
    assert((await ownCol(loner).get()).size === 1, "refused: the own box stays");

    const guest = `guest-${RUN}`;
    await seedHousehold(`hh-guest-${RUN}`, [guest]);
    await seedBoxes(ownCol(guest), forSeed([["x", box("Soppa")]]));
    const run = (auth: Row) => rejects(
      (mergeOwnMealBoxesIntoHousehold.run as (r: unknown) => Promise<unknown>)({ auth, data: {} }));
    const g = await run({ uid: guest, token: { ageCompliant: true, firebase: { sign_in_provider: "anonymous" } } });
    assert(g?.message === "guest-not-allowed", "guest: refused");
    const u = await run({ uid: guest, token: { firebase: { sign_in_provider: "password" } } });
    assert(u?.message === "Account is not age-verified for social features.", "no age claim: refused");
    const none = await run(undefined as unknown as Row);
    assert(none?.code === "unauthenticated", "signed out: refused");
    assert((await ownCol(guest).get()).size === 1 && (await hhBoxes(`hh-guest-${RUN}`).get()).size === 0,
      "refused callers: nothing moved");
  }

  // No own boxes: nothing to move, stamped.
  {
    const uid = `empty-${RUN}`;
    const hid = `hh-empty-${RUN}`;
    await seedHousehold(hid, [uid]);
    const res: Result = await mergeOwnMealBoxesWithDeps(db, uid);
    assert(res.status === "merged" && res.moved + res.merged + res.remaining + res.skipped === 0,
      "no own boxes: nothing moved");
    assert((await hhDoc(hid).get()).data()?.mealBoxesMergedBy?.[uid] instanceof Timestamp,
      "no own boxes: mealBoxesMergedBy set");
  }

  // The move box by box, a same-id join, the bounds, the logs, and the rule on every box written.
  {
    const uid = `basic-${RUN}`;
    const other = `basic-other-${RUN}`;
    const hid = `hh-basic-${RUN}`;
    await seedHousehold(hid, [uid, other]);
    await seedBoxes(hhBoxes(hid), forSeed(HOUSEHOLD_SEED));
    await seedBoxes(ownCol(uid), forSeed(OWN_SEED));
    const { result, logs } = await captureLogs(() => mergeOwnMealBoxesWithDeps(db, uid));
    const res = result as Result;
    assert(res.moved === 3 && res.merged === 1 && res.skipped === 3 && res.remaining === 0,
      `counts: moved 3, merged 1, skipped 3 (got ${JSON.stringify(res)})`);
    const hh = await rowsOf(hhBoxes(hid));
    assert(JSON.stringify([...hh.keys()].sort()) === JSON.stringify(["a", "b", "c", "dup", "theirs"]),
      `the moved boxes keep their ids (${[...hh.keys()].sort().join(",")})`);
    const dup = hh.get("dup")!;
    assert(dup.count === 5, `same id: 3 + 2 = 5 (got ${dup.count})`);
    assert(JSON.stringify(Object.entries(dup.takes as Row).sort()) ===
      JSON.stringify([["2026-12-21", 2], ["2026-12-22", 1], ["2026-12-25", 1]]),
    `same id: the larger take per date (${JSON.stringify(dup.takes)})`);
    assert(dup.recipeTitle === "Hushållets linssoppa" && dup.location === "fridge" &&
      dup.recipeId === "recipe-Hushållets linssoppa",
    "same id: the household's name, place and recipe stay");
    assert((dup.updatedAt as Timestamp).isEqual(OLD), "same id: the later of the two updatedAt, not the time of the move");
    const a = hh.get("a")!;
    assert(a.count === 4 && JSON.stringify(a.takes) === JSON.stringify({ "2026-12-23": 1 }) &&
      a.recipeTitle === "Köttbullar" && (a.storedOn as Timestamp).isEqual(STORED_ON),
    "moved: count, takes, name and date as they were");
    assert((a.updatedAt as Timestamp).isEqual(OLD), "moved: updatedAt carried over, not the time of the move");
    const c = hh.get("c")!;
    assert(!("count" in c) && !("recipeId" in c), "moved: a box without count or recipe id stays without them");
    assert(hh.get("theirs")!.updatedBy === "someone", "a household box the run does not join is untouched");
    const written = ["a", "b", "c", "dup"].map((id) => hh.get(id)!);
    assert(written.every((r) => r.updatedBy === uid), "every box written is stamped by the caller");
    assert([...hh.values()].every((r) => Object.keys(r).every((k) => RULE_KEYS.has(k))),
      "every household box holds only rule keys");
    const left = await rowsOf(ownCol(uid));
    assert(JSON.stringify([...left.keys()].sort()) === JSON.stringify(["bad-count", "bad-place", "no-title"]),
      `only the boxes outside the bounds stay (${[...left.keys()].sort().join(",")})`);
    assert((await hhDoc(hid).get()).data()?.mealBoxesMergedBy?.[uid] instanceof Timestamp,
      "mealBoxesMergedBy set at the end");

    const done = logs.find((l) => String(l[1]).includes("done"));
    assert(done !== undefined && JSON.stringify(Object.keys(done[2] as object).sort()) ===
      '["droppedTakes","merged","moved","remaining","skipped"]',
    `the done log carries counts only (${JSON.stringify(done)})`);
    const logText = JSON.stringify(logs);
    assert(!logText.includes(uid) && !logText.includes(uid.slice(0, 6)) && !logText.includes(hid) &&
      !logText.includes("Linssoppa") && !logText.includes("Köttbullar") && !logText.includes("recipe-"),
    "no log names the caller, the household, a dish or a recipe");

    // The rule takes every box written: another member edits each one.
    const client = env.authenticatedContext(other, { ageCompliant: true }).firestore();
    let ruleOk = 0;
    for (const id of ["a", "b", "c", "dup"]) {
      await assertSucceeds(client.doc(`households/${hid}/household_meal_boxes/${id}`).update({
        count: firebase.firestore.FieldValue.increment(0),
        updatedBy: other,
        updatedAt: firebase.firestore.FieldValue.serverTimestamp(),
      }));
      ruleOk++;
    }
    assert(ruleOk === 4, `the household rule accepts all ${ruleOk} boxes written`);
  }

  // What a dish was cooked with moves with its box; one-sided swaps make the joined box unknown.
  {
    const uid = `swaps-${RUN}`;
    const other = `swaps-other-${RUN}`;
    const hid = `hh-swaps-${RUN}`;
    const swaps = [{ ingredientIndex: 2, lineHash: "0123456789abcdef", chosen: "2 dl havregrädde" }];
    await seedHousehold(hid, [uid, other]);
    await seedBoxes(hhBoxes(hid), forSeed([["joined", box("Gryta", { updatedBy: "someone" })]]));
    await seedBoxes(ownCol(uid), forSeed([
      ["moved", box("Soppa", { swaps })],
      ["joined", box("Gryta", { swaps })],
      ["bad", box("Paj", { swaps: Array(13).fill(swaps[0]) })],
    ]));
    const res: Result = await mergeOwnMealBoxesWithDeps(db, uid);
    assert(res.moved === 1 && res.merged === 1 && res.skipped === 1,
      `swaps: moved 1, merged 1, skipped 1 (got ${JSON.stringify(res)})`);
    const hh = await rowsOf(hhBoxes(hid));
    const [got] = hh.get("moved")?.swaps as Row[];
    assert((hh.get("moved")?.swaps as Row[]).length === 1 &&
      JSON.stringify(Object.entries(got).sort()) === JSON.stringify(Object.entries(swaps[0]).sort()),
    `swaps: moved as stored (${JSON.stringify(got)})`);
    assert(JSON.stringify(hh.get("joined")?.swaps) === '[{"unreadable":true}]',
      "swaps: on one side only, the joined box's food is unknown");
    const left = await rowsOf(ownCol(uid));
    assert([...left.keys()].join() === "bad" && !hh.has("bad"), "swaps: a box with 13 is left in place");
    const client = env.authenticatedContext(other, { ageCompliant: true }).firestore();
    for (const id of ["moved", "joined"]) {
      await assertSucceeds(client.doc(`households/${hid}/household_meal_boxes/${id}`).update({
        updatedBy: other,
        updatedAt: firebase.firestore.FieldValue.serverTimestamp(),
      }));
    }
    assert(true, "swaps: the household rule accepts both boxes written");
  }

  // A run stopped by its budget, or by a failure, and run again gives the same result.
  {
    const reference = `ref-${RUN}`;
    const halves = `halves-${RUN}`;
    const crash = `crash-${RUN}`;
    for (const uid of [reference, halves, crash]) {
      await seedHousehold(`hh-${uid}`, [uid]);
      await seedBoxes(hhBoxes(`hh-${uid}`), forSeed(HOUSEHOLD_SEED));
      await seedBoxes(ownCol(uid), forSeed(OWN_SEED));
    }
    await mergeOwnMealBoxesWithDeps(db, reference);
    const want = totals(await rowsOf(hhBoxes(`hh-${reference}`)));

    const first: Result = await mergeOwnMealBoxesWithDeps(db, halves, { maxBoxes: 2 });
    assert(first.remaining > 0 && first.moved + first.merged === 2, "budget of 2: stops with boxes left");
    assert((await hhDoc(`hh-${halves}`).get()).data()?.mealBoxesMergedBy === undefined,
      "a stopped run is not stamped");
    await mergeUntilDone(halves);
    assert(totals(await rowsOf(hhBoxes(`hh-${halves}`))) === want,
      "stopped by budget and run again: the same counts, takes and ids");

    let seen = 0;
    const { error, logs } = await captureLogs(() => mergeOwnMealBoxesWithDeps(db, crash, {
      afterBoxRead: async () => {
        if (++seen === 2) throw new Error(`killed mid-run users/${crash}/meal_boxes/dup`);
      },
    }));
    const crashed = error as { code?: string; message?: string } | null;
    assert(crashed?.code === "aborted" && crashed?.message === "retry",
      `a failure on box 2 answers aborted/retry (got ${crashed?.code} ${crashed?.message})`);
    const boxLog = logs.find((l) => String(l[1]).includes("a box failed"));
    assert(boxLog !== undefined && JSON.stringify(Object.keys(boxLog[2] as object)) === '["errCode"]' &&
      !JSON.stringify(logs).includes(crash),
    `the failed box is logged by its error code only (${JSON.stringify(boxLog)})`);
    assert((await ownCol(crash).get()).size === OWN_SEED.length - 1, "only the box before the failure moved");
    await mergeUntilDone(crash);
    assert(totals(await rowsOf(hhBoxes(`hh-${crash}`))) === want,
      "failed mid-run and run again: the same counts, takes and ids");
    assert((await ownCol(crash).get()).size === 3, "run again: only the boxes outside the bounds are left");
  }

  // The household's and the caller's boxes together above the cap: refused before any move.
  {
    const uid = `cap-${RUN}`;
    const hid = `hh-cap-${RUN}`;
    await seedHousehold(hid, [uid]);
    await seedBoxes(hhBoxes(hid), forSeed(HOUSEHOLD_SEED));
    await seedBoxes(ownCol(uid), forSeed([["x", box("Soppa")], ["y", box("Gryta")]]));
    const over = await rejects(mergeOwnMealBoxesWithDeps(db, uid, { householdCap: 3 }));
    assert(over?.code === "failed-precondition" && over?.message === "household-meal-boxes-too-large",
      `2 own + 2 household over a cap of 3: refused (got ${over?.code} ${over?.message})`);
    assert((await ownCol(uid).get()).size === 2 && (await hhBoxes(hid).get()).size === 2,
      "over the cap: nothing moved");
    const at: Result = await mergeOwnMealBoxesWithDeps(db, uid, { householdCap: 4 });
    assert(at.moved === 2 && (await ownCol(uid).get()).size === 0, "at the cap: moved");
  }

  // 250 own boxes: the first call stops at 200 and says so, the second finishes.
  {
    const uid = `bulk-${RUN}`;
    const hid = `hh-bulk-${RUN}`;
    await seedHousehold(hid, [uid]);
    await seedBoxes(ownCol(uid), forSeed(Array.from({ length: 250 }, (_, i) =>
      [`box${String(i).padStart(3, "0")}`, box(`Rätt ${i}`)] as [string, Row])));
    const first: Result = await mergeOwnMealBoxesWithDeps(db, uid);
    assert(first.moved === 200 && first.remaining === 50, `250 boxes: the first call moves 200, 50 remain (${JSON.stringify(first)})`);
    assert((await hhDoc(hid).get()).data()?.mealBoxesMergedBy === undefined, "250 boxes: not stamped after the first call");
    const second: Result = await mergeOwnMealBoxesWithDeps(db, uid);
    assert(second.moved === 50 && second.remaining === 0 && (await ownCol(uid).get()).size === 0,
      `250 boxes: the second call moves the rest (${JSON.stringify(second)})`);
    assert((await hhBoxes(hid).get()).size === 250 &&
      (await hhDoc(hid).get()).data()?.mealBoxesMergedBy?.[uid] instanceof Timestamp,
    "250 boxes: all in the household, stamped");
  }

  // Someone who leaves during the run is not stamped.
  {
    const uid = `leaver-${RUN}`;
    const stay = `stayer-${RUN}`;
    const hid = `hh-leaver-${RUN}`;
    await seedHousehold(hid, [uid, stay]);
    await seedBoxes(ownCol(uid), forSeed([["x", box("Soppa")]]));
    await mergeOwnMealBoxesWithDeps(db, uid, {
      afterBoxRead: async () => {
        await hhDoc(hid).update({ memberUserIds: [stay] });
      },
    });
    assert((await hhDoc(hid).get()).data()?.mealBoxesMergedBy === undefined,
      "left during the run: not stamped");
  }

  // A write to an own box while it moves.
  {
    const uid = `race-${RUN}`;
    const hid = `hh-race-${RUN}`;
    await seedHousehold(hid, [uid]);
    const before = ownCol(uid).doc("before");
    await before.set(box("Soppa", { count: 1 }));
    await before.update({ count: FieldValue.increment(5) });
    const during = ownCol(uid).doc("during");
    await during.set(box("Gryta", { count: 2 }));
    let write: Promise<string> | null = null;
    await mergeOwnMealBoxesWithDeps(db, uid, {
      afterBoxRead: async (id: string) => {
        if (id !== "during" || write !== null) return;
        write = during.update({ count: FieldValue.increment(3) })
          .then(() => "applied", (e: { code?: number }) => `refused ${e.code}`);
        await new Promise((r) => setTimeout(r, 300));
      },
    });
    const outcome = await (write as unknown as Promise<string>);
    const hh = await rowsOf(hhBoxes(hid));
    assert(hh.get("before")?.count === 6, "a change made before the move moves with the box (1 + 5)");
    const ownLeft = await rowsOf(ownCol(uid));
    const consistent = (outcome === "applied" && hh.get("during")?.count === 5) ||
      (outcome === "refused 5" && hh.get("during")?.count === 2 && ownLeft.size === 0);
    assert(consistent,
      `a change during the move is carried with the box or refused as not found, never half-applied (${outcome}, count ${hh.get("during")?.count}, own boxes ${ownLeft.size})`);
  }

  await env.cleanup();
  console.log(failed === 0 ? "\nALL PASS" : `\n${failed} FAILED`);
  if (failed > 0) process.exit(1);
  process.exit(0);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
