// BUT-2803: retired. Keep this algorithm only for regression tests against
// injected stores. Never expose a replay endpoint or run it on live ratings.
import { HttpsError } from "firebase-functions/v2/https";
import { logger } from "firebase-functions/logger";
import { DocumentReference, FieldPath, FieldValue, Firestore, Timestamp } from "firebase-admin/firestore";
import { Auth, getAuth } from "firebase-admin/auth";

import { computePoolKey } from "../ratings/canonical-pool-key";
import {
  isAccountMatured,
  recipeContentToKey,
  CANONICAL_EVENTS_SUBCOLLECTION,
} from "../ratings/canonical-rating-aggregation";

// Firestore writeBatch hard cap is 500; 450 leaves headroom (BUT-741 precedent).
const BATCH_SIZE = 450;
// 23 × 450 = 10,350 ratings/invocation ceiling; `maxRatings` (default 10,000)
// short-circuits first. Re-invoke while hasMore to continue past this.
const MAX_BATCHES_PER_INVOCATION = 23;


interface BackfillResponse {
  success: boolean;
  /** Events written (or, in dryRun, that WOULD be written). One per unique pool. */
  mirrored: number;
  /** Already-identical events skipped (idempotent no-op). */
  skippedIdentical: number;
  /** Ratings with an immature/deleted rater account (decision 7 gate). */
  skippedImmature: number;
  /** Ratings whose rater has no own recipe copy (cannot derive key). */
  skippedNoRecipe: number;
  /** Ratings whose dish yields no key (fail-closed: generic/no anchor). */
  skippedNoKey: number;
  /** Malformed rating docs (missing uid/recipeId or out-of-range value). */
  skippedInvalid: number;
  batchesProcessed: number;
  hasMore: boolean;
  /**
   * When `hasMore`, the doc-id to pass as `startAfter` on the next invocation to
   * resume (points at the LAST PROCESSED rating, never past unprocessed ones).
   * null when the whole corpus is done.
   */
  nextCursor: string | null;
  dryRun: boolean;
}

/**
 * Regression fixture for the canonical pool event store.
 */
export async function runCanonicalRatingsBackfill(
  db: Firestore,
  options: {
    dryRun: boolean;
    maxRatings: number;
    startAfter?: string;
    auth?: Auth;
    now?: () => number;
    computeKey?: (title: string, ingredients: string[]) => string | null;
  }
): Promise<BackfillResponse> {
  const { dryRun } = options;
  // Clamp to >=1: maxRatings:0 would cut off on doc #1 (nothing processed) and
  // then advance the cursor past the whole unprocessed batch — a silent skip.
  const maxRatings = Math.max(1, options.maxRatings);
  const now = options.now ?? (() => Date.now());
  const computeKey = options.computeKey ?? computePoolKey;
  // Reuse the live mirror's maturity gate through its deps shape.
  const gateDeps = { db, auth: options.auth ?? getAuth() };

  let mirrored = 0;
  let skippedIdentical = 0;
  let skippedImmature = 0;
  let skippedNoRecipe = 0;
  let skippedNoKey = 0;
  let skippedInvalid = 0;
  let batchesProcessed = 0;
  let totalScanned = 0;
  // Resume cursor: start where the previous invocation left off (exclusive), so
  // no rating is ever re-scanned and re-invocation makes real forward progress.
  let lastDocId: string | null = options.startAfter ?? null;
  // The last rating actually PROCESSED (not merely fetched) — the resume point.
  // Never advances past a doc skipped by the maxRatings cutoff.
  let lastProcessedId: string | null = options.startAfter ?? null;
  let hasMore = false;
  let reachedEnd = false;

  while (batchesProcessed < MAX_BATCHES_PER_INVOCATION) {
    // Cursor that BEGAN this batch. Nothing in the current batch is committed
    // until the loop below finishes, so this is the only safe resume point if
    // the batch aborts mid-way (transient maturity error) — resuming from a
    // half-processed doc would skip its uncommitted siblings.
    const batchStartCursor = lastDocId;
    let query = db
      .collection("recipe_ratings")
      .orderBy(FieldPath.documentId())
      .limit(BATCH_SIZE);
    if (lastDocId) query = query.startAfter(lastDocId);

    const snapshot = await query.get();
    if (snapshot.empty) {
      reachedEnd = true;
      break;
    }

    // One resolved event per rating, then collapsed per (uid, poolKey) keeping
    // the LAST by doc-id (deterministic last-write, matching the live mirror and
    // accepted-deviations edge #1). Collapsing BEFORE writing removes the
    // same-batch double-`set` that made a collision pool oscillate across runs.
    interface Resolved {
      ref: DocumentReference;
      poolKey: string;
      ratingValue: number;
      recipeId: string;
      createdAt: Timestamp | FieldValue;
    }
    const winners = new Map<string, Resolved>();
    let cutoffHit = false;

    for (const doc of snapshot.docs) {
      totalScanned += 1;
      if (totalScanned > maxRatings) {
        cutoffHit = true;
        break; // stop BEFORE processing — lastProcessedId stays at the prior doc
      }

      const data = doc.data();
      const uid = data.userId as string | undefined;
      const recipeId = data.recipeId as string | undefined;
      const rating = data.rating as number | undefined;

      // Same validity gate as the live mirror: finite, in [1,5]; half-stars OK.
      if (
        !uid ||
        !recipeId ||
        typeof rating !== "number" ||
        !Number.isFinite(rating) ||
        rating < 1 ||
        rating > 5
      ) {
        skippedInvalid += 1;
        lastProcessedId = doc.id;
        continue;
      }

      // Maturity gate (decision 7) — reused from the mirror. A transient auth
      // error THROWS (propagates → the operator re-invokes from the cursor),
      // never silently drops a mature rater. Terminal (account gone) → skip.
      let matured: boolean;
      try {
        matured = await isAccountMatured(uid, now(), gateDeps);
      } catch (err) {
        throw new HttpsError(
          "unavailable",
          `maturity lookup failed for ${uid}; this batch was NOT committed — ` +
            `re-invoke with startAfter=${
              batchStartCursor ?? "(start)"
            } to resume safely: ${
              err instanceof Error ? err.message : String(err)
            }`
        );
      }
      if (!matured) {
        skippedImmature += 1;
        lastProcessedId = doc.id;
        continue;
      }

      // Server-recompute the key from the rater's OWN recipe copy (never the
      // client) — the pool-poisoning defence, identical to the mirror.
      const keyed = await recipeContentToKey(db, uid, recipeId, computeKey);
      if (!keyed.found) {
        skippedNoRecipe += 1;
        lastProcessedId = doc.id;
        continue;
      }
      if (keyed.poolKey === null) {
        skippedNoKey += 1;
        lastProcessedId = doc.id;
        continue;
      }
      const poolKey = keyed.poolKey;

      // Preserve the ORIGINAL rating time when it is a real Timestamp (more
      // truthful for a historical event; no reader depends on it today), else
      // serverTimestamp — guarded so a malformed createdAt never rides through.
      const createdAt =
        data.createdAt instanceof Timestamp
          ? data.createdAt
          : FieldValue.serverTimestamp();

      // Later doc-id overwrites earlier ⇒ last-write winner for this pool.
      // Key delimiter is "/": both uid and poolKey are Firestore document IDs,
      // which cannot contain "/", so the composite key is collision-free (and
      // the string is never parsed back — only its uniqueness matters). It
      // replaces an earlier NUL (\0) separator that made this whole file a git
      // BINARY blob — undiffable and unreviewable (BUT-1624).
      winners.set(`${uid}/${poolKey}`, {
        ref: db
          .collection("users")
          .doc(uid)
          .collection(CANONICAL_EVENTS_SUBCOLLECTION)
          .doc(poolKey),
        poolKey,
        ratingValue: rating,
        recipeId,
        createdAt,
      });
      lastProcessedId = doc.id;
    }

    // Idempotency + write, one unique pool at a time. Skipping on an exact match
    // (recipeId + value) makes a re-run of the SAME deterministic winner a no-op,
    // so a collision pool converges instead of oscillating.
    const batchWrites = dryRun ? null : db.batch();
    let writesInBatch = 0;
    for (const w of winners.values()) {
      const existing = await w.ref.get();
      if (existing.exists) {
        const ex = existing.data() ?? {};
        if (ex.recipeId === w.recipeId && ex.ratingValue === w.ratingValue) {
          skippedIdentical += 1;
          continue;
        }
      }
      if (!dryRun && batchWrites) {
        batchWrites.set(w.ref, {
          poolKey: w.poolKey,
          ratingValue: w.ratingValue,
          recipeId: w.recipeId,
          createdAt: w.createdAt,
        });
        writesInBatch += 1;
      }
      mirrored += 1;
    }

    if (!dryRun && batchWrites && writesInBatch > 0) {
      await batchWrites.commit();
    }

    batchesProcessed += 1;
    logger.info(
      JSON.stringify({
        tag: "backfill-canonical-ratings",
        dryRun,
        mirrored,
        skippedIdentical,
        skippedImmature,
        skippedNoRecipe,
        skippedNoKey,
        skippedInvalid,
        batchNumber: batchesProcessed,
      })
    );

    lastDocId = snapshot.docs[snapshot.docs.length - 1].id;
    if (cutoffHit) {
      hasMore = true; // more docs exist past the maxRatings ceiling
      break;
    }
    if (snapshot.size < BATCH_SIZE) {
      reachedEnd = true; // last (short) page consumed — corpus exhausted
      break;
    }
  }

  // Genuinely more to do only if we stopped WITHOUT reaching the end.
  if (!reachedEnd && (hasMore || batchesProcessed >= MAX_BATCHES_PER_INVOCATION)) {
    hasMore = true;
  }

  return {
    success: true,
    mirrored,
    skippedIdentical,
    skippedImmature,
    skippedNoRecipe,
    skippedNoKey,
    skippedInvalid,
    batchesProcessed,
    hasMore,
    // Resume from the last PROCESSED doc (cutoff) or the last FETCHED doc (batch
    // ceiling); null when there is nothing left.
    nextCursor: hasMore ? (lastProcessedId ?? lastDocId) : null,
    dryRun,
  };
}
