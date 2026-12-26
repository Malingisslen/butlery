/**
 * Emulator test for `mergeOwnPantryIntoHousehold` (Hushållet del 4, vägval 6):
 * the server switch, who may call it, how own rows join the household pantry,
 * a stopped run run again, the household pantry cap, a deadline spent before
 * the household pantry is read, 1 000 rows, two members at once, a write to an own
 * row while it moves, and that every row it writes passes the household
 * pantry rule.
 *
 * Run: FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 \
 *   ts-node src/__tests__/merge-own-pantry.test.ts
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
const PROJECT_ID = "butlery-merge-own-pantry";
if (!getApps().length) initializeApp({ projectId: PROJECT_ID });
const db: Firestore = getFirestore();

// eslint-disable-next-line @typescript-eslint/no-require-imports
const {
  mergeOwnPantryWithDeps,
  mergeOwnPantryIntoHousehold,
  MERGE_GATE_COLLECTION,
  MERGE_GATE_DOC,
  MERGE_GATE_FIELD,
} = require("../family/merge-own-pantry");
// eslint-disable-next-line @typescript-eslint/no-require-imports
const { canonicalUnit, nameKey } = require("../family/pantry-identity");
// eslint-disable-next-line @typescript-eslint/no-require-imports
const { logger } = require("firebase-functions/logger");

const RUN = Date.now().toString(36);
const RULES_PATH = path.resolve(__dirname, "../../../firestore.rules");

/** The keys `householdPantryItemValid()` allows (firestore.rules). */
const RULE_KEYS = new Set(["ingredientId", "ingredientName", "quantity", "unit",
  "location", "expiryDate", "addedAt", "note", "isStaple", "previous",
  "updatedAt", "updatedBy"]);

let failed = 0;
function assert(cond: boolean, msg: string): void {
  console.log(`  ${cond ? "PASS" : "FAIL"}  ${msg}`);
  if (!cond) failed++;
}

type Row = Record<string, unknown>;

const gateRef = () => db.collection(MERGE_GATE_COLLECTION).doc(MERGE_GATE_DOC);
const ownCol = (uid: string) => db.collection("users").doc(uid).collection("pantry");
const hhPantry = (hid: string) => db.collection("households").doc(hid).collection("household_pantry");

async function setGate(value: unknown): Promise<void> {
  if (value === undefined) await gateRef().delete();
  else await gateRef().set({ [MERGE_GATE_FIELD]: value });
}

async function seedHousehold(hid: string, members: string[], createdAtMs = 1): Promise<void> {
  await db.collection("households").doc(hid).set({
    name: "Vårt hushåll",
    members: members.map((userId) => ({ userId, permission: "admin" })),
    memberUserIds: members,
    memberPermissions: Object.fromEntries(members.map((m) => [m, "admin"])),
    createdBy: members[0],
    createdAt: Timestamp.fromMillis(createdAtMs),
    updatedAt: Timestamp.fromMillis(createdAtMs),
  });
}

async function seedRows(col: FirebaseFirestore.CollectionReference, rows: Row[]): Promise<void> {
  for (let i = 0; i < rows.length; i += 400) {
    const batch = db.batch();
    for (const r of rows.slice(i, i + 400)) batch.set(col.doc(), r);
    await batch.commit();
  }
}

const item = (ingredientName: string, quantity: number | null, unit: string, extra: Row = {}): Row => ({
  ingredientName, quantity, unit, location: "pantry", addedAt: Timestamp.fromMillis(1000), ...extra,
});

async function rowsOf(col: FirebaseFirestore.CollectionReference): Promise<Row[]> {
  return (await col.get()).docs.map((d) => ({ __id: d.id, ...d.data() }));
}

/** Known amounts per (name key, unit), plus "har hemma" rows counted apart. */
function totals(rows: Row[]): Record<string, number> {
  const out: Record<string, number> = {};
  for (const r of rows) {
    const k = `${nameKey(r.ingredientName as string)}|${canonicalUnit((r.unit as string) ?? "")}`;
    if (typeof r.quantity === "number") out[k] = (out[k] ?? 0) + r.quantity;
    else out[`${k}|unknown`] = (out[`${k}|unknown`] ?? 0) + 1;
  }
  return out;
}

const sameTotals = (a: Record<string, number>, b: Record<string, number>) =>
  JSON.stringify(Object.entries(a).sort()) === JSON.stringify(Object.entries(b).sort());

async function mergeUntilDone(uid: string, options: Row = {}): Promise<{ calls: number; last: Row }> {
  let calls = 0;
  let last: Row = {};
  do {
    last = await mergeOwnPantryWithDeps(db, uid, options);
    calls++;
  } while ((last.remaining as number) > 0 && calls < 20);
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

const HOUSEHOLD_SEED: Row[] = [
  item("Mjölk", 2, "liter"),
  item("salt", 500, "g"),
  item("ris", null, ""),
];
const OWN_SEED: Row[] = [
  item("mjölk", 1, "l"), // add: 2 + 1
  item("salt", null, "g"), // keep: known stays
  item("ris", 2, "kg"), // fill: unknown takes 2 kg
  item("Arla smör", 1, "paket", { note: "n".repeat(1500), isStaple: true }), // create, clipped
  item("vetemjöl", 2, "kg", { previous: { fields: { quantity: 1 }, at: Timestamp.now() } }),
];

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
    await seedRows(ownCol(uid), [item("mjölk", 1, "l")]);
    for (const gate of [undefined, false, "true"]) {
      await setGate(gate);
      const res = await mergeOwnPantryWithDeps(db, uid);
      assert(res.status === "disabled" && res.moved === 0,
        `switch ${JSON.stringify(gate)}: answers disabled`);
    }
    assert((await ownCol(uid).get()).size === 1, "switch off: the own row stays");
    assert((await hhPantry(hid).get()).size === 0, "switch off: the household pantry is untouched");
    const hh = (await db.collection("households").doc(hid).get()).data();
    assert(hh?.pantryMergedBy === undefined, "switch off: no pantryMergedBy");
  }
  await setGate(true);

  // Who may call: no household, guest, no age claim.
  {
    const loner = `loner-${RUN}`;
    await seedRows(ownCol(loner), [item("mjölk", 1, "l")]);
    const err = await rejects(mergeOwnPantryWithDeps(db, loner));
    assert(err?.code === "permission-denied" && err?.message === "no-household",
      "no household: refused");
    assert((await ownCol(loner).get()).size === 1, "no household: the own row stays");

    const formerHid = `hh-former-${RUN}`;
    await seedHousehold(formerHid, [`someone-${RUN}`]);
    const formerErr = await rejects(mergeOwnPantryWithDeps(db, loner));
    assert(formerErr?.message === "no-household", "a household they are not in is not theirs");

    const guest = `guest-${RUN}`;
    await seedHousehold(`hh-guest-${RUN}`, [guest]);
    await seedRows(ownCol(guest), [item("mjölk", 1, "l")]);
    const run = (auth: Row) => rejects(
      (mergeOwnPantryIntoHousehold.run as (r: unknown) => Promise<unknown>)({ auth, data: {} }));
    const g = await run({ uid: guest, token: { ageCompliant: true, firebase: { sign_in_provider: "anonymous" } } });
    assert(g?.message === "guest-not-allowed", "guest: refused");
    const u = await run({ uid: guest, token: { firebase: { sign_in_provider: "password" } } });
    assert(u?.message === "Account is not age-verified for social features.", "no age claim: refused");
    const none = await run(undefined as unknown as Row);
    assert(none?.code === "unauthenticated", "signed out: refused");
    assert((await ownCol(guest).get()).size === 1, "refused callers: the own row stays");
  }

  // Empty own pantry: nothing to move, stamped.
  {
    const uid = `empty-${RUN}`;
    const hid = `hh-empty-${RUN}`;
    await seedHousehold(hid, [uid]);
    const res = await mergeOwnPantryWithDeps(db, uid);
    assert(res.status === "merged" && res.moved + res.merged + res.remaining === 0,
      "empty pantry: nothing moved");
    const hh = (await db.collection("households").doc(hid).get()).data();
    assert(hh?.pantryMergedBy?.[uid] instanceof Timestamp, "empty pantry: pantryMergedBy set");
  }

  // The joining, row by row, and the rule on every row written.
  {
    const uid = `basic-${RUN}`;
    const other = `basic-other-${RUN}`;
    const hid = `hh-basic-${RUN}`;
    await seedHousehold(hid, [uid, other]);
    await seedRows(hhPantry(hid), HOUSEHOLD_SEED);
    const { addedAt: _, ...undated } = item("havregryn", 1, "kg");
    await seedRows(ownCol(uid), [...OWN_SEED, undated, { quantity: 3, unit: "st" }]);
    const res = await mergeOwnPantryWithDeps(db, uid);
    assert(res.moved === 3 && res.merged === 3 && res.skipped === 1 && res.remaining === 0,
      `counts: moved 3, merged 3, skipped 1 (got ${JSON.stringify(res)})`);
    const rows = await rowsOf(hhPantry(hid));
    const byName = (n: string) => rows.filter((r) => r.ingredientName === n);
    assert(byName("Mjölk").length === 1 && byName("Mjölk")[0].quantity === 3, "mjölk: 2 + 1 = 3");
    assert(byName("salt")[0].quantity === 500, "salt: null + known keeps 500");
    assert(byName("ris")[0].quantity === 2 && byName("ris")[0].unit === "kg",
      "ris: the unknown row takes 2 kg");
    const butter = byName("Arla smör")[0];
    assert(butter !== undefined && (butter.note as string).length === 1000 && butter.isStaple === true,
      "smör: a new row, note clipped to 1000");
    const flour = byName("vetemjöl")[0];
    assert(flour !== undefined && !("previous" in flour), "vetemjöl: previous not copied");
    const oats = byName("havregryn")[0];
    assert(oats !== undefined && !("addedAt" in oats), "havregryn: a row without a date gets none");
    assert((flour?.addedAt as Timestamp).toMillis() === 1000, "vetemjöl: its date is carried over");
    assert(rows.every((r) => Object.keys(r).every((k) => k === "__id" || RULE_KEYS.has(k))),
      "every household row holds only rule keys");
    const written = rows.filter((r) => r.updatedBy === uid);
    assert(written.length === 5, "the rows written are stamped by the caller");
    assert(byName("salt")[0].updatedBy === undefined, "the kept row is not written");
    const left = await rowsOf(ownCol(uid));
    assert(left.length === 1 && left[0].ingredientName === undefined,
      "only the row without a name stays");
    const hh = (await db.collection("households").doc(hid).get()).data();
    assert(hh?.pantryMergedBy?.[uid] instanceof Timestamp, "pantryMergedBy set at the end");

    // The rule takes every written row as it is: a member re-stamps each one.
    const client = env.authenticatedContext(other, { ageCompliant: true }).firestore();
    let ruleOk = 0;
    for (const r of written) {
      await assertSucceeds(client.doc(`households/${hid}/household_pantry/${r.__id}`).update({
        updatedBy: other,
        updatedAt: firebase.firestore.FieldValue.serverTimestamp(),
      }));
      ruleOk++;
    }
    assert(ruleOk === written.length, `the household rule accepts all ${ruleOk} written rows`);
  }

  // A run that stops, by budget or by a failure, and is run again sums the same.
  {
    const reference = `ref-${RUN}`;
    const halves = `halves-${RUN}`;
    const crash = `crash-${RUN}`;
    for (const uid of [reference, halves, crash]) {
      await seedHousehold(`hh-${uid}`, [uid]);
      await seedRows(hhPantry(`hh-${uid}`), HOUSEHOLD_SEED);
      await seedRows(ownCol(uid), OWN_SEED);
    }
    await mergeOwnPantryWithDeps(db, reference);
    const want = totals(await rowsOf(hhPantry(`hh-${reference}`)));

    const first = await mergeOwnPantryWithDeps(db, halves, { maxRows: 2 });
    assert(first.remaining > 0 && first.moved + first.merged === 2, "budget of 2: stops with rows left");
    const hhHalf = (await db.collection("households").doc(`hh-${halves}`).get()).data();
    assert(hhHalf?.pantryMergedBy === undefined, "a stopped run is not stamped");
    await mergeUntilDone(halves);
    assert(sameTotals(totals(await rowsOf(hhPantry(`hh-${halves}`))), want),
      "stopped by budget and run again: the same sums");

    let seen = 0;
    const warned: unknown[][] = [];
    const realWarn = logger.warn;
    logger.warn = (...args: unknown[]) => void warned.push(args);
    let crashed: { code?: string; message?: string } | null;
    try {
      crashed = await rejects(mergeOwnPantryWithDeps(db, crash, {
        afterRowRead: async () => {
          if (++seen === 3) throw new Error(`killed mid-run users/${crash}/pantry`);
        },
      }));
    } finally {
      logger.warn = realWarn;
    }
    assert(crashed?.code === "aborted" && crashed?.message === "retry",
      `a failure on row 3 answers aborted/retry (got ${crashed?.code} ${crashed?.message})`);
    const rowLog = warned.find((a) => String(a[0]).includes("a row failed"));
    assert(rowLog !== undefined &&
      JSON.stringify(Object.keys(rowLog[1] as object).sort()) === '["caller_prefix","errCode"]' &&
      (rowLog[1] as Row).errCode === "unknown" && !JSON.stringify(warned).includes(crash),
    `the failed row is logged by its error code only (${JSON.stringify(rowLog)})`);
    assert((await ownCol(crash).get()).size === OWN_SEED.length - 2, "the failed row stayed");
    await mergeUntilDone(crash);
    assert(sameTotals(totals(await rowsOf(hhPantry(`hh-${crash}`))), want),
      "failed mid-run and run again: the same sums");
    assert((await ownCol(crash).get()).size === 0, "run again: no own row left");
  }

  // A household pantry over the cap is refused whole; at the cap it merges.
  {
    const uid = `cap-${RUN}`;
    const hid = `hh-cap-${RUN}`;
    await seedHousehold(hid, [uid]);
    await seedRows(hhPantry(hid), HOUSEHOLD_SEED);
    await seedRows(ownCol(uid), [item("mjölk", 1, "l")]);
    const over = await rejects(mergeOwnPantryWithDeps(db, uid, { householdCap: HOUSEHOLD_SEED.length - 1 }));
    assert(over?.code === "failed-precondition" && over?.message === "household-pantry-too-large",
      `over the cap: refused (got ${over?.code} ${over?.message})`);
    assert((await ownCol(uid).get()).size === 1 &&
      sameTotals(totals(await rowsOf(hhPantry(hid))), totals(HOUSEHOLD_SEED)),
    "over the cap: nothing moved, the household pantry unchanged");
    const at = await mergeOwnPantryWithDeps(db, uid, { householdCap: HOUSEHOLD_SEED.length });
    assert(at.merged === 1 && (await ownCol(uid).get()).size === 0, "at the cap: merged");
  }

  // The deadline runs from before the household pantry is read.
  {
    const uid = `deadline-${RUN}`;
    const hid = `hh-deadline-${RUN}`;
    await seedHousehold(hid, [uid]);
    await seedRows(hhPantry(hid), HOUSEHOLD_SEED);
    await seedRows(ownCol(uid), [item("mjölk", 1, "l")]);
    const late = await rejects(mergeOwnPantryWithDeps(db, uid, { deadlineMs: 0 }));
    assert(late?.code === "aborted" && late?.message === "retry",
      `a deadline spent before the household pantry is read answers retry (got ${late?.code} ${late?.message})`);
    assert((await ownCol(uid).get()).size === 1, "deadline spent: the own row stays");
  }

  // 1 000 rows, some of one product twice.
  {
    const uid = `bulk-${RUN}`;
    const hid = `hh-bulk-${RUN}`;
    await seedHousehold(hid, [uid]);
    await seedRows(ownCol(uid), Array.from({ length: 1000 }, (_, i) => item(`vara ${i % 700}x`, 1, "st")));
    const t0 = Date.now();
    const { calls, last } = await mergeUntilDone(uid);
    const ms = Date.now() - t0;
    const rows = await rowsOf(hhPantry(hid));
    const sum = rows.reduce((s, r) => s + (r.quantity as number), 0);
    assert(last.remaining === 0 && (await ownCol(uid).get()).size === 0,
      `1 000 rows: all moved in ${calls} calls, ${ms} ms`);
    assert(rows.length === 700 && sum === 1000, `1 000 rows: 700 products, total 1000 (got ${rows.length}, ${sum})`);
  }

  // Two members of one household at once, both adding to the same rows:
  // nothing is lost.
  {
    const x = `pair-x-${RUN}`;
    const y = `pair-y-${RUN}`;
    const hid = `hh-pair-${RUN}`;
    await seedHousehold(hid, [x, y]);
    await hhPantry(hid).doc("milk").set(item("mjölk", 1, "l"));
    await hhPantry(hid).doc("eggs").set(item("ägg", 2, "st"));
    await seedRows(ownCol(x), [item("mjölk", 1, "l"), item("ägg", 6, "st"), item("ost", null, "")]);
    await seedRows(ownCol(y), [item("Mjölk", 2, "liter"), item("ägg", 4, "styck"), item("ost", null, "")]);
    const [rx, ry] = await Promise.all([mergeOwnPantryWithDeps(db, x), mergeOwnPantryWithDeps(db, y)]);
    const rows = await rowsOf(hhPantry(hid));
    const t = totals(rows);
    assert(t["mjolk|l"] === 4 && t["agg|st"] === 12, `two at once: mjölk 1+1+2 = 4, ägg 2+6+4 = 12 (got ${JSON.stringify(t)})`);
    const quantityOf = (id: string) => rows.find((r) => r.__id === id)?.quantity;
    const sameKey = (k: string) => rows.filter((r) =>
      `${nameKey(r.ingredientName as string)}|${canonicalUnit(r.unit as string)}` === k).length;
    assert(quantityOf("milk") === 4 && quantityOf("eggs") === 12 &&
      sameKey("mjolk|l") === 1 && sameKey("agg|st") === 1,
    "two at once: both runs added to the seeded rows, and no second mjölk or ägg row was made");
    assert(rx.merged >= 2 && ry.merged >= 2,
      `two at once: each run merged into existing rows (x ${JSON.stringify(rx)}, y ${JSON.stringify(ry)})`);
    assert((await ownCol(x).get()).size === 0 && (await ownCol(y).get()).size === 0,
      "two at once: both own pantries empty");
  }

  // A write to an own row while it moves.
  {
    const uid = `race-${RUN}`;
    const hid = `hh-race-${RUN}`;
    await seedHousehold(hid, [uid]);
    const before = ownCol(uid).doc("before");
    await before.set(item("mjölk", 1, "l"));
    await before.update({ quantity: FieldValue.increment(5) });
    const during = ownCol(uid).doc("during");
    await during.set(item("ägg", 6, "st"));
    let write: Promise<string> | null = null;
    await mergeOwnPantryWithDeps(db, uid, {
      afterRowRead: async (id: string) => {
        if (id !== "during" || write !== null) return;
        // The app's own-pantry write is an update (`adjustQuantity`).
        write = during.update({ quantity: FieldValue.increment(5) })
          .then(() => "applied", (e: { code?: number }) => `refused ${e.code}`);
        await new Promise((r) => setTimeout(r, 300));
      },
    });
    const outcome = await (write as unknown as Promise<string>);
    const t = totals(await rowsOf(hhPantry(hid)));
    assert(t["mjolk|l"] === 6, "an increment made before the move moves with the row (1 + 5)");
    const ownLeft = await rowsOf(ownCol(uid));
    const consistent = (outcome === "applied" && t["agg|st"] === 11) ||
      (outcome === "refused 5" && t["agg|st"] === 6 && ownLeft.length === 0);
    assert(consistent,
      `an increment during the move is moved with the row or refused as not found, never half-applied (${outcome}, ägg ${t["agg|st"]}, own rows ${ownLeft.length})`);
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
