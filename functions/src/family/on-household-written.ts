/**
 * Hushållet del 1 (vägval 3 and 4): keeps a household's weeks
 * (`households/{hid}/weeks`) in step with the household document, whoever
 * wrote it: `onHouseholdGroupWritten`, `handOverGroup`, the account cascade or
 * any future server writer.
 *
 * - The household is deleted: every collection in `HOUSEHOLD_SUBCOLLECTIONS`
 *   is deleted with it, and the chat it was linked to loses the link. A
 *   member who leaves takes nothing from the list, pantry or meal boxes
 *   (del 4).
 * - A member is no longer in `memberUserIds`: they are taken out of every
 *   week's role fields (`presenceBySlot`, `awayBySlot`, `usualEaters`, the
 *   lunchboxes' `takerIds`), since they no longer eat in this household, and out of its
 *   change stamps (`entries[].changedBy`/`changedAt`, `lastChangedBy`/
 *   `lastChangedAt`) in the same write. Their name on a dish (`proposedBy`,
 *   `votedInBy`) and in `contributorUserIds` stays, as in a group's weeks
 *   (BUT-1971, Malin 2026-08-30). Their keys in `pantryMergedBy` and
 *   `mealBoxesMergedBy` come off the household, and they come out of its usual
 *   weeks (`usual-weeks-scrub.ts`). On the household's dish
 *   wishes their name does come off, unlike on a week's dishes, and wishes
 *   for their own recipes are deleted, since those recipes leave the
 *   household (`household-dish-wish-scrub.ts`). Their own trip in the
 *   household (`household_away/{uid}`, del 5b) is deleted.
 * - Members change (del 3a): every recipe grant naming the household takes
 *   its readers from the new members, and a leaver's own recipes leave it.
 *   A deleted household is taken out of every grant.
 * - Members change (del 3b): every owner in the household's
 *   `recipeSharerIds` gets their share's readers from the new members, and a
 *   leaver stops sharing with it (`household-recipe-share-store.ts`).
 *
 * - The household week stops applying to a member (del 5a): they get its
 *   dishes for this and coming weeks as their own week
 *   (`household-week-handover.ts`).
 *
 * Who departed is read from the event's before and after, so a retry finds
 * the same uids, and a write that removes nobody reads nothing. Each changed
 * week is rewritten in its own transaction with a new `revId` and the old one
 * in `baseRevId`, so an app holding the week from before is refused rather
 * than writing the departed uid back. `createdAt` and `updatedAt` are left
 * alone; the app compares `createdAt` to tell whether a week moved on.
 *
 * Region: inherits europe-west1 via `setGlobalOptions` in index.ts.
 */

import { onDocumentWritten } from "firebase-functions/v2/firestore";
import { logger } from "firebase-functions/logger";
import {
  DocumentData,
  FieldPath,
  FieldValue,
  Firestore,
  QueryDocumentSnapshot,
  getFirestore,
} from "firebase-admin/firestore";
import { randomUUID } from "crypto";
import { Collections } from "../shared/collections";
import { isValidDocId } from "../shared/valid-doc-id";
import { memberIdsOf } from "./group-household";
import { syncHouseholdChatLink } from "./household-chat-link";
import { deleteHouseholdSubcollections } from "./household-subcollections";
import { syncHouseholdMembers } from "./household-recipe-access-store";
import { syncHouseholdShares } from "./household-recipe-share-store";
import { handOverHouseholdWeek } from "./household-week-handover";
import { scrubDepartedFromDishWishes } from "./household-dish-wish-scrub";
import { deleteDepartedAway } from "./household-away";
import { scrubDepartedFromUsualWeeks } from "./usual-weeks-scrub";

export const WEEK_PAGE_SIZE = 50;
/** About twenty years of weeks; a household holding more is planted. */
export const WEEK_SCAN_CAP = 1000;

/** Uids in [before]'s `memberUserIds` that [after]'s no longer holds. */
export function departedMembers(
  before: DocumentData | undefined,
  after: DocumentData | undefined,
): string[] {
  const remaining = new Set(memberIdsOf(after));
  return [...new Set(memberIdsOf(before))].filter((id) => !remaining.has(id));
}

export interface WeekScrubPatch {
  presenceBySlot?: Record<string, unknown>;
  awayBySlot?: Record<string, unknown>;
  usualEaters?: Record<string, unknown>;
  lunchboxes?: Record<string, unknown>;
  /** `entries` without the departed's `changedBy`/`changedAt` pairs. */
  entries?: unknown[];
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
  gone: Set<string>,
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
function scrubEntryStamps(raw: unknown, gone: Set<string>): unknown[] | null {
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
  departed: Set<string>,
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
      const kept = ids.filter((id) => !(typeof id === "string" && departed.has(id)));
      if (kept.length !== ids.length) changed = true;
      if (dropEmptied && kept.length === 0 && ids.length > 0) continue;
      slots[slot] = kept;
    }
    out[day] = slots;
  }
  return changed ? out : null;
}

/** The week's `lunchboxes` with [departed] out of every `takerIds`. */
function scrubLunchboxes(
  raw: unknown,
  departed: Set<string>,
): Record<string, unknown> | null {
  if (raw === null || typeof raw !== "object" || Array.isArray(raw)) {
    return null;
  }
  let changed = false;
  const out: Record<string, unknown> = {};
  for (const [key, box] of Object.entries(raw as Record<string, unknown>)) {
    const takers = (box as Record<string, unknown> | null)?.takerIds;
    if (box === null || typeof box !== "object" || !Array.isArray(takers)) {
      out[key] = box;
      continue;
    }
    const kept = takers.filter((id) => !(typeof id === "string" && departed.has(id)));
    if (kept.length !== takers.length) changed = true;
    out[key] = { ...(box as Record<string, unknown>), takerIds: kept };
  }
  return changed ? out : null;
}

/**
 * The write that takes [departed] out of [week]'s role fields and change
 * stamps, or null when the week does not name any of them there. Pure:
 * [mintRevId] supplies the new `revId`.
 */
export function planDepartedWeekScrub(
  week: DocumentData | undefined,
  departed: Set<string>,
  mintRevId: () => string = randomUUID,
): WeekScrubPatch | null {
  if (week === undefined || departed.size === 0) return null;
  const presenceBySlot = scrubSlotMemberMap(week.presenceBySlot, departed);
  const awayBySlot = scrubSlotMemberMap(week.awayBySlot, departed);
  const usualEaters = scrubSlotMemberMap(week.usualEaters, departed, true);
  const lunchboxes = scrubLunchboxes(week.lunchboxes, departed);
  const entries = scrubEntryStamps(week.entries, departed);
  const removeLastChanged = typeof week.lastChangedBy === "string" &&
    departed.has(week.lastChangedBy);
  if (
    presenceBySlot === null && awayBySlot === null && usualEaters === null &&
    lunchboxes === null && entries === null && !removeLastChanged
  ) {
    return null;
  }
  return {
    ...(presenceBySlot !== null ? { presenceBySlot } : {}),
    ...(awayBySlot !== null ? { awayBySlot } : {}),
    ...(usualEaters !== null ? { usualEaters } : {}),
    ...(lunchboxes !== null ? { lunchboxes } : {}),
    ...(entries !== null ? { entries } : {}),
    ...(removeLastChanged ? { removeLastChanged: true as const } : {}),
    revId: mintRevId(),
    baseRevId: typeof week.revId === "string" ? week.revId : null,
  };
}

/** The household fields the two merges stamp per member (`{uid: time}`). */
const MERGE_STAMP_FIELDS = ["pantryMergedBy", "mealBoxesMergedBy"] as const;

/**
 * The `update()` fields that take [uids]' merge stamps off [household], or
 * null when it holds none of them.
 */
export function mergeStampDeletes(
  household: DocumentData | undefined,
  uids: string[],
): Record<string, FieldValue> | null {
  const out: Record<string, FieldValue> = {};
  for (const field of MERGE_STAMP_FIELDS) {
    const stamps = household?.[field];
    if (stamps === null || typeof stamps !== "object" || Array.isArray(stamps)) {
      continue;
    }
    for (const uid of uids) {
      if (Object.prototype.hasOwnProperty.call(stamps, uid)) {
        out[`${field}.${uid}`] = FieldValue.delete();
      }
    }
  }
  return Object.keys(out).length > 0 ? out : null;
}

/**
 * Takes [departed]'s merge stamps off the household in one update. Reads
 * nothing when [after] holds none; otherwise re-reads the household in a
 * transaction, so a retry writes nothing once they are gone and a stamp of
 * someone who has rejoined since stays.
 */
async function dropDepartedMergeStamps(
  db: Firestore,
  householdId: string,
  after: DocumentData,
  departed: string[],
): Promise<boolean> {
  if (mergeStampDeletes(after, departed) === null) return false;
  const ref = db.collection(Collections.households).doc(householdId);
  return db.runTransaction(async (tx) => {
    const fresh = await tx.get(ref);
    if (!fresh.exists) return false;
    const current = fresh.data();
    const members = new Set(memberIdsOf(current));
    const deletes = mergeStampDeletes(
      current, departed.filter((id) => !members.has(id)));
    if (deletes === null) return false;
    tx.update(ref, deletes);
    return true;
  });
}

function weeksOf(db: Firestore, householdId: string) {
  return db.collection(Collections.households).doc(householdId)
    .collection(Collections.householdWeeks);
}

/**
 * Takes [departed] out of the newest [WEEK_SCAN_CAP] weeks of [householdId],
 * 50 weeks a page. A week is re-read in its transaction only when the page
 * shows it names one of them.
 */
export async function scrubDepartedFromWeeks(
  db: Firestore,
  householdId: string,
  departed: string[],
): Promise<{ scanned: number; changed: number }> {
  const gone = new Set(departed);
  let scanned = 0;
  let changed = 0;
  let last: QueryDocumentSnapshot | undefined;
  while (scanned < WEEK_SCAN_CAP) {
    let query = weeksOf(db, householdId)
      .orderBy(FieldPath.documentId(), "desc");
    if (last !== undefined) query = query.startAfter(last);
    const want = Math.min(WEEK_PAGE_SIZE, WEEK_SCAN_CAP - scanned);
    const page = await query.limit(want).get();
    scanned += page.size;
    for (const doc of page.docs) {
      if (planDepartedWeekScrub(doc.data(), gone) === null) continue;
      const wrote = await db.runTransaction(async (tx) => {
        const fresh = await tx.get(doc.ref);
        const patch = planDepartedWeekScrub(fresh.data(), gone);
        if (!fresh.exists || patch === null) return false;
        const { removeLastChanged, baseRevId, ...fields } = patch;
        tx.update(doc.ref, {
          ...fields,
          baseRevId: baseRevId ?? FieldValue.delete(),
          ...(removeLastChanged ? lastChangedDeletes() : {}),
        });
        return true;
      });
      if (wrote) changed++;
    }
    if (page.size < want) break;
    last = page.docs[page.docs.length - 1];
  }
  if (scanned >= WEEK_SCAN_CAP) {
    logger.warn("[onHouseholdWritten] week scan reached its cap", {
      householdId,
      cap: WEEK_SCAN_CAP,
    });
  }
  return { scanned, changed };
}

/** Dependency-injected core, exposed for tests. */
export async function handleHouseholdWritten(
  db: Firestore,
  householdId: string,
  before: DocumentData | undefined,
  after: DocumentData | undefined,
  now: Date = new Date(),
): Promise<void> {
  if (after === undefined) {
    if (before === undefined) return;
    // A retried delete may run after the group re-created the household
    // under the same id; what lies under it is then the new household's.
    const householdRef = db.collection(Collections.households).doc(householdId);
    const current = await householdRef.get();
    if (current.exists) return;
    // Access goes first, so a delete that fails and is retried does not keep
    // recipes open to the household meanwhile.
    await syncHouseholdMembers(db, householdId, [], new Date());
    await syncHouseholdShares(db, before, undefined, new Date());
    // Before the weeks go with the household.
    await handOverHouseholdWeek(db, householdId, before, undefined, now);
    await deleteHouseholdSubcollections(db, householdRef);
    const linked = before.conversationId;
    if (isValidDocId(linked)) {
      await syncHouseholdChatLink(db, householdId, linked);
    }
    logger.info("[onHouseholdWritten] household deleted, subcollections deleted", {
      householdId,
    });
    return;
  }
  const departed = departedMembers(before, after);
  if (departed.length > 0) {
    // First: until it has run, a phone that was offline can write the leaver
    // back into the usual weeks.
    await scrubDepartedFromUsualWeeks(db, householdId, before, departed);
    const { scanned, changed } =
      await scrubDepartedFromWeeks(db, householdId, departed);
    logger.info("[onHouseholdWritten] departed members scrubbed from weeks", {
      householdId,
      departed: departed.length,
      scanned,
      changed,
    });
    if (await dropDepartedMergeStamps(db, householdId, after, departed)) {
      logger.info("[onHouseholdWritten] departed members' merge stamps removed", {
        householdId,
      });
    }
  }
  if (departed.length > 0 ||departedMembers(after, before).length > 0) {
    const recipes = await syncHouseholdMembers(
      db, householdId, memberIdsOf(after), new Date());
    logger.info("[onHouseholdWritten] recipe readers follow the members", {
      householdId,
      ...recipes,
    });
    const shares = await syncHouseholdShares(db, before, after, new Date());
    if (shares.owners > 0) {
      logger.info("[onHouseholdWritten] shared collections follow the members", {
        householdId,
        ...shares,
      });
    }
  }
  // After access, as the copy below, so a failure here does not hold back
  // closing recipes to a leaver.
  await scrubDepartedFromDishWishes(db, householdId, departed);
  await deleteDepartedAway(db, householdId, departed);
  // After access, so a failed copy that is retried does not keep recipes open
  // to a leaver; the copy takes only dishes, which the scrub leaves alone.
  await handOverHouseholdWeek(db, householdId, before, after, now);
}

export const onHouseholdWritten = onDocumentWritten(
  {
    document: `${Collections.households}/{householdId}`,
    // A dropped event would leave a departed member eating in the
    // household's weeks, or the weeks of a deleted household behind.
    retry: true,
    timeoutSeconds: 300,
  },
  async (event) => {
    await handleHouseholdWritten(
      getFirestore(),
      event.params.householdId,
      event.data?.before?.exists ? event.data.before.data() : undefined,
      event.data?.after?.exists ? event.data.after.data() : undefined,
    );
  },
);
