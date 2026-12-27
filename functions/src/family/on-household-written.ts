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
 *   lunchboxes' `takerIds`) and the numbers that follow them, since they no
 *   longer eat in this household (`week-people-scrub.ts`), and out of its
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
 * - A member leaves: they are taken out of the remaining members' own weeks
 *   and usual weeks, and the household's people out of theirs, except those
 *   who still share another household. What they avoid goes as a reason on the
 *   dishes there too (`own-weeks-people-scrub.ts`).
 * - A member leaves and no adult is left: the children's diner profiles are
 *   deleted (`children-without-adult.ts`, BUT-2764).
 *
 * Who departed is read from the event's before and after, so a retry finds
 * the same uids, and a write that removes nobody reads nothing; someone who
 * has rejoined since is left out of the week scrubs. Each changed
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
  FieldValue,
  Firestore,
  getFirestore,
} from "firebase-admin/firestore";
import { logCascadeAbandoned } from "../shared/cascade-abandoned";
import { Collections } from "../shared/collections";
import { isValidDocId } from "../shared/valid-doc-id";
import { followLastAdult } from "./children-without-adult";
import { memberIdsOf } from "./group-household";
import { syncHouseholdChatLink } from "./household-chat-link";
import { deleteHouseholdSubcollections } from "./household-subcollections";
import { syncHouseholdMembers } from "./household-recipe-access-store";
import { syncHouseholdShares } from "./household-recipe-share-store";
import { handOverHouseholdWeek } from "./household-week-handover";
import { scrubDepartedFromDishWishes } from "./household-dish-wish-scrub";
import { deleteDepartedAway } from "./household-away";
import { scrubDepartedFromUsualWeeks } from "./usual-weeks-scrub";
import { scrubOwnWeeksAfterLeave } from "./own-weeks-people-scrub";
import { scrubDepartedFromWeeks } from "./week-people-scrub";
import { Wait } from "./week-reason-scrub";
import {
  CASCADE_TIMEOUT_MS,
  CASCADE_TIMEOUT_SECONDS,
  isCascadeEventExpired,
} from "../shared/with-timeout";

export {
  WEEK_PAGE_SIZE,
  WEEK_SCAN_CAP,
  lastChangedDeletes,
  planDepartedWeekScrub,
  withoutDepartedMarksOf,
} from "./week-people-scrub";

/** Uids in [before]'s `memberUserIds` that [after]'s no longer holds. */
export function departedMembers(
  before: DocumentData | undefined,
  after: DocumentData | undefined,
): string[] {
  const remaining = new Set(memberIdsOf(after));
  return [...new Set(memberIdsOf(before))].filter((id) => !remaining.has(id));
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

type HouseholdRun = {
  eventTime?: string; startedAtMs?: number; clock?: () => number; wait?: Wait;
};

/**
 * Dependency-injected core, exposed for tests. A step before the own weeks
 * that fails keeps them from being reached, and the platform drops the event
 * in silence when it stops retrying, so a failing old event is reported too.
 */
export async function handleHouseholdWritten(
  db: Firestore,
  householdId: string,
  before: DocumentData | undefined,
  after: DocumentData | undefined,
  now: Date = new Date(),
  run: HouseholdRun = {},
): Promise<void> {
  try {
    await followHousehold(db, householdId, before, after, now, run);
  } catch (err) {
    if (isCascadeEventExpired(run.eventTime)) {
      logCascadeAbandoned("onHouseholdWritten", run.eventTime);
    }
    throw err;
  }
}

async function followHousehold(
  db: Firestore,
  householdId: string,
  before: DocumentData | undefined,
  after: DocumentData | undefined,
  now: Date,
  run: HouseholdRun,
): Promise<void> {
  const clock = run.clock ?? Date.now;
  const budget = {
    clock,
    endsAtMs: (run.startedAtMs ?? clock()) + CASCADE_TIMEOUT_MS,
  };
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
    const current = new Set(memberIdsOf(
      (await db.collection(Collections.households).doc(householdId).get()).data()));
    const { scanned, changed } = await scrubDepartedFromWeeks(
      db, householdId, departed.filter((id) => !current.has(id)), { budget });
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
  if (departed.length === 0) return;
  // A failure here holds back nothing above. Only this step gives up on an old
  // event: the others include closing recipes to a leaver.
  if (isCascadeEventExpired(run.eventTime)) {
    logCascadeAbandoned("onHouseholdWritten own weeks", run.eventTime);
  } else {
    await scrubOwnWeeksAfterLeave(db, householdId, before, after, budget, run.wait);
  }
  // Last: the step above reads which children a leaver ate with.
  await followLastAdult(db, householdId, before, after, budget);
}

export const onHouseholdWritten = onDocumentWritten(
  {
    document: `${Collections.households}/{householdId}`,
    // A dropped event would leave a departed member eating in the
    // household's weeks, or the weeks of a deleted household behind.
    retry: true,
    timeoutSeconds: CASCADE_TIMEOUT_SECONDS,
  },
  async (event) => {
    await handleHouseholdWritten(
      getFirestore(),
      event.params.householdId,
      event.data?.before?.exists ? event.data.before.data() : undefined,
      event.data?.after?.exists ? event.data.after.data() : undefined,
      new Date(),
      { eventTime: event.time },
    );
  },
);
