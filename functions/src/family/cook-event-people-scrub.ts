/**
 * Taking people who are gone out of who ate what somebody has cooked
 * (`recipe_cook_events/{uid}/events`, BUT-2739). The dish, the day, the rating
 * and the note are the cook's own and stay.
 *
 * Only here: `firestore.rules` lets no client change who ate.
 */

import { FieldPath, FieldValue, Firestore, QueryDocumentSnapshot } from "firebase-admin/firestore";
import { ScrubStepError, TimeBudget, budgetLeft } from "./week-people-scrub";

const STEP = "cooked dishes";
const PAGE_SIZE = 50;
const NOT_FOUND = 5;

/**
 * Takes [gone] out of every cooked dish of [uid]. Returns how many it wrote.
 * Asks for the dishes that name each of them, so the others are not read. One
 * that fails does not stop the rest; the first failure is thrown at the end.
 */
export async function scrubPeopleFromCookEvents(
  db: Firestore,
  uid: string,
  gone: ReadonlySet<string>,
  budget?: TimeBudget,
): Promise<number> {
  const events = db.collection("recipe_cook_events").doc(uid).collection("events");
  let changed = 0;
  let failure: ScrubStepError | undefined;
  for (const id of gone) {
    const naming = events
      .where("attendeeMemberIds", "array-contains", id)
      .orderBy(FieldPath.documentId());
    let last: QueryDocumentSnapshot | undefined;
    for (;;) {
      if (!budgetLeft(budget)) throw ScrubStepError.outOfTime(STEP);
      let docs: QueryDocumentSnapshot[];
      try {
        docs = (await (last === undefined ? naming : naming.startAfter(last))
          .limit(PAGE_SIZE).get()).docs;
      } catch (err) {
        throw ScrubStepError.from(STEP, err);
      }
      await Promise.all(docs.map(async (doc) => {
        try {
          await doc.ref.update({ attendeeMemberIds: FieldValue.arrayRemove(id) });
          changed++;
        } catch (err) {
          // Undone with "Ångra" meanwhile.
          if ((err as { code?: unknown })?.code === NOT_FOUND) return;
          failure ??= ScrubStepError.from(STEP, err);
        }
      }));
      if (docs.length < PAGE_SIZE) break;
      last = docs[docs.length - 1];
    }
  }
  if (failure !== undefined) throw failure;
  return changed;
}
