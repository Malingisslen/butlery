/**
 * Removes a deleted recipe's picture from its owner's `shared` feed events.
 *
 * A share event copies the recipe's first photo URL into
 * `extraData.recipeImageUrl` when it is written, so once the photo is
 * deleted from Storage the feed would point at a missing file. The URL is
 * the link between the event and the photo. The event's fields are
 * client-written, so the match is narrowed to events whose
 * `actorId` is the recipe's owner and to URLs under the owner's own recipe
 * folder, the files the photo cleanup deletes.
 */

import { logger } from "firebase-functions/logger";
import { FieldValue } from "firebase-admin/firestore";
import { recipePhotoPath } from "./storage-path-guard";

// The cap bounds the read for events a user wrote themselves.
export const MAX_SHARED_EVENTS_PER_RECIPE = 10;

// Firestore's limit on the values of one `in` filter.
export const IN_FILTER_CHUNK = 30;

interface SharedEventDoc {
  ref: unknown;
  data(): Record<string, unknown> | undefined;
}

interface SharedEventQuery {
  where(field: string, op: "==" | "in", value: unknown): SharedEventQuery;
  limit(n: number): SharedEventQuery;
  get(): Promise<{ docs: SharedEventDoc[] }>;
}

export interface SharedEventDb {
  collection(name: string): SharedEventQuery;
  batch(): {
    update(ref: unknown, data: Record<string, unknown>): unknown;
    commit(): Promise<unknown>;
  };
}

function ownedPhotoUrls(ownerId: string, urls: string[]): string[] {
  const kept = urls.filter(
    (u) => typeof u === "string" && recipePhotoPath(u, ownerId) !== null,
  );
  return [...new Set(kept)];
}

async function clearOrThrow(
  db: SharedEventDb,
  ownerId: string,
  urls: string[],
  caller: string,
): Promise<number> {
  const targets = ownedPhotoUrls(ownerId, urls);
  if (targets.length === 0) return 0;

  const found: unknown[] = [];
  let read = 0;
  for (let i = 0; i < targets.length; i += IN_FILTER_CHUNK) {
    const room = MAX_SHARED_EVENTS_PER_RECIPE - read;
    if (room <= 0) break;
    const snap = await db
      .collection("activity_events")
      .where("actorId", "==", ownerId)
      .where("type", "==", "shared")
      .where(
        "extraData.recipeImageUrl",
        "in",
        targets.slice(i, i + IN_FILTER_CHUNK),
      )
      .limit(room)
      .get();
    read += snap.docs.length;
    for (const doc of snap.docs) {
      // Second guard on the query's type filter.
      if (doc.data()?.type === "shared") found.push(doc.ref);
    }
  }
  if (read >= MAX_SHARED_EVENTS_PER_RECIPE) {
    logger.warn(`[${caller}] shared feed events at the cap; rest kept`, {
      uid_prefix: ownerId.slice(0, 6),
    });
  }
  if (found.length === 0) return 0;

  const batch = db.batch();
  for (const ref of found) {
    batch.update(ref, { "extraData.recipeImageUrl": FieldValue.delete() });
  }
  await batch.commit();
  logger.info(`[${caller}] recipe picture cleared from shared feed events`, {
    uid_prefix: ownerId.slice(0, 6),
    cleared: found.length,
  });
  return found.length;
}

/**
 * Clears `extraData.recipeImageUrl` on [ownerId]'s `shared` events that carry
 * one of [urls]. Returns how many were cleared. A failure is logged and
 * returns 0, so the photo cleanup that calls it carries on.
 */
export async function clearSharedEventImages(
  db: SharedEventDb,
  ownerId: string,
  urls: string[],
  caller: string,
): Promise<number> {
  try {
    return await clearOrThrow(db, ownerId, urls, caller);
  } catch (err) {
    logger.error(`[${caller}] shared feed event cleanup failed`, {
      uid_prefix: ownerId.slice(0, 6),
      errName: err instanceof Error ? err.name : typeof err,
      errCode: (err as { code?: unknown } | null)?.code,
    });
    return 0;
  }
}
