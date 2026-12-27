/**
 * Taking an allergen or a diet out of the weeks when nobody has the need any
 * more: `variants[].reasonKey` says what a dish's choice or swap was made for.
 * Used when a member stops sharing (H-84), when a diner profile is deleted or
 * loses a need (BUT-2740), and when an adult leaves or erases their account
 * (BUT-2748).
 *
 * Whoever is left behind is judged by the keys the event names, not by "every
 * reason nobody has": a renewed share is gone for some seconds, and its choices
 * must stand. The exceptions are in `own-weeks-people-scrub.ts`, which waits.
 *
 * What is cooked for somebody who still eats is not changed. A need counts as
 * long as a current member's share or a diner profile holds it. At a party the
 * guests' needs (`partyNeeds`) count too, until the day is over, but only where
 * the food would otherwise change: a row that keeps its food without a reason
 * loses the reason at once.
 *
 * The key is health data: neither it, an id nor a path is logged, and every
 * failure here is a [ScrubStepError].
 */

import { randomUUID } from "crypto";
import { logger } from "firebase-functions/logger";
import {
  DocumentData, DocumentReference, FieldPath, FieldValue, Firestore, QueryDocumentSnapshot,
  Transaction,
} from "firebase-admin/firestore";
import { Collections } from "../shared/collections";
import { hashUid } from "../shared/hash-uid";
import { isValidDocId } from "../shared/valid-doc-id";
import { stockholmDay } from "./household-away";
import { mondayOfWeekId, withoutPassedNeeds } from "./party-need-days";
import {
  ScrubStepError, TimeBudget, WEEK_PAGE_SIZE, WEEK_SCAN_CAP, WeekScrubCount, budgetLeft,
} from "./week-people-scrub";

type Row = Record<string, unknown>;

const asRow = (raw: unknown): Row =>
  raw !== null && typeof raw === "object" ? raw as Row : {};
const strings = (raw: unknown): string[] =>
  Array.isArray(raw) ? raw.filter((v): v is string => typeof v === "string") : [];

/** The allergen and diet keys a share or a profile's `allergenPreferences` holds. */
export function keysOf(source: unknown): string[] {
  const s = asRow(source);
  return [...strings(s.trackedAllergens), ...strings(s.trackedDietary)];
}

/** The keys [before] holds that [after] does not. */
export function removedKeys(before: unknown, after: unknown): Set<string> {
  const kept = new Set(keysOf(after));
  return new Set(keysOf(before).filter((key) => !kept.has(key)));
}

/**
 * A renewed consent is a delete followed by a create, so a deleted share is
 * given this long to come back before what it explained is judged.
 */
export const RENEWAL_WAIT_MS = 10_000;

export type Wait = (ms: number) => Promise<void>;
export const realWait: Wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

/**
 * The collections, beside the household itself, that say what its people avoid.
 * `week-reason-wiring.test.ts` requires a trigger for each, so that a need that
 * goes away also goes out of the weeks.
 */
export const NEED_SOURCES = {
  shares: Collections.householdAllergenShares,
  diners: Collections.dinerProfiles,
} as const;

/** Anything that can say whether it holds a key. */
export type KeySet = Pick<ReadonlySet<string>, "has">;

/** What people still avoid. */
export interface HeldKeys {
  allergens: ReadonlySet<string>;
  diets: ReadonlySet<string>;
}

/**
 * What the people of [householdId] avoid, with its current members. A read
 * that fails throws: what could not be read is never "nobody has it".
 */
export async function heldInHousehold(
  db: Firestore,
  householdId: string,
): Promise<{ held: HeldKeys; members: Set<string> }> {
  const byHousehold = (name: string) =>
    db.collection(name).where("householdId", "==", householdId).get();
  const [household, shares, diners] = await Promise.all([
    db.collection(Collections.households).doc(householdId).get(),
    byHousehold(NEED_SOURCES.shares),
    byHousehold(NEED_SOURCES.diners),
  ]);
  const members = new Set(strings(household.data()?.memberUserIds));
  // Whatever consent version a share carries: a choice kept too long is a
  // smaller fault than another person's choice taken away.
  const sources = [
    ...shares.docs.map((d) => d.data()).filter((d) => members.has(d.userId)),
    ...diners.docs.map((d) => asRow(d.data().allergenPreferences)),
  ];
  return {
    held: {
      allergens: new Set(sources.flatMap((s) => strings(s.trackedAllergens))),
      diets: new Set(sources.flatMap((s) => strings(s.trackedDietary))),
    },
    members,
  };
}

/** Those of [keys] that [held] does not have. */
export function keysNotHeld(keys: ReadonlySet<string>, held: HeldKeys): Set<string> {
  return new Set([...keys].filter((k) => !held.allergens.has(k) && !held.diets.has(k)));
}

/** The diets among `PartyNeeds.keys` (lib/models/menu/week_parties.dart). */
const PARTY_DIETS: ReadonlySet<string> = new Set(["vegetarisk", "vegansk"]);

/**
 * What the guests need of the dish a [row] of [week] is on: a middag, a
 * party's other dishes included, on a day that is not over.
 */
function guestNeeds(week: DocumentData, weekId: string, row: unknown, today: string): string[] {
  if (typeof week.partyNeeds !== "string") return [];
  const dish = dishOf(week, row);
  if (dish === undefined || (dish.slot !== "middag" && dish.course == null)) return [];
  const coming = withoutPassedNeeds(week.partyNeeds, mondayOfWeekId(weekId), today) ?? week.partyNeeds;
  return coming.split(";")
    .map((part) => part.split(":"))
    .filter(([day]) => day.trim() === dish.day)
    .flatMap(([, needs]) => (needs ?? "").split(",").map((n) => n.trim()))
    .filter((n) => n !== "");
}

function dishOf(week: DocumentData, row: unknown): Row | undefined {
  return (Array.isArray(week.entries) ? week.entries : [])
    .map(asRow).find((e) => e.id === asRow(row).entryId);
}

function rowsOf(week: DocumentData | undefined): unknown[] {
  return Array.isArray(week?.variants) ? week.variants : [];
}

/** Whether [row]'s reason is one of [gone]. */
function names(row: unknown, gone: KeySet): boolean {
  const reason = asRow(row).reasonKey;
  return typeof reason === "string" && gone.has(reason);
}

/**
 * The rows of a person's OWN week without the reasons in [gone], or null when
 * none names one. The food stays as it was chosen, since this week takes a
 * choice without a reason, at a party too. A swap on somebody's own portion is
 * found by its reason, so it goes whole, once no guest at its dish needs it.
 */
export function ownRowsWithoutReasons(
  week: DocumentData, weekId: string, gone: KeySet, now: Date,
): unknown[] | null {
  const today = stockholmDay(now);
  let changed = false;
  const kept: unknown[] = [];
  for (const row of rowsOf(week)) {
    const portion = asRow(row).kind === "portionSwap";
    if (!names(row, gone) || (portion &&
      guestNeeds(week, weekId, row, today).includes(String(asRow(row).reasonKey)))) {
      kept.push(row);
      continue;
    }
    changed = true;
    if (!portion) kept.push({ ...asRow(row), reasonKey: null });
  }
  return changed ? kept : null;
}

/**
 * The key someone still avoids that [variant] also serves on its recipe, or
 * null. A choice stores only the first key it was made for, so margarine
 * picked for two people names one of them; when that one goes, the other still
 * needs it. A key counts under the app's own conditions
 * (`HouseholdChoiceVerdict.forEntry`): the rest of the recipe is free of it,
 * another alternative on the line may carry it, and the chosen one does not.
 * The household's needs are tried before [guests]', which are over with the day.
 *
 * With [swapped] another row of the dish is swapped, and the recipe as written
 * does not say what the rest of it is free of. The choice is then kept; the app,
 * which judges the dish as it is cooked, corrects the key at its next save.
 * Pure.
 */
export function keyStillServed(
  recipe: DocumentData | undefined,
  variant: unknown,
  held: HeldKeys,
  guests: readonly string[] = [],
  swapped = false,
): string | null {
  const row = asRow(variant);
  const choices = asRow(asRow(asRow(recipe?.core).tagResult).lineChoices);
  const line = (Array.isArray(choices.lines) ? choices.lines : [])
    .map(asRow)
    .find((l) => l.index === row.ingredientIndex && l.hash === row.lineHash);
  const alternatives = Array.isArray(line?.alternatives) ? line.alternatives.map(asRow) : [];
  const chosen = alternatives.find((a) => a.name === row.chosen && a.known === true);
  if (chosen === undefined) return null;
  const first = (
    keys: Iterable<string>, field: "allergens" | "diets", free: string[],
  ): string | undefined => [...keys].sort().find((key) =>
    (swapped || free.includes(key)) &&
    !strings(chosen[field]).includes(key) &&
    alternatives.some((a) => a.known !== true || strings(a[field]).includes(key)));
  const firstOf = (allergens: Iterable<string>, diets: Iterable<string>) =>
    first(allergens, "allergens", strings(choices.freeAllergens)) ??
    first(diets, "diets", strings(choices.freeDiets));
  return firstOf(held.allergens, held.diets) ??
    firstOf(guests.filter((n) => !PARTY_DIETS.has(n)), guests.filter((n) => PARTY_DIETS.has(n))) ??
    null;
}

/** The reasons to take out of a household's weeks, and who is still there. */
export interface HouseholdReasons {
  gone: KeySet;
  held: HeldKeys;
  members: ReadonlySet<string>;
}

/**
 * The rows of a household's week without the reasons in [gone], or null when
 * nothing changes. Reads the recipe of each choice it judges through [tx], so
 * it runs before the transaction writes.
 */
export async function householdRowsWithoutReasons(
  db: Firestore,
  tx: Transaction,
  week: DocumentData,
  weekId: string,
  { gone, held, members }: HouseholdReasons,
  today: string,
): Promise<unknown[] | null> {
  const rows = rowsOf(week);
  const kept = await Promise.all(rows.map(async (row) => {
    if (!names(row, gone)) return row;
    const { kind, entryId, reasonKey: reason } = asRow(row);
    // Without its swap (BUT-2488) the dish would be judged as the recipe is
    // written, so only the reason goes. A row that says no kind counts as a
    // choice, as in `firestore.rules`.
    if (typeof kind === "string" && kind !== "choice" && kind !== "portionSwap") {
      return { ...asRow(row), reasonKey: null };
    }
    const guests = guestNeeds(week, weekId, row, today);
    const forGuests = guests.includes(String(reason));
    // A swap on somebody's own portion is found by its reason: with nobody
    // left who has the need there is nobody to cook it for.
    if (kind === "portionSwap") return forGuests ? row : null;
    const { recipeOwnerId, recipeId } = dishOf(week, row) ?? {};
    // `recipeOwnerId` is client-written: only a member's recipe is read.
    const recipe = typeof recipeOwnerId === "string" && members.has(recipeOwnerId) &&
      isValidDocId(recipeId) ?
      (await tx.get(db.collection(Collections.users).doc(recipeOwnerId)
        .collection(Collections.recipes).doc(recipeId))).data() :
      undefined;
    const swapped = rows.map(asRow).some((r) =>
      r.entryId === entryId && typeof r.kind === "string" && r.kind !== "choice");
    const reasonKey = keyStillServed(recipe, row, held, forGuests ? [] : guests, swapped);
    if (reasonKey === null) return forGuests ? row : null;
    return { ...asRow(row), reasonKey };
  }));
  return kept.every((row, i) => row === rows[i]) ? null : kept.filter((row) => row !== null);
}

/** The `update()` fields that store [rows] on [week] as a revision of its own. */
export function rowsPatch(week: DocumentData, rows: unknown[]): Record<string, unknown> {
  return {
    variants: rows.length > 0 ? rows : FieldValue.delete(),
    revId: randomUUID(),
    baseRevId: typeof week.revId === "string" ? week.revId : FieldValue.delete(),
  };
}

async function scrubWeekReasons(
  db: Firestore,
  ref: DocumentReference,
  weekId: string,
  reasons: HouseholdReasons,
  today: string,
): Promise<boolean> {
  return db.runTransaction(async (tx) => {
    const week = (await tx.get(ref)).data();
    if (week === undefined) return false;
    const rows = await householdRowsWithoutReasons(db, tx, week, weekId, reasons, today);
    if (rows === null) return false;
    tx.update(ref, rowsPatch(week, rows));
    return true;
  });
}

const STEP = "reasons in household weeks";

/**
 * Takes the reasons in [keys] that nobody in [householdId] has any more out of
 * its weeks. A choice that serves another key still held stays, named after
 * that key instead. A household week refuses a choice without a reason, so one
 * that serves nobody goes. One week that fails does not stop the older ones;
 * the first failure is thrown at the end.
 */
export async function scrubReasonsFromHouseholdWeeks(
  db: Firestore,
  householdId: string,
  keys: ReadonlySet<string>,
  options: { budget?: TimeBudget; now?: Date } = {},
): Promise<WeekScrubCount> {
  if (keys.size === 0) return { scanned: 0, changed: 0 };
  const today = stockholmDay(options.now ?? new Date());
  let scanned = 0;
  let changed = 0;
  let failure: ScrubStepError | undefined;
  try {
    const { held, members } = await heldInHousehold(db, householdId);
    const gone = keysNotHeld(keys, held);
    if (gone.size === 0) return { scanned, changed };
    const weeks = db.collection(Collections.households).doc(householdId)
      .collection(Collections.householdWeeks);
    let last: QueryDocumentSnapshot | undefined;
    while (scanned < WEEK_SCAN_CAP) {
      if (!budgetLeft(options.budget)) throw ScrubStepError.outOfTime(STEP);
      let query = weeks.orderBy(FieldPath.documentId(), "desc");
      if (last !== undefined) query = query.startAfter(last);
      const page = await query.limit(WEEK_PAGE_SIZE).get();
      scanned += page.size;
      for (const doc of page.docs) {
        if (!rowsOf(doc.data()).some((row) => names(row, gone))) continue;
        if (!budgetLeft(options.budget)) throw ScrubStepError.outOfTime(STEP);
        try {
          if (await scrubWeekReasons(db, doc.ref, doc.id, { gone, held, members }, today)) changed++;
        } catch (err) {
          failure ??= ScrubStepError.from(STEP, err);
        }
      }
      if (page.size < WEEK_PAGE_SIZE) break;
      last = page.docs[page.docs.length - 1];
    }
  } catch (err) {
    throw ScrubStepError.from(STEP, err);
  }
  if (scanned >= WEEK_SCAN_CAP) {
    logger.warn("[week-reason-scrub] household week scan reached its cap", {
      household: hashUid(householdId),
      cap: WEEK_SCAN_CAP,
    });
  }
  if (failure !== undefined) throw failure;
  return { scanned, changed };
}
