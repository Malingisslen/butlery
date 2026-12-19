/**
 * The household a person's app treats as theirs, picked on the server the way
 * `Household.pickActive` (lib/models/household.dart) picks it in the app, so a
 * callable that takes no household id acts on the household the person sees.
 */

import {
  DocumentData,
  DocumentReference,
  Firestore,
  Timestamp,
} from "firebase-admin/firestore";
import { Collections } from "../shared/collections";
import { membersOf } from "./group-household";

/** `FirebaseHouseholdRepository._maxHouseholdsPerUser` in the app. */
export const MAX_HOUSEHOLDS_PER_USER = 50;

export interface HouseholdChoice {
  id: string;
  data: DocumentData;
}

function createdAtMs(data: DocumentData): number {
  const v = data.createdAt;
  if (v instanceof Timestamp) return v.toMillis();
  // The app reads a missing date as the time of reading (`clock.now()`).
  return Number.POSITIVE_INFINITY;
}

export function isLinkedToGroup(data: DocumentData): boolean {
  const createdBy = typeof data.createdBy === "string" ? data.createdBy : "";
  return typeof data.sourceGroupId === "string" &&
    data.sourceGroupOwnerId === createdBy;
}

/**
 * `Household.pickActive`: among the households [uid] is a member of, one
 * linked to their own group first, then one linked to a group they joined,
 * then an unlinked one; ties go to the oldest, then the lowest id.
 */
export function pickActiveHousehold<T extends HouseholdChoice>(
  households: T[],
  uid: string,
): T | null {
  const rank = (h: T) => {
    if (isLinkedToGroup(h.data) && h.data.createdBy === uid) return 0;
    if (isLinkedToGroup(h.data)) return 1;
    return 2;
  };
  let best: T | null = null;
  for (const h of households) {
    if (!membersOf(h.data).some((m) => m.userId === uid)) continue;
    if (best === null) {
      best = h;
      continue;
    }
    const byRank = rank(h) - rank(best);
    const a = createdAtMs(h.data);
    const b = createdAtMs(best.data);
    const byAge = a === b ? 0 : (a < b ? -1 : 1);
    if (byRank < 0 || (byRank === 0 && (byAge < 0 || (byAge === 0 && h.id < best.id)))) {
      best = h;
    }
  }
  return best;
}

/** One query on `memberUserIds`, as the app's household repository makes. */
export async function activeHouseholdFor(
  db: Firestore,
  uid: string,
): Promise<(HouseholdChoice & { ref: DocumentReference }) | null> {
  const snap = await db.collection(Collections.households)
    .where("memberUserIds", "array-contains", uid)
    .limit(MAX_HOUSEHOLDS_PER_USER)
    .get();
  return pickActiveHousehold(
    snap.docs.map((d) => ({ id: d.id, data: d.data(), ref: d.ref })),
    uid,
  );
}
