/**
 * Hushållet, H-84: when a member stops sharing an allergen or a diet with the
 * household, the choices its week made for that key go at once
 * (`week-reason-scrub.ts`).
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

import { onDocumentWritten } from "firebase-functions/v2/firestore";
import { logger } from "firebase-functions/logger";
import { DocumentData, Firestore, getFirestore } from "firebase-admin/firestore";
import { Collections } from "../shared/collections";
import { hashUid } from "../shared/hash-uid";
import { isValidDocId } from "../shared/valid-doc-id";
import { removedKeys, scrubReasonsFromHouseholdWeeks } from "./week-reason-scrub";

/**
 * A renewed consent is a delete followed by a create, so a deleted share is
 * given this long to come back before its choices are judged.
 */
export const RENEWAL_WAIT_MS = 10_000;

/** Dependency-injected core, exposed for tests. */
export async function handleHouseholdAllergenShareWritten(
  db: Firestore,
  before: DocumentData | undefined,
  after: DocumentData | undefined,
  wait: (ms: number) => Promise<void> = (ms) =>
    new Promise((resolve) => setTimeout(resolve, ms)),
  now?: Date,
): Promise<void> {
  const removed = removedKeys(before, after);
  const householdId = before?.householdId;
  if (removed.size === 0 || !isValidDocId(householdId)) return;
  if (after === undefined) await wait(RENEWAL_WAIT_MS);
  const counts = await scrubReasonsFromHouseholdWeeks(db, householdId, removed, { now });
  logger.info("[onHouseholdAllergenShareWritten] choices no one needs removed", {
    household: hashUid(householdId),
    ...counts,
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
