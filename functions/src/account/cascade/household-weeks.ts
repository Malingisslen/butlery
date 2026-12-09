/**
 * Hushållet del 1 (1a-ii): account deletion for the household's weeks
 * (`households/{hid}/weeks/{YYYY-Www}`).
 *
 * Three legs, called from `family.ts`:
 *  - A household that is torn down loses its weeks first, and the household
 *    document is deleted only once none is left, so a failure leaves the
 *    household standing and the retry finds it again.
 *  - A household the user is still a member of is scrubbed of the uid in every
 *    week before the membership update that hides it from the re-entry query.
 *  - A household the user LEFT earlier still names them on dishes they
 *    proposed or voted for (BUT-1971). Those weeks are found through
 *    `contributorUserIds` across the `weeks` collection group, filtered on a
 *    `households` parent.
 *
 * Every week rewrite runs in its own transaction with a new `revId` and the
 * stored one in `baseRevId`, so an app holding the week from before the
 * erasure is refused instead of writing the uid back. `createdAt` and
 * `updatedAt` are left alone: `updatedAt` is the household's activity signal
 * for `purgeDormantFamilyData`, and an erasure is not activity.
 */

import {
  DocumentData,
  DocumentReference,
  FieldValue,
  Firestore,
  Query,
  QueryDocumentSnapshot,
} from "firebase-admin/firestore";
import { randomUUID } from "crypto";
import { logger } from "firebase-functions/logger";
import { Collections } from "../../shared/collections";
import {
  WEEK_PAGE_SIZE,
  lastChangedDeletes,
  planDepartedWeekScrub,
  withoutChangeStampOf,
} from "../../family/on-household-written";
import { logLegFailure } from "./core";

export interface ErasedWeekPatch {
  presenceBySlot?: Record<string, unknown>;
  awayBySlot?: Record<string, unknown>;
  lunchboxes?: Record<string, unknown>;
  entries?: Record<string, unknown>[];
  /** True when `contributorUserIds` names the uid. */
  removeContributor: boolean;
  /** True when `lastChangedBy` names the uid. */
  removeLastChanged: boolean;
  revId: string;
  baseRevId: string | null;
}

/**
 * `entries` without [uid] as proposer, voter, recipe owner or the one who
 * last changed the dish, or null when no entry names them. An entry that is not a map is kept
 * as it is.
 */
function scrubEntries(
  raw: unknown,
  uid: string,
): Record<string, unknown>[] | null {
  if (!Array.isArray(raw)) return null;
  let changed = false;
  const gone = new Set([uid]);
  const out = raw.map((e) => {
    if (e === null || typeof e !== "object" || Array.isArray(e)) return e;
    const unstamped = withoutChangeStampOf(e, gone);
    if (unstamped !== null) changed = true;
    const entry = unstamped ?? { ...(e as Record<string, unknown>) };
    if (entry.proposedBy === uid) {
      delete entry.proposedBy;
      changed = true;
    }
    // Hushållet del 3a: the dish's recipe owner. The grant itself goes in
    // the `household_recipe_grants` step.
    if (entry.recipeOwnerId === uid) {
      delete entry.recipeOwnerId;
      changed = true;
    }
    const voted = entry.votedInBy;
    if (Array.isArray(voted)) {
      const kept = voted.filter((v) => v !== uid);
      if (kept.length !== voted.length) {
        changed = true;
        if (kept.length === 0) {
          delete entry.votedInBy;
        } else {
          entry.votedInBy = kept;
        }
      }
    }
    return entry;
  });
  return changed ? (out as Record<string, unknown>[]) : null;
}

/**
 * The write that takes [uid] out of every person field of [week], or null
 * when the week does not name them. Pure: [mintRevId] supplies the new
 * `revId`.
 */
export function planErasedWeekScrub(
  week: DocumentData | undefined,
  uid: string,
  mintRevId: () => string = randomUUID,
): ErasedWeekPatch | null {
  if (week === undefined) return null;
  const roles = planDepartedWeekScrub(week, new Set([uid]), () => "");
  const entries = scrubEntries(week.entries, uid);
  const removeContributor = Array.isArray(week.contributorUserIds) &&
    (week.contributorUserIds as unknown[]).includes(uid);
  const removeLastChanged = roles?.removeLastChanged === true;
  if (
    roles === null && entries === null && !removeContributor &&
    !removeLastChanged
  ) {
    return null;
  }
  // `entries` comes from [scrubEntries], which takes the uid's change stamps
  // too, so the roles patch's own `entries` is not needed.
  return {
    ...(roles?.presenceBySlot !== undefined
      ? { presenceBySlot: roles.presenceBySlot }
      : {}),
    ...(roles?.awayBySlot !== undefined ? { awayBySlot: roles.awayBySlot } : {}),
    ...(roles?.lunchboxes !== undefined ? { lunchboxes: roles.lunchboxes } : {}),
    ...(entries !== null ? { entries } : {}),
    removeContributor,
    removeLastChanged,
    revId: mintRevId(),
    baseRevId: typeof week.revId === "string" ? week.revId : null,
  };
}

/** Re-reads [ref] and erases [uid] from it. True when it wrote. */
async function eraseFromWeek(
  db: Firestore,
  ref: DocumentReference,
  uid: string,
): Promise<boolean> {
  return db.runTransaction(async (tx) => {
    const fresh = await tx.get(ref);
    const patch = planErasedWeekScrub(fresh.data(), uid);
    if (!fresh.exists || patch === null) return false;
    const { removeContributor, removeLastChanged, baseRevId, ...fields } = patch;
    tx.update(ref, {
      ...fields,
      baseRevId: baseRevId ?? FieldValue.delete(),
      ...(removeLastChanged ? lastChangedDeletes() : {}),
      // `arrayRemove`: the rules refuse a client write that drops a
      // contributor, and only the Admin SDK may take one out.
      ...(removeContributor
        ? { contributorUserIds: FieldValue.arrayRemove(uid) }
        : {}),
    });
    return true;
  });
}

function weeksOf(db: Firestore, householdId: string) {
  return db.collection(Collections.households).doc(householdId)
    .collection(Collections.householdWeeks);
}

/**
 * Deletes every week of [householdId] and throws unless none is left, so the
 * caller deletes the household only when its weeks are gone.
 */
export async function deleteHouseholdWeeks(
  db: Firestore,
  householdId: string,
): Promise<void> {
  const weeks = weeksOf(db, householdId);
  await db.recursiveDelete(weeks);
  const left = await weeks.limit(1).get();
  if (!left.empty) {
    throw new Error(`household ${householdId} still has weeks after delete`);
  }
}

/**
 * Erases [uid] from every week of [householdId], 50 a page. Throws on the
 * first failure, so the caller's membership update does not run.
 */
export async function eraseUidFromHouseholdWeeks(
  db: Firestore,
  householdId: string,
  uid: string,
): Promise<number> {
  return erasePaged(db, weeksOf(db, householdId), uid, () => true);
}

/** True for a week document directly under `households/{hid}/weeks`. */
export function isHouseholdWeekPath(path: string): boolean {
  const parts = path.split("/");
  return parts.length === 4 &&
    parts[0] === Collections.households &&
    parts[2] === Collections.householdWeeks;
}

/**
 * Erases [uid] from the weeks of households they are no longer a member of,
 * found through `contributorUserIds`. Weeks of current households were
 * already handled by the per-household leg and match nothing here.
 */
export async function eraseUidFromFormerHouseholdWeeks(
  db: Firestore,
  uid: string,
): Promise<boolean> {
  try {
    await erasePaged(
      db,
      db.collectionGroup(Collections.householdWeeks)
        .where("contributorUserIds", "array-contains", uid),
      uid,
      (doc) => isHouseholdWeekPath(doc.ref.path),
    );
    return true;
  } catch (err) {
    logLegFailure("household_weeks former", uid, err);
    return false;
  }
}

/**
 * Walks [query] by cursor, never by "what is left", and erases [uid] from
 * each document [keep] accepts. A document is re-read in its transaction
 * only when the page shows it names the uid.
 */
async function erasePaged(
  db: Firestore,
  query: Query,
  uid: string,
  keep: (doc: QueryDocumentSnapshot) => boolean,
): Promise<number> {
  let changed = 0;
  let last: QueryDocumentSnapshot | undefined;
  for (;;) {
    let page = query.limit(WEEK_PAGE_SIZE);
    if (last !== undefined) page = page.startAfter(last);
    const snap = await page.get();
    for (const doc of snap.docs) {
      if (!keep(doc)) continue;
      if (planErasedWeekScrub(doc.data(), uid) === null) continue;
      if (await eraseFromWeek(db, doc.ref, uid)) changed++;
    }
    if (snap.size < WEEK_PAGE_SIZE) break;
    last = snap.docs[snap.docs.length - 1];
  }
  return changed;
}

/**
 * Residual probe: household weeks whose `contributorUserIds` still names
 * [uid] after the cascade. A failed count counts as one, as in the other
 * probes, so a missing index reads as residue rather than an all-clear. A
 * change stamp the app wrote is counted through the same list, since its
 * save keeps every uid it stamps there; one another client wrote naming a
 * uid outside the list is not.
 */
export async function probeHouseholdWeeks(
  db: Firestore,
  uid: string,
): Promise<number> {
  try {
    const snap = await db.collectionGroup(Collections.householdWeeks)
      .where("contributorUserIds", "array-contains", uid)
      .count()
      .get();
    const count = snap.data().count ?? 0;
    if (count > 0) {
      logger.warn("[deletion-cascade] residual household weeks", {
        uid_prefix: uid.slice(0, 6),
        count,
      });
    }
    return count;
  } catch (err) {
    logLegFailure("probe household_weeks", uid, err);
    return 1;
  }
}
