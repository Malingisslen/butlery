/**
 * Hushållet del 1c: the first time an adult member opens the household's
 * shared week (flag `enable_household_week` on), their app calls this once.
 * It copies the dishes of the household group's coming weeks
 * (`group_weekly_menu_plans/{conversationId}_{YYYY-Www}`, this ISO week and
 * later) into the household's weeks (`households/{hid}/weeks/{YYYY-Www}`),
 * then stamps `households/{hid}.householdWeekStartedAt` so it runs once.
 *
 * - Free places only: nothing the household already planned is overwritten.
 * - A dish is copied with its recipe (id, title, image). Who proposed and who
 *   voted are kept only for current household members: the group's chat can
 *   hold people outside the household (panel condition 6).
 * - The group's weeks stay where they are; the existing cascade owns them.
 * - The household is read in the same transaction as every write, so a
 *   missing household gets no weeks.
 * - A copied dish the caller proposed from their own recipes carries
 *   `recipeOwnerId` and opens to the household (del 3a, basis `copy`).
 *
 * The callable mirrors the week rule's writer gates (firestore.rules,
 * `households/{hid}/weeks`), because the Admin SDK bypasses them: signed in,
 * App Check, not a guest, `ageCompliant`, member, adult.
 *
 * Region: inherits europe-west1 via `setGlobalOptions` in index.ts.
 */

import { onCall, HttpsError } from "firebase-functions/v2/https";
import { WEB_CALLABLE_ORIGINS } from "../shared/web-origins";
import { logger } from "firebase-functions/logger";
import {
  DocumentData,
  FieldPath,
  FieldValue,
  Firestore,
  Timestamp,
  getFirestore,
} from "firebase-admin/firestore";
import { randomUUID } from "crypto";
import { Collections } from "../shared/collections";
import { assertAgeCompliant, assertNotGuest } from "../shared/caller-eligibility";
import { enforceRateLimit } from "../middleware/rate_limiter";
import { isValidDocId } from "../shared/valid-doc-id";
import { isoWeekLabel } from "../scheduled/north-star-weekly";
import { memberIdsOf } from "./group-household";
import { grantServerDishes } from "./household-recipe-access-store";

export interface StartHouseholdWeekRequest {
  householdId: string;
}

export interface StartHouseholdWeekResponse {
  /** False only when the household has no linked chat yet; nothing is stamped then. */
  started: boolean;
  /** Dishes copied by this call. */
  moved: number;
  alreadyStarted?: boolean;
}

export const GROUP_WEEK_LIMIT = 12;
/** The same bound the week rule puts on `contributorUserIds`. */
export const MAX_WEEK_CONTRIBUTORS = 200;
/** What `WeeklyMenuPlan.schemaVersion` defaults to in the app. */
export const WEEK_SCHEMA_VERSION = 1;

/** The week rule's key pattern (firestore.rules, `households/{hid}/weeks`). */
const WEEK_KEY = /^20[2-9][0-9]-W(0[1-9]|[1-4][0-9]|5[0-3])$/;
const DAYS = new Set(["mon", "tue", "wed", "thu", "fri", "sat", "sun"]);
const SLOTS = new Set(["lunch", "middag", "ovrigt"]);
const TIME_ZONE = "Europe/Stockholm";

export const startHouseholdWeek = onCall<StartHouseholdWeekRequest>(
  { cors: WEB_CALLABLE_ORIGINS, enforceAppCheck: true },
  async (request): Promise<StartHouseholdWeekResponse> => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Sign-in required.");
    }
    assertNotGuest(request.auth);
    const householdId = request.data?.householdId;
    if (!isValidDocId(householdId)) {
      throw new HttpsError("invalid-argument", "householdId is required.");
    }
    assertAgeCompliant(request.auth);
    await enforceRateLimit(request.auth.uid, "startHouseholdWeek");
    return startHouseholdWeekWithDeps(
      getFirestore(),
      request.auth.uid,
      householdId,
      new Date(),
    );
  },
);

/**
 * Mirrors `isAccountAdult()` in firestore.rules, including its UTC year
 * (`request.time.year()`), so the server never admits someone the rule would
 * refuse: an integer `birthYear` decides by the year count, otherwise
 * `isMinor == false`; with neither the answer is no.
 */
export function isAccountAdult(user: DocumentData | undefined, now: Date): boolean {
  const birthYear = user?.birthYear;
  if (typeof birthYear === "number" && Number.isInteger(birthYear)) {
    return now.getUTCFullYear() - birthYear >= 18;
  }
  return user?.isMinor === false;
}

/** The ISO week the household is in, by the Swedish calendar date. */
export function currentWeekKey(now: Date): string {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: TIME_ZONE,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).formatToParts(now);
  const part = (type: string) => Number(parts.find((p) => p.type === type)?.value);
  return isoWeekLabel(new Date(Date.UTC(part("year"), part("month") - 1, part("day"))));
}

/** The week key of a group week's document id, or null when it is not one. */
export function groupWeekKeyOf(conversationId: string, docId: string): string | null {
  const prefix = `${conversationId}_`;
  if (!docId.startsWith(prefix)) return null;
  const key = docId.slice(prefix.length);
  return WEEK_KEY.test(key) ? key : null;
}

export interface GroupWeekSource {
  weekKey: string;
  data: DocumentData;
}

export interface PlannedWeekWrite {
  weekKey: string;
  /** Null for a new week; otherwise the stored `revId` (null when it had none). */
  update: { baseRevId: string | null } | null;
  data: Record<string, unknown>;
  copied: number;
  /** The dishes this write copies, the same objects as in `data.entries`. */
  copiedEntries: Record<string, unknown>[];
}

export interface HouseholdWeekStartInput {
  householdId: string;
  callerUid: string;
  members: string[];
  groupWeeks: GroupWeekSource[];
  /** The stored household week per week key, undefined when there is none. */
  householdWeeks: Map<string, DocumentData | undefined>;
  now: Timestamp;
  mintRevId?: () => string;
}

function isRecord(v: unknown): v is Record<string, unknown> {
  return v !== null && typeof v === "object" && !Array.isArray(v);
}

function nonEmptyString(v: unknown): v is string {
  return typeof v === "string" && v.length > 0;
}

/**
 * The lunchbox key for a meal, as `Lunchbox.keyOf` writes it: a box at a
 * lunch or middag is that meal, so no dish may be placed there.
 */
function boxKeyOf(day: string, slot: string): string {
  return slot === "lunch" ? day : `${day}_${slot}`;
}

/**
 * A group entry as a household entry, provenance limited to [members], or
 * null when the entry is not a well-formed dish.
 */
function copyEntry(raw: unknown, members: Set<string>): Record<string, unknown> | null {
  if (!isRecord(raw)) return null;
  const { id, day, slot, recipeId, recipeTitle } = raw;
  if (!nonEmptyString(id) || !nonEmptyString(recipeId) ||
      typeof recipeTitle !== "string" ||
      typeof day !== "string" || !DAYS.has(day) ||
      typeof slot !== "string" || !SLOTS.has(slot)) {
    return null;
  }
  const out: Record<string, unknown> = { id, day, slot, recipeId, recipeTitle };
  if (nonEmptyString(raw.recipeImageUrl)) out.recipeImageUrl = raw.recipeImageUrl;
  if (typeof raw.proposedBy === "string" && members.has(raw.proposedBy)) {
    out.proposedBy = raw.proposedBy;
  }
  const voters = Array.isArray(raw.votedInBy)
    ? [...new Set(raw.votedInBy.filter(
      (v): v is string => typeof v === "string" && members.has(v)))]
    : [];
  // Omitted when empty, as `weeklyMenuPlanEntryToMap` does.
  if (voters.length > 0) out.votedInBy = voters;
  return out;
}

/**
 * The household week writes that copy [groupWeeks]' dishes into free places.
 * Pure: the caller reads, this decides, the caller writes.
 *
 * Lunch and middag hold one dish, so the first group dish fills a free one
 * and a later one for the same meal is not copied; övrigt holds several, so
 * every group dish lands when the household has none there yet. A week the
 * copy would push past [MAX_WEEK_CONTRIBUTORS] is skipped rather than
 * truncated: every uid named on a dish must stay findable through
 * `contributorUserIds` when the account is erased.
 */
export function planHouseholdWeekStart(
  input: HouseholdWeekStartInput,
): { writes: PlannedWeekWrite[]; moved: number; skippedOverCap: number } {
  const mint = input.mintRevId ?? randomUUID;
  const members = new Set(input.members);
  const writes: PlannedWeekWrite[] = [];
  let moved = 0;
  let skippedOverCap = 0;

  for (const group of input.groupWeeks) {
    const stored = input.householdWeeks.get(group.weekKey);
    const storedEntries: unknown[] = Array.isArray(stored?.entries) ? stored?.entries : [];
    const boxes = isRecord(stored?.lunchboxes) ? stored?.lunchboxes : {};
    const taken = new Set<string>();
    const ids = new Set<string>();
    for (const e of storedEntries) {
      if (!isRecord(e)) continue;
      if (typeof e.day === "string" && typeof e.slot === "string") {
        taken.add(`${e.day}|${e.slot}`);
      }
      if (typeof e.id === "string") ids.add(e.id);
    }

    const copied: Record<string, unknown>[] = [];
    const filledNow = new Set<string>();
    const groupEntries: unknown[] = Array.isArray(group.data.entries) ? group.data.entries : [];
    for (const raw of groupEntries) {
      const entry = copyEntry(raw, members);
      if (entry === null) continue;
      const day = entry.day as string;
      const slot = entry.slot as string;
      const place = `${day}|${slot}`;
      if (taken.has(place) || ids.has(entry.id as string)) continue;
      if (slot !== "ovrigt" && (filledNow.has(place) || boxKeyOf(day, slot) in boxes)) {
        continue;
      }
      copied.push(entry);
      ids.add(entry.id as string);
      if (slot !== "ovrigt") filledNow.add(place);
    }
    if (copied.length === 0) continue;

    const traced = new Set<string>([input.callerUid]);
    for (const e of copied) {
      if (typeof e.proposedBy === "string") traced.add(e.proposedBy);
      for (const v of (e.votedInBy as string[] | undefined) ?? []) traced.add(v);
    }
    const storedContributors: string[] = Array.isArray(stored?.contributorUserIds)
      ? (stored?.contributorUserIds as unknown[]).filter(
        (v): v is string => typeof v === "string")
      : [];
    const contributors = [...new Set([...storedContributors, ...traced])];
    if (contributors.length > MAX_WEEK_CONTRIBUTORS) {
      skippedOverCap++;
      continue;
    }

    if (stored === undefined) {
      if (!(group.data.weekStartDate instanceof Timestamp)) continue;
      writes.push({
        weekKey: group.weekKey,
        update: null,
        data: {
          userId: input.householdId,
          householdId: input.householdId,
          weekStartDate: group.data.weekStartDate,
          entries: copied,
          createdAt: input.now,
          updatedAt: input.now,
          schemaVersion: WEEK_SCHEMA_VERSION,
          revId: mint(),
          contributorUserIds: contributors,
        },
        copied: copied.length,
        copiedEntries: copied,
      });
    } else {
      // `createdAt` is left alone: the app compares it to tell whether a
      // week moved on.
      writes.push({
        weekKey: group.weekKey,
        update: { baseRevId: typeof stored.revId === "string" ? stored.revId : null },
        data: {
          entries: [...storedEntries, ...copied],
          revId: mint(),
          contributorUserIds: contributors,
          updatedAt: input.now,
        },
        copied: copied.length,
        copiedEntries: copied,
      });
    }
    moved += copied.length;
  }
  return { writes, moved, skippedOverCap };
}

type OwnDish = { weekKey: string; recipeId: string };

/**
 * Hushållet del 3a: the copied dishes the caller proposed whose recipe the
 * caller owns get `recipeOwnerId`, so the household can open them (basis
 * `copy`). A dish someone else proposed gets none: `proposedBy` is
 * forgeable on a group's weeks, and nobody else's recipe is opened on the
 * caller's word.
 */
async function markCallersOwnDishes(
  tx: FirebaseFirestore.Transaction,
  db: Firestore,
  callerUid: string,
  writes: PlannedWeekWrite[],
): Promise<OwnDish[]> {
  const candidates = writes.flatMap((w) => w.copiedEntries
    .filter((e) => e.proposedBy === callerUid && isValidDocId(e.recipeId))
    .map((e) => ({ weekKey: w.weekKey, entry: e })));
  if (candidates.length === 0) return [];
  const recipeIds = [...new Set(candidates.map((c) => c.entry.recipeId as string))];
  const recipes = db.collection(Collections.users).doc(callerUid)
    .collection(Collections.recipes);
  const snaps = await tx.getAll(...recipeIds.map((id) => recipes.doc(id)));
  const owned = new Set(recipeIds.filter((_, i) => snaps[i].exists));
  const out: OwnDish[] = [];
  for (const c of candidates) {
    const recipeId = c.entry.recipeId as string;
    if (!owned.has(recipeId)) continue;
    c.entry.recipeOwnerId = callerUid;
    out.push({ weekKey: c.weekKey, recipeId });
  }
  return out;
}

/** Dependency-injected core, exposed for tests. */
export async function startHouseholdWeekWithDeps(
  db: Firestore,
  callerUid: string,
  householdId: string,
  now: Date,
  mintRevId: () => string = randomUUID,
): Promise<StartHouseholdWeekResponse> {
  const householdRef = db.collection(Collections.households).doc(householdId);
  const userRef = db.collection(Collections.users).doc(callerUid);

  const result = await db.runTransaction(async (tx) => {
    const [householdSnap, userSnap] = await Promise.all([
      tx.get(householdRef),
      tx.get(userRef),
    ]);
    const household = householdSnap.data();
    const members = memberIdsOf(household);
    // One answer for "no such household" and "not in it", so a non-member
    // cannot probe whether a household exists.
    if (!householdSnap.exists || !members.includes(callerUid)) {
      throw new HttpsError("permission-denied", "Not allowed.");
    }
    if (!isAccountAdult(userSnap.data(), now)) {
      throw new HttpsError("permission-denied", "adult-only");
    }
    if (household?.householdWeekStartedAt != null) {
      return {
        started: true, moved: 0, alreadyStarted: true, skippedOverCap: 0,
        ownDishes: [] as OwnDish[],
      };
    }
    const conversationId = household?.conversationId;
    if (!isValidDocId(conversationId)) {
      // The chat link is server-written and may come later; group weeks are
      // keyed by the chat's id, so there is nothing to copy yet and the next
      // open should try again.
      return { started: false, moved: 0, skippedOverCap: 0, ownDishes: [] as OwnDish[] };
    }

    const groupWeeksCol = db.collection(Collections.groupWeeklyMenuPlans);
    const groupSnap = await tx.get(
      groupWeeksCol
        .where(FieldPath.documentId(), ">=",
          groupWeeksCol.doc(`${conversationId}_${currentWeekKey(now)}`))
        .where(FieldPath.documentId(), "<",
          groupWeeksCol.doc(`${conversationId}_\uf8ff`))
        .limit(GROUP_WEEK_LIMIT),
    );
    const groupWeeks: GroupWeekSource[] = [];
    for (const doc of groupSnap.docs) {
      const weekKey = groupWeekKeyOf(conversationId, doc.id);
      if (weekKey !== null) groupWeeks.push({ weekKey, data: doc.data() });
    }

    const weekRef = (key: string) =>
      householdRef.collection(Collections.householdWeeks).doc(key);
    const householdWeeks = new Map<string, DocumentData | undefined>();
    if (groupWeeks.length > 0) {
      const snaps = await tx.getAll(...groupWeeks.map((g) => weekRef(g.weekKey)));
      snaps.forEach((s, i) => {
        householdWeeks.set(groupWeeks[i].weekKey, s.exists ? s.data() : undefined);
      });
    }

    const plan = planHouseholdWeekStart({
      householdId,
      callerUid,
      members,
      groupWeeks,
      householdWeeks,
      now: Timestamp.fromDate(now),
      mintRevId,
    });
    const ownDishes = await markCallersOwnDishes(tx, db, callerUid, plan.writes);
    for (const w of plan.writes) {
      if (w.update === null) {
        tx.set(weekRef(w.weekKey), w.data);
      } else {
        tx.update(weekRef(w.weekKey), {
          ...w.data,
          baseRevId: w.update.baseRevId ?? FieldValue.delete(),
        });
      }
    }
    // Last, as panel condition 6 asks: the stamp is what makes this run once.
    tx.update(householdRef, { householdWeekStartedAt: FieldValue.serverTimestamp() });
    return {
      started: true,
      moved: plan.moved,
      alreadyStarted: false,
      skippedOverCap: plan.skippedOverCap,
      ownDishes,
    };
  });

  if (result.ownDishes.length > 0) {
    // The week has started either way; a lost grant leaves the copied dishes
    // closed to the household, which is better than reporting a failed start.
    try {
      await grantServerDishes(db, householdId, callerUid, result.ownDishes, "copy", now);
    } catch (err) {
      logger.warn("[startHouseholdWeek] copy grant failed", {
        householdId,
        errCode: (err as { code?: unknown }).code ?? null,
      });
    }
  }

  logger.info("[startHouseholdWeek] done", {
    caller_prefix: callerUid.slice(0, 6),
    householdId,
    started: result.started,
    moved: result.moved,
    alreadyStarted: result.alreadyStarted === true,
    skippedOverCap: result.skippedOverCap,
  });
  if (!result.started) return { started: false, moved: 0 };
  return {
    started: true,
    moved: result.moved,
    alreadyStarted: result.alreadyStarted === true,
  };
}
