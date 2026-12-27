/**
 * Hushållet, H-84: when a member stops sharing an allergen or a diet with the
 * household, the choices its week made for that key go at once
 * (`week-reason-scrub.ts`). BUT-2748: so do the reasons in the other members'
 * own weeks.
 *
 * Every way out of a household deletes the member's share, and the event still
 * holds its keys, so this one trigger also covers leaving and an erased
 * account. A week's choice (`variants[].reasonKey`)
 * names an allergen or diet key and no person, so a choice stays as long as
 * another member's share or a diner profile in the household holds a key it
 * serves. A swap stays whatever happens and only loses its key.
 *
 * The sharer's own weeks are left alone (BUT-2569). What a leaver's own weeks
 * hold goes in `onHouseholdWritten`.
 *
 * The key is health data: it is never logged.
 *
 * Region: inherits europe-west1 via `setGlobalOptions` in index.ts.
 */

import { onDocumentWritten } from "firebase-functions/v2/firestore";
import { logger } from "firebase-functions/logger";
import { DocumentData, Firestore, getFirestore } from "firebase-admin/firestore";
import { logCascadeAbandoned } from "../shared/cascade-abandoned";
import { Collections } from "../shared/collections";
import { hashUid } from "../shared/hash-uid";
import { isValidDocId } from "../shared/valid-doc-id";
import {
  CASCADE_TIMEOUT_MS,
  CASCADE_TIMEOUT_SECONDS,
  isCascadeEventExpired,
} from "../shared/with-timeout";
import { memberIdsOf } from "./group-household";
import { scrubAccountsOwnWeeks } from "./own-weeks-people-scrub";
import { TimeBudget } from "./week-people-scrub";
import {
  RENEWAL_WAIT_MS,
  Wait,
  realWait,
  removedKeys,
  scrubReasonsFromHouseholdWeeks,
} from "./week-reason-scrub";

export { RENEWAL_WAIT_MS };

/** Every current member's own weeks but the sharer's. */
async function scrubOthersOwnWeeks(
  db: Firestore,
  householdId: string,
  sharer: unknown,
  removed: ReadonlySet<string>,
  budget: TimeBudget,
) {
  const household = await db.collection(Collections.households).doc(householdId).get();
  return scrubAccountsOwnWeeks(
    db,
    memberIdsOf(household.data()).filter((uid) => uid !== sharer)
      .map((uid) => ({ uid, gone: new Set<string>(), reasons: removed })),
    budget,
  );
}

/** Dependency-injected core, exposed for tests. */
export async function handleHouseholdAllergenShareWritten(
  db: Firestore,
  before: DocumentData | undefined,
  after: DocumentData | undefined,
  wait: Wait = realWait,
  now?: Date,
  run: { eventTime?: string; startedAtMs?: number; clock?: () => number } = {},
): Promise<void> {
  const clock = run.clock ?? Date.now;
  const budget = {
    clock,
    endsAtMs: (run.startedAtMs ?? clock()) + CASCADE_TIMEOUT_MS,
  };
  const removed = removedKeys(before, after);
  const householdId = before?.householdId;
  if (removed.size === 0 || !isValidDocId(householdId)) return;
  if (after === undefined) await wait(RENEWAL_WAIT_MS);
  // Neither step stops the other: each is health data left behind.
  let failure: unknown;
  try {
    const counts = await scrubReasonsFromHouseholdWeeks(db, householdId, removed, { now, budget });
    logger.info("[onHouseholdAllergenShareWritten] choices no one needs removed", {
      household: hashUid(householdId),
      ...counts,
    });
  } catch (err) {
    failure = err;
  }
  // Only this step gives up on an old event; the household's weeks are tried
  // for as long as the platform delivers it.
  if (isCascadeEventExpired(run.eventTime)) {
    logCascadeAbandoned("onHouseholdAllergenShareWritten own weeks", run.eventTime);
  } else {
    const counts = await scrubOthersOwnWeeks(db, householdId, before?.userId, removed, budget);
    logger.info("[onHouseholdAllergenShareWritten] own weeks follow the share", {
      household: hashUid(householdId),
      ...counts,
    });
  }
  if (failure !== undefined) throw failure;
}

export const onHouseholdAllergenShareWritten = onDocumentWritten(
  {
    document: `${Collections.householdAllergenShares}/{shareId}`,
    // A dropped event would leave the key on the household's week.
    retry: true,
    timeoutSeconds: CASCADE_TIMEOUT_SECONDS,
  },
  async (event) => {
    await handleHouseholdAllergenShareWritten(
      getFirestore(),
      event.data?.before?.exists ? event.data.before.data() : undefined,
      event.data?.after?.exists ? event.data.after.data() : undefined,
      realWait,
      undefined,
      { eventTime: event.time },
    );
  },
);
