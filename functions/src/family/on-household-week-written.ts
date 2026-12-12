/**
 * Hushållet del 3a: keeps recipe read grants in step with a household's
 * weeks (`households/{hid}/weeks/{YYYY-Www}`).
 *
 * A dish gives the household's other members read access to its recipe only
 * when the recipe's owner put it in the week themselves: the dish is new in
 * this write, carries `recipeOwnerId`, and the write was the owner's own
 * (`authId` equals `recipeOwnerId`, `authType` not a server's). `recipeOwnerId`
 * is client-written and never grants anything on its own. A dish already
 * granted in the household keeps its grant when it is copied into another
 * week; a dish taken out of every week takes its readers with it. Server
 * writes (the Admin SDK, the account cascade) never add a basis.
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

// Staging run 48871972539 (2026-12-11) saw an adult's own signed-in write
// arrive as "api_key", which the moderation deny list counts as no person.
// The grant itself still needs `authId` to be the dish's recipe owner.
const SERVER_AUTH = ["service_account", "system", "unauthenticated", "unknown"];

/** The writer's uid when [auth] can be a person's own write, else null. */
export function writerUid(
  auth: { authType: string | undefined; authId: string | undefined },
): string | null {
  if (typeof auth.authType !== "string" || SERVER_AUTH.includes(auth.authType)) return null;
  return typeof auth.authId === "string" && auth.authId.length > 0 ? auth.authId : null;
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
