// BUT-2112, BUT-2803: retired. Do not replay. An erased owner's comments
// deliberately lack recipeOwnerId. The original resolver survives only
// to exercise ownership and erasure regressions against test doubles.
import { logger } from "firebase-functions/logger";
import { FieldPath, Firestore } from "firebase-admin/firestore";
import pLimit from "p-limit";


// BATCH_SIZE bumped from 200 → 450 (BUT-741): Firestore writeBatch hard cap
// is 500 ops; previous setting wasted ~55% of per-batch capacity, doubling
// the number of round-trips needed.
const BATCH_SIZE = 450;
// Hard ceiling on doc count per invocation: 23 × 450 = 10,350 docs. The
// effective cap is the request's `maxComments` (default 10,000) which
// short-circuits via `totalScanned > maxComments` before hitting this.
const MAX_BATCHES_PER_INVOCATION = 23;
// Concurrency cap on resolveRecipeOwnership (BUT-741). Each resolve issues a
// `collectionGroup('recipes')` read; capped at 20 in-flight to stay well
// under Firestore's per-second per-database read quota during the burst.
const RESOLVE_CONCURRENCY = 20;


/**
 * Resolve the recipe-ownership snapshot for a given recipeId by
 * scanning the `recipes` collection group. Returns null if no recipe
 * doc with that id is found.
 */
export async function resolveRecipeOwnership(
  recipeId: string,
  db: Firestore
): Promise<{ recipeOwnerId: string; sharedWithUserIds: string[] } | null> {
  // Try the user-subcollection path first via collectionGroup. Recipe
  // ids are server-generated UUIDs so we expect 0 or 1 hit.
  const cgQuery = await db
    .collectionGroup("recipes")
    .where(FieldPath.documentId(), "==", recipeId)
    .limit(1)
    .get();

  if (cgQuery.empty) {
    return null;
  }

  // Pick the first match. If two users somehow hold the same recipeId
  // (shouldn't happen with UUID generation), the first wins — the
  // backfill stamps something rather than nothing, which is the
  // safe-degrade direction.
  const recipeDoc = cgQuery.docs[0];
  const recipeData = recipeDoc.data();

  // Parent path: users/{uid}/recipes/{recipeId} — uid is two segments up.
  const parentUserDoc = recipeDoc.ref.parent.parent;
  const ownerFromPath = parentUserDoc?.id ?? null;

  // Prefer socialData.ownerId for collaborative recipes; fall back to
  // path-derived uid (which is also `core.createdBy` for personal).
  const core = recipeData.core ?? recipeData;
  const socialData = core.socialData ?? null;
  const recipeOwnerId =
    (socialData?.ownerId as string | undefined) ||
    (core.createdBy as string | undefined) ||
    ownerFromPath ||
    null;

  if (!recipeOwnerId) {
    return null;
  }

  // Members from socialData (any permission level grants read).
  const memberPermissions =
    (socialData?.memberPermissions as Record<string, unknown> | undefined) ||
    {};
  const sharedWithUserIds = Object.keys(memberPermissions).filter(
    (uid) => uid && uid !== recipeOwnerId
  );

  return { recipeOwnerId, sharedWithUserIds };
}


interface BackfillResponse {
  success: boolean;
  migrated: number;
  skipped: number;
  failed: number;
  orphanedAuthorOnly: number;
  batchesProcessed: number;
  hasMore: boolean;
}

/**
 * Iterate `recipe_comments` paginated by document id, stamping denorm
 * fields in a test store.
 */
export async function runBackfill(
  db: Firestore,
  options: { dryRun: boolean; maxComments: number }
): Promise<BackfillResponse> {
  const { dryRun, maxComments } = options;

  let migrated = 0;
  let skipped = 0;
  let failed = 0;
  let orphanedAuthorOnly = 0;
  let batchesProcessed = 0;
  let totalScanned = 0;
  let lastDocId: string | null = null;
  let hasMore = false;

  while (batchesProcessed < MAX_BATCHES_PER_INVOCATION) {
    let query = db
      .collection("recipe_comments")
      .orderBy(FieldPath.documentId())
      .limit(BATCH_SIZE);

    if (lastDocId) {
      query = query.startAfter(lastDocId);
    }

    const snapshot = await query.get();
    if (snapshot.empty) {
      break;
    }

    // Pre-pass (BUT-741): walk the batch once to bucket comments by
    // outcome-of-the-pre-checks. We avoid the expensive resolve for any
    // already-migrated/malformed/over-cap comment, and we DEDUP recipeIds
    // so each unique recipeId hits Firestore exactly once even when many
    // comments reference the same recipe (chatty recipes are common).
    interface Pending {
      commentDoc: (typeof snapshot.docs)[number];
      recipeId: string;
      authorId: string;
    }
    const pending: Pending[] = [];
    const uniqueRecipeIds = new Set<string>();

    for (const commentDoc of snapshot.docs) {
      totalScanned += 1;
      if (totalScanned > maxComments) {
        hasMore = true;
        break;
      }

      const data = commentDoc.data();

      // Idempotency: skip if already migrated (recipeOwnerId present).
      if (typeof data.recipeOwnerId === "string" && data.recipeOwnerId) {
        skipped += 1;
        continue;
      }

      const recipeId = data.recipeId as string | undefined;
      const authorId = data.authorId as string | undefined;
      if (!recipeId || !authorId) {
        // Malformed doc — log but don't crash the batch.
        failed += 1;
        logger.warn(
          `[backfill-recipe-comments] doc ${commentDoc.id} missing recipeId/authorId; skipping`
        );
        continue;
      }

      pending.push({ commentDoc, recipeId, authorId });
      uniqueRecipeIds.add(recipeId);
    }

    // Resolve each unique recipeId once, in parallel up to
    // RESOLVE_CONCURRENCY. Failures are captured per-id so they fan out
    // to every comment referencing that id (counted as `failed` below).
    const limit = pLimit(RESOLVE_CONCURRENCY);
    type OwnershipResult =
      | { ok: true; value: Awaited<ReturnType<typeof resolveRecipeOwnership>> }
      | { ok: false; err: unknown };
    const ownershipMap = new Map<string, OwnershipResult>();
    await Promise.all(
      Array.from(uniqueRecipeIds).map((recipeId) =>
        limit(async () => {
          try {
            const ownership = await resolveRecipeOwnership(recipeId, db);
            ownershipMap.set(recipeId, { ok: true, value: ownership });
          } catch (err) {
            ownershipMap.set(recipeId, { ok: false, err });
          }
        })
      )
    );

    const writeBatch = db.batch();
    let batchWrites = 0;

    for (const { commentDoc, recipeId, authorId } of pending) {
      const result = ownershipMap.get(recipeId);
      if (!result || !result.ok) {
        failed += 1;
        const errStr = result
          ? String((result as { err: unknown }).err)
          : "missing-ownership-result";
        logger.warn(
          `[backfill-recipe-comments] resolve failed for comment ${commentDoc.id} (recipe ${recipeId}): ${errStr}`
        );
        continue;
      }

      const ownership = result.value;
      let recipeOwnerId: string;
      let sharedWithUserIds: string[];

      if (ownership === null) {
        // Orphan: recipe gone or in a shape we don't index. Stamp
        // author-only so the row stays readable by the comment author
        // but invisible to others — graceful degradation.
        recipeOwnerId = authorId;
        sharedWithUserIds = [];
        orphanedAuthorOnly += 1;
      } else {
        recipeOwnerId = ownership.recipeOwnerId;
        sharedWithUserIds = ownership.sharedWithUserIds;
      }

      if (!dryRun) {
        writeBatch.update(commentDoc.ref, {
          recipeOwnerId,
          sharedWithUserIds,
        });
        batchWrites += 1;
      }
      migrated += 1;
    }

    if (!dryRun && batchWrites > 0) {
      await writeBatch.commit();
    }

    batchesProcessed += 1;
    logger.info(
      JSON.stringify({
        migrated,
        skipped,
        failed,
        orphanedAuthorOnly,
        batchNumber: batchesProcessed,
      })
    );

    lastDocId = snapshot.docs[snapshot.docs.length - 1].id;

    // Stop if this batch was the last one or we hit the cap.
    if (snapshot.size < BATCH_SIZE) break;
    if (totalScanned >= maxComments) {
      hasMore = true;
      break;
    }
  }

  if (batchesProcessed >= MAX_BATCHES_PER_INVOCATION) {
    hasMore = true;
  }

  return {
    success: true,
    migrated,
    skipped,
    failed,
    orphanedAuthorOnly,
    batchesProcessed,
    hasMore,
  };
}
