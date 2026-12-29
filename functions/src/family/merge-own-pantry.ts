/**
 * Hushållet del 4 (vägval 6): `mergeOwnPantryIntoHousehold` moves the
 * caller's own pantry (`users/{uid}/pantry`) into the pantry of their active
 * household (`households/{hid}/household_pantry`). It cannot be undone.
 *
 * - The household is the one `Household.pickActive` picks in the app
 *   (`pickActiveHousehold`); the client names none.
 * - Off unless `system/config.householdListEnabled` is true; off answers
 *   `disabled` and changes nothing.
 * - One transaction per own row: it re-reads the row, joins it to the
 *   household row the check-off would add to (`pickMergeTarget`) or creates
 *   one, and deletes the own row. A run that stops between rows has moved
 *   each row once or not at all, so running it again adds nothing twice.
 * - Rows a call does not reach are answered as `remaining`; calling again
 *   moves them. A row without a name cannot be moved (the household rule
 *   needs one): it stays, counted in `skipped`.
 * - `pantryMergedBy.{uid}` on the household is stamped when no row is left
 *   to move.
 * - A household pantry above `DEFAULT_HOUSEHOLD_CAP` rows is refused with
 *   `household-pantry-too-large` before any row moves. A row that fails, or
 *   a deadline passed while the household pantry is read, answers `retry`;
 *   rows already moved stay moved.
 *
 * The callable mirrors the household pantry rule's writer gates
 * (firestore.rules, `householdShareWriter()`), because the Admin SDK bypasses
 * them: signed in, App Check, not a guest, `ageCompliant`, member.
 *
 * Region: inherits europe-west1 via `setGlobalOptions` in index.ts.
 */

import { onCall, HttpsError } from "firebase-functions/v2/https";
import { WEB_CALLABLE_ORIGINS } from "../shared/web-origins";
import { logger } from "firebase-functions/logger";
import {
  CollectionReference,
  DocumentReference,
  FieldPath,
  FieldValue,
  Firestore,
  Query,
  getFirestore,
} from "firebase-admin/firestore";
import { Collections } from "../shared/collections";
import { assertAgeCompliant, assertNotGuest } from "../shared/caller-eligibility";
import { enforceRateLimit } from "../middleware/rate_limiter";
import { isValidDocId } from "../shared/valid-doc-id";
import { activeHouseholdFor } from "./active-household";
import { memberIdsOf } from "./group-household";
import { nameKey } from "./pantry-identity";
import {
  PantryRowView,
  householdRowFrom,
  householdUpdateFor,
  pickMergeTarget,
  viewOf,
} from "./pantry-merge-plan";

/** The server's own switch, beside the other server switches. */
export const MERGE_GATE_COLLECTION = "system";
export const MERGE_GATE_DOC = "config";
export const MERGE_GATE_FIELD = "householdListEnabled";

/** The own pantry, `users/{uid}/pantry` (`FirestoreCollections.pantry`). */
export const OWN_PANTRY = "pantry";

export const DEFAULT_MAX_ROWS = 400;
export const DEFAULT_DEADLINE_MS = 50_000;
export const DEFAULT_HOUSEHOLD_CAP = 2000;
const OWN_PAGE = 100;
const HOUSEHOLD_PAGE = 500;

export interface MergeOwnPantryResponse {
  status: "merged" | "disabled";
  /** Own rows that became new household rows. */
  moved: number;
  /** Own rows joined to a household row already there. */
  merged: number;
  /** Own rows this call did not reach; call again while above 0. */
  remaining: number;
  /** Own rows that cannot be moved and stay. */
  skipped: number;
}

export interface MergeOwnPantryOptions {
  maxRows?: number;
  deadlineMs?: number;
  householdCap?: number;
  /** Test seam: runs inside each row's transaction, after its reads. */
  afterRowRead?: (ownRowId: string) => Promise<void>;
}

export const mergeOwnPantryIntoHousehold = onCall(
  { cors: WEB_CALLABLE_ORIGINS, enforceAppCheck: true, timeoutSeconds: 120 },
  async (request): Promise<MergeOwnPantryResponse> => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Sign-in required.");
    }
    assertNotGuest(request.auth);
    assertAgeCompliant(request.auth);
    await enforceRateLimit(request.auth.uid, "mergeOwnPantryIntoHousehold");
    return mergeOwnPantryWithDeps(getFirestore(), request.auth.uid);
  },
);

interface IndexedRow {
  ref: DocumentReference;
  key: string;
  ingredientId: string | null;
}

/**
 * The household pantry's rows, read whole or not at all: matching against
 * part of it would add rows that are already there.
 */
async function readHouseholdIndex(
  pantry: CollectionReference,
  cap: number,
  deadline: number,
): Promise<IndexedRow[]> {
  const rows: IndexedRow[] = [];
  let read = 0;
  let after: string | null = null;
  for (;;) {
    if (Date.now() >= deadline) throw new HttpsError("aborted", "retry");
    let query: Query = pantry.orderBy(FieldPath.documentId());
    if (after !== null) query = query.startAfter(after);
    const want = Math.min(HOUSEHOLD_PAGE, cap + 1 - read);
    const snap = await query.limit(want).get();
    read += snap.size;
    if (read > cap) {
      throw new HttpsError("failed-precondition", "household-pantry-too-large");
    }
    for (const doc of snap.docs) {
      const view = viewOf(doc.id, doc.data());
      if (view !== null) {
        rows.push({ ref: doc.ref, key: nameKey(view.name), ingredientId: view.ingredientId });
      }
    }
    if (snap.size < want) return rows;
    after = snap.docs[snap.docs.length - 1].id;
  }
}

type RowOutcome = "moved" | "merged" | "skipped" | "gone";

async function mergeRow(
  db: Firestore,
  uid: string,
  ownRef: DocumentReference,
  householdPantry: CollectionReference,
  index: IndexedRow[],
  options: MergeOwnPantryOptions,
): Promise<RowOutcome> {
  const result = await db.runTransaction(async (tx) => {
    const ownSnap = await tx.get(ownRef);
    if (!ownSnap.exists) return { outcome: "gone" as const, created: null };
    const data = ownSnap.data() ?? {};
    const own = viewOf(ownRef.id, data);
    if (own === null) return { outcome: "skipped" as const, created: null };
    const key = nameKey(own.name);
    const candidates = index
      .filter((r) => r.key === key ||
        (own.ingredientId !== null && r.ingredientId === own.ingredientId))
      .sort((a, b) => (a.ref.id < b.ref.id ? -1 : a.ref.id > b.ref.id ? 1 : 0));
    const snaps = candidates.length > 0 ? await tx.getAll(...candidates.map((c) => c.ref)) : [];
    const fresh: PantryRowView[] = [];
    for (const s of snaps) {
      const view = s.exists ? viewOf(s.id, s.data()) : null;
      if (view !== null) fresh.push(view);
    }
    if (options.afterRowRead) await options.afterRowRead(ownRef.id);

    const target = pickMergeTarget(own, fresh);
    let created: IndexedRow | null = null;
    if (target.kind === "create") {
      const ref = householdPantry.doc();
      tx.set(ref, householdRowFrom(data, own, uid));
      created = { ref, key, ingredientId: own.ingredientId };
    } else if (target.kind === "add" || target.kind === "fill") {
      tx.update(householdPantry.doc(target.row.id), householdUpdateFor(target, own, uid));
    }
    tx.delete(ownRef);
    return {
      outcome: target.kind === "create" ? "moved" as const : "merged" as const,
      created,
    };
  });
  // Only the attempt that committed reaches here, so a retried transaction
  // adds its row to the index once.
  if (result.created !== null) index.push(result.created);
  return result.outcome;
}

/** Dependency-injected core, exposed for tests. */
export async function mergeOwnPantryWithDeps(
  db: Firestore,
  uid: string,
  options: MergeOwnPantryOptions = {},
): Promise<MergeOwnPantryResponse> {
  const response: MergeOwnPantryResponse = {
    status: "disabled", moved: 0, merged: 0, remaining: 0, skipped: 0,
  };
  if (!isValidDocId(uid)) {
    throw new HttpsError("invalid-argument", "Bad caller.");
  }
  const gate = await db.collection(MERGE_GATE_COLLECTION).doc(MERGE_GATE_DOC).get();
  if (gate.data()?.[MERGE_GATE_FIELD] !== true) return response;
  response.status = "merged";

  const household = await activeHouseholdFor(db, uid);
  if (household === null) {
    throw new HttpsError("permission-denied", "no-household");
  }
  const deadline = Date.now() + (options.deadlineMs ?? DEFAULT_DEADLINE_MS);
  const householdPantry = household.ref.collection(Collections.householdPantry);
  const index = await readHouseholdIndex(householdPantry,
    options.householdCap ?? DEFAULT_HOUSEHOLD_CAP, deadline);

  const maxRows = options.maxRows ?? DEFAULT_MAX_ROWS;
  const ownPantry = db.collection(Collections.users).doc(uid).collection(OWN_PANTRY);
  let processed = 0;
  let stoppedEarly = false;
  let query: Query = ownPantry.orderBy(FieldPath.documentId()).limit(OWN_PAGE);
  walk: for (;;) {
    const page = await query.get();
    for (const doc of page.docs) {
      if (processed >= maxRows || Date.now() >= deadline) {
        stoppedEarly = true;
        break walk;
      }
      let outcome: RowOutcome;
      try {
        outcome = await mergeRow(db, uid, doc.ref, householdPantry, index, options);
      } catch (err) {
        // The error's message can carry a document path, and with it a uid.
        logger.warn("[mergeOwnPantryIntoHousehold] a row failed", {
          caller_prefix: uid.slice(0, 6),
          errCode: (err as { code?: unknown } | null)?.code ?? "unknown",
        });
        throw new HttpsError("aborted", "retry");
      }
      if (outcome === "moved") response.moved++;
      else if (outcome === "merged") response.merged++;
      else if (outcome === "skipped") response.skipped++;
      if (outcome !== "skipped") processed++;
    }
    if (page.size < OWN_PAGE) break;
    query = ownPantry.orderBy(FieldPath.documentId())
      .startAfter(page.docs[page.docs.length - 1].id).limit(OWN_PAGE);
  }

  if (stoppedEarly) {
    const left = (await ownPantry.count().get()).data().count;
    // At least one row was seen and not reached; the skipped rows stay too.
    response.remaining = Math.max(1, left - response.skipped);
  } else {
    await db.runTransaction(async (tx) => {
      const snap = await tx.get(household.ref);
      // Someone who left during the run is not stamped as merged.
      if (!snap.exists || !memberIdsOf(snap.data()).includes(uid)) return;
      tx.update(household.ref, new FieldPath("pantryMergedBy", uid),
        FieldValue.serverTimestamp());
    });
  }

  logger.info("[mergeOwnPantryIntoHousehold] done", {
    caller_prefix: uid.slice(0, 6),
    householdId: household.id,
    moved: response.moved,
    merged: response.merged,
    remaining: response.remaining,
    skipped: response.skipped,
  });
  return response;
}
