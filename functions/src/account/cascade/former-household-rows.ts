import { Firestore, Query, QuerySnapshot } from "firebase-admin/firestore";
import { Collections } from "../../shared/collections";
import { memberIdsOf } from "../../family/group-household";
import { batchDeleteAll, runLegs, scrubRows, updateWith } from "./core";
import { NO_HOUSEHOLD_OWNER } from "./household-successor";

/** Declines above this, like the sibling sweeps, rather than truncate. */
export const MAX_FORMER_HOUSEHOLD_ROWS = 2000;

async function readCapped(query: Query): Promise<QuerySnapshot> {
  const snap = await query.limit(MAX_FORMER_HOUSEHOLD_ROWS + 1).get();
  if (snap.size > MAX_FORMER_HOUSEHOLD_ROWS) {
    throw new Error("former household rows: over the cap");
  }
  return snap;
}

/**
 * BUT-2564: what the user left in households they are no longer a member of:
 * their own verdicts, their name on verdicts they entered for others, and the
 * diner profiles they created. Found by the uid alone, so it also covers a
 * household that no longer exists. Runs after the per-household pass, which
 * clears the same fields where the user is still a member.
 *
 * A household whose pass failed still names the user, and its diner profiles
 * are left to the retry, which can pick the person to hand them to.
 */
export async function eraseUidFromFormerHouseholdRows(
  db: Firestore,
  uid: string,
): Promise<boolean> {
  const ratings = db.collection("family_ratings");
  return runLegs("family_data former households", uid, [
    async () => {
      const own = await readCapped(ratings.where("memberId", "==", uid));
      await batchDeleteAll(db, own.docs);
    },
    async () => {
      const entered = await readCapped(ratings.where("enteredByUid", "==", uid));
      await scrubRows(
        db,
        entered.docs,
        updateWith({ enteredByUid: "deleted" }),
        "scrubFormerProxyAttribution",
      );
    },
    async () => {
      const diners = await readCapped(
        db.collection("diner_profiles").where("createdBy", "==", uid),
      );
      const targets = new Map<string, string | null>();
      for (const doc of diners.docs) {
        const hid = doc.data().householdId;
        if (typeof hid !== "string" || hid === "" || targets.has(hid)) continue;
        targets.set(hid, await newDinerOwner(db, hid, uid));
      }
      await scrubRows(
        db,
        diners.docs.filter((d) => targets.get(d.data().householdId) !== null),
        (batch, doc) =>
          batch.update(doc.ref, {
            createdBy: targets.get(doc.data().householdId) ?? NO_HOUSEHOLD_OWNER,
          }),
        "rehomeFormerDinerProfiles",
      );
    },
  ]);
}

/**
 * The household's owner, who the diner profiles there follow, or
 * [NO_HOUSEHOLD_OWNER] when it has no owner among its members. Null while [uid]
 * is still a member.
 */
async function newDinerOwner(
  db: Firestore,
  householdId: string,
  uid: string,
): Promise<string | null> {
  const household = (
    await db.collection(Collections.households).doc(householdId).get()
  ).data();
  const members = memberIdsOf(household);
  if (members.includes(uid)) return null;
  const owner = household?.createdBy;
  return typeof owner === "string" && members.includes(owner)
    ? owner
    : NO_HOUSEHOLD_OWNER;
}
