/**
 * Integration test, BUT-2729: diner profiles that are really deleted leave who
 * eats, against the Firestore emulator and `firestore.rules`: several at once,
 * with a phone saving a week in the middle, and a phone holding the usual
 * weeks from before the deletion, which the rules refuse.
 *
 * Also BUT-2739: they leave who ate what a member has cooked, which no phone
 * may change.
 *
 * Also BUT-2740: a consent withdrawn from a phone, as the app writes it, and a
 * deletion, take the allergy out of the weeks as a reason, and the rules then
 * take the phone's next save of both weeks.
 *
 * NOT covered: the page query over the household's weeks. It reads the newest
 * first, and the emulator answers every such query with "Firestore does not
 * support descending key scans", whatever index is declared. [newestFirst]
 * stands in for that one query; its transactions are the emulator's.
 *
 * Run: npm run test:integration:diner-profile-deleted
 */

import * as fs from "fs";
import * as path from "path";
import {
  initializeTestEnvironment,
  RulesTestEnvironment,
} from "@firebase/rules-unit-testing";
import firebase from "firebase/compat/app";
import { getFirestore } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";

process.env.FIRESTORE_EMULATOR_HOST =
  process.env.FIRESTORE_EMULATOR_HOST ?? "127.0.0.1:8080";
const PROJECT_ID = "butlery-test-diner-profile-deleted";
if (!getApps().length) initializeApp({ projectId: PROJECT_ID });
const db = getFirestore();

// eslint-disable-next-line @typescript-eslint/no-require-imports
const { handleDinerProfileDeleted } = require("../family/on-diner-profile-deleted");

// eslint-disable-next-line @typescript-eslint/no-require-imports
const { handleDinerProfileUpdated } = require("../family/on-diner-profile-updated");

// eslint-disable-next-line @typescript-eslint/no-require-imports
const { stripAdultDinerHealthData } = require("../family/strip-adult-diner-health-data");

const RULES_PATH = process.env.RULES_PATH ??
  path.resolve(__dirname, "../../../firestore.rules");

type Doc = Record<string, unknown>;

const HID = "dpd-household";
const ANNA = "dpd-anna";
const BO = "dpd-bo";
const CHILDREN = ["dpd-kim", "dpd-lo", "dpd-mio"];
const EVERYONE = [ANNA, BO, ...CHILDREN];
const KEYS = ["2026-W51", "2026-W52", "2026-W53"];
const CREATED = new Date("2026-12-01T00:00:00Z");
const SAVED = new Date("2026-12-20T00:00:00Z");

const json = (v: unknown): string => JSON.stringify(v);

let failed = 0;
function assert(cond: boolean, msg: string): void {
  console.log(`  ${cond ? "PASS" : "FAIL"}  ${msg}`);
  if (!cond) failed++;
}

/** True when the rules refused [write]. */
async function refused(write: Promise<unknown>): Promise<boolean> {
  try {
    await write;
    return false;
  } catch (err) {
    if ((err as { code?: string }).code === "permission-denied") return true;
    throw err;
  }
}

const week = (userId: string): Doc => ({
  userId,
  entries: [],
  presenceBySlot: { mon: { middag: EVERYONE } },
  awayBySlot: { tue: { middag: CHILDREN } },
  eaterCounts: { mon: { middag: 7 } },
  lunchboxes: { mon: { source: "leftovers", fromDay: "sun", portions: 4, takerIds: [ANNA, ...CHILDREN] } },
  createdAt: CREATED,
  updatedAt: SAVED,
  revId: "old",
});

const usualWeeks = (): Doc => ({
  weeks: [
    { id: "barn", name: "Barnvecka", dinners: "1234567", lunchboxes: "2", away: [] },
    { id: "egen", name: "Egen vecka", dinners: "1234567", lunchboxes: "2", away: CHILDREN },
  ],
  people: CHILDREN,
  pattern: { start: "2026-09-18", first: "barn", second: "egen" },
  picks: {},
  leftovers: true,
  epoch: 0,
});

/** The weeks of [HID] newest first, sorted here instead of by the query. */
function newestFirst(size = 50, after?: string): Doc {
  return {
    limit: (n: number) => newestFirst(n, after),
    startAfter: (doc: { id: string }) => newestFirst(size, doc.id),
    get: async () => {
      const all = await db.collection(`households/${HID}/weeks`).get();
      const docs = [...all.docs].reverse()
        .filter((d) => after === undefined || d.id < after).slice(0, size);
      return { docs, size: docs.length };
    },
  };
}

/** The emulator's Firestore, with [newestFirst] for the household's weeks. */
const dbForTrigger = new Proxy(db, {
  get: (target, key) => {
    if (key !== "collection") {
      const value = Reflect.get(target, key, target);
      return typeof value === "function" ? value.bind(target) : value;
    }
    return (name: string) => name !== "households" ? target.collection(name) : {
      where: (field: string, op: FirebaseFirestore.WhereFilterOp, value: unknown) =>
        target.collection(name).where(field, op, value),
      doc: (id: string) => {
        const ref = target.collection(name).doc(id);
        return Object.assign(ref, {
          collection: () => ({ orderBy: () => newestFirst() }),
        });
      },
    };
  },
});

/** The trigger as the platform runs it: a failed run is delivered again. */
async function deliver(profileId: string, profile: Doc): Promise<void> {
  for (let attempt = 1; ; attempt++) {
    try {
      await handleDinerProfileDeleted(dbForTrigger, profileId, profile);
      return;
    } catch (err) {
      if (attempt === 5) throw err;
    }
  }
}

const row = (kind: string, reasonKey: string | null, ingredientIndex: number): Doc => ({
  entryId: "e1", ingredientIndex, lineHash: "0123456789abcdef",
  chosen: "margarin", kind, reasonKey, auto: true, personId: null,
});

/** BUT-2740, after the deletions above: Anna and Bo are left, and Kim is added again. */
async function reasonsLeaveTheWeeks(
  phone: (uid: string) => firebase.firestore.Firestore,
): Promise<void> {
  const [kim] = CHILDREN;
  const kimsPath = `diner_profiles/${kim}`;
  // `DinerProfile.toFirestore`, and what "Ta tillbaka samtycket" sets instead.
  const base = { householdId: HID, name: "Kim", ageBand: "child", createdBy: ANNA, createdAt: CREATED, updatedAt: SAVED, schemaVersion: 1 };
  const consent = { byUid: ANNA, at: CREATED, consentVersion: "v2" };
  const withMilk: Doc = {
    ...base,
    allergenPreferences: {
      trackedAllergens: ["mjölk"], trackedDietary: [],
      showOnDetail: true, showCoverage: true, includeUnknownInMenu: null,
    },
    guardianConsent: { ...consent, includesAllergenConsent: true },
  };
  const withdrawn: Doc = { ...base, guardianConsent: { ...consent, includesAllergenConsent: false } };

  const key = KEYS[0];
  const ours = `households/${HID}/weeks/${key}`;
  const annas = `weekly_menu_plans/${ANNA}_${key}`;
  const rows = [row("choice", "mjölk", 0), row("swap", "mjölk", 1), row("portionSwap", "mjölk", 2)];
  const stored = (userId: string, extra: Doc = {}): Doc => ({
    userId,
    entries: [{ id: "e1", day: "wed", slot: "middag", recipeId: "r1", recipeTitle: "Kaka" }],
    variants: rows,
    createdAt: CREATED, updatedAt: SAVED, revId: "old", ...extra,
  });
  const read = async (p: string) => (await db.doc(p).get()).data() as Doc;
  /** The phone saves the week it now reads, with [change], as the app does. */
  const saveAgain = async (p: string, change: Doc = {}) => {
    const now = await read(p);
    return refused(phone(ANNA).doc(p).set({
      ...now, createdAt: CREATED, updatedAt: new Date(), revId: `phone-${now.revId}`, baseRevId: now.revId, ...change,
    }));
  };

  for (const way of ["withdrawn", "deleted"]) {
    await db.doc(kimsPath).delete();
    assert(!(await refused(phone(ANNA).doc(kimsPath).set(withMilk))), `${way}: the profile is saved with its allergy`);
    await db.doc(ours).set(stored(HID, { householdId: HID, contributorUserIds: [ANNA] }));
    await db.doc(annas).set(stored(ANNA));

    if (way === "withdrawn") {
      assert(!(await refused(phone(ANNA).doc(kimsPath).set(withdrawn))), "the consent is withdrawn from a phone");
      const after = await read(kimsPath);
      assert(!("allergenPreferences" in after), "the profile holds no allergy any more");
      await handleDinerProfileUpdated(dbForTrigger, withMilk, after);
    } else {
      assert(!(await refused(phone(ANNA).doc(kimsPath).delete())), "the profile is deleted from a phone");
      await deliver(kim, withMilk);
    }

    const [household, own] = [await read(ours), await read(annas)];
    const sorted = (v: unknown) => json((v as Doc[]).map((r) => Object.entries(r).sort(([a], [b]) => (a < b ? -1 : 1))));
    assert(sorted(household.variants) === sorted([row("swap", null, 1)]),
      `${way}: the household's week keeps the swap alone: ${json(household.variants)}`);
    assert(sorted(own.variants) === sorted([row("choice", null, 0), row("swap", null, 1)]),
      `${way}: Anna's own week keeps the food, not the reason: ${json(own.variants)}`);
    assert(await saveAgain(ours, { variants: [row("choice", null, 0)] }),
      `${way}: the household's week refuses a choice without a reason`);
    assert(!(await saveAgain(ours)), `${way}: the household's week can be saved afterwards`);
    assert(!(await saveAgain(annas)), `${way}: Anna's own week can be saved afterwards`);
  }
}

/** BUT-2724: the one-time clean-up touches adults alone, and only with `apply`. */
async function adultsLoseHealthData(): Promise<void> {
  const profiles = db.collection("diner_profiles");
  for (const doc of (await profiles.get()).docs) await doc.ref.delete();
  const allergenPreferences = { trackedAllergens: ["gluten"], trackedDietary: [] };
  const guardianConsent = { byUid: ANNA, at: CREATED, includesAllergenConsent: true };
  const held: Record<string, Doc> = {
    farmor: { ageBand: "adult", allergenPreferences, guardianConsent },
    farfar: { ageBand: "adult", guardianConsent },
    moster: { ageBand: "adult" },
    kim: { ageBand: "child", allergenPreferences, guardianConsent },
    lo: { ageBand: "teen", allergenPreferences, guardianConsent },
  };
  for (const [id, data] of Object.entries(held)) {
    await profiles.doc(id).set({ householdId: HID, name: id, ...data });
  }
  const keysOf = async (id: string) =>
    Object.keys((await profiles.doc(id).get()).data() as Doc)
      .filter((k) => k === "allergenPreferences" || k === "guardianConsent").length;

  const dry = await stripAdultDinerHealthData(db, { apply: false });
  assert(json(dry) === json({ adults: 3, withAllergenField: 1, found: 2, stripped: 0 }), `dry run counts: ${json(dry)}`);
  assert((await keysOf("farmor")) === 2, "a dry run writes nothing");
  // The household makes the profile a child's after the query, before the delete.
  const racing = {
    collection: (name: string) => db.collection(name),
    runTransaction: async (body: (tx: FirebaseFirestore.Transaction) => Promise<boolean>) => {
      await profiles.doc("farmor").update({ ageBand: "child" });
      return db.runTransaction(body);
    },
  };
  await profiles.doc("farfar").update({ ageBand: "teen" });
  const raced = await stripAdultDinerHealthData(racing, { apply: true });
  assert(raced.found === 1 && raced.stripped === 0, `a profile just made a child's is skipped: ${json(raced)}`);
  assert((await keysOf("farmor")) === 2, "a profile just made a child's keeps its allergies");
  for (const id of ["farmor", "farfar"]) await profiles.doc(id).update({ ageBand: "adult" });

  const done = await stripAdultDinerHealthData(db, { apply: true });
  assert(done.stripped === 2, `two adults are stripped: ${json(done)}`);
  assert((await keysOf("farmor")) + (await keysOf("farfar")) === 0, "the adults hold neither field");
  assert((await keysOf("kim")) === 2 && (await keysOf("lo")) === 2, "the children keep theirs");
  assert((await profiles.doc("farmor").get()).get("name") === "farmor", "the rest of the profile stays");
  const again = await stripAdultDinerHealthData(db, { apply: true });
  assert(again.found === 0 && again.stripped === 0, "a second run finds nothing");
}

async function main(): Promise<void> {
  console.log("diner-profile-deleted");
  const env: RulesTestEnvironment = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: {
      rules: fs.readFileSync(RULES_PATH, "utf8"), host: "127.0.0.1", port: 8080,
    },
  });
  await env.clearFirestore();

  const year = new Date().getUTCFullYear();
  await db.doc(`households/${HID}`).set({
    name: "Hemma",
    members: [ANNA, BO].map((userId) => ({ userId, permission: "admin", addedAt: CREATED })),
    memberUserIds: [ANNA, BO],
    memberPermissions: { [ANNA]: "admin", [BO]: "admin" },
    createdBy: ANNA,
    createdAt: CREATED,
    updatedAt: SAVED,
    schemaVersion: 1,
    usualWeeks: usualWeeks(),
  });
  const profile = { householdId: HID, name: "Barn" };
  for (const id of CHILDREN) await db.doc(`diner_profiles/${id}`).set(profile);
  for (const uid of [ANNA, BO]) {
    await db.doc(`users/${uid}`).set({ birthYear: year - 40 });
    await db.doc(`users/${uid}/settings/preferences`).set({
      theme: "dark", usualWeeks: usualWeeks(),
    });
  }
  const paths = KEYS.flatMap((key) => [
    `households/${HID}/weeks/${key}`,
    `weekly_menu_plans/${ANNA}_${key}`,
    `weekly_menu_plans/${BO}_${key}`,
  ]);
  for (const p of paths) {
    await db.doc(p).set(week(p.startsWith("households") ? HID : p.split("/")[1].split("_")[0]));
  }

  const phone = (uid: string) =>
    env.authenticatedContext(uid, { ageCompliant: true }).firestore();
  const annasWeek = `weekly_menu_plans/${ANNA}_${KEYS[0]}`;
  const saveFromPhone = (revId: string) => refused(phone(ANNA).doc(annasWeek).update({
    ...week(ANNA), entries: [{ id: "e1", day: "wed", slot: "middag", recipeId: "r1", recipeTitle: "Soppa" }],
    createdAt: CREATED, updatedAt: new Date(), revId, baseRevId: "old",
  }));

  const annasCooked = db.collection(`recipe_cook_events/${ANNA}/events`);
  const cookedAt = new Date(Date.now() - 86_400_000);
  for (let i = 0; i < 60; i++) {
    await annasCooked.doc(`e${100 + i}`).set({
      recipeId: "r1", cookedAt, attendeeMemberIds: i === 0 ? [ANNA] : EVERYONE, rating: 4,
    });
  }

  for (const id of CHILDREN) await db.doc(`diner_profiles/${id}`).delete();
  const [phoneRefused] = await Promise.all([
    saveFromPhone("phone-1"),
    ...CHILDREN.map((id) => deliver(id, profile)),
  ]);
  console.log(`  (the phone's save in the middle was ${phoneRefused ? "refused" : "taken"})`);

  for (const p of paths) {
    const stored = (await db.doc(p).get()).data() as Doc;
    assert(
      json(stored.presenceBySlot) === json({ mon: { middag: [ANNA, BO] } }) &&
        json(stored.awayBySlot) === json({ tue: { middag: [] } }) &&
        json(stored.eaterCounts) === json({ mon: { middag: 4 } }) &&
        (stored.lunchboxes as { mon: Doc }).mon.portions === 1,
      `${p}: the three are gone and each number is lowered once: ${json(stored)}`,
    );
  }
  const dishes = (await annasCooked.get()).docs.map((d) => d.data());
  assert(dishes.length === 60 && dishes.every((d, i) => d.rating === 4 &&
    json(d.attendeeMemberIds) === json(i === 0 ? [ANNA] : [ANNA, BO])),
  "the three are gone from who ate in every cooked dish, the rest of it stays");
  const annasDish = phone(ANNA).doc(`recipe_cook_events/${ANNA}/events/e101`);
  assert(await refused(annasDish.update({ attendeeMemberIds: EVERYONE })), "a phone cannot put them back");
  assert(!(await refused(annasDish.update({ note: "Mer salt" }))), "but still adds a note");
  const annas = (await db.doc(annasWeek).get()).data() as Doc;
  assert(((annas.entries as unknown[]).length === 0) === phoneRefused, "the phone's dish is kept when its save was taken");
  assert(await saveFromPhone("phone-2"), "a save built on the week from before is refused afterwards");

  const settings = (uid: string) => `users/${uid}/settings/preferences`;
  for (const p of [`households/${HID}`, settings(ANNA), settings(BO)]) {
    const stored = (await db.doc(p).get()).data() as Doc;
    const weeks = stored.usualWeeks as Doc;
    assert(
      json(weeks.people) === "[]" && CHILDREN.every((id) => !json(weeks).includes(id)) &&
        (stored.usualWeeksEpoch as number) >= CHILDREN.length &&
        weeks.epoch === stored.usualWeeksEpoch,
      `${p}: out of the usual weeks, with the epoch raised: ${json(weeks)}`,
    );
  }

  /** Anna's phone saves usual weeks where [away] are away, built on [epoch]. */
  const saveUsual = (docPath: string, epoch: number, away: string[]) =>
    refused(phone(ANNA).doc(docPath).update({
      usualWeeks: {
        ...usualWeeks(),
        weeks: (usualWeeks().weeks as Doc[]).map((w, i) => (i === 1 ? { ...w, away } : w)),
        people: away,
        epoch,
      },
      updatedAt: firebase.firestore.FieldValue.serverTimestamp(),
    }));
  for (const p of [`households/${HID}`, settings(ANNA)]) {
    const epoch = (await db.doc(p).get()).get("usualWeeksEpoch") as number;
    assert(await saveUsual(p, 0, CHILDREN), `${p}: usual weeks from before are refused`);
    // Differs from the save that is taken in the epoch alone.
    assert(await saveUsual(p, 0, []), `${p}: refused for its epoch, whoever it names`);
    assert(!(await saveUsual(p, epoch, [])), `${p}: a save built on today's is taken`);
  }

  await reasonsLeaveTheWeeks(phone);
  await adultsLoseHealthData();

  await env.cleanup();
  console.log(failed === 0 ? "\nall passed" : `\n${failed} failed`);
  process.exit(failed === 0 ? 0 : 1);
}

main().catch((err) => {
  console.error("Test runner crashed:", err);
  process.exit(1);
});
