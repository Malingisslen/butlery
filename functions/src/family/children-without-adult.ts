/**
 * Children's diner profiles are deleted when no adult is left in the household
 * (BUT-2764, Malin 2026-12-27). `firestore.rules` lets only an adult member
 * change or delete one, so nobody could withdraw the consent it rests on.
 *
 * The deletion cannot be undone, so it needs proof: every member's stored birth
 * year says minor. A member whose age is not known keeps the profiles, and so
 * does a household that lists no members. The household, its profiles and the
 * members' ages are read in the transaction that deletes, so an adult who
 * joins before it commits is seen.
 *
 * An adult's profile stays. It holds no allergies or diets (BUT-2724), and it
 * is not a member who can manage a child.
 */

import { logger } from "firebase-functions/logger";
import { DocumentData, Firestore } from "firebase-admin/firestore";
import {
  ADULT_AGE_YEARS,
  currentUtcYear,
  isAdultProfile,
} from "../account/cascade/household-successor";
import { Collections } from "../shared/collections";
import { hashUid } from "../shared/hash-uid";
import { isValidDocId } from "../shared/valid-doc-id";
import { memberIdsOf, membersOf } from "./group-household";
import {
  scrubAccountsCookEvents,
  scrubAccountsOwnWeeks,
  scrubAccountsUsualWeeks,
} from "./own-weeks-people-scrub";
import { TimeBudget } from "./week-people-scrub";

/** A profile without an age band counts as a child's, as in `firestore.rules`. */
export const isChildProfile = (profile: DocumentData | undefined): boolean =>
  profile?.ageBand !== "adult";

/**
 * Only a birth year proves it. `isMinor` alone does not: `releaseGrownUpMinors`
 * clears it by the birth year, so without one it stays on a grown adult.
 */
export function isKnownMinor(
  user: DocumentData | undefined,
  currentYear: number,
): boolean {
  const birthYear = user?.birthYear;
  return typeof birthYear === "number" && Number.isInteger(birthYear) &&
    birthYear <= currentYear && currentYear - birthYear < ADULT_AGE_YEARS;
}

/**
 * Deletes the children's profiles of [householdId] if every member is a known
 * minor. Returns the ids it deleted.
 */
export async function deleteChildProfilesWithoutAdult(
  db: Firestore,
  householdId: string,
  currentYear: number = currentUtcYear(),
): Promise<string[]> {
  const { deleted, unknown } = await db.runTransaction(async (tx) => {
    const kept = { deleted: [] as string[], unknown: 0 };
    const profiles = await tx.get(db.collection(Collections.dinerProfiles)
      .where("householdId", "==", householdId));
    const children = profiles.docs.filter((d) => isChildProfile(d.data()));
    if (children.length === 0) return kept;

    const household =
      await tx.get(db.collection(Collections.households).doc(householdId));
    if (!household.exists) return kept;
    // Either list may lack someone the other has.
    const members = [...new Set([
      ...memberIdsOf(household.data()),
      ...membersOf(household.data()).map((m) => m.userId),
    ])];
    if (members.length === 0 || !members.every(isValidDocId)) {
      return { ...kept, unknown: Math.max(members.length, 1) };
    }
    const users = (await Promise.all(members.map((uid) =>
      tx.get(db.collection(Collections.users).doc(uid))))).map((u) => u.data());
    if (users.some((u) => isAdultProfile(u, currentYear))) return kept;
    const unclear = users.filter((u) => !isKnownMinor(u, currentYear)).length;
    if (unclear > 0) return { ...kept, unknown: unclear };

    for (const child of children) tx.delete(child.ref);
    return { deleted: children.map((d) => d.id), unknown: 0 };
  });
  const household = hashUid(householdId);
  if (unknown > 0) {
    logger.warn(
      "[children-without-adult] a member's age is unknown; profiles kept",
      { household, members: unknown },
    );
  }
  if (deleted.length > 0) {
    logger.info("[children-without-adult] no adult left, profiles deleted", {
      household,
      profiles: deleted.length,
    });
  }
  return deleted;
}

/**
 * The step of `onHouseholdWritten` after somebody left. [before] and [after]
 * name the people of the event: of those, whoever is no longer a member loses
 * the deleted children from their own weeks and cooked dishes. `scrubOwnWeeksAfterLeave` has
 * normally done it, but it finds no profiles when another leaver's event
 * deleted them first, and `onDinerProfileDeleted` reaches members only.
 */
export async function followLastAdult(
  db: Firestore,
  householdId: string,
  before: DocumentData | undefined,
  after: DocumentData | undefined,
  budget: TimeBudget,
): Promise<void> {
  const deleted = await deleteChildProfilesWithoutAdult(db, householdId);
  if (deleted.length === 0) return;
  const household =
    await db.collection(Collections.households).doc(householdId).get();
  const members = new Set(memberIdsOf(household.data()));
  const gone = new Set(deleted);
  const left = [...new Set([...memberIdsOf(before), ...memberIdsOf(after)])]
    .filter((uid) => !members.has(uid))
    .map((uid) => ({ uid, gone }));
  await scrubAccountsUsualWeeks(db, left, budget);
  await scrubAccountsCookEvents(db, left, budget);
  await scrubAccountsOwnWeeks(db, left, budget);
}
