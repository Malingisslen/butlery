/**
 * Hushållet del 3a: every Monday morning, re-derives the recipe grants whose
 * `extendAfter` has come. A dish planned more than eight weeks ahead starts
 * giving readers the Monday it comes within the window (ADR-0047), ended weeks
 * are pruned, and readers are checked against each household's members once a
 * week in case a trigger was lost.
 *
 * Del 3b: then every shared collection's readers and the households'
 * `recipeSharerIds` are checked against the members and their adult status,
 * for the same reason, and a share left without its index gets one.
 *
 * Monday 03:00 Stockholm, so it runs after a week's activation moment
 * (Monday 00:00 UTC) and before the household wakes up. The Sunday family
 * sweep would open such a week six days late.
 *
 * Region: inherits europe-west1 via `setGlobalOptions` in index.ts.
 */

import { onSchedule } from "firebase-functions/v2/scheduler";
import { logger } from "firebase-functions/logger";
import { getFirestore } from "firebase-admin/firestore";
import { activateDueGrants } from "./household-recipe-access-store";
import { reconcileShares } from "./household-recipe-share-store";

/** The body of `activateHouseholdRecipeAccess`, called by its schedule and by `activateHouseholdRecipeAccessTask`. */
export async function activateHouseholdRecipeAccessJob(): Promise<void> {
  const db = getFirestore();
  const grants = await activateDueGrants(db, new Date());
  logger.info("[activateHouseholdRecipeAccess] done", grants);
  const shares = await reconcileShares(db, new Date());
  logger.info("[activateHouseholdRecipeAccess] shares reconciled", shares);
}

export const activateHouseholdRecipeAccess = onSchedule(
  // Two budgets run one after the other: ACTIVATE_BUDGET_MS and
  // SHARE_RECONCILE_BUDGET_MS, each with a page's room to finish.
  { schedule: "0 3 * * 1", timeZone: "Europe/Stockholm", timeoutSeconds: 540 },
  activateHouseholdRecipeAccessJob,
);
