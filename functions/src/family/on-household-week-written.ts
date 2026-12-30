/**
 * Hushållet del 3a: keeps recipe read grants in step with a household's
 * weeks (`households/{hid}/weeks/{YYYY-Www}`).
 *
 * A dish gives the household's other members read access to its recipe
 * when the recipe's owner put it in the week themselves: the dish is new in
 * this write, carries `recipeOwnerId`, and the write was the owner's own
 * (`authId` equals `recipeOwnerId`, `authType` not a server's). `recipeOwnerId`
 * is client-written and never grants anything on its own.
 *
 * A dish newly marked cooked is also counted on its owner's recipe
 * (`household-week-cooked.ts`).
 *
 * Retries are safe: the transaction re-reads the week, the household and the
 * grants, and writes only what differs.
 *
 * Region: inherits europe-west1 via `setGlobalOptions` in index.ts.
 */

import { onDocumentWrittenWithAuthContext } from "firebase-functions/v2/firestore";
import { logger } from "firebase-functions/logger";
import { DocumentData, Firestore, getFirestore } from "firebase-admin/firestore";
import { Collections } from "../shared/collections";
import { dishPairsOf, weekMondayMs } from "./household-recipe-access";
import { syncWeekGrants } from "./household-recipe-access-store";
import { countCookedForOwners, newlyCooked } from "./household-week-cooked";
import { isPersonAuth } from "../moderation/report-decision";
import { logCascadeAbandoned } from "../shared/cascade-abandoned";
import { isCascadeEventExpired } from "../shared/with-timeout";

/** The writer's uid when [auth] can be a person's own write, else null. */
export function writerUid(
  auth: { authType: string | undefined; authId: string | undefined },
): string | null {
  if (!isPersonAuth(auth.authType)) return null;
  return typeof auth.authId === "string" && auth.authId.length > 0 ? auth.authId : null;
}

/**
 * Top-level keys "Hur gick veckan" (del 8) writes on its own: the week's
 * review, the cooked marks and the revision stamps. None of them bears on a
 * dish's recipe grant.
 */
const REVIEW_ONLY_KEYS: ReadonlySet<string> = new Set(
  ["review", "cooked", "revId", "baseRevId", "updatedAt"],
);

function sameValue(a: unknown, b: unknown): boolean {
  if (a === b) return true;
  if (a === null || b === null || typeof a !== "object" || typeof b !== "object") return false;
  const eq = (a as { isEqual?: (o: unknown) => boolean }).isEqual;
  if (typeof eq === "function") return eq.call(a, b);
  if (Array.isArray(a) !== Array.isArray(b)) return false;
  const ka = Object.keys(a as object);
  const kb = Object.keys(b as object);
  if (ka.length !== kb.length) return false;
  return ka.every((k) => sameValue(
    (a as Record<string, unknown>)[k], (b as Record<string, unknown>)[k]));
}

/**
 * True when the write changed nothing but [REVIEW_ONLY_KEYS]; such a write
 * skips the grant transaction (two reads plus one per dish).
 */
export function onlyReviewKeysChanged(
  before: DocumentData | undefined,
  after: DocumentData | undefined,
): boolean {
  if (before === undefined || after === undefined) return false;
  const keys = new Set([...Object.keys(before), ...Object.keys(after)]);
  for (const k of keys) {
    if (REVIEW_ONLY_KEYS.has(k)) continue;
    if (!sameValue(before[k], after[k])) return false;
  }
  return true;
}

/** Dependency-injected core, exposed for tests. */
export async function handleHouseholdWeekWritten(
  db: Firestore,
  params: { householdId: string; weekKey: string },
  before: DocumentData | undefined,
  after: DocumentData | undefined,
  auth: { authType: string | undefined; authId: string | undefined },
  now: Date,
): Promise<void> {
  if (weekMondayMs(params.weekKey) === null) return;
  const personUid = writerUid(auth);
  if (!onlyReviewKeysChanged(before, after)) {
    await syncGrants(db, params, before, after, auth, personUid, now);
  }
  if (personUid !== null) {
    await countCookedForOwners(db, params.householdId,
      newlyCooked(before, after, params.weekKey, personUid, now.getTime()));
  }
}

async function syncGrants(
  db: Firestore,
  params: { householdId: string; weekKey: string },
  before: DocumentData | undefined,
  after: DocumentData | undefined,
  auth: { authType: string | undefined; authId: string | undefined },
  personUid: string | null,
  now: Date,
): Promise<void> {
  const { pairs, written } = await syncWeekGrants(db, {
    householdId: params.householdId,
    weekKey: params.weekKey,
    before,
    after,
    personUid,
    now,
  });
  // authType is logged: whether a person's write is recognised
  // is decided by it, and the staging journey reads this line.
  logger.info("[onHouseholdWeekWritten] week written", {
    householdId: params.householdId,
    weekKey: params.weekKey,
    authType: auth.authType ?? null,
    person: personUid !== null,
    ownerMatch: personUid !== null && [...dishPairsOf(after?.entries).values()]
      .some((p) => p.ownerId === personUid),
    pairs,
    written,
  });
}

export const onHouseholdWeekWritten = onDocumentWrittenWithAuthContext(
  {
    document: `${Collections.households}/{householdId}/${Collections.householdWeeks}/{weekKey}`,
    // A dropped event would leave a dish unopenable, or readers behind on a
    // dish that was taken out.
    retry: true,
  },
  async (event) => {
    if (isCascadeEventExpired(event.time)) {
      logCascadeAbandoned("onHouseholdWeekWritten", event.time);
      return;
    }
    await handleHouseholdWeekWritten(
      getFirestore(),
      { householdId: event.params.householdId, weekKey: event.params.weekKey },
      event.data?.before?.exists ? event.data.before.data() : undefined,
      event.data?.after?.exists ? event.data.after.data() : undefined,
      { authType: event.authType, authId: event.authId },
      new Date(),
    );
  },
);
