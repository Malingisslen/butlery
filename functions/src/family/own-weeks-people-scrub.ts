/**
 * Taking people who are gone out of what accounts keep for themselves: their
 * own weeks (`weekly_menu_plans`), their own usual weeks
 * (`users/{uid}/settings/preferences`) and who ate what they have cooked
 * (`cook-event-people-scrub.ts`). Used when a member leaves a household
 * or stops sharing, and when a diner profile is deleted or loses a need.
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
import { MAX_HOUSEHOLDS_PER_USER, userSettingsRef } from "./active-household";
import { scrubPeopleFromCookEvents } from "./cook-event-people-scrub";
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
import {
  HeldKeys,
  KeySet,
  RENEWAL_WAIT_MS,
  Wait,
  heldInHousehold,
  keysOf,
  ownRowsWithoutReasons,
  realWait,
} from "./week-reason-scrub";

/** How many accounts are scrubbed at a time. */
const ACCOUNTS_AT_A_TIME = 5;

/** One account and the ids to take out of what it keeps. */
export interface AccountScrub {
  uid: string;
  gone: ReadonlySet<string>;
  /**
   * Allergen and diet keys somebody no longer has. Those that neither the
   * account nor anyone it lives with has come off the reasons in its weeks.
   * "any" judges every reason in them: whoever has left has nothing more to do
   * with the household's needs, and when two leave together the other one's
   * share is gone before its keys can be read.
   */
  reasons?: ReadonlySet<string> | "any";
}

/**
 * Takes [gone] out of every own week of [uid], past ones too: "Kopiera veckan"
 * takes who eats from an older week. `entries` is left alone, since only a
 * household's week holds change stamps and cooks. The reasons in [lost] come
 * out of the dishes' `variants` in the same write.
 */
export async function scrubPeopleFromOwnWeeks(
  db: Firestore,
  uid: string,
  gone: ReadonlySet<string>,
  budget?: TimeBudget,
  lost?: KeySet,
): Promise<WeekScrubCount> {
  if (gone.size === 0 && lost === undefined) return { scanned: 0, changed: 0 };
  const now = new Date();
  const weeks = db.collection(WEEKLY_MENU_PLANS)
    .where("userId", "==", uid)
    .orderBy(FieldPath.documentId());
  const { scanned, changed, capped } = await scrubWeekPages(
    db, weeks, gone, "own weeks", {
      keepMarks: true,
      budget,
      rewriteVariants: (week, weekId) =>
        lost === undefined ? null : ownRowsWithoutReasons(week, weekId, lost, now),
    });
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

/** The cooked dishes of every account in [accounts]. Returns how many it wrote. */
export async function scrubAccountsCookEvents(
  db: Firestore,
  accounts: readonly AccountScrub[],
  budget: TimeBudget,
): Promise<number> {
  let changed = 0;
  await forEachAccount(accounts, "cooked dishes", budget, async ({ uid, gone }) => {
    changed += await scrubPeopleFromCookEvents(db, uid, gone, budget);
  });
  return changed;
}

export type HeldIn = (householdId: string) => Promise<HeldKeys>;

/** What each household's people avoid, read once however many accounts ask. */
export function heldOnce(db: Firestore): HeldIn {
  const read = new Map<string, Promise<HeldKeys>>();
  return (householdId) => {
    const known = read.get(householdId) ??
      heldInHousehold(db, householdId).then(({ held }) => held);
    read.set(householdId, known);
    return known;
  };
}

/** The keys on [uid]'s own list. */
async function ownKeys(db: Firestore, uid: string): Promise<string[]> {
  const settings = await userSettingsRef(db, uid).get();
  // Also a list stored without its consent record: kept too long is a smaller
  // fault than a swap taken from someone who needs it.
  return keysOf(settings.data()?.allergenPreferences);
}

/**
 * What [uid] and everyone it lives with avoid, or null when it is in more
 * households than are read. A read that fails throws, so nothing unread counts
 * as gone.
 */
export async function heldAround(
  db: Firestore,
  uid: string,
  heldIn: HeldIn,
): Promise<ReadonlySet<string> | null> {
  const households = await householdsNow(db, uid);
  if (households === null) {
    logger.warn("[own-weeks-people-scrub] too many households; reasons kept");
    return null;
  }
  const all = await Promise.all(households.map(({ id }) => heldIn(id)));
  return new Set([
    ...await ownKeys(db, uid),
    ...all.flatMap((h) => [...h.allergens, ...h.diets]),
  ]);
}

/** The reasons [scrub] is to take, less those somebody around it still has. */
async function lostReasons(
  db: Firestore,
  { uid, reasons }: AccountScrub,
  heldIn: HeldIn,
): Promise<KeySet | undefined> {
  if (reasons === undefined || (reasons !== "any" && reasons.size === 0)) return undefined;
  const held = await heldAround(db, uid, heldIn);
  if (held === null) return undefined;
  if (reasons === "any") return { has: (key) => !held.has(key) };
  const gone = new Set([...reasons].filter((key) => !held.has(key)));
  return gone.size > 0 ? gone : undefined;
}

/**
 * The own weeks of every account in [accounts]. When it cannot be read who
 * still has a need, the people are taken out all the same and the run fails
 * afterwards, so that a repeated one takes the reasons.
 */
export async function scrubAccountsOwnWeeks(
  db: Firestore,
  accounts: readonly AccountScrub[],
  budget: TimeBudget,
): Promise<WeekScrubCount> {
  const total = { scanned: 0, changed: 0 };
  const heldIn = heldOnce(db);
  await forEachAccount(accounts, "own weeks", budget, async (account) => {
    let lost: KeySet | undefined;
    let unread: ScrubStepError | undefined;
    try {
      lost = await lostReasons(db, account, heldIn);
    } catch (err) {
      unread = ScrubStepError.from("reasons in own weeks", err);
    }
    const { scanned, changed } =
      await scrubPeopleFromOwnWeeks(db, account.uid, account.gone, budget, lost);
    total.scanned += scanned;
    total.changed += changed;
    if (unread !== undefined) throw unread;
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
 *
 * A leaver's weeks also lose the household's needs. What a leaver shared goes
 * out of the others' weeks in `onHouseholdAllergenShareWritten`.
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
    if (left) {
      // Even with nobody to take out: two who still share another household may
      // no longer share this one's diners.
      accounts.push({ uid, gone, reasons: "any" });
    } else if (gone.size > 0) {
      accounts.push({ uid, gone });
    }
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
  wait: Wait = realWait,
): Promise<void> {
  const accounts = await accountsAfterLeave(db, householdId, before, after, budget);
  if (accounts.length === 0) return;
  let failure: unknown;
  let usualWeeks = 0;
  let cookedDishes = 0;
  try {
    usualWeeks = await scrubAccountsUsualWeeks(db, accounts, budget);
  } catch (err) {
    failure = err;
  }
  try {
    cookedDishes = await scrubAccountsCookEvents(db, accounts, budget);
  } catch (err) {
    failure ??= err;
  }
  // Reasons no event names are judged here, so a consent somebody is renewing
  // right now must be back before it counts as gone.
  await wait(RENEWAL_WAIT_MS);
  const weeks = await scrubAccountsOwnWeeks(db, accounts, budget);
  if (failure !== undefined) throw failure;
  logger.info("[onHouseholdWritten] own weeks follow who left", {
    household: hashUid(householdId),
    accounts: accounts.length,
    usualWeeks,
    cookedDishes,
    ...weeks,
  });
}
