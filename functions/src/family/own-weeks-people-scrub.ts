/**
 * Taking people who are gone out of what accounts keep for themselves: their
 * own weeks (`weekly_menu_plans`) and their own usual weeks
 * (`users/{uid}/settings/preferences`). Used when a member leaves a household
 * and when a diner profile is deleted.
 *
 * Usual weeks go first: until they are done, a phone with an older copy can
 * save the id again.
 *
 * Nothing here logs a person's id, and every failure is a [ScrubStepError].
 */

import { logger } from "firebase-functions/logger";
import {
  DocumentData,
  FieldPath,
  Firestore,
} from "firebase-admin/firestore";
import { Collections } from "../shared/collections";
import { hashUid } from "../shared/hash-uid";
import { MAX_HOUSEHOLDS_PER_USER } from "./active-household";
import { memberIdsOf } from "./group-household";
import { WEEKLY_MENU_PLANS } from "./household-week-handover";
import { scrubPeopleFromOwnUsualWeeks } from "./usual-weeks-scrub";
import {
  ScrubStepError,
  TimeBudget,
  WEEK_SCAN_CAP,
  WeekScrubCount,
  budgetLeft,
  scrubWeekPages,
} from "./week-people-scrub";

/** How many accounts are scrubbed at a time. */
const ACCOUNTS_AT_A_TIME = 5;

/** One account and the ids to take out of what it keeps. */
export interface AccountScrub {
  uid: string;
  gone: ReadonlySet<string>;
}

/**
 * Takes [gone] out of every own week of [uid], past ones too: "Kopiera veckan"
 * takes who eats from an older week. `entries` is left alone, since only a
 * household's week holds change stamps and cooks.
 */
export async function scrubPeopleFromOwnWeeks(
  db: Firestore,
  uid: string,
  gone: ReadonlySet<string>,
  budget?: TimeBudget,
): Promise<WeekScrubCount> {
  if (gone.size === 0) return { scanned: 0, changed: 0 };
  const weeks = db.collection(WEEKLY_MENU_PLANS)
    .where("userId", "==", uid)
    .orderBy(FieldPath.documentId());
  const { scanned, changed, capped } = await scrubWeekPages(
    db, weeks, gone, "own weeks", { keepMarks: true, budget });
  if (capped) {
    logger.warn("[own-weeks-people-scrub] own week scan reached its cap", {
      cap: WEEK_SCAN_CAP,
    });
  }
  return { scanned, changed };
}

/**
 * Runs [work] for each of [items], [ACCOUNTS_AT_A_TIME] at a time. One that
 * fails does not stop the others; the first failure is thrown at the end.
 */
async function forEachAccount<T>(
  items: readonly T[],
  step: string,
  budget: TimeBudget,
  work: (item: T) => Promise<void>,
): Promise<void> {
  const queue = [...items];
  let failure: ScrubStepError | undefined;
  const worker = async (): Promise<void> => {
    for (let item = queue.shift(); item !== undefined; item = queue.shift()) {
      try {
        if (!budgetLeft(budget)) throw ScrubStepError.outOfTime(step);
        await work(item);
      } catch (err) {
        failure ??= ScrubStepError.from(step, err);
      }
    }
  };
  await Promise.all(Array.from({ length: ACCOUNTS_AT_A_TIME }, worker));
  if (failure !== undefined) throw failure;
}

/** The usual weeks of every account in [accounts]. Returns how many it wrote. */
export async function scrubAccountsUsualWeeks(
  db: Firestore,
  accounts: readonly AccountScrub[],
  budget: TimeBudget,
): Promise<number> {
  let changed = 0;
  await forEachAccount(accounts, "own usual weeks", budget, async ({ uid, gone }) => {
    if (await scrubPeopleFromOwnUsualWeeks(db, uid, gone)) changed++;
  });
  return changed;
}

/** The own weeks of every account in [accounts]. */
export async function scrubAccountsOwnWeeks(
  db: Firestore,
  accounts: readonly AccountScrub[],
  budget: TimeBudget,
): Promise<WeekScrubCount> {
  const total = { scanned: 0, changed: 0 };
  await forEachAccount(accounts, "own weeks", budget, async ({ uid, gone }) => {
    const { scanned, changed } = await scrubPeopleFromOwnWeeks(db, uid, gone, budget);
    total.scanned += scanned;
    total.changed += changed;
  });
  return total;
}

/** The households [uid] is in now, or null when there are more than the app reads. */
async function householdsNow(
  db: Firestore,
  uid: string,
): Promise<{ id: string; members: string[] }[] | null> {
  const snap = await db.collection(Collections.households)
    .where("memberUserIds", "array-contains", uid)
    .limit(MAX_HOUSEHOLDS_PER_USER + 1)
    .get();
  if (snap.size > MAX_HOUSEHOLDS_PER_USER) return null;
  return snap.docs.map((d) => ({ id: d.id, members: memberIdsOf(d.data()) }));
}

/**
 * What a leave means for each account: the remaining members lose the leavers,
 * and a leaver loses the other members and the household's diner profiles.
 * Whoever the account still shares a household with stays, which covers a
 * leaver who has rejoined.
 */
async function accountsAfterLeave(
  db: Firestore,
  householdId: string,
  before: DocumentData | undefined,
  after: DocumentData | undefined,
  budget: TimeBudget,
): Promise<AccountScrub[]> {
  const step = "own weeks after a leave";
  const was = memberIdsOf(before);
  const stayed = new Set(memberIdsOf(after));
  const departed = was.filter((id) => !stayed.has(id));
  if (departed.length === 0) return [];
  let diners: string[];
  try {
    const snap = await db.collection(Collections.dinerProfiles)
      .where("householdId", "==", householdId)
      .select()
      .get();
    diners = snap.docs.map((d) => d.id);
  } catch (err) {
    throw ScrubStepError.from(step, err);
  }

  const accounts: AccountScrub[] = [];
  await forEachAccount([...new Set([...stayed, ...was])], step, budget, async (uid) => {
    const households = await householdsNow(db, uid);
    if (households === null) {
      logger.warn("[own-weeks-people-scrub] too many households; account skipped", {
        household: hashUid(householdId),
      });
      return;
    }
    const left = !stayed.has(uid);
    if (left && households.some((h) => h.id === householdId)) return;
    const shared = new Set([uid, ...households.flatMap((h) => h.members)]);
    const gone = new Set((left ? [...was, ...diners] : departed)
      .filter((id) => !shared.has(id)));
    if (gone.size > 0) accounts.push({ uid, gone });
  });
  return accounts;
}

/** The last step of `onHouseholdWritten` when a member has left. */
export async function scrubOwnWeeksAfterLeave(
  db: Firestore,
  householdId: string,
  before: DocumentData | undefined,
  after: DocumentData | undefined,
  budget: TimeBudget,
): Promise<void> {
  const accounts = await accountsAfterLeave(db, householdId, before, after, budget);
  if (accounts.length === 0) return;
  let failure: unknown;
  let usualWeeks = 0;
  try {
    usualWeeks = await scrubAccountsUsualWeeks(db, accounts, budget);
  } catch (err) {
    failure = err;
  }
  const weeks = await scrubAccountsOwnWeeks(db, accounts, budget);
  if (failure !== undefined) throw failure;
  logger.info("[onHouseholdWritten] own weeks follow who left", {
    household: hashUid(householdId),
    accounts: accounts.length,
    usualWeeks,
    ...weeks,
  });
}
