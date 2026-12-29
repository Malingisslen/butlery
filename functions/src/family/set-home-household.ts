/**
 * Hushållet del 5c, "Mitt hem": someone in more than one household chooses
 * which one their week, list, pantry and meal boxes follow. The choice lives
 * in their owner-only settings (`users/{uid}/settings/preferences`,
 * `homeHouseholdId`), which erasure and the Art. 15 export already take whole;
 * `pickActiveHousehold` and the app's `Household.pickActive` honour it while
 * they are a member, so a household they left is read as no choice.
 *
 * The app writes the field only through this callable, because a switch away
 * from a household whose shared week applied to them must also give them its
 * weeks as their own (del 5a's copy), in the same transaction as the choice.
 * Nothing is copied when the new choice has a shared week of its own.
 *
 * Gates as `startHouseholdWeek`: signed in, App Check, not a guest, a valid
 * id, `ageCompliant`, its own rate bucket. A household that does not exist
 * and one the caller is not in get the same error, so the callable tells
 * nobody which ids exist.
 *
 * Region: inherits europe-west1 via `setGlobalOptions` in index.ts.
 */

import { onCall, HttpsError } from "firebase-functions/v2/https";
import { WEB_CALLABLE_ORIGINS } from "../shared/web-origins";
import { logger } from "firebase-functions/logger";
import { FieldValue, Firestore, getFirestore } from "firebase-admin/firestore";
import { randomUUID } from "crypto";
import { Collections } from "../shared/collections";
import { assertAgeCompliant, assertNotGuest } from "../shared/caller-eligibility";
import { enforceRateLimit } from "../middleware/rate_limiter";
import { isValidDocId } from "../shared/valid-doc-id";
import { erasureUnderway } from "../social/hold-shares-on-block";
import { membersOf } from "./group-household";
import {
  HouseholdChoice,
  MAX_HOUSEHOLDS_PER_USER,
  homeHouseholdIdOf,
  pickActiveHousehold,
  userSettingsRef,
} from "./active-household";
import {
  appliedSinceMs,
  copyHouseholdWeeksInTx,
  householdWeekCanApply,
} from "./household-week-handover";

export interface SetHomeHouseholdRequest {
  /** The household to call home, or null to go back to the automatic pick. */
  householdId: string | null;
}

export interface SetHomeHouseholdResponse {
  changed: boolean;
  weeksCopied: number;
}

export const NOT_YOUR_HOUSEHOLD = "Not a household you belong to.";
const ACCOUNT_UNAVAILABLE = "The account is not available.";

export const setHomeHousehold = onCall<SetHomeHouseholdRequest>(
  { cors: WEB_CALLABLE_ORIGINS, enforceAppCheck: true },
  async (request): Promise<SetHomeHouseholdResponse> => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Sign-in required.");
    }
    assertNotGuest(request.auth);
    // Absent is refused rather than read as null, so a client bug cannot
    // clear the choice.
    const householdId = request.data?.householdId;
    if (householdId !== null && !isValidDocId(householdId)) {
      throw new HttpsError("invalid-argument", "householdId must be an id or null.");
    }
    assertAgeCompliant(request.auth);
    await enforceRateLimit(request.auth.uid, "setHomeHousehold");
    return setHomeHouseholdWithDeps(getFirestore(), request.auth.uid, householdId, new Date());
  },
);

/** The same membership test `pickActiveHousehold` makes. */
function isMember(h: HouseholdChoice, uid: string): boolean {
  return membersOf(h.data).some((m) => m.userId === uid);
}

export async function setHomeHouseholdWithDeps(
  db: Firestore,
  uid: string,
  householdId: string | null,
  now: Date,
  mintRevId: () => string = randomUUID,
): Promise<SetHomeHouseholdResponse> {
  const settingsRef = userSettingsRef(db, uid);
  // The same choice again costs one read and writes nothing.
  if (homeHouseholdIdOf((await settingsRef.get()).data()) === householdId) {
    return { changed: false, weeksCopied: 0 };
  }
  const queried = await db.collection(Collections.households)
    .where("memberUserIds", "array-contains", uid)
    .limit(MAX_HOUSEHOLDS_PER_USER)
    .get();
  const listed: HouseholdChoice[] = queried.docs.map((d) => ({ id: d.id, data: d.data() }));

  const result = await db.runTransaction(async (tx) => {
    const oldHome = homeHouseholdIdOf((await tx.get(settingsRef)).data());
    if (oldHome === householdId) return { changed: false, weeksCopied: 0 };

    // The households the decision rests on are read again here, so a leave
    // or an unlink since the query is seen.
    const ids = new Set<string>();
    const oldPick = pickActiveHousehold(listed, uid, oldHome);
    const newPick = pickActiveHousehold(listed, uid, householdId);
    if (oldPick !== null) ids.add(oldPick.id);
    if (newPick !== null) ids.add(newPick.id);
    if (householdId !== null) ids.add(householdId);
    const fresh = new Map<string, HouseholdChoice>();
    const readFresh = async (id: string) => {
      ids.add(id);
      const snap = await tx.get(db.collection(Collections.households).doc(id));
      if (snap.exists) fresh.set(id, { id, data: snap.data() ?? {} });
    };
    for (const id of [...ids]) await readFresh(id);
    const choicesNow = () => [
      ...listed.filter((h) => !ids.has(h.id)),
      ...fresh.values(),
    ];

    if (householdId !== null) {
      const target = fresh.get(householdId);
      if (target === undefined || !isMember(target, uid)) {
        throw new HttpsError("failed-precondition", NOT_YOUR_HOUSEHOLD);
      }
    }
    const marker = await tx.get(db.collection(Collections.erasuresInProgress).doc(uid));
    if (erasureUnderway(marker, now.getTime())) {
      throw new HttpsError("failed-precondition", ACCOUNT_UNAVAILABLE);
    }
    const profile = await tx.get(db.collection(Collections.users).doc(uid));
    if (!profile.exists) {
      throw new HttpsError("failed-precondition", ACCOUNT_UNAVAILABLE);
    }

    // A household the fresh reads moved the pick to is read too, so the
    // decision never rests on a document read before the transaction.
    let before = pickActiveHousehold(choicesNow(), uid, oldHome);
    let after = pickActiveHousehold(choicesNow(), uid, householdId);
    const unread = [before?.id, after?.id].filter(
      (id): id is string => id !== undefined && !ids.has(id));
    if (unread.length > 0) {
      for (const id of new Set(unread)) await readFresh(id);
      before = pickActiveHousehold(choicesNow(), uid, oldHome);
      after = pickActiveHousehold(choicesNow(), uid, householdId);
    }
    let weeksCopied = 0;
    if (before !== null && before.id !== after?.id &&
        householdWeekCanApply(before.data, uid) &&
        !(after !== null && householdWeekCanApply(after.data, uid))) {
      weeksCopied = await copyHouseholdWeeksInTx(
        db,
        tx,
        db.collection(Collections.households).doc(before.id),
        uid,
        appliedSinceMs(before.data, uid),
        now,
        mintRevId,
      );
    }
    tx.set(
      settingsRef,
      { homeHouseholdId: householdId === null ? FieldValue.delete() : householdId },
      { merge: true },
    );
    return { changed: true, weeksCopied };
  });
  logger.info("[setHomeHousehold] home household set", {
    changed: result.changed,
    cleared: householdId === null,
    weeksCopied: result.weeksCopied,
  });
  return result;
}
