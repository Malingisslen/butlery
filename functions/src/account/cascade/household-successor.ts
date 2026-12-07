/**
 * Hushållet (villkor 13): who takes a household over when the member who
 * created it erases their account. Used by the group handover before tier 1
 * (`group-handover.ts`) and by `deleteFamilyData` in tier 1, so both name the
 * same person.
 *
 * The rule: the adult who has been a member longest (`members[].addedAt`;
 * missing last, a tie to the lowest uid). With no adult left the household
 * keeps no owner: `createdBy` is `NO_HOUSEHOLD_OWNER` and nobody is admin, so
 * no child is given the other children's diner profiles in their export.
 */

import { DocumentData, Firestore } from "firebase-admin/firestore";
import type { Auth } from "firebase-admin/auth";
import { Collections } from "../../shared/collections";
import { memberIdsOf, membersOf } from "../../family/group-household";

export type AuthLookup = Pick<Auth, "getUser">;

/** `createdBy` of a household no adult could take over. */
export const NO_HOUSEHOLD_OWNER = "deleted";

/**
 * `AGE_OF_MAJORITY_YEARS` in `verify-signup-age.ts`. Not imported from there:
 * that module reads Firestore when it is loaded, and the cascade suites load
 * this one without an app.
 */
export const ADULT_AGE_YEARS = 18;

export interface AccountFacts {
  exists: boolean;
  disabled: boolean;
  ageCompliant: boolean;
}

/** The Auth record's facts. A missing account is a fact, not an error. */
export async function readAuthFacts(
  auth: AuthLookup,
  uid: string,
): Promise<AccountFacts> {
  try {
    const user = await auth.getUser(uid);
    return {
      exists: true,
      disabled: user.disabled === true,
      ageCompliant: user.customClaims?.ageCompliant === true,
    };
  } catch (err) {
    const code = (err as { code?: string }).code;
    if (code === "auth/user-not-found" || code === "auth/invalid-uid") {
      return { exists: false, disabled: false, ageCompliant: false };
    }
    throw err;
  }
}

/**
 * The year count of `isAccountAdult()` in `firestore.rules`: a whole-number
 * `birthYear` decides; without one, `isMinor == false`; with neither, no.
 */
export function isAdultProfile(
  user: DocumentData | undefined,
  currentYear: number,
): boolean {
  const birthYear = user?.birthYear;
  if (typeof birthYear === "number" && Number.isInteger(birthYear)) {
    return currentYear - birthYear >= ADULT_AGE_YEARS;
  }
  return user?.isMinor === false;
}

export function currentUtcYear(): number {
  return new Date().getUTCFullYear();
}

/** The age claim AND the profile's year count. */
export async function isAccountAdult(
  db: Firestore,
  auth: AuthLookup,
  uid: string,
  currentYear: number = currentUtcYear(),
): Promise<boolean> {
  const [facts, user] = await Promise.all([
    readAuthFacts(auth, uid),
    db.collection(Collections.users).doc(uid).get(),
  ]);
  return facts.ageCompliant && isAdultProfile(user.data(), currentYear);
}

function millisOf(v: unknown): number | null {
  if (typeof v === "number" && Number.isFinite(v)) return v;
  const toMillis = (v as { toMillis?: unknown } | null)?.toMillis;
  return typeof toMillis === "function" ?
    (toMillis as () => number).call(v) :
    null;
}

function compareUid(a: string, b: string): number {
  return a < b ? -1 : a > b ? 1 : 0;
}

/** [ids] ordered longest membership first. */
export function byTenure(
  household: DocumentData | undefined,
  ids: string[],
): string[] {
  const addedAt = new Map<string, number | null>();
  for (const m of membersOf(household)) {
    addedAt.set(m.userId, millisOf(m.addedAt));
  }
  return [...ids].sort((a, b) => {
    const x = addedAt.get(a) ?? null;
    const y = addedAt.get(b) ?? null;
    if (x === null && y === null) return compareUid(a, b);
    if (x === null) return 1;
    if (y === null) return -1;
    return x - y || compareUid(a, b);
  });
}

export interface Successor {
  uid: string;
  adult: boolean;
}

/** Who follows [erasedUid] as `createdBy` of [household]. */
export async function householdSuccessor(
  db: Firestore,
  auth: AuthLookup,
  household: DocumentData | undefined,
  erasedUid: string,
): Promise<Successor> {
  const remaining = memberIdsOf(household).filter((id) => id !== erasedUid);
  const year = currentUtcYear();
  for (const id of byTenure(household, remaining)) {
    if (await isAccountAdult(db, auth, id, year)) return { uid: id, adult: true };
  }
  return { uid: NO_HOUSEHOLD_OWNER, adult: false };
}
