/**
 * What a party's food had to be (`partyNeeds`, BUT-2546) can say something
 * about a guest's health, so it goes once the day is over. The app stops
 * using and storing it by itself; this takes the weeks nobody saves again.
 *
 * BUT-2748: a dish chosen for the guests keeps their need as its reason until
 * the day is over (`week-reason-scrub.ts`). It goes in the same write as the
 * needs, unless somebody at home has the need too. When that cannot be read
 * both stay for the next run: without the needs nothing says which reason to
 * look for.
 *
 * Runs on Mondays, when every passed day but one of the running week lies in
 * a week that has ended, so no phone is editing what is rewritten here. Logs
 * counts only.
 */

import { randomUUID } from "crypto";
import { logger } from "firebase-functions/logger";
import {
  DocumentData,
  DocumentReference,
  FieldValue,
  Firestore,
  Query,
  QueryDocumentSnapshot,
  QuerySnapshot,
  Transaction,
  getFirestore,
} from "firebase-admin/firestore";
import { Collections } from "../shared/collections";
import { isValidDocId } from "../shared/valid-doc-id";
import { stockholmDay } from "./household-away";
import { HeldIn, heldAround, heldOnce } from "./own-weeks-people-scrub";
import { mondayOfWeekId, withoutPassedNeeds } from "./party-need-days";
import {
  heldInHousehold,
  householdRowsWithoutReasons,
  keysNotHeld,
  ownRowsWithoutReasons,
} from "./week-reason-scrub";

export { mondayOfWeekId, withoutPassedNeeds };

const PAGE_SIZE = 300;
/** Below the weekly chain's limit per task, which would stop the whole chain. */
const BUDGET_MS = 45 * 1000;
export interface PartyNeedsPurge {
  read: number;
  rewritten: number;
  failed: number;
  /** Left for the next run when the time was up. */
  deferred: number;
  /** Pages were left unread, so nobody knows what they hold. */
  outOfTime: boolean;
}

/** The keys [needs] holds, day names left out. */
function needKeys(needs: string): string[] {
  return needs.split(";")
    .flatMap((part) => (part.split(":")[1] ?? "").split(","))
    .map((key) => key.trim())
    .filter((key) => key !== "");
}

/** [week]'s rows without those of [keys] nobody has, or null when none goes. */
type Rows = (tx: Transaction, week: DocumentData, keys: Set<string>) => Promise<unknown[] | null>;

/** Reads who has a need around the week at [ref]. A read that fails throws. */
async function judgeOf(
  db: Firestore, ref: DocumentReference, userId: unknown, heldIn: HeldIn, now: Date,
): Promise<Rows> {
  const household = ref.parent.parent;
  if (household !== null) {
    const { held, members } = await heldInHousehold(db, household.id);
    return (tx, week, keys) => householdRowsWithoutReasons(
      db, tx, week, ref.id, { gone: keysNotHeld(keys, held), held, members }, stockholmDay(now));
  }
  const held = isValidDocId(userId) ? await heldAround(db, userId, heldIn) : null;
  return async (_tx, week, keys) => held === null ? null : ownRowsWithoutReasons(
    week, ref.id, new Set([...keys].filter((key) => !held.has(key))), now);
}

async function purgeWeek(
  db: Firestore,
  ref: DocumentReference,
  monday: number | null,
  now: Date,
  heldIn: HeldIn,
): Promise<boolean> {
  const today = stockholmDay(now);
  const attempt = (judge?: Rows) => db.runTransaction(async (tx) => {
    const week = (await tx.get(ref)).data();
    if (typeof week?.partyNeeds !== "string") return { done: false };
    const left = withoutPassedNeeds(week.partyNeeds, monday, today);
    if (left === null) return { done: false };
    const coming = new Set(needKeys(left));
    const passed = new Set(needKeys(week.partyNeeds).filter((key) => !coming.has(key)));
    const reasoned = Array.isArray(week.variants) &&
      week.variants.some((row) => passed.has(row?.reasonKey));
    // Few weeks have such a dish, and only they cost the reads.
    if (reasoned && judge === undefined) return { judge: week.userId as unknown };
    const rows = reasoned && judge !== undefined ? await judge(tx, week, passed) : null;
    // `updatedAt` stays: a household's dormancy is read from it.
    tx.update(ref, {
      ...(rows === null ? {} : { variants: rows.length > 0 ? rows : FieldValue.delete() }),
      partyNeeds: left === "" ? FieldValue.delete() : left,
      revId: randomUUID(),
      baseRevId: typeof week.revId === "string" ? week.revId : null,
    });
    return { done: true };
  });
  let result = await attempt();
  if ("judge" in result) result = await attempt(await judgeOf(db, ref, result.judge, heldIn, now));
  return result.done === true;
}

function isHouseholdWeek(ref: DocumentReference): boolean {
  const household = ref.parent.parent;
  return household !== null &&
    household.parent.id === Collections.households &&
    household.parent.parent === null;
}

/**
 * Takes the passed days' needs off every week that holds some. One week's
 * failure does not stop the next, and no week is started after [budgetMs].
 */
export async function purgePassedPartyNeeds(
  db: Firestore,
  now: Date,
  pageSize: number = PAGE_SIZE,
  budgetMs: number = BUDGET_MS,
): Promise<PartyNeedsPurge> {
  const deadline = Date.now() + budgetMs;
  const today = stockholmDay(now);
  const heldIn = heldOnce(db);
  const result: PartyNeedsPurge = { read: 0, rewritten: 0, failed: 0, deferred: 0, outOfTime: false };
  const sources: { query: Query; mine: (ref: DocumentReference) => boolean }[] = [
    { query: db.collection("weekly_menu_plans"), mine: () => true },
    { query: db.collectionGroup(Collections.householdWeeks), mine: isHouseholdWeek },
  ];
  for (const { query, mine } of sources) {
    const holding = query.where("partyNeeds", ">", "").orderBy("partyNeeds").limit(pageSize);
    let after: QueryDocumentSnapshot | null = null;
    for (;;) {
      const page: QuerySnapshot = await (after === null ? holding : holding.startAfter(after)).get();
      result.read += page.size;
      for (const doc of page.docs) {
        if (!mine(doc.ref)) continue;
        const monday = mondayOfWeekId(doc.id);
        // Most rows hold a party still to come: judged from the page, so they
        // cost no second read.
        if (withoutPassedNeeds(String(doc.get("partyNeeds")), monday, today) === null) continue;
        if (Date.now() >= deadline) {
          result.deferred++;
          continue;
        }
        try {
          if (await purgeWeek(db, doc.ref, monday, now, heldIn)) result.rewritten++;
        } catch (err) {
          result.failed++;
          logger.error("party_needs.week_failed", {
            code: (err as { code?: unknown })?.code ?? null,
          });
        }
      }
      if (page.size < pageSize) break;
      if (Date.now() >= deadline) {
        result.outOfTime = true;
        break;
      }
      after = page.docs[page.size - 1];
    }
  }
  return result;
}

/** The task in `WEEKLY_REPORT_TASKS`. Throws when a week was left behind. */
export async function runPurgePassedPartyNeeds(
  deps: { db?: Firestore; now?: Date; budgetMs?: number } = {},
): Promise<void> {
  const result = await purgePassedPartyNeeds(
    deps.db ?? getFirestore(), deps.now ?? new Date(), PAGE_SIZE, deps.budgetMs);
  logger.info("party_needs.purged", result);
  if (result.failed > 0 || result.deferred > 0 || result.outOfTime) {
    throw new Error(
      `party needs left behind: ${result.failed} failed, ${result.deferred} deferred, ` +
      `out of time: ${result.outOfTime}`);
  }
}
