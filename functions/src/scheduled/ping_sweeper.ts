/**
 * BUT-627: Ping sweeper.
 *
 * Sweeps `pings/{groupId}/pings/{pingId}` documents that expired more than an
 * hour ago, every 10 minutes, via collection-group query. Pings carry `expiresAt` (default TTL
 * set client-side via `kPingDefaultTtl`); this server-side sweeper exists
 * as a defence-in-depth backstop in case clients fail to clean up after
 * themselves.
 *
 * Required single-field index (firestore.indexes.json fieldOverrides):
 *   `pings`.`expiresAt` ASC at COLLECTION_GROUP scope. A single-field
 *   collection-group query needs a fieldOverride, not a composite index —
 *   Firestore rejects single-field entries in the composite `indexes` array.
 *
 * Region pinned via `setGlobalOptions` in index.ts.
 */

import { logger } from "firebase-functions/logger";
import { Firestore, Timestamp, getFirestore } from "firebase-admin/firestore";
import { batchDeleteDocs } from "../shared/batch-delete";

/**
 * How long an expired ping is kept. Both hourly caps (`onPingCreated` and
 * `PingService`) count the pings still stored, so one swept earlier than an
 * hour after it was sent would no longer count.
 */
export const PING_KEEP_AFTER_EXPIRY_MS = 60 * 60 * 1000;

const PAGE_SIZE = 500;
const MAX_PAGES = 20;

export interface SweeperDeps {
  db?: Firestore;
  now?: () => Date;
}

export async function runPingSweeper(
  deps: SweeperDeps = {}
): Promise<{ deleted: number; durationMs: number }> {
  const start = Date.now();
  const db = deps.db ?? getFirestore();
  const now = (deps.now ?? (() => new Date()))();
  const cutoff = Timestamp.fromMillis(now.getTime() - PING_KEEP_AFTER_EXPIRY_MS);

  let deleted = 0;
  // 500/page × 20 pages = 10k pings/run, far above realistic single-run
  // volume. The `<` filter + the deletes make each page disappear from
  // the query, so re-running the same query walks forward naturally.
  for (let page = 0; page < MAX_PAGES; page++) {
    const snap = await db
      .collectionGroup("pings")
      .where("expiresAt", "<", cutoff)
      .limit(PAGE_SIZE)
      .get();

    if (snap.empty) break;

    deleted += await batchDeleteDocs(db, snap);

    if (snap.size < PAGE_SIZE) break;
  }

  return { deleted, durationMs: Date.now() - start };
}

/** The body of `pingSweeperTask`. */
export async function pingSweeperJob(): Promise<void> {
  const { deleted, durationMs } = await runPingSweeper();
  logger.info("ping_sweeper.complete", {
    event: "ping_sweeper.complete",
    deleted,
    durationMs,
  });
}

