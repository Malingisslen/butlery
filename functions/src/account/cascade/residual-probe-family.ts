import { Firestore } from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import { Collections } from "../../shared/collections";

/**
 * Hushållet (villkor 13): the household traces `deleteFamilyData` and the
 * group handover erase. A household allergen share is not here: the
 * `userId` leg in `residual-probe-top-level.ts` counts it, and
 * `firestore.rules` requires a share's id to be `{householdId}_{userId}`.
 * A leg goes here only for a field the deleter can find and clear every
 * match of.
 */
const LEGS = [
  { collection: Collections.households, field: "memberUserIds", op: "array-contains" },
  { collection: Collections.households, field: "createdBy", op: "==" },
  // BUT-2564: found by the uid alone, in households left as well.
  { collection: "family_ratings", field: "memberId", op: "==" },
  { collection: "family_ratings", field: "enteredByUid", op: "==" },
  { collection: "diner_profiles", field: "createdBy", op: "==" },
] as const;

export async function probeFamilyData(
  db: Firestore,
  uid: string,
): Promise<number> {
  let residual = 0;
  for (const leg of LEGS) {
    const label = `${leg.collection}.${leg.field}`;
    try {
      const snap = await db
        .collection(leg.collection)
        .where(leg.field, leg.op, uid)
        .count()
        .get();
      const count = snap.data().count ?? 0;
      if (count > 0) {
        residual += count;
        logger.warn("[deletion-cascade] residual family data", {
          uid_prefix: uid.slice(0, 6),
          leg: label,
          count,
        });
      }
    } catch (err) {
      residual += 1;
      logger.error("[deletion-cascade] residual probe failed: family data", {
        uid_prefix: uid.slice(0, 6),
        leg: label,
        errCode: (err as { code?: number | string }).code ?? null,
        errName: err instanceof Error ? err.name : typeof err,
      });
    }
  }
  return residual;
}
