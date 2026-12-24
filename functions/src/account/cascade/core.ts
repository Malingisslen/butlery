import { Firestore, QueryDocumentSnapshot, QuerySnapshot, Timestamp, WriteBatch } from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import {
  BATCH_LIMIT,
  ChunkCommitError,
  commitInChunks,
} from "../../shared/batch-update";

/**
 * One thing kept, and why — the Art. 12(4) notice is rendered from this.
 */
export interface RetainedRecord {
  /** Collection the retained rows live in. */
  resourceType: string;
  /** GDPR article the retention rests on. */
  legalBasis: string;
  /** When the hold lifts at the latest, regardless of the case. */
  holdUntil: Timestamp;
  /**
   * True when the hold was placed without the predicate being answered — the
   * query threw, or the hold write did.
   *
   * It crosses to the client because the Art. 12(4) notice must not assert a
   * pending review as fact when nothing measured one — Malin's call, 2026-09-09
   * (BUT-2047). The sweep treats both kinds identically; only the wording
   * differs.
   */
  provisional: boolean;
}

export interface DeletionResult {
  deletedCollections: string[];
  failedCollections: string[];
  errors: string[];
  /**
   * Records LAWFULLY kept, with the article they rest on (BUT-2046 follow-up).
   *
   * Deliberately separate from `failedCollections`: a disclosed refusal under
   * Art. 17(3) is not a failure, and expressing one as `gdprCompliant: false`
   * would say "something went wrong" about a decision that went right — and
   * nothing could ever clear the flag.
   */
  retained: RetainedRecord[];
}

export type Step = () => Promise<boolean>;

/**
 * Run one cascade step, recording its outcome on `result`. Never throws —
 * a step exception is logged and rolled into `failedCollections`.
 */
export async function runStep(
  name: string,
  result: DeletionResult,
  step: Step,
): Promise<void> {
  try {
    const ok = await step();
    if (ok) {
      result.deletedCollections.push(name);
    } else {
      result.failedCollections.push(name);
    }
  } catch (err) {
    result.failedCollections.push(name);
    result.errors.push(
      `${name}: ${err instanceof Error ? err.message : String(err)}`,
    );
    // Classified, never the raw error: a Firestore message embeds the document
    // path, which carries a uid.
    logger.error(`[deletion-cascade] step ${name} failed`, {
      errCode: (err as { code?: number | string } | null)?.code ?? "unknown",
      errName: err instanceof Error ? err.name : typeof err,
      ...chunkDetail(err),
    });
  }
}

/**
 * Batch-delete every doc, chunked at `BATCH_LIMIT` (500) ops/batch. Every chunk
 * is attempted; if any failed it throws a `ChunkCommitError` afterwards, so a
 * caller deleting a parent after this must not reach that delete (BUT-2512).
 */
export async function batchDeleteAll(
  db: Firestore,
  docs: QueryDocumentSnapshot[],
): Promise<void> {
  if (docs.length === 0) return;
  await commitInChunks(db, docs, (batch, doc) => batch.delete(doc.ref), {
    label: "batchDeleteAll",
    strict: "attempt-all",
  });
}

export function chunkDetail(err: unknown): Record<string, unknown> {
  return err instanceof ChunkCommitError
    ? { chunkCodes: err.codes, failedChunks: err.failedChunks }
    : {};
}

/** Log a failed leg a caller caught itself: codes only, never the raw error. */
export function logLegFailure(label: string, uid: string, err: unknown): void {
  logger.error(`[deletion-cascade] ${label}: a leg failed`, {
    uid_prefix: uid.slice(0, 6),
    errCode: (err as { code?: number | string } | null)?.code ?? "unknown",
    errName: err instanceof Error ? err.name : typeof err,
    ...chunkDetail(err),
  });
}

/**
 * Run independent legs of one step in order. A leg that throws or returns
 * `false` does not stop the legs after it; the step reports `false` at the end.
 * Only a classified code is logged: a Firestore error message embeds the
 * document path, which carries a uid (BUT-2512).
 */
export async function runLegs(
  label: string,
  uid: string,
  legs: ReadonlyArray<() => Promise<unknown>>,
): Promise<boolean> {
  let ok = true;
  for (const leg of legs) {
    try {
      if ((await leg()) === false) ok = false;
    } catch (err) {
      ok = false;
      logLegFailure(label, uid, err);
    }
  }
  return ok;
}

/**
 * BUT-2338: a strict scrub over rows other people can delete — a comment or
 * rating whose recipe `onRecipeDeleted` cleans up, or whose author removes it;
 * a share or a recipe its owner deletes (BUT-2344). One such delete between
 * the read and the commit rejects the whole chunk with NOT_FOUND, so a
 * NOT_FOUND re-reads once and writes what is still there. Any other failure,
 * a second one, or a throwing re-read throws.
 */
export async function scrubWithOneReread(
  db: Firestore,
  rows: QueryDocumentSnapshot[],
  reread: () => Promise<QueryDocumentSnapshot[]>,
  mutate: (
    batch: WriteBatch,
    doc: QueryDocumentSnapshot,
  ) => void,
  label: string,
): Promise<void> {
  const write = (docs: QueryDocumentSnapshot[]) =>
    commitInChunks(db, docs, mutate, { label, strict: true });

  try {
    await write(rows);
    return;
  } catch (err) {
    if ((err as { code?: number | string }).code !== 5) throw err;
  }
  await write(await reread());
}

const NOT_FOUND = 5;
const ROW_WAVE = 10;

/**
 * BUT-2514: rewrite rows that stay behind, one `mutate` op per row. Every chunk
 * is attempted, and a `ChunkCommitError` is thrown at the end if anything was
 * left unwritten, so the step reaches `failedCollections`.
 *
 * A batch is atomic, so one row deleted by somebody else since the read rejects
 * its whole chunk with NOT_FOUND. That chunk is written row by row, where only
 * NOT_FOUND counts as done: the row is gone and so is what it held.
 */
export async function scrubRows(
  db: Firestore,
  rows: readonly QueryDocumentSnapshot[],
  mutate: (batch: WriteBatch, doc: QueryDocumentSnapshot) => void,
  label: string,
): Promise<void> {
  const codes: string[] = [];
  let chunks = 0;
  for (let i = 0; i < rows.length; i += BATCH_LIMIT) {
    const chunk = rows.slice(i, i + BATCH_LIMIT);
    chunks++;
    const batch = db.batch();
    chunk.forEach((doc) => mutate(batch, doc));
    try {
      await batch.commit();
      continue;
    } catch (err) {
      if (errorCode(err) !== NOT_FOUND) {
        codes.push(String(errorCode(err)));
        continue;
      }
    }
    const failed = await writeRowByRow(db, chunk, mutate);
    if (failed !== null) codes.push(failed);
  }
  if (codes.length > 0) {
    throw new ChunkCommitError(label, codes.length, chunks, codes);
  }
}

/** The code of one refused row, or null when every row was written or gone. */
async function writeRowByRow(
  db: Firestore,
  rows: readonly QueryDocumentSnapshot[],
  mutate: (batch: WriteBatch, doc: QueryDocumentSnapshot) => void,
): Promise<string | null> {
  let failed: string | null = null;
  for (let i = 0; i < rows.length; i += ROW_WAVE) {
    await Promise.all(
      rows.slice(i, i + ROW_WAVE).map(async (doc) => {
        const batch = db.batch();
        mutate(batch, doc);
        try {
          await batch.commit();
        } catch (err) {
          if (errorCode(err) !== NOT_FOUND) failed = String(errorCode(err));
        }
      }),
    );
  }
  return failed;
}

function errorCode(err: unknown): number | string {
  return (err as { code?: number | string } | null)?.code ?? "unknown";
}

/**
 * The re-read for `scrubWithOneReread` over one capped query: throws over the
 * cap, and keeps only the rows `keep` accepts, as the first read did.
 */
export function cappedReread(
  read: () => Promise<Pick<QuerySnapshot, "docs" | "size">>,
  cap: number,
  label: string,
  keep: (doc: QueryDocumentSnapshot) => boolean = () => true,
): () => Promise<QueryDocumentSnapshot[]> {
  return async () => {
    const again = await read();
    if (again.size > cap) {
      throw new Error(`${label}: re-read over the cap (${again.size})`);
    }
    return again.docs.filter(keep);
  };
}

/** One fixed update map for every row, as the BUT-2338 scrubs write. */
export function updateWith(
  update: Record<string, unknown>,
): (
  batch: WriteBatch,
  doc: QueryDocumentSnapshot,
) => void {
  return (batch, doc) => {
    batch.update(doc.ref, update);
  };
}
