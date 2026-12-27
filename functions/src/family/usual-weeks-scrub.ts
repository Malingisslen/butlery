/**
 * BUT-2539: taking a person out of the usual weeks (`usualWeeks`) that a
 * household shares (`households/{hid}`) or another account keeps
 * (`users/{uid}/settings/preferences`).
 *
 * `usualWeeksEpoch` beside the field is raised in the same write. A client's
 * save names the epoch it was built on and `firestore.rules` refuses another
 * one, so a phone that was offline cannot write the person back. It is raised
 * for a leaver nobody's stored weeks name, too: the phone's own copy may.
 */

import {
  DocumentData,
  DocumentReference,
  Firestore,
} from "firebase-admin/firestore";
import { Collections } from "../shared/collections";
import { memberIdsOf } from "./group-household";
import { userSettingsRef } from "./active-household";

function epochOf(doc: DocumentData | undefined): number {
  const epoch: unknown = doc?.usualWeeksEpoch;
  return typeof epoch === "number" ? epoch : 0;
}

function isMap(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

/**
 * `usualWeeks` without [gone] in `people` and in every week's `away`, or null
 * when it names none of them.
 */
export function usualWeeksWithout(
  raw: unknown,
  gone: ReadonlySet<string>,
): Record<string, unknown> | null {
  if (!isMap(raw)) return null;
  let changed = false;
  const without = (list: unknown): unknown => {
    if (!Array.isArray(list)) return list;
    const kept = list.filter((id) => !(typeof id === "string" && gone.has(id)));
    if (kept.length !== list.length) changed = true;
    return kept;
  };
  const out: Record<string, unknown> = { ...raw };
  if ("people" in raw) out.people = without(raw.people);
  if (Array.isArray(raw.weeks)) {
    out.weeks = raw.weeks.map((week) =>
      isMap(week) && "away" in week ? { ...week, away: without(week.away) } : week);
  }
  return changed ? out : null;
}

/**
 * The `update()` fields that take [gone] out of [doc] and raise its epoch to
 * at least [floor], or null when there is nothing to do. [floor] comes from
 * the event that is handled, so a retry does not raise the epoch once more
 * and refuse a save made in between.
 */
export function planUsualWeeksScrub(
  doc: DocumentData | undefined,
  gone: ReadonlySet<string>,
  floor = 0,
): Record<string, unknown> | null {
  if (doc === undefined) return null;
  const now = epochOf(doc);
  const scrubbed = usualWeeksWithout(doc.usualWeeks, gone);
  const epoch = scrubbed !== null ? Math.max(now + 1, floor) : Math.max(now, floor);
  if (scrubbed === null && epoch === now) return null;
  return {
    usualWeeksEpoch: epoch,
    ...(scrubbed !== null ? { usualWeeks: { ...scrubbed, epoch } } :
      isMap(doc.usualWeeks) ? { "usualWeeks.epoch": epoch } : {}),
  };
}

/**
 * Takes [departed] out of the usual weeks of [householdId], leaving out anyone
 * who is a member again. [before] is the household as the event found it.
 * `updatedAt` is left alone: it is the household's activity signal.
 */
export async function scrubDepartedFromUsualWeeks(
  db: Firestore,
  householdId: string,
  before: DocumentData | undefined,
  departed: string[],
): Promise<boolean> {
  const ref = db.collection(Collections.households).doc(householdId);
  return db.runTransaction(async (tx) => {
    const fresh = (await tx.get(ref)).data();
    const members = new Set(memberIdsOf(fresh));
    const gone = new Set(departed.filter((id) => !members.has(id)));
    if (gone.size === 0) return false;
    const update = planUsualWeeksScrub(fresh, gone, epochOf(before) + 1);
    if (update === null) return false;
    tx.update(ref, update);
    return true;
  });
}

/** Erases [uid] from the usual weeks on [ref]. True when it wrote. */
export async function eraseFromUsualWeeks(
  db: Firestore,
  ref: DocumentReference,
  uid: string,
): Promise<boolean> {
  return db.runTransaction(async (tx) => {
    const update = planUsualWeeksScrub((await tx.get(ref)).data(), new Set([uid]));
    if (update === null) return false;
    tx.update(ref, update);
    return true;
  });
}

/**
 * Takes [gone] out of [uid]'s own usual weeks and raises the epoch whether or
 * not the stored weeks name them, since an older copy on a phone may. A
 * repeated event therefore raises it once more, which can refuse a save made
 * in between; the app then says that the weeks changed.
 *
 * The document also holds the account's allergens and consent, so only the
 * usual weeks' two fields are written, with `update()`; an account without the
 * document gets none.
 */
export async function scrubPeopleFromOwnUsualWeeks(
  db: Firestore,
  uid: string,
  gone: ReadonlySet<string>,
): Promise<boolean> {
  if (gone.size === 0) return false;
  const ref = userSettingsRef(db, uid);
  return db.runTransaction(async (tx) => {
    const doc = (await tx.get(ref)).data();
    const update = planUsualWeeksScrub(doc, gone, epochOf(doc) + 1);
    if (update === null) return false;
    tx.update(ref, update);
    return true;
  });
}
