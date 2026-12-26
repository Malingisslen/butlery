/**
 * Hushållet del 5a: when a household's week stops applying to someone, they
 * get its dishes for this and coming weeks as their own week (Malin
 * 2026-12-06: "den som lämnar får kopia av veckans + kommande veckors rätter
 * som egen vecka"). It stops applying when they leave or are removed (any
 * path: the group's reconcile, an admin, the minor backstop, handOverGroup),
 * when they are left alone in it, or when the group link goes.
 *
 * The week applied to a member when the household was the one their app
 * picks (`pickActiveHousehold`, with their "Mitt hem" choice), was linked to a group, had at least two
 * members and had `householdWeekStartedAt`, which only `startHouseholdWeek`
 * writes, and only once an app with the household week on has shown it.
 *
 * Nothing is copied for someone whose account is being erased (the
 * `erasures_in_progress` marker, or `users/{uid}` gone), read inside the
 * transaction that writes. A failed marker write in the cascade is swallowed
 * there, so a copy can still land during such a cascade; the residual probe
 * on `weekly_menu_plans` by `userId` is the backstop.
 *
 * Each dish is copied through an allowlist. A week of their own is
 * created where none exists; one they planned before the household week
 * applied to them is overwritten; one written since is left alone.
 *
 * Region: inherits europe-west1 via `setGlobalOptions` in index.ts.
 */

import { logger } from "firebase-functions/logger";
import {
  DocumentData,
  DocumentReference,
  DocumentSnapshot,
  FieldPath,
  Firestore,
  Timestamp,
  Transaction,
} from "firebase-admin/firestore";
import { randomUUID } from "crypto";
import { Collections } from "../shared/collections";
import { erasureUnderway } from "../social/hold-shares-on-block";
import { memberIdsOf, membersOf } from "./group-household";
import {
  HouseholdChoice,
  MAX_HOUSEHOLDS_PER_USER,
  homeHouseholdIdOf,
  isLinkedToGroup,
  pickActiveHousehold,
  userSettingsRef,
} from "./active-household";
import { WEEK_SCHEMA_VERSION, currentWeekKey } from "./start-household-week";

/** The person's own weeks, named as the cascade names them. */
export const WEEKLY_MENU_PLANS = "weekly_menu_plans";

/** How many weeks from this one are copied; the app plans about eight ahead. */
export const HANDOVER_WEEK_CAP = 26;

/**
 * A phone writes a week's `updatedAt` with its own clock and the household
 * week's start is server time, so a week is counted as from before only when
 * it is clearly older.
 */
export const CLOCK_MARGIN_MS = 10 * 60 * 1000;

/** Keys of a dish copied to the person's own week. */
export const COPIED_ENTRY_KEYS = [
  "id",
  "day",
  "slot",
  "recipeId",
  "recipeTitle",
  "recipeImageUrl",
] as const;

const REQUIRED_ENTRY_KEYS = ["id", "day", "slot", "recipeId", "recipeTitle"];

/**
 * Whether the household week can apply to [uid] on this document, before
 * asking which household their app picks.
 */
export function householdWeekCanApply(
  data: DocumentData | undefined,
  uid: string,
): boolean {
  if (data === undefined) return false;
  const members = memberIdsOf(data);
  return members.includes(uid) &&
    members.length >= 2 &&
    isLinkedToGroup(data) &&
    data.householdWeekStartedAt != null;
}

/**
 * The members the household week applied to on [before] that it cannot apply
 * to on [after]. Whether it really applied also depends on their other
 * households, which [weekStoppedFor] checks.
 */
export function handoverCandidates(
  before: DocumentData | undefined,
  after: DocumentData | undefined,
): string[] {
  return [...new Set(memberIdsOf(before))].filter(
    (uid) => householdWeekCanApply(before, uid) && !householdWeekCanApply(after, uid));
}

/**
 * Whether the week of [householdId] applied to [uid] on [before] and no other (claim-lint:ok a predicate's definition, tested by the "another household" cases)
 * household's week applies to them now. [others] are the person's households
 * as queried now; this household's entry in it is replaced by [before], then
 * by [after].
 */
export function weekStoppedFor(
  householdId: string,
  before: DocumentData,
  after: DocumentData | undefined,
  others: HouseholdChoice[],
  uid: string,
  homeHouseholdId: string | null = null,
): boolean {
  const rest = others.filter((h) => h.id !== householdId);
  const then = pickActiveHousehold(
    [...rest, { id: householdId, data: before }], uid, homeHouseholdId);
  if (then?.id !== householdId) return false;
  const nowSet = after === undefined ? rest : [...rest, { id: householdId, data: after }];
  const now = pickActiveHousehold(nowSet, uid, homeHouseholdId);
  return now === null || !householdWeekCanApply(now.data, uid);
}

/**
 * A dish through the allowlist, or null when it lacks what the app reads or is
 * one of a party's dishes beside the main one: the party stays with the
 * household, and without it that row would be a dish of its own.
 */
export function copiedEntry(raw: unknown): Record<string, string> | null {
  if (raw === null || typeof raw !== "object" || Array.isArray(raw)) return null;
  const e = raw as Record<string, unknown>;
  if (typeof e.course === "string") return null;
  const out: Record<string, string> = {};
  for (const key of COPIED_ENTRY_KEYS) {
    const v = e[key];
    if (typeof v === "string") out[key] = v;
  }
  return REQUIRED_ENTRY_KEYS.every((k) => k in out) ? out : null;
}

/**
 * What [entries]' dishes were swapped for, so the copy is still the dish the
 * household planned: without its swap an oat cream dish would read as free of
 * gluten. Any row that is not a choice comes along, also a kind this code
 * does not know. The reason and the person stay with the household, and so do
 * the choices, which the app makes again for the person's own allergies, and
 * the swaps on somebody's own portion (`portionSwap`), which say what a person
 * who stays behind cannot eat.
 */
function copiedSwaps(raw: unknown, entries: Record<string, string>[]): DocumentData[] {
  const ids = new Set(entries.map((e) => e.id));
  return (Array.isArray(raw) ? raw : [])
    .filter((row): row is DocumentData =>
      row !== null && typeof row === "object" && row.kind !== "choice" &&
      row.kind !== "portionSwap" && ids.has(row.entryId))
    .map((row) => ({ ...row, reasonKey: null, personId: null }));
}

/**
 * The person's own week made from a household week, or null when it holds no
 * dish to copy or no start date.
 */
export function personalWeekCopy(
  uid: string,
  householdWeek: DocumentData,
  now: Date,
  revId: string,
): DocumentData | null {
  if (!(householdWeek.weekStartDate instanceof Timestamp)) return null;
  const raw: unknown[] = Array.isArray(householdWeek.entries) ? householdWeek.entries : [];
  const entries = raw
    .map(copiedEntry)
    .filter((e): e is Record<string, string> => e !== null);
  if (entries.length === 0) return null;
  const variants = copiedSwaps(householdWeek.variants, entries);
  const at = Timestamp.fromDate(now);
  return {
    userId: uid,
    weekStartDate: householdWeek.weekStartDate,
    entries,
    ...(variants.length > 0 ? { variants } : {}),
    schemaVersion: WEEK_SCHEMA_VERSION,
    createdAt: at,
    updatedAt: at,
    revId,
  };
}

function millisOf(v: unknown): number | null {
  if (v instanceof Timestamp) return v.toMillis();
  if (v instanceof Date) return v.getTime();
  return null;
}

/**
 * When the household week began to apply to [uid]: the later of their
 * `addedAt` and the household's `householdWeekStartedAt`, or null when either
 * cannot be read.
 */
export function appliedSinceMs(household: DocumentData, uid: string): number | null {
  const member = membersOf(household).find((m) => m.userId === uid);
  const added = millisOf(member?.addedAt);
  const started = millisOf(household.householdWeekStartedAt);
  if (added === null || started === null) return null;
  return Math.max(added, started);
}

/**
 * Whether the copy may take the place of the person's [own] week: when there
 * is none, or when it was last written clearly before [sinceMs]. Anything
 * that cannot be read keeps the person's week.
 */
export function mayWriteOver(own: DocumentData | undefined, sinceMs: number | null): boolean {
  if (own === undefined) return true;
  if (sinceMs === null) return false;
  const updated = millisOf(own.updatedAt);
  if (updated === null) return false;
  return updated < sinceMs - CLOCK_MARGIN_MS;
}

export interface HandoverResult {
  candidates: number;
  handedOver: number;
  weeksWritten: number;
}

/**
 * Inside [tx]: copies [householdRef]'s weeks from this ISO week on (at most
 * [HANDOVER_WEEK_CAP]) to [uid]'s own weeks where [mayWriteOver] allows.
 * Does every read before its first write, so a caller may only have read
 * before calling it. Returns the number of weeks written.
 */
export async function copyHouseholdWeeksInTx(
  db: Firestore,
  tx: Transaction,
  householdRef: DocumentReference,
  uid: string,
  sinceMs: number | null,
  now: Date,
  mintRevId: () => string,
): Promise<number> {
  // A document-id range returns the weeks in id order, oldest first.
  const weeksCol = householdRef.collection(Collections.householdWeeks);
  const weeks = await tx.get(weeksCol
    .where(FieldPath.documentId(), ">=", weeksCol.doc(currentWeekKey(now)))
    .limit(HANDOVER_WEEK_CAP));
  if (weeks.empty) return 0;
  const ownRefs = weeks.docs.map((w) =>
    db.collection(WEEKLY_MENU_PLANS).doc(`${uid}_${w.id}`));
  const owns: DocumentSnapshot[] = [];
  for (const ref of ownRefs) owns.push(await tx.get(ref));

  let count = 0;
  weeks.docs.forEach((w, i) => {
    const own = owns[i].exists ? owns[i].data() : undefined;
    if (!mayWriteOver(own, sinceMs)) return;
    const copy = personalWeekCopy(uid, w.data(), now, mintRevId());
    if (copy === null) return;
    tx.set(ownRefs[i], copy);
    count++;
  });
  return count;
}

/**
 * Copies the household's weeks to each member the week stopped applying to.
 * Reads nothing when no member can have lost it.
 */
export async function handOverHouseholdWeek(
  db: Firestore,
  householdId: string,
  before: DocumentData | undefined,
  after: DocumentData | undefined,
  now: Date,
  mintRevId: () => string = randomUUID,
): Promise<HandoverResult> {
  const result: HandoverResult = { candidates: 0, handedOver: 0, weeksWritten: 0 };
  if (before === undefined) return result;
  const candidates = handoverCandidates(before, after);
  result.candidates = candidates.length;
  if (candidates.length === 0) return result;

  const householdRef = db.collection(Collections.households).doc(householdId);
  for (const uid of candidates) {
    const settingsRef = userSettingsRef(db, uid);
    const [others, settings] = await Promise.all([
      db.collection(Collections.households)
        .where("memberUserIds", "array-contains", uid)
        .limit(MAX_HOUSEHOLDS_PER_USER)
        .get(),
      settingsRef.get(),
    ]);
    const choices = others.docs.map((d) => ({ id: d.id, data: d.data() }));
    const home = homeHouseholdIdOf(settings.data());
    if (!weekStoppedFor(householdId, before, after, choices, uid, home)) continue;
    const sinceMs = appliedSinceMs(before, uid);
    const rest = choices.filter((h) => h.id !== householdId);

    const written = await db.runTransaction(async (tx) => {
      const fresh = await tx.get(householdRef);
      const freshData = fresh.exists ? fresh.data() : undefined;
      const freshSettings = await tx.get(settingsRef);
      const freshHome = homeHouseholdIdOf(freshSettings.data());
      // Rejoined, or the week applies again: the event is stale.
      if (freshData !== undefined && householdWeekCanApply(freshData, uid) &&
          pickActiveHousehold(
            [...rest, { id: householdId, data: freshData }], uid, freshHome,
          )?.id === householdId) {
        return 0;
      }
      const marker = await tx.get(
        db.collection(Collections.erasuresInProgress).doc(uid));
      if (erasureUnderway(marker, now.getTime())) return 0;
      const profile = await tx.get(db.collection(Collections.users).doc(uid));
      if (!profile.exists) return 0;
      return copyHouseholdWeeksInTx(db, tx, householdRef, uid, sinceMs, now, mintRevId);
    });
    if (written > 0) {
      result.handedOver++;
      result.weeksWritten += written;
    }
  }
  logger.info("[onHouseholdWritten] household week handed over", {
    householdId,
    ...result,
  });
  return result;
}
