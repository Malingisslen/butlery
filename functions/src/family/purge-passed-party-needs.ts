/**
 * What a party's food had to be (`partyNeeds`, BUT-2546) can say something
 * about a guest's health, so it goes once the day is over. The app stops
 * using and storing it by itself; this takes the weeks nobody saves again.
 *
 * Runs on Mondays, when every passed day but one of the running week lies in
 * a week that has ended, so no phone is editing what is rewritten here. The
 * day comes from the document's id, never from `weekStartDate`, which is the
 * saving phone's midnight. Logs counts only.
 */

import { randomUUID } from "crypto";
import { logger } from "firebase-functions/logger";
import {
  DocumentReference,
  FieldValue,
  Firestore,
  Query,
  QueryDocumentSnapshot,
  QuerySnapshot,
  getFirestore,
} from "firebase-admin/firestore";
import { Collections } from "../shared/collections";
import { stockholmDay } from "./household-away";

const DAY_MS = 24 * 60 * 60 * 1000;
const PAGE_SIZE = 300;
/** Below the weekly chain's limit per task, which would stop the whole chain. */
const BUDGET_MS = 45 * 1000;
const DAYS = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"];
const WEEK_KEY = /(?:^|_)(\d{4})-W(0[1-9]|[1-4]\d|5[0-3])$/;

/** The Monday, as UTC midnight, of the ISO week [id] ends with; else null. */
export function mondayOfWeekId(id: string): number | null {
  const match = WEEK_KEY.exec(id);
  if (match === null) return null;
  // 4 January is always in ISO week 1.
  const jan4 = new Date(Date.UTC(Number(match[1]), 0, 4));
  const weekday = jan4.getUTCDay() || 7;
  return jan4.getTime() + (1 - weekday + (Number(match[2]) - 1) * 7) * DAY_MS;
}

/**
 * [needs] without the days before [today] ("YYYY-MM-DD"), or null when no day
 * has passed. A part that names no weekday goes as well: nothing can tell when
 * its day is. A week without a date ([weekMonday] null) loses them all: the app
 * reads no such week, and what is kept there would never go.
 */
export function withoutPassedNeeds(
  needs: string,
  weekMonday: number | null,
  today: string,
): string | null {
  if (weekMonday === null) return "";
  const parts = needs.split(";").filter((p) => p.trim() !== "");
  const kept = parts.filter((part) => {
    const day = DAYS.indexOf(part.split(":")[0].trim());
    if (day < 0) return false;
    return new Date(weekMonday + day * DAY_MS).toISOString().slice(0, 10) >= today;
  });
  return kept.length === parts.length ? null : kept.map((p) => `${p};`).join("");
}

export interface PartyNeedsPurge {
  read: number;
  rewritten: number;
  failed: number;
  /** Left for the next run when the time was up. */
  deferred: number;
  /** Pages were left unread, so nobody knows what they hold. */
  outOfTime: boolean;
}

async function purgeWeek(
  db: Firestore,
  ref: DocumentReference,
  monday: number | null,
  today: string,
): Promise<boolean> {
  return db.runTransaction(async (tx) => {
    const week = (await tx.get(ref)).data();
    if (typeof week?.partyNeeds !== "string") return false;
    const left = withoutPassedNeeds(week.partyNeeds, monday, today);
    if (left === null) return false;
    // `updatedAt` stays: a household's dormancy is read from it.
    tx.update(ref, {
      partyNeeds: left === "" ? FieldValue.delete() : left,
      revId: randomUUID(),
      baseRevId: typeof week.revId === "string" ? week.revId : null,
    });
    return true;
  });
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
          if (await purgeWeek(db, doc.ref, monday, today)) result.rewritten++;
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
