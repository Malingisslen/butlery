/**
 * Storage-limitation sweep for family-rating data (GDPR Art. 5(1)(e)).
 *
 * DPO-confirmed retention: a household whose FAMILY data has been dormant for
 * 24 months is **warned, then purged** unless it reactivates. See
 * `docs/security/family-data-retention.md`.
 *
 * The household doc and member accounts have their own lifecycle and are NOT
 * deleted here.
 *
 * Two-pass, so data is never purged the instant it becomes eligible:
 *   1. WARN — first time a household crosses the dormancy line: put a warning in
 *      each member's notification list, stamp `familyDataPurgeScheduledAt` =
 *      now + grace in the same batch, and push the warning
 *      (`dormant-household-warning.ts`).
 *   2. PURGE — only once the grace window has elapsed AND the household is still
 *      dormant: delete the family data (strict batch — a failed chunk throws so
 *      the run is recorded as failed, never a silent partial purge).
 * Reactivation at any point clears the scheduled purge.
 *
 * Dormancy signal: the newest of the household's `updatedAt`, its diner
 * profiles' `updatedAt`, shared allergy grants and edits, its ratings and weeks'
 * `updatedAt`, its list rows', pantry rows' and meal boxes' `updatedAt`, and
 * when a member last used the app (BUT-2721). A member who opens the app after
 * the warning has therefore cancelled the purge.
 *
 * A purge also deletes the household's list, pantry and meal boxes
 * (`household-shares-retention.ts`) and its usual weeks (BUT-2539), and a
 * household with only those to purge goes through the same warn and grace steps.
 *
 * BUT-2561: each household visited also loses its weeks older than two years
 * and its list's ticked rows older than 30 days (`runHouseholdRetention`),
 * after its dormancy is judged.
 *
 * BUT-1600 — orphan reconciliation (runs first, every household, every sweep,
 * regardless of dormancy): a `family_ratings` doc whose `memberId` left the
 * roster still counts toward the recipe's family average though no row shows
 * it. Diner-profile deletion does not cascade to its ratings, so this janitor
 * deletes them and recomputes `core.familyAverage`/`core.familyRatingCount` on
 * each member's own recipe copy.
 */

import { logger } from "firebase-functions/logger";
import { FieldPath, FieldValue, Firestore, QueryDocumentSnapshot, QuerySnapshot, Timestamp, getFirestore } from "firebase-admin/firestore";
import { commitInChunks } from "../shared/batch-update";
import { Collections } from "../shared/collections";
import {
  deleteChildProfilesWithoutAdult,
  isChildProfile,
} from "./children-without-adult";
import {
  DormancyDeps,
  defaultDormancyDeps,
  warnAndSchedulePurge,
} from "./dormant-household-warning";
import { recomputeDenormalisedAverages } from "./family-card-averages";
import { runHouseholdRetention } from "./household-retention-pass";
import {
  HouseholdShareActivity,
  householdShareActivity,
} from "./household-shares-retention";
import {
  HOUSEHOLD_SHARED_SUBCOLLECTIONS,
  deleteHouseholdSubcollections,
} from "./household-subcollections";

const DAY_MS = 24 * 60 * 60 * 1000;
const DORMANCY_DAYS = 730; // 24 months (DPO-confirmed)
const GRACE_DAYS = 30; // warn-before-purge window
const HOUSEHOLDS_PER_RUN = 200; // bounded; paginates at scale

/**
 * BUT-1671: wall clock one run gives itself, under the 300 s function timeout,
 * before it saves its place and leaves the rest of the pass to next week. A
 * pass that outgrows one run therefore spans several, and every household is
 * still reached in turn instead of the front of the collection every week.
 */
const SWEEP_DEADLINE_MS = 240_000;

/**
 * The longest a pass may take before the run is recorded failed: the accepted
 * maximum slip past a household's purge date (Privacy / DPO, 2026-10-09).
 */
const MAX_PASS_AGE_DAYS = 28;

/**
 * Where an unfinished pass resumes. It holds the last household id visited, so
 * it is deleted when a pass completes and overwritten on every run before then.
 */
export const PURGE_CURSOR_DOC = "_internal/family_purge_cursor";

export interface PurgeRunResult {
  scanned: number;
  warned: number;
  purged: number;
  reactivated: number;
  /** BUT-1600: family_ratings deleted because their rater left the household. */
  orphansReconciled: number;
  /** Households whose processing threw; the pass moved past each of them. */
  failed: number;
  /** BUT-2561: household weeks deleted for being older than two years. */
  weeksDeleted: number;
  /** Households whose old-weeks deletion threw. */
  weeksFailed: number;
  /** Ticked household-list rows deleted for being older than 30 days. */
  boughtRowsDeleted: number;
  /** Households whose ticked-row deletion threw. */
  boughtRowsFailed: number;
  /** True when this run reached the end of the collection. */
  passComplete: boolean;
  /** Whole days since the current pass started. */
  passAgeDays: number;
  /** The pass is older than `MAX_PASS_AGE_DAYS`. */
  overdue: boolean;
}

/** String memberIds still present in the household roster (accounts + diners). */
function rosterMemberIds(
  memberUserIds: string[],
  diners: QuerySnapshot
): Set<string> {
  return new Set<string>([...memberUserIds, ...diners.docs.map((d) => d.id)]);
}

/**
 * BUT-1600: delete family_ratings whose rater left the roster and recompute the
 * affected recipe cards. Reuses the already-fetched `diners`/`ratings`
 * snapshots (no extra household reads). Returns the surviving rating docs so the
 * dormancy pass below judges activity + purges on the reconciled set. Idempotent:
 * a re-run finds no orphans (set difference) and the recompute is deterministic.
 */
async function reconcileDepartedMemberRatings(
  db: Firestore,
  memberUserIds: string[],
  diners: QuerySnapshot,
  ratings: QuerySnapshot,
  result: PurgeRunResult
): Promise<QueryDocumentSnapshot[]> {
  if (ratings.empty) return ratings.docs;
  const roster = rosterMemberIds(memberUserIds, diners);
  // Fail closed on a fully-empty keep-set (BOTH id-space halves collapsed). A
  // rating's existence proves a member once existed, so an empty roster means the
  // read was empty/under-populated, NOT that everyone left. Diff-deleting against
  // ∅ would delete EVERY rating — irreversible, silent (strict:false), and it
  // also corrupts public aggregates via onFamilyRatingDeleted. Skip; the orphans
  // re-detect next sweep once the roster reads correctly.
  if (roster.size === 0) {
    logger.warn("family-retention: skipped orphan reconcile (empty roster)", {
      householdId: (ratings.docs[0].data().householdId as string) ?? "unknown",
      ratingCount: ratings.docs.length,
    });
    return ratings.docs;
  }
  // The keep-set has two INDEPENDENT halves with different trust properties:
  //  - Diner ids come from an authoritative equality query: an empty result is
  //    the genuine "all diner profiles deleted" signal, so a profile-type rating
  //    absent from it is a real orphan even when the diner set is empty.
  //  - Account ids come from `memberUserIds`, a DENORMALISED projection that can
  //    read empty/missing on a corrupt or partially-written household doc. An
  //    empty projection is "unknown", not "no members" — trusting it would delete
  //    EVERY account-holder rating at once (same fault as the total wipe above,
  //    but hidden because live diners keep `roster` non-empty). So only treat a
  //    user-type rating as orphaned when the account half is non-empty; otherwise
  //    defer it to a sweep that reads a real roster.
  const accountRosterTrusted = memberUserIds.length > 0;
  const orphans = ratings.docs.filter((r) => {
    const data = r.data();
    const mid = data.memberId;
    if (typeof mid !== "string" || roster.has(mid)) return false;
    // Delete only when the rating positively belongs to a TRUSTED keep-half.
    // Fail closed on anything else: a user-type rating whose account half is
    // untrusted, and any rating whose memberType is missing/unrecognised (legacy
    // or corrupt doc), is kept rather than deleted — a stale count is cheap; an
    // irreversible wrong delete of a member's/child's rating is not.
    const type = data.memberType;
    if (type === "user") return accountRosterTrusted;
    if (type === "profile") return true; // diner half is authoritative
    return false;
  });
  if (orphans.length === 0) return ratings.docs;

  const orphanIds = new Set(orphans.map((o) => o.id));
  const survivors = ratings.docs.filter((d) => !orphanIds.has(d.id));

  // Best-effort (strict:false): an orphan left behind is re-detected next sweep,
  // and this is hygiene, not a legal-retention guarantee (that is the purge pass
  // below, which stays strict).
  await commitInChunks(db, orphans, (batch, doc) => batch.delete(doc.ref), {
    label: "reconcileDepartedFamilyRatings",
    strict: false,
  });
  result.orphansReconciled += orphans.length;

  await recomputeDenormalisedAverages(db, orphans, survivors, memberUserIds);
  return survivors;
}

/** Millis of a Firestore Timestamp-ish value, or 0 if absent/!Timestamp. */
function millisOf(v: unknown): number {
  return v && typeof (v as Timestamp).toMillis === "function"
    ? (v as Timestamp).toMillis()
    : 0;
}

/**
 * The accounts to ask about and warn. `memberUserIds` is a projection of
 * `members` and can read empty; that means "unknown", not "no members".
 */
function accountsOf(
  hid: string,
  memberUserIds: string[],
  members: unknown
): string[] {
  if (memberUserIds.length > 0) return memberUserIds;
  const listed = (Array.isArray(members) ? members : [])
    .map((m) => (m as { userId?: unknown } | null)?.userId)
    .filter((id): id is string => typeof id === "string" && id !== "");
  if (listed.length === 0) {
    logger.warn("family-retention: dormant household lists no members", {
      householdId: hid,
    });
  }
  return listed;
}

/** Warn / purge / reactivate one household. Mutates `result`. */
async function processHousehold(
  db: Firestore,
  hh: QueryDocumentSnapshot,
  now: Date,
  dormancyCutoffMs: number,
  result: PurgeRunResult,
  deps: DormancyDeps
): Promise<void> {
  result.scanned++;
  const data = hh.data();
  const hid = hh.id;
  const memberUserIds = Array.isArray(data.memberUserIds)
    ? (data.memberUserIds as unknown[]).filter(
        (id): id is string => typeof id === "string"
      )
    : [];

  const dinersQuery =
    db.collection("diner_profiles").where("householdId", "==", hid);
  const [listed, ratings] = await Promise.all([
    dinersQuery.get(),
    db.collection("family_ratings").where("householdId", "==", hid).get(),
  ]);

  // BUT-2764: `onHouseholdWritten` deletes the children's profiles when the
  // last adult leaves. This takes those a lost event left behind, before the
  // ratings below, which then go with them.
  const orphaned = listed.docs.some((d) => isChildProfile(d.data())) &&
    (await deleteChildProfilesWithoutAdult(
      db, hid, now.getUTCFullYear())).length > 0;
  const diners = orphaned ? await dinersQuery.get() : listed;

  // BUT-1600: prune ratings whose rater left the roster (and refresh the
  // affected recipe cards) before any dormancy judgement — an orphan's activity
  // must not keep a household alive, and the purge pass acts on the pruned set.
  const liveRatings = await reconcileDepartedMemberRatings(
    db,
    memberUserIds,
    diners,
    ratings,
    result
  );

  let lastActivityMs = millisOf(data.updatedAt);
  diners.forEach((d) => {
    lastActivityMs = Math.max(lastActivityMs, millisOf(d.data().updatedAt));
  });
  liveRatings.forEach((r) => {
    lastActivityMs = Math.max(lastActivityMs, millisOf(r.data().lastUpdatedAt));
  });
  // Hushållet del 4: the list, pantry and meal boxes, read only for a household that
  // otherwise looks dormant. Without family data they are all there is to
  // purge, so they are read before the weeks.
  const familyEmpty = diners.empty && liveRatings.length === 0;
  let shares: HouseholdShareActivity | null =
    familyEmpty && lastActivityMs < dormancyCutoffMs
      ? await householdShareActivity(hh.ref)
      : null;

  // BUT-2539: who is away which week says when the children live there.
  const usualWeeks = data.usualWeeks !== undefined;

  // A share may be the only family data. Avoid reading it for an active home.
  const allergies = lastActivityMs < dormancyCutoffMs
    ? (await db.collection(Collections.householdAllergenShares)
      .where("householdId", "==", hid).get()).docs
    : [];
  for (const doc of allergies) {
    lastActivityMs = Math.max(lastActivityMs, millisOf(doc.get("consentGrantedAt")),
      millisOf(doc.get("updatedAt")));
  }

  // Nothing to purge → don't carry a stale schedule.
  if (familyEmpty && allergies.length === 0 && !usualWeeks && shares?.exists !== true) {
    if (data.familyDataPurgeScheduledAt) {
      await hh.ref.update({
        familyDataPurgeScheduledAt: FieldValue.delete(),
        familyDataWarningAt: FieldValue.delete(),
      });
    }
    return;
  }

  // Hushållet del 1: a household that plans its weeks is in use. Read only
  // when nothing else already shows activity, one document.
  if (lastActivityMs < dormancyCutoffMs) {
    const newestWeek = await hh.ref.collection(Collections.householdWeeks)
      .orderBy("updatedAt", "desc").limit(1).get();
    newestWeek.forEach((w) => {
      lastActivityMs = Math.max(lastActivityMs, millisOf(w.data().updatedAt));
    });
  }
  if (lastActivityMs < dormancyCutoffMs) {
    shares ??= await householdShareActivity(hh.ref);
    lastActivityMs = Math.max(lastActivityMs, shares.newestMs);
  }
  // Last, and only for a household all of whose data is old: someone who plans
  // in their own week and never touches the household still relies on it.
  let accounts: string[] = [];
  if (lastActivityMs < dormancyCutoffMs) {
    accounts = accountsOf(hid, memberUserIds, data.members);
    lastActivityMs = Math.max(
      lastActivityMs, await deps.newestMemberUse(accounts));
  }

  // Active within the window → clear any pending purge.
  if (lastActivityMs >= dormancyCutoffMs) {
    if (data.familyDataPurgeScheduledAt) {
      await hh.ref.update({
        familyDataPurgeScheduledAt: FieldValue.delete(),
        familyDataWarningAt: FieldValue.delete(),
      });
      result.reactivated++;
    }
    return;
  }

  // Dormant. First time → warn + schedule; never purge on the same pass.
  const scheduledAt = data.familyDataPurgeScheduledAt as
    | Timestamp
    | undefined;
  // Old notices did not mention allergy shares. Start a full new grace
  // period for those households, even when the previous date has passed.
  const warnedAt = millisOf(data.familyDataWarningAt);
  if (!scheduledAt || (allergies.length > 0 &&
    (!warnedAt || millisOf(scheduledAt) < warnedAt + GRACE_DAYS * DAY_MS))) {
    await warnAndSchedulePurge(
      db,
      hh.ref,
      accounts,
      new Date(now.getTime() + GRACE_DAYS * DAY_MS),
      now,
      deps.push
    );
    result.warned++;
    return;
  }

  // Still inside the grace window → wait.
  if (now.getTime() < scheduledAt.toMillis()) return;

  // Grace elapsed and still dormant → purge the family data. strict:true so a
  // failed chunk throws (run recorded failed), never a silent partial
  // purge of children's data.
  if (allergies.length > 0) {
    // An edit or re-grant between the read and commit must survive.
    await commitInChunks(db, allergies, (batch, doc) =>
      batch.delete(doc.ref, {lastUpdateTime: doc.updateTime}), {
      label: "purgeDormantAllergenShares", strict: true,
    });
  }
  const childDocs = [...diners.docs, ...liveRatings];
  await commitInChunks(db, childDocs, (batch, doc) => batch.delete(doc.ref), {
    label: "purgeDormantFamilyData",
    strict: true,
  });
  if (shares?.exists === true) {
    await deleteHouseholdSubcollections(
      db, hh.ref, HOUSEHOLD_SHARED_SUBCOLLECTIONS);
  }
  await hh.ref.update({
    // The epoch too: a phone still holding the weeks could save them back.
    ...(usualWeeks
      ? {
        usualWeeks: FieldValue.delete(),
        usualWeeksEpoch: FieldValue.increment(1),
      }
      : {}),
    familyDataPurgeScheduledAt: FieldValue.delete(),
    familyDataWarningAt: FieldValue.delete(),
    familyDataPurgedAt: Timestamp.fromDate(now),
  });
  result.purged++;
  const purgedWhat = [
    ...(allergies.length > 0 ? ["allergy shares"] : []),
    ...(childDocs.length > 0 ? [`${childDocs.length} family docs`] : []),
    ...(shares?.exists === true ? ["the list, pantry and meal boxes"] : []),
    ...(usualWeeks ? ["the usual weeks"] : []),
  ].join(" and ");
  logger.info(`family-retention: purged ${purgedWhat} for household ${hid}`);
}

/**
 * Core sweep — `db` and `now` injected for emulator tests, the wall-clock
 * budget with its clock so the deferral branch is reachable from a test, and
 * `deps` because the emulator suite has neither Auth nor FCM.
 *
 * Resumes after the stored cursor and saves it after every page, so a run cut
 * off by the platform repeats at most one page. A household that throws is
 * logged and passed over, so it cannot hold the cursor and stop every
 * household behind it; the failure is counted.
 */
export async function runDormantFamilyPurge(
  db: Firestore,
  now: Date,
  deadlineMs: number = SWEEP_DEADLINE_MS,
  clock: () => number = Date.now,
  deps: DormancyDeps = defaultDormancyDeps
): Promise<PurgeRunResult> {
  const result: PurgeRunResult = {
    scanned: 0,
    warned: 0,
    purged: 0,
    reactivated: 0,
    orphansReconciled: 0,
    failed: 0,
    weeksDeleted: 0,
    weeksFailed: 0,
    boughtRowsDeleted: 0,
    boughtRowsFailed: 0,
    passComplete: false,
    passAgeDays: 0,
    overdue: false,
  };
  const dormancyCutoffMs = now.getTime() - DORMANCY_DAYS * DAY_MS;
  const startedAt = clock();

  const cursorRef = db.doc(PURGE_CURSOR_DOC);
  const stored = (await cursorRef.get()).data();
  let lastHouseholdId =
    typeof stored?.lastHouseholdId === "string" ? stored.lastHouseholdId : null;
  const passStartedAt =
    lastHouseholdId != null && stored?.passStartedAt instanceof Timestamp
      ? stored.passStartedAt
      : Timestamp.fromDate(now);

  const saveCursor = (): Promise<unknown> =>
    cursorRef.set({
      lastHouseholdId,
      passStartedAt,
      updatedAt: Timestamp.fromDate(now),
    });

  let deferred = false;
  for (;;) {
    let q = db
      .collection("households")
      .orderBy(FieldPath.documentId())
      .limit(HOUSEHOLDS_PER_RUN);
    // A plain id string, so a cursor household deleted since needs no document.
    if (lastHouseholdId != null) q = q.startAfter(lastHouseholdId);
    const page = await q.get();
    if (page.empty) {
      result.passComplete = true;
      break;
    }
    for (const hh of page.docs) {
      if (result.scanned > 0 && clock() - startedAt >= deadlineMs) {
        deferred = true;
        break;
      }
      try {
        await processHousehold(db, hh, now, dormancyCutoffMs, result, deps);
      } catch (err) {
        result.failed++;
        logger.error("family-retention.household_failed", {
          event: "family-retention.household_failed",
          householdId: hh.id,
          errName: err instanceof Error ? err.name : typeof err,
          errCode: (err as { code?: number | string })?.code,
        });
      }
      await runHouseholdRetention(db, hh.ref, now, result);
      lastHouseholdId = hh.id;
    }
    if (deferred) break;
    if (page.size < HOUSEHOLDS_PER_RUN) {
      result.passComplete = true;
      break;
    }
    await saveCursor();
  }

  if (result.passComplete) {
    await cursorRef.delete();
  } else {
    await saveCursor();
  }

  result.passAgeDays = Math.floor(
    (now.getTime() - passStartedAt.toMillis()) / DAY_MS
  );
  result.overdue = result.passAgeDays > MAX_PASS_AGE_DAYS;
  const event = result.passComplete
    ? "family-retention.sweep_complete"
    : "family-retention.sweep_deferred";
  logger.info(event, { event, ...result });
  if (result.overdue) {
    logger.error("family-retention.pass_overdue", {
      event: "family-retention.pass_overdue",
      passAgeDays: result.passAgeDays,
      maxPassAgeDays: MAX_PASS_AGE_DAYS,
    });
  }
  return result;
}

/** Why the run must be recorded as failed, or null when it need not be. */
export function purgeRunFailure(result: PurgeRunResult): string | null {
  if (
    result.failed === 0 &&
    result.weeksFailed === 0 &&
    result.boughtRowsFailed === 0 &&
    !result.overdue
  ) {
    return null;
  }
  return (
    `purgeDormantFamilyData: ${result.failed} household(s) failed` +
    (result.weeksFailed > 0
      ? `, old weeks of ${result.weeksFailed} not deleted`
      : "") +
    (result.boughtRowsFailed > 0
      ? `, bought list rows of ${result.boughtRowsFailed} not deleted`
      : "") +
    (result.overdue ? `, pass is ${result.passAgeDays} days old` : "")
  );
}

/** The body of `purgeDormantFamilyDataTask`. */
export async function purgeDormantFamilyDataJob(): Promise<void> {
  const result = await runDormantFamilyPurge(getFirestore(), new Date());
  const failure = purgeRunFailure(result);
  if (failure) throw new Error(failure);
}

