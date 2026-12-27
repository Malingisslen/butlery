/**
 * A deleted diner profile (`diner_profiles/{id}`) is taken out of who eats:
 * the household's usual weeks and weeks, each member's own, and who ate what
 * each member has cooked (BUT-2739). It stays as cook on a dish as long as the
 * week exists (H-86). What the profile avoided goes as the reason for a dish's
 * choice or swap, unless somebody else has the need (BUT-2740).
 *
 * On the server and not in the app that deletes, since a member may not write
 * another member's own weeks, and a teen may delete an adult guest but not write
 * the household's week.
 *
 * A diner profile's id can be another person's account id: `firestore.rules`
 * does not check the id a client chooses. Such a profile, created and deleted,
 * must not take that person out of anyone's weeks. So nothing is done when
 * `users/{id}` exists, which also covers someone a member eats with in another
 * household, and the household is read again before each pass and the id let go
 * if it is a member by then.
 *
 * The passes run in an order: usual weeks before weeks, since a phone with an
 * older copy of the usual weeks can save the id again until they are done.
 *
 * Logs hold numbers and the household's hash only.
 *
 * Region: inherits europe-west1 via `setGlobalOptions` in index.ts.
 */

import { onDocumentDeleted } from "firebase-functions/v2/firestore";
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
import {
  AccountScrub,
  scrubAccountsCookEvents,
  scrubAccountsOwnWeeks,
  scrubAccountsUsualWeeks,
} from "./own-weeks-people-scrub";
import { scrubDepartedFromUsualWeeks } from "./usual-weeks-scrub";
import { ScrubStepError, TimeBudget, scrubDepartedFromWeeks } from "./week-people-scrub";
import { keysOf, scrubReasonsFromHouseholdWeeks } from "./week-reason-scrub";

const LABEL = "[onDinerProfileDeleted]";

/** Dependency-injected core, exposed for tests. */
export async function handleDinerProfileDeleted(
  db: Firestore,
  profileId: string,
  profile: DocumentData | undefined,
  budget: TimeBudget = { clock: Date.now, endsAtMs: Date.now() + CASCADE_TIMEOUT_MS },
): Promise<void> {
  const householdId = profile?.householdId;
  if (!isValidDocId(householdId)) return;
  const household = hashUid(householdId);
  const householdRef = db.collection(Collections.households).doc(householdId);
  const gone = new Set([profileId]);
  const reasons = new Set(keysOf(profile?.allergenPreferences));

  const [current, account] = await Promise.all([
    db.collection(Collections.dinerProfiles).doc(profileId).get(),
    db.collection(Collections.users).doc(profileId).get(),
  ]).catch((err) => {
    throw ScrubStepError.from("diner profile check", err);
  });
  // Created again since: the event is stale.
  if (current.exists) return;
  if (account.exists) {
    logger.warn(`${LABEL} the profile's id is an account's; nothing scrubbed`, {
      household,
    });
    return;
  }

  const counts: Record<string, unknown> = {};
  const everyMember = (now: DocumentData): AccountScrub[] =>
    [...new Set(memberIdsOf(now))].map((uid) => ({ uid, gone, reasons }));
  const passes: [string, (now: DocumentData) => Promise<unknown>][] = [
    ["householdUsualWeeks", (now) =>
      scrubDepartedFromUsualWeeks(db, householdId, now, [profileId])],
    ["ownUsualWeeks", (now) =>
      scrubAccountsUsualWeeks(db, everyMember(now), budget)],
    ["householdWeeks", (now) =>
      scrubDepartedFromWeeks(
        db, householdId, [profileId], { keepMarks: true, budget })],
    ["ownWeeks", (now) =>
      scrubAccountsOwnWeeks(db, everyMember(now), budget)],
    ["cookedDishes", (now) =>
      scrubAccountsCookEvents(db, everyMember(now), budget)],
    ["householdReasons", () =>
      scrubReasonsFromHouseholdWeeks(db, householdId, reasons, { budget })],
  ];
  let failure: ScrubStepError | undefined;
  for (const [step, pass] of passes) {
    try {
      const now = (await householdRef.get()).data();
      if (now === undefined) break;
      if (memberIdsOf(now).includes(profileId)) {
        logger.warn(`${LABEL} the profile's id is a member's; stopped`, {
          household,
          step,
        });
        break;
      }
      counts[step] = await pass(now);
    } catch (err) {
      failure ??= ScrubStepError.from(step, err);
    }
  }
  if (failure !== undefined) throw failure;
  logger.info(`${LABEL} profile taken out of who eats`, { household, ...counts });
}

export const onDinerProfileDeleted = onDocumentDeleted(
  {
    document: `${Collections.dinerProfiles}/{profileId}`,
    // A dropped event would leave the profile among who eats, and the
    // shopping list buying for it.
    retry: true,
    timeoutSeconds: CASCADE_TIMEOUT_SECONDS,
  },
  async (event) => {
    if (isCascadeEventExpired(event.time)) {
      logCascadeAbandoned("onDinerProfileDeleted", event.time);
      return;
    }
    await handleDinerProfileDeleted(
      getFirestore(),
      event.params.profileId,
      event.data?.data(),
    );
  },
);
