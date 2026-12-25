/**
 * Whether anything may be counted from an account: the unknown names of its
 * recipes (`track-unmatched-ingredients.ts`) and the corrections it sends
 * (`food-corrections.ts`).
 *
 * Everything unread or unset refuses, except the person's own choice, which is
 * on until they turn it off (Malin, 2026-12-06).
 */

import { getAuth } from "firebase-admin/auth";
import { Firestore } from "firebase-admin/firestore";

export type IsGuest = (uid: string) => Promise<boolean>;

/** An anonymous sign-in has no provider and no address. */
export const isGuestAccount: IsGuest = async (uid) => {
  const user = await getAuth().getUser(uid);
  return user.providerData.length === 0 && !user.email;
};

/**
 * True when the server's switch is on, the person has not turned the choice
 * off, and the account is an adult's and not a guest's.
 */
export async function mayCollectFrom(
  db: Firestore,
  uid: string,
  isGuest: IsGuest = isGuestAccount
): Promise<boolean> {
  const config = await db.collection("system").doc("config").get();
  if (config.data()?.foodCorrectionsEnabled !== true) return false;

  const [account, settings] = await Promise.all([
    db.collection("users").doc(uid).get(),
    db.collection("users").doc(uid).collection("settings").doc("preferences").get(),
  ]);
  if (account.data()?.isMinor !== false) return false;
  if (settings.data()?.shareFoodCorrections === false) return false;
  return !(await isGuest(uid));
}
