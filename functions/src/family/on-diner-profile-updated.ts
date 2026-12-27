/**
 * A diner profile that loses an allergen or a diet (`diner_profiles/{id}`),
 * most often because the consent was withdrawn: nobody's week goes on saying
 * what a dish was chosen for once no one has the need (BUT-2740).
 *
 * Apart from `onDinerProfileDeleted`, since a profile that is deleted after
 * its consent was withdrawn no longer holds the keys to look for.
 *
 * Logs hold numbers and the household's hash only.
 *
 * Region: inherits europe-west1 via `setGlobalOptions` in index.ts.
 */

import { onDocumentUpdated } from "firebase-functions/v2/firestore";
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
import { ScrubStepError, TimeBudget } from "./week-people-scrub";
import { removedKeys, scrubReasonsFromHouseholdWeeks } from "./week-reason-scrub";

const LABEL = "[onDinerProfileUpdated]";

/** Dependency-injected core, exposed for tests. */
export async function handleDinerProfileUpdated(
  db: Firestore,
  before: DocumentData | undefined,
  after: DocumentData | undefined,
  budget: TimeBudget = { clock: Date.now, endsAtMs: Date.now() + CASCADE_TIMEOUT_MS },
): Promise<void> {
  const householdId = before?.householdId;
  const reasons = removedKeys(before?.allergenPreferences, after?.allergenPreferences);
  if (reasons.size === 0 || !isValidDocId(householdId)) return;

  const counts: Record<string, unknown> = {};
  let failure: ScrubStepError | undefined;
  const passes: [string, () => Promise<unknown>][] = [
    ["householdWeeks", () =>
      scrubReasonsFromHouseholdWeeks(db, householdId, reasons, { budget })],
    ["ownWeeks", async () => {
      const household = await db.collection(Collections.households).doc(householdId).get();
      const uids = [...new Set(memberIdsOf(household.data()))];
      return scrubAccountsOwnWeeks(
        db, uids.map((uid) => ({ uid, gone: new Set<string>(), reasons })), budget);
    }],
  ];
  for (const [step, pass] of passes) {
    try {
      counts[step] = await pass();
    } catch (err) {
      failure ??= ScrubStepError.from(step, err);
    }
  }
  if (failure !== undefined) throw failure;
  logger.info(`${LABEL} reasons nobody has taken out of the weeks`, {
    household: hashUid(householdId),
    ...counts,
  });
}

export const onDinerProfileUpdated = onDocumentUpdated(
  {
    document: `${Collections.dinerProfiles}/{profileId}`,
    // A dropped event would leave a child's allergy in the weeks after the
    // consent to store it was withdrawn.
    retry: true,
    timeoutSeconds: CASCADE_TIMEOUT_SECONDS,
  },
  async (event) => {
    if (isCascadeEventExpired(event.time)) {
      logCascadeAbandoned("onDinerProfileUpdated", event.time);
      return;
    }
    await handleDinerProfileUpdated(
      getFirestore(), event.data?.before.data(), event.data?.after.data());
  },
);
