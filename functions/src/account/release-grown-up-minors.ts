/**
 * BUT-2600: clears `isMinor` once a teen has become an adult.
 *
 * `isMinor` is stored at sign-up, so without this pass an adult would keep a
 * teen's limits for good. The verdict is `ageVerdict`, the one sign-up uses. `isSearchable` is left as the person has it.
 */

import { logger } from "firebase-functions/logger";
import { Firestore, getFirestore } from "firebase-admin/firestore";
import { Collections } from "../shared/collections";
import { AGE_OF_MAJORITY_YEARS, ageVerdict } from "./verify-signup-age";

/** Birth years looked at per run, so a year of missed runs is still caught up. */
const YEARS_BACK = 5;

/** Accounts per run; the rest wait for the next weekly run. */
export const MAX_RELEASES_PER_RUN = 300;

/** Under the task's 60 s budget. */
const RUN_BUDGET_MS = 45_000;

export async function runReleaseGrownUpMinors(
  db: Firestore = getFirestore(),
  currentYear: number = new Date().getFullYear(),
): Promise<number> {
  const newestAdultYear = currentYear - AGE_OF_MAJORITY_YEARS - 1;
  const years = Array.from({ length: YEARS_BACK }, (_, i) => newestAdultYear - i);
  // Equality on both fields, so the automatic single-field indexes serve it.
  const due = await db
    .collection(Collections.users)
    .where("isMinor", "==", true)
    .where("birthYear", "in", years)
    .limit(MAX_RELEASES_PER_RUN)
    .get();

  const deadline = Date.now() + RUN_BUDGET_MS;
  let released = 0;
  let failed = 0;
  for (const doc of due.docs) {
    if (Date.now() > deadline) break;
    const settingsRef = doc.ref.collection("settings").doc("preferences");
    // `update` on documents read in the transaction, so an account erased since
    // the query is never written back.
    const release = db.runTransaction(async (tx) => {
      const [user, settings] = await tx.getAll(doc.ref, settingsRef);
      const birthYear = user.data()?.birthYear;
      if (user.data()?.isMinor !== true || typeof birthYear !== "number") {
        return false;
      }
      const verdict = ageVerdict(birthYear, currentYear);
      if (!verdict.compliant || verdict.isMinor) return false;
      tx.update(doc.ref, { isMinor: false });
      if (settings.exists) tx.update(settingsRef, { isMinor: false });
      return true;
    });
    try {
      if (await release) released++;
    } catch (err) {
      failed++;
      logger.warn("[releaseGrownUpMinors] one account failed", {
        errCode: (err as { code?: unknown })?.code ?? null,
      });
    }
  }
  logger.info("[releaseGrownUpMinors] done", { due: due.size, released, failed });
  if (failed > 0) throw new Error(`releaseGrownUpMinors: ${failed} failed`);
  return released;
}
