/**
 * Hushållet del 5b: a member's own trip, `households/{hid}/household_away/{uid}`
 * (`from`, `to` as calendar days "YYYY-MM-DD"). The server's part:
 *  - a member who leaves loses their trip in that household
 *    (`onHouseholdWritten`);
 *  - a trip that has ended is deleted by the weekly family sweep
 *    (`runHouseholdRetention`).
 */

import { DocumentReference, Firestore } from "firebase-admin/firestore";
import { commitInChunks } from "../shared/batch-update";
import { Collections } from "../shared/collections";

const DAY_MS = 24 * 60 * 60 * 1000;
const PAGE_SIZE = 400;

/**
 * Deletes each of [departed]'s trip in [householdId]. A trip that is not
 * there is no error, so a retried event deletes nothing twice.
 */
export async function deleteDepartedAway(
  db: Firestore,
  householdId: string,
  departed: readonly string[],
): Promise<void> {
  if (departed.length === 0) return;
  const trips = db
    .collection(Collections.households)
    .doc(householdId)
    .collection(Collections.householdAway);
  for (const uid of departed) {
    await trips.doc(uid).delete();
  }
}

/** [now]'s calendar day in Stockholm, as "YYYY-MM-DD". */
export function stockholmDay(now: Date): string {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: "Europe/Stockholm",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).formatToParts(now);
  const get = (type: string) => parts.find((p) => p.type === type)?.value;
  return `${get("year")}-${get("month")}-${get("day")}`;
}

/**
 * The last day a trip may end on and still be kept: yesterday in Stockholm.
 * A trip whose `to` is before it is deleted.
 */
export function awayRetentionCutoff(now: Date): string {
  const [y, m, d] = stockholmDay(now).split("-").map(Number);
  return new Date(Date.UTC(y, m - 1, d) - DAY_MS).toISOString().slice(0, 10);
}

/**
 * Deletes [household]'s trips whose `to` is before yesterday in Stockholm
 * and returns how many it deleted. Throws on a failed batch, so the caller
 * can count it.
 */
export async function purgeEndedHouseholdAway(
  db: Firestore,
  household: DocumentReference,
  now: Date,
  pageSize: number = PAGE_SIZE,
): Promise<number> {
  const cutoff = awayRetentionCutoff(now);
  const trips = household.collection(Collections.householdAway);
  let deleted = 0;
  let after: FirebaseFirestore.QueryDocumentSnapshot | null = null;
  for (;;) {
    let query = trips.where("to", "<", cutoff).orderBy("to").limit(pageSize);
    if (after !== null) query = query.startAfter(after);
    const page = await query.get();
    deleted += await commitInChunks(db, page.docs, (batch, d) => batch.delete(d.ref), {
      label: "purgeEndedHouseholdAway",
      strict: true,
    });
    if (page.size < pageSize) break;
    after = page.docs[page.size - 1];
  }
  return deleted;
}
