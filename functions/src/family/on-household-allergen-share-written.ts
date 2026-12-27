/**
 * Hushållet, H-84: when a member stops sharing an allergen or a diet with the
 * household, the choices its week made for that key go at once.
 *
 * Every way out of a household deletes the member's share, so this one
 * trigger also covers leaving. A week's choice (`variants[].reasonKey`)
 * names an allergen or diet key and no person, so a choice stays as long as
 * another member's share or a diner profile in the household holds a key it
 * serves. A swap stays whatever happens and only loses its key.
 *
 * The key is health data: it is never logged.
 *
 * Region: inherits europe-west1 via `setGlobalOptions` in index.ts.
 */

import { randomUUID } from "crypto";
import { onDocumentWritten } from "firebase-functions/v2/firestore";
import { logger } from "firebase-functions/logger";
import {
  DocumentData, FieldPath, FieldValue, Firestore, QueryDocumentSnapshot, getFirestore,
} from "firebase-admin/firestore";
import { Collections } from "../shared/collections";
import { isValidDocId } from "../shared/valid-doc-id";
import { WEEK_PAGE_SIZE, WEEK_SCAN_CAP } from "./on-household-written";

/**
 * A renewed consent is a delete followed by a create, so a deleted share is
 * given this long to come back before its choices are judged.
 */
export const RENEWAL_WAIT_MS = 10_000;

function keysOf(share: DocumentData | undefined): string[] {
  return [...strings(share?.trackedAllergens), ...strings(share?.trackedDietary)];
}

/** The allergen and diet keys [before] shares that [after] does not. Pure. */
export function removedShareKeys(
  before: DocumentData | undefined,
  after: DocumentData | undefined,
): Set<string> {
  const kept = new Set(keysOf(after));
  return new Set(keysOf(before).filter((key) => !kept.has(key)));
}

/** What the household's people still avoid. */
export interface HeldKeys {
  allergens: ReadonlySet<string>;
  diets: ReadonlySet<string>;
}

type Row = Record<string, unknown>;

const asRow = (raw: unknown): Row =>
  raw !== null && typeof raw === "object" ? raw as Row : {};
const strings = (raw: unknown): string[] =>
  Array.isArray(raw) ? raw.filter((v): v is string => typeof v === "string") : [];
const isOneOf = (row: unknown, keys: ReadonlySet<string>): boolean => {
  const reason = asRow(row).reasonKey;
  return typeof reason === "string" && keys.has(reason);
};

/**
 * The key someone in the household still avoids that [variant] also serves on
 * its recipe, or null. A choice stores only the first key it was made for, so
 * margarine picked for two people names one of them; when that one goes, the
 * other still needs it. A key counts under the app's own conditions
 * (`HouseholdChoiceVerdict.forEntry`): the rest of the recipe is free of it,
 * another alternative on the line may carry it, and the chosen one does not.
 * Pure.
 */
export function keyStillServed(
  recipe: DocumentData | undefined,
  variant: unknown,
  held: HeldKeys,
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
    keys: ReadonlySet<string>, field: "allergens" | "diets", free: string[],
  ): string | undefined => [...keys].sort().find((key) =>
    free.includes(key) &&
    !strings(chosen[field]).includes(key) &&
    alternatives.some((a) => a.known !== true || strings(a[field]).includes(key)));
  return first(held.allergens, "allergens", strings(choices.freeAllergens)) ??
    first(held.diets, "diets", strings(choices.freeDiets)) ?? null;
}

/** Those of [keys] nobody in the household holds, and what is still held. */
async function keysNobodyHolds(
  db: Firestore,
  householdId: string,
  keys: Set<string>,
): Promise<{ gone: Set<string>; held: HeldKeys; members: Set<string> }> {
  const byHousehold = (name: string) =>
    db.collection(name).where("householdId", "==", householdId).get();
  const [household, shares, diners] = await Promise.all([
    db.collection(Collections.households).doc(householdId).get(),
    byHousehold(Collections.householdAllergenShares),
    byHousehold(Collections.dinerProfiles),
  ]);
  const members = new Set(strings(household.data()?.memberUserIds));
  // Whatever consent version a share carries: a choice kept too long is a
  // smaller fault than another person's choice taken away.
  const sources = [
    ...shares.docs.map((d) => d.data()).filter((d) => members.has(d.userId)),
    ...diners.docs.map((d) => asRow(d.data().allergenPreferences)),
  ];
  const held = {
    allergens: new Set(sources.flatMap((s) => strings(s.trackedAllergens))),
    diets: new Set(sources.flatMap((s) => strings(s.trackedDietary))),
  };
  const gone = new Set([...keys].filter((k) => !held.allergens.has(k) && !held.diets.has(k)));
  return { gone, held, members };
}

function hasChoiceFor(week: DocumentData | undefined, keys: ReadonlySet<string>): boolean {
  return Array.isArray(week?.variants) && week.variants.some((row) => isOneOf(row, keys));
}

/**
 * Takes the choices made for the [gone] keys out of the household's weeks. One
 * that serves another key still held stays, named after that key instead.
 */
async function scrubChoices(
  db: Firestore,
  householdId: string,
  { gone, held, members }: { gone: Set<string>; held: HeldKeys; members: Set<string> },
): Promise<{ scanned: number; changed: number }> {
  const weeks = db.collection(Collections.households).doc(householdId)
    .collection(Collections.householdWeeks);
  let scanned = 0;
  let changed = 0;
  let last: QueryDocumentSnapshot | undefined;
  while (scanned < WEEK_SCAN_CAP) {
    let query = weeks.orderBy(FieldPath.documentId(), "desc");
    if (last !== undefined) query = query.startAfter(last);
    const page = await query.limit(WEEK_PAGE_SIZE).get();
    scanned += page.size;
    for (const doc of page.docs) {
      if (!hasChoiceFor(doc.data(), gone)) continue;
      const wrote = await db.runTransaction(async (tx) => {
        const week = (await tx.get(doc.ref)).data();
        if (!hasChoiceFor(week, gone)) return false;
        const rows = week?.variants as unknown[];
        const kept = (await Promise.all(rows.map(async (row) => {
          if (!isOneOf(row, gone)) return row;
          // Without its swap (BUT-2488) the dish would be judged as the
          // recipe is written, so only the reason goes. A row that says no
          // kind counts as a choice, as in `firestore.rules`.
          const { kind } = asRow(row);
          // A swap on somebody's own portion is found by its reason: with
          // nobody left who has the need there is nobody to cook it for.
          if (kind === "portionSwap") return null;
          if (typeof kind === "string" && kind !== "choice") return { ...asRow(row), reasonKey: null };
          const dish = (Array.isArray(week?.entries) ? week.entries : [])
            .map(asRow).find((e) => e.id === asRow(row).entryId);
          const { recipeOwnerId, recipeId } = dish ?? {};
          // `recipeOwnerId` is client-written: only a member's recipe is read.
          if (typeof recipeOwnerId !== "string" || !members.has(recipeOwnerId) ||
            !isValidDocId(recipeId)) return null;
          const recipe = await tx.get(
            db.collection(Collections.users).doc(recipeOwnerId)
              .collection(Collections.recipes).doc(recipeId));
          const reasonKey = keyStillServed(recipe.data(), row, held);
          return reasonKey === null ? null : { ...asRow(row), reasonKey };
        }))).filter((row) => row !== null);
        tx.update(doc.ref, {
          variants: kept.length > 0 ? kept : FieldValue.delete(),
          revId: randomUUID(),
          baseRevId: typeof week?.revId === "string" ? week.revId : FieldValue.delete(),
        });
        return true;
      });
      if (wrote) changed++;
    }
    if (page.size < WEEK_PAGE_SIZE) break;
    last = page.docs[page.docs.length - 1];
  }
  if (scanned >= WEEK_SCAN_CAP) {
    logger.warn("[onHouseholdAllergenShareWritten] week scan reached its cap", {
      householdId,
      cap: WEEK_SCAN_CAP,
    });
  }
  return { scanned, changed };
}

/** Dependency-injected core, exposed for tests. */
export async function handleHouseholdAllergenShareWritten(
  db: Firestore,
  before: DocumentData | undefined,
  after: DocumentData | undefined,
  wait: (ms: number) => Promise<void> = (ms) =>
    new Promise((resolve) => setTimeout(resolve, ms)),
): Promise<void> {
  const removed = removedShareKeys(before, after);
  const householdId = before?.householdId;
  if (removed.size === 0 || !isValidDocId(householdId)) return;
  if (after === undefined) await wait(RENEWAL_WAIT_MS);
  const judged = await keysNobodyHolds(db, householdId, removed);
  if (judged.gone.size === 0) return;
  const { scanned, changed } = await scrubChoices(db, householdId, judged);
  logger.info("[onHouseholdAllergenShareWritten] choices no one needs removed", {
    householdId,
    scanned,
    changed,
  });
}

export const onHouseholdAllergenShareWritten = onDocumentWritten(
  {
    document: `${Collections.householdAllergenShares}/{shareId}`,
    // A dropped event would leave the key on the household's week.
    retry: true,
    timeoutSeconds: 300,
  },
  async (event) => {
    await handleHouseholdAllergenShareWritten(
      getFirestore(),
      event.data?.before?.exists ? event.data.before.data() : undefined,
      event.data?.after?.exists ? event.data.after.data() : undefined,
    );
  },
);
