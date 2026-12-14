/**
 * Hushållet del 3a: every Monday morning, re-derives the recipe grants whose
 * `extendAfter` has come. A dish planned more than eight weeks ahead starts
 * giving readers the Monday it comes within the window (ADR-0047), ended weeks
 * are pruned, and readers are checked against each household's members once a
 * week in case a trigger was lost.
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

export const activateHouseholdRecipeAccess = onSchedule(
  { schedule: "0 3 * * 1", timeZone: "Europe/Stockholm", timeoutSeconds: 300 },
  async () => {
    const result = await activateDueGrants(getFirestore(), new Date());
    logger.info("[activateHouseholdRecipeAccess] done", result);
  },
);
