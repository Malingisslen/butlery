import { Firestore } from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import { Collections } from "../../shared/collections";

/**
 * BUT-2661: the erased uid in the friend lists of [friendIds], read by path
 * since a friend row holds no field to query. Null means that nobody knows
 * whom to ask, which counts as a row left.
 */
export async function probeFriendRows(
  db: Firestore,
  uid: string,
  friendIds: readonly string[] | null,
): Promise<number> {
  if (friendIds === null) return 1;
  if (friendIds.length === 0) return 0;
  try {
    const snaps = await db.getAll(
      ...friendIds.map((id) =>
        db.collection(Collections.users).doc(id).collection("friends").doc(uid)),
    );
    const count = snaps.filter((s) => s.exists).length;
    if (count > 0) {
      logger.warn("[deletion-cascade] residual friend rows", {
        uid_prefix: uid.slice(0, 6),
        count,
      });
    }
    return count;
  } catch (err) {
    logger.error("[deletion-cascade] residual probe failed: friends", {
      uid_prefix: uid.slice(0, 6),
      errCode: (err as { code?: number | string }).code ?? null,
      errName: err instanceof Error ? err.name : typeof err,
    });
    return 1;
  }
}
