/**
 * Taking people who are gone out of a week's role fields: the household's
 * weeks (`households/{hid}/weeks`) and people's own (`weekly_menu_plans`).
 * Both store the same fields.
 *
 * Only ids that are named are removed, never "everyone not on the list", and
 * the numbers follow only an id that is removed in the same transaction, so a
 * repeated run or a second delivery of the same event lowers nothing twice.
 *
 * A changed week gets a new `revId` with the old one in `baseRevId`, so an app
 * holding the week from before is refused rather than writing the id back.
 * `updatedAt` is left alone: the handover of a household's week reads it to
 * decide whether a person's own week may be replaced (`mayWriteOver`).
 *
 * This file imports nothing from the triggers that use it.
 */

import { logger } from "firebase-functions/logger";
import {
  DocumentData,
  DocumentReference,
  FieldPath,
  FieldValue,
  Firestore,
  Query,
  QueryDocumentSnapshot,
} from "firebase-admin/firestore";
import { randomUUID } from "crypto";
import { Collections } from "../shared/collections";
import { hashUid } from "../shared/hash-uid";

export const WEEK_PAGE_SIZE = 50;
/** About twenty years of weeks; an owner holding more is planted. */
export const WEEK_SCAN_CAP = 1000;

/** `isValidEaterCount` in the app, which ignores a stored count outside it. */
const MAX_EATER_COUNT = 20;

type Row = Record<string, unknown>;

function isMap(value: unknown): value is Row {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

/** [ids] without the strings in [gone]; anything else is kept. */
function without(ids: unknown[], gone: ReadonlySet<string>): unknown[] {
  return ids.filter((id) => !(typeof id === "string" && gone.has(id)));
}

export interface WeekScrubPatch {
  presenceBySlot?: Record<string, unknown>;
  awayBySlot?: Record<string, unknown>;
  usualEaters?: Record<string, unknown>;
  lunchboxes?: Record<string, unknown>;
  eaterCounts?: Record<string, unknown>;
  /** `entries` without the departed's `changedBy`/`changedAt` pairs. */
  entries?: unknown[];
  /** What [WeekScrubOptions.rewriteVariants] made of them; may be empty. */
  variants?: unknown[];
  /** Set when `lastChangedBy` names one of the departed. */
  removeLastChanged?: true;
  revId: string;
  /** The stored `revId`, or null when the week had none. */
  baseRevId: string | null;
}

/**
 * [entry] without its `changedBy`/`changedAt` pair when `changedBy` is one of
 * [gone], and without `cookId` (hushållet del 7, who cooks the dish) when it
 * is one of [gone]; null when it names neither. A cook who no longer lives in
 * the household is not planned to cook there, whereas `proposedBy` stays
 * until erasure. Anything not a map is not an entry the app wrote and is left
 * alone.
 */
export function withoutDepartedMarksOf(
  entry: unknown,
  gone: ReadonlySet<string>,
): Record<string, unknown> | null {
  if (entry === null || typeof entry !== "object" || Array.isArray(entry)) {
    return null;
  }
  const e = entry as Record<string, unknown>;
  const stamp = typeof e.changedBy === "string" && gone.has(e.changedBy);
  const cook = typeof e.cookId === "string" && gone.has(e.cookId);
  if (!stamp && !cook) return null;
  const out = { ...e };
  if (stamp) {
    delete out.changedBy;
    delete out.changedAt;
  }
  if (cook) delete out.cookId;
  return out;
}

/**
 * `entries` without [gone]'s change stamps and cook marks, or null when none
 * names them.
 */
function scrubEntryStamps(raw: unknown, gone: ReadonlySet<string>): unknown[] | null {
  if (!Array.isArray(raw)) return null;
  let changed = false;
  const out = raw.map((e) => {
    const scrubbed = withoutDepartedMarksOf(e, gone);
    if (scrubbed === null) return e;
    changed = true;
    return scrubbed;
  });
  return changed ? out : null;
}

/** The `update()` fields that remove a week's `lastChanged*` pair. */
export function lastChangedDeletes(): Record<string, FieldValue> {
  return {
    lastChangedBy: FieldValue.delete(),
    lastChangedAt: FieldValue.delete(),
  };
}

/**
 * `{day: {slot: [uid]}}` without [departed]. Null when nothing was removed.
 * Anything that is not that shape is kept as it is.
 *
 * An emptied list stays empty: it says nobody eats there, where a missing slot
 * would fall back to everyone. With [dropEmptied] the slot goes instead: in
 * `usualEaters` nobody chose that no one eats.
 */
function scrubSlotMemberMap(
  raw: unknown,
  departed: ReadonlySet<string>,
  dropEmptied = false,
): Record<string, unknown> | null {
  if (raw === null || typeof raw !== "object" || Array.isArray(raw)) {
    return null;
  }
  let changed = false;
  const out: Record<string, unknown> = {};
  for (const [day, bySlot] of Object.entries(raw as Record<string, unknown>)) {
    if (bySlot === null || typeof bySlot !== "object" || Array.isArray(bySlot)) {
      out[day] = bySlot;
      continue;
    }
    const slots: Record<string, unknown> = {};
    for (const [slot, ids] of Object.entries(bySlot as Record<string, unknown>)) {
      if (!Array.isArray(ids)) {
        slots[slot] = ids;
        continue;
      }
      const kept = without(ids, departed);
      if (kept.length !== ids.length) changed = true;
      if (dropEmptied && kept.length === 0 && ids.length > 0) continue;
      slots[slot] = kept;
    }
    out[day] = slots;
  }
  return changed ? out : null;
}

/**
 * The week's `lunchboxes` with [gone] out of every `takerIds`, or null when
 * none names them. The number of boxes follows the takers, at least one.
 *
 * Kept as they are but for the takers: a box from the fridge or freezer
 * (`mealBoxId`), whose number is mirrored in that box's `takes`, and a
 * leftover evening (`dinner`), whose number the app works out from the recipe
 * and the reheating, which this code does not have.
 *
 * Any other box is removed when nobody is left to take it: an empty list reads
 * as "not said", so the food would still be bought (BUT-2729, a default taken).
 */
function scrubLunchboxes(
  raw: unknown,
  gone: ReadonlySet<string>,
): Row | null {
  if (!isMap(raw)) return null;
  let changed = false;
  const out: Row = {};
  for (const [key, box] of Object.entries(raw)) {
    if (!isMap(box) || !Array.isArray(box.takerIds)) {
      out[key] = box;
      continue;
    }
    const takerIds = without(box.takerIds, gone);
    const removed = box.takerIds.length - takerIds.length;
    if (removed === 0) {
      out[key] = box;
      continue;
    }
    changed = true;
    if (box.mealBoxId != null || box.dinner != null) {
      out[key] = { ...box, takerIds };
    } else if (takerIds.length > 0) {
      out[key] = {
        ...box,
        ...(typeof box.portions === "number"
          ? { portions: Math.max(1, box.portions - removed) }
          : {}),
        takerIds,
      };
    }
  }
  return changed ? out : null;
}

/**
 * The week's `eaterCounts` lowered by one for each of [gone] who was ticked
 * at that meal, or null when no count changes. A count that reaches zero is
 * removed, and so is a day left without counts.
 *
 * A meal without a list of who eats is left alone: there the number is one
 * somebody typed (BUT-2729, a default taken). A count above the number ticked
 * stays above it, since the app then checks the meal for the whole household.
 */
function scrubEaterCounts(
  raw: unknown,
  presenceBySlot: unknown,
  gone: ReadonlySet<string>,
): Row | null {
  if (!isMap(raw) || !isMap(presenceBySlot)) return null;
  let changed = false;
  const out: Row = {};
  for (const [day, counts] of Object.entries(raw)) {
    const presence = presenceBySlot[day];
    if (!isMap(counts) || !isMap(presence)) {
      out[day] = counts;
      continue;
    }
    const slots: Row = {};
    for (const [slot, count] of Object.entries(counts)) {
      const ids = presence[slot];
      const removed = Array.isArray(ids) ? ids.length - without(ids, gone).length : 0;
      if (
        removed === 0 || typeof count !== "number" || !Number.isInteger(count) ||
        count < 1 || count > MAX_EATER_COUNT
      ) {
        slots[slot] = count;
        continue;
      }
      changed = true;
      if (count > removed) slots[slot] = count - removed;
    }
    if (Object.keys(slots).length > 0 || Object.keys(counts).length === 0) {
      out[day] = slots;
    }
  }
  return changed ? out : null;
}

export interface WeekScrubOptions {
  /**
   * Leaves `entries` and `lastChanged*` alone. For a diner profile: a child
   * named as cook stays on the dish as long as the week exists (H-86).
   */
  keepMarks?: boolean;
  /**
   * The week's `variants` as they are to be, or null to leave them; [weekId]
   * is the document's id. In the same write as the people (BUT-2740).
   */
  rewriteVariants?: (week: DocumentData, weekId: string) => unknown[] | null;
}

/**
 * The write that takes [departed] out of [week]'s role fields, the numbers
 * that follow them, and its change stamps, or null when nothing changes. Pure:
 * [mintRevId] supplies the new `revId`.
 */
export function planDepartedWeekScrub(
  week: DocumentData | undefined,
  departed: ReadonlySet<string>,
  mintRevId: () => string = randomUUID,
  options: WeekScrubOptions = {},
  weekId = "",
): WeekScrubPatch | null {
  if (week === undefined) return null;
  const variants = options.rewriteVariants?.(week, weekId) ?? null;
  if (departed.size === 0 && variants === null) return null;
  const presenceBySlot = scrubSlotMemberMap(week.presenceBySlot, departed);
  const awayBySlot = scrubSlotMemberMap(week.awayBySlot, departed);
  const usualEaters = scrubSlotMemberMap(week.usualEaters, departed, true);
  const lunchboxes = scrubLunchboxes(week.lunchboxes, departed);
  // A count changes only with a name in `presenceBySlot`, so it never makes a
  // patch of its own.
  const eaterCounts =
    scrubEaterCounts(week.eaterCounts, week.presenceBySlot, departed);
  const keepMarks = options.keepMarks === true;
  const entries = keepMarks ? null : scrubEntryStamps(week.entries, departed);
  const removeLastChanged = !keepMarks && typeof week.lastChangedBy === "string" &&
    departed.has(week.lastChangedBy);
  if (
    presenceBySlot === null && awayBySlot === null && usualEaters === null &&
    lunchboxes === null && entries === null && variants === null && !removeLastChanged
  ) {
    return null;
  }
  return {
    ...(presenceBySlot !== null ? { presenceBySlot } : {}),
    ...(awayBySlot !== null ? { awayBySlot } : {}),
    ...(usualEaters !== null ? { usualEaters } : {}),
    ...(lunchboxes !== null ? { lunchboxes } : {}),
    ...(eaterCounts !== null ? { eaterCounts } : {}),
    ...(entries !== null ? { entries } : {}),
    ...(variants !== null ? { variants } : {}),
    ...(removeLastChanged ? { removeLastChanged: true as const } : {}),
    revId: mintRevId(),
    baseRevId: typeof week.revId === "string" ? week.revId : null,
  };
}

/** When a run must stop by itself, before the platform kills it. */
export interface TimeBudget {
  endsAtMs: number;
  clock: () => number;
}

export function budgetLeft(budget: TimeBudget | undefined): boolean {
  return budget === undefined || budget.clock() < budget.endsAtMs;
}

/**
 * A step of a scrub that did not finish. Says which step and why, and nothing
 * else: a Firestore error's message holds the document's path, which for a
 * person's own week is their account id (BUT-2512).
 */
export class ScrubStepError extends Error {
  constructor(step: string, readonly reason: string) {
    super(`${step} did not finish (${reason})`);
    this.name = "ScrubStepError";
  }

  /** [err] under [step]'s name; one that is already safe is kept. */
  static from(step: string, err: unknown): ScrubStepError {
    if (err instanceof ScrubStepError) return err;
    const code = (err as { code?: unknown } | null)?.code;
    return new ScrubStepError(
      step,
      `code ${typeof code === "number" || typeof code === "string" ? code : "unknown"}`,
    );
  }

  static outOfTime(step: string): ScrubStepError {
    return new ScrubStepError(step, "out of time");
  }
}

export interface WeekScrubCount {
  scanned: number;
  changed: number;
}

/**
 * Takes [gone] out of the week at [ref], planned from what the transaction
 * reads. `update()`, so a week deleted meanwhile is not created again.
 */
async function scrubWeek(
  db: Firestore,
  ref: DocumentReference,
  gone: ReadonlySet<string>,
  options: WeekScrubOptions,
): Promise<boolean> {
  return db.runTransaction(async (tx) => {
    const fresh = await tx.get(ref);
    const patch = planDepartedWeekScrub(fresh.data(), gone, randomUUID, options, ref.id);
    if (!fresh.exists || patch === null) return false;
    const { removeLastChanged, baseRevId, ...fields } = patch;
    tx.update(ref, {
      ...fields,
      ...(fields.variants?.length === 0 ? { variants: FieldValue.delete() } : {}),
      baseRevId: baseRevId ?? FieldValue.delete(),
      ...(removeLastChanged ? lastChangedDeletes() : {}),
    });
    return true;
  });
}

/**
 * Takes [gone] out of the first [WEEK_SCAN_CAP] weeks of [weeks], a query
 * ordered by document id, a page at a time. A week is re-read in its
 * transaction only when the page shows it names one of them. A week that
 * cannot be written does not stop the others; the run throws at the end, and
 * a repeated one finds the finished weeks with nothing to write.
 */
export async function scrubWeekPages(
  db: Firestore,
  weeks: Query,
  gone: ReadonlySet<string>,
  step: string,
  options: WeekScrubOptions & { budget?: TimeBudget } = {},
): Promise<WeekScrubCount & { capped: boolean }> {
  let scanned = 0;
  let changed = 0;
  let failure: ScrubStepError | undefined;
  let last: QueryDocumentSnapshot | undefined;
  while (scanned < WEEK_SCAN_CAP) {
    if (!budgetLeft(options.budget)) throw ScrubStepError.outOfTime(step);
    const want = Math.min(WEEK_PAGE_SIZE, WEEK_SCAN_CAP - scanned);
    let page;
    try {
      page = await (last === undefined ? weeks : weeks.startAfter(last))
        .limit(want).get();
    } catch (err) {
      throw ScrubStepError.from(step, err);
    }
    scanned += page.size;
    for (const doc of page.docs) {
      if (planDepartedWeekScrub(doc.data(), gone, randomUUID, options, doc.id) === null) {
        continue;
      }
      if (!budgetLeft(options.budget)) throw ScrubStepError.outOfTime(step);
      try {
        if (await scrubWeek(db, doc.ref, gone, options)) changed++;
      } catch (err) {
        failure ??= ScrubStepError.from(step, err);
      }
    }
    if (page.size < want) break;
    last = page.docs[page.docs.length - 1];
  }
  if (failure !== undefined) throw failure;
  return { scanned, changed, capped: scanned >= WEEK_SCAN_CAP };
}

/** Takes [departed] out of the newest [WEEK_SCAN_CAP] weeks of [householdId]. */
export async function scrubDepartedFromWeeks(
  db: Firestore,
  householdId: string,
  departed: string[],
  options: WeekScrubOptions & { budget?: TimeBudget } = {},
): Promise<WeekScrubCount> {
  if (departed.length === 0) return { scanned: 0, changed: 0 };
  const weeks = db.collection(Collections.households).doc(householdId)
    .collection(Collections.householdWeeks)
    .orderBy(FieldPath.documentId(), "desc");
  const { scanned, changed, capped } = await scrubWeekPages(
    db, weeks, new Set(departed), "household weeks", options);
  if (capped) {
    logger.warn("[week-people-scrub] household week scan reached its cap", {
      household: hashUid(householdId),
      cap: WEEK_SCAN_CAP,
    });
  }
  return { scanned, changed };
}
