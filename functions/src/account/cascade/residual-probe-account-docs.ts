import { Firestore } from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import { Collections } from "../../shared/collections";
// P6-U09: the two-step-verification collections. Imported rather than
// retyped so the cascade and the writer cannot disagree about a name or about
// the shape of the per-account counter key.
import {
  BACKUP_CODES_COLLECTION,
  RECOVERY_ATTEMPTS_COLLECTION,
  uidAttemptKey,
} from "../mfa-backup-codes";

export async function probeUidKeyedAccountDocs(
  db: Firestore,
  uid: string,
): Promise<number> {
  let residual = 0;
  // P6-U09: the two documents `deleteMfaRecoveryData` removes. Both are keyed
  // by the uid itself and carry no uid field, so neither the `probes` list
  // nor the field-filter loop can see them; an existence read is the leg.
  // BUT-920: `guest_quotas/{uid}` (`deleteGuestQuota`) is keyed the same way.
  for (const [col, id] of [
    [BACKUP_CODES_COLLECTION, uid],
    [RECOVERY_ATTEMPTS_COLLECTION, uidAttemptKey(uid)],
    [Collections.guestQuotas, uid],
    // BUT-2788: `public_profiles/{uid}` is now deleted synchronously before the probe.
    [Collections.publicProfiles, uid],
  ] as const) {
    try {
      const snap = await db.collection(col).doc(id).get();
      if (snap.exists) {
        residual += 1;
        logger.warn(`[deletion-cascade] residual in ${col}`, {
          uid_prefix: uid.slice(0, 6),
        });
      }
    } catch (err) {
      residual += 1;
      logger.error(`[deletion-cascade] residual probe failed: ${col}`, {
        uid_prefix: uid.slice(0, 6),
        errCode: (err as { code?: number | string }).code ?? null,
        errName: err instanceof Error ? err.name : typeof err,
      });
    }
  }
  return residual;
}

/**
 * BUT-2788: verify `recipe_cook_events/{uid}` and every discovered subcollection
 * beneath it are empty after `deleteRecipeCookEvents`. Fails closed on read errors.
 */
export async function probeRecipeCookEvents(
  db: Firestore,
  uid: string,
): Promise<number> {
  let residual = 0;
  const rootRef = db.collection("recipe_cook_events").doc(uid);

  try {
    const subcollections = await rootRef.listCollections();
    for (const subcoll of subcollections) {
      try {
        const snap = await subcoll.count().get();
        const count = snap.data().count ?? 0;
        if (count > 0) {
          residual += count;
          logger.warn("[deletion-cascade] residual in recipe_cook_events subcollection", {
            uid_prefix: uid.slice(0, 6),
            subcollection: subcoll.id,
            count,
          });
        }
      } catch (err) {
        residual += 1;
        logger.error("[deletion-cascade] residual probe failed: recipe_cook_events subcollection", {
          uid_prefix: uid.slice(0, 6),
          subcollection: subcoll.id,
          errCode: (err as { code?: number | string }).code ?? null,
          errName: err instanceof Error ? err.name : typeof err,
        });
      }
    }
  } catch (err) {
    residual += 1;
    logger.error("[deletion-cascade] residual probe failed: recipe_cook_events listCollections", {
      uid_prefix: uid.slice(0, 6),
      errCode: (err as { code?: number | string }).code ?? null,
      errName: err instanceof Error ? err.name : typeof err,
    });
  }

  try {
    const rootSnap = await rootRef.get();
    if (rootSnap.exists) {
      residual += 1;
      logger.warn("[deletion-cascade] residual in recipe_cook_events root", {
        uid_prefix: uid.slice(0, 6),
      });
    }
  } catch (err) {
    residual += 1;
    logger.error("[deletion-cascade] residual probe failed: recipe_cook_events root", {
      uid_prefix: uid.slice(0, 6),
      errCode: (err as { code?: number | string }).code ?? null,
      errName: err instanceof Error ? err.name : typeof err,
    });
  }

  return residual;
}
