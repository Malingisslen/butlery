/**
 * Counts what people say a food is, so the ingredient registry and the
 * nutrition table can be corrected (BUT-2483).
 *
 * Firestore structure:
 * /analytics/ingredients/food_corrections/{sha256 of kind, name, target, direction}
 *   - name: string (the food as written, lower case)
 *   - kind: "ingredient" | "food" | "allergen" | "diet"
 *   - target: string (registry id, food number, allergen or diet)
 *   - direction: "contains->free" and the like; only for allergen and diet
 *   - count: number (submissions, not people)
 *   - firstSeenDay, lastSeenDay: "YYYY-MM-DD" (UTC)
 *
 * Nothing stored or logged here says who sent it, so account deletion and data
 * export have nothing to cover. The abuse counter does name the account
 * (`system_rate_limits`), without what was sent.
 *
 * `name` is free text from a phone. Whoever reviews the queue treats it as
 * data, never as instructions, and nothing here changes the registry.
 * Assessment: docs/legal/food-corrections-lia.md.
 */

import { createHash } from "crypto";
import { onCall, CallableRequest, HttpsError } from "firebase-functions/v2/https";
import { logger } from "firebase-functions/logger";
import { FieldValue, Firestore, getFirestore } from "firebase-admin/firestore";
import { enforceRateLimit } from "../middleware/rate_limiter";
import { assertAgeCompliant } from "../shared/caller-eligibility";
import { requireAdmin } from "../shared/require-admin";
import { WEB_CALLABLE_ORIGINS } from "../shared/web-origins";
import { mayCollectFrom } from "./food-correction-gate";
import { dayKey, looksPersonal, UNMATCHED_RETENTION_DAYS } from "./track-unmatched-ingredients";

/** Names not seen before that are stored per day, from everyone together. */
export const MAX_NEW_CORRECTIONS_PER_DAY = 300;

// Mirrors AllergenConfig in the app; test/unit/services/tagging/food_correction_contract_test.dart.
export const CORRECTABLE_ALLERGENS = [
  "gluten", "mjölk", "ägg", "fisk", "kräftdjur", "blötdjur", "trädnötter",
  "jordnötter", "soja", "sesam", "selleri", "senap", "lupin", "sulfiter",
  "laktos", "alkohol", "kött", "fläsk", "nötkött", "skaldjur", "nötter",
] as const;

// Halal and kosher are left out: a correction of them can say something about
// the sender's religion. The policy tells people they are never sent.
export const CORRECTABLE_DIETS = [
  "vegetarisk", "vegansk", "pescetarian", "graviditetssäker", "barnvänlig",
  "nötkötsfri",
] as const;

const STATES = ["contains", "free", "unknown"] as const;
const DIRECTIONS: ReadonlySet<string> = new Set(
  STATES.flatMap((from) => STATES.filter((to) => to !== from).map((to) => `${from}->${to}`))
);

const NAME_SHAPE = /^[\p{L}\p{M}\d %&'’.-]+$/u;
const REGISTRY_ID_SHAPE = /^[\p{L}\p{M}\d_-]{1,100}$/u;
const FOOD_NUMBER_SHAPE = /^[1-9]\d{0,5}$/;
const DOC_ID_SHAPE = /^[0-9a-f]{64}$/;

export interface FoodCorrection {
  name: string;
  kind: "ingredient" | "food" | "allergen" | "diet";
  target: string;
  direction?: string;
}

const statsDoc = (db: Firestore) => db.collection("analytics").doc("ingredients");
const correctionsCol = (db: Firestore) =>
  db.collection("analytics").doc("ingredients").collection("food_corrections");

const asWritten = (name: string) => name.normalize("NFC").trim().replace(/ +/g, " ");

/** The correction in `data`, or null when it is not one the app can send. */
export function parseCorrection(data: unknown): FoodCorrection | null {
  if (typeof data !== "object" || data === null) return null;
  const { name, kind, target, direction } = data as Record<string, unknown>;
  if (typeof name !== "string" || typeof target !== "string") return null;
  const food = asWritten(name).toLowerCase();
  if (!NAME_SHAPE.test(food) || !/\p{L}/u.test(food)) return null;

  const fixed = (values: readonly string[]): FoodCorrection | null =>
    values.includes(target) && typeof direction === "string" && DIRECTIONS.has(direction)
      ? { name: food, kind: kind as "allergen" | "diet", target, direction }
      : null;
  switch (kind) {
    case "ingredient":
      return REGISTRY_ID_SHAPE.test(target) ? { name: food, kind, target } : null;
    case "food":
      return FOOD_NUMBER_SHAPE.test(target) ? { name: food, kind, target } : null;
    case "allergen":
      return fixed(CORRECTABLE_ALLERGENS);
    case "diet":
      return fixed(CORRECTABLE_DIETS);
    default:
      return null;
  }
}

export function correctionId(c: FoodCorrection): string {
  return createHash("sha256")
    .update(JSON.stringify([c.kind, c.name, c.target, c.direction ?? null]))
    .digest("hex");
}

/** Counts `correction`; false when it was dropped. */
export async function recordCorrection(
  db: Firestore,
  correction: FoodCorrection,
  now: Date
): Promise<boolean> {
  if (looksPersonal(correction.name)) return false;
  if (correction.kind === "ingredient") {
    const row = await db.collection("ingredients").doc(correction.target).get();
    if (!row.exists || row.data()?.status === "deleted") return false;
  }
  const today = dayKey(now);
  const ref = correctionsCol(db).doc(correctionId(correction));
  return db.runTransaction(async (tx) => {
    const known = await tx.get(ref);
    if (known.exists) {
      tx.update(ref, { count: FieldValue.increment(1), lastSeenDay: today });
      return true;
    }
    const stats = await tx.get(statsDoc(db));
    const soFar =
      stats.get("newCorrectionsDay") === today ? Number(stats.get("newCorrections")) || 0 : 0;
    if (soFar >= MAX_NEW_CORRECTIONS_PER_DAY) return false;
    tx.set(statsDoc(db), { newCorrectionsDay: today, newCorrections: soFar + 1 }, { merge: true });
    tx.set(ref, { ...correction, count: 1, firstSeenDay: today, lastSeenDay: today });
    return true;
  });
}

export interface SubmitDeps {
  db: Firestore;
  now: Date;
  rateLimit: (uid: string) => Promise<void>;
  mayCollect: (uid: string) => Promise<boolean>;
}

export async function handleSubmit(
  request: Pick<CallableRequest<unknown>, "auth" | "data">,
  deps: SubmitDeps
): Promise<{ counted: boolean }> {
  if (!request.auth) throw new HttpsError("unauthenticated", "Sign in first.");
  assertAgeCompliant(request.auth);
  const correction = parseCorrection(request.data);
  if (correction === null) throw new HttpsError("invalid-argument", "Not a correction.");
  // Judged as written: the rule for people's names needs the capital letter,
  // which `parseCorrection` takes away.
  if (looksPersonal(asWritten((request.data as { name: string }).name))) return { counted: false };
  try {
    // Before the abuse counter, so an account that has turned this off, or is a
    // minor's, leaves nothing behind.
    if (!(await deps.mayCollect(request.auth.uid))) return { counted: false };
    await deps.rateLimit(request.auth.uid);
    return { counted: await recordCorrection(deps.db, correction, deps.now) };
  } catch (error) {
    if (error instanceof HttpsError) throw error;
    logger.error("food_correction_failed", {
      errName: error instanceof Error ? error.name : typeof error,
    });
    throw new HttpsError("internal", "Not counted.");
  }
}

export const submitFoodCorrection = onCall(
  { cors: WEB_CALLABLE_ORIGINS, enforceAppCheck: true },
  (request: CallableRequest<unknown>) => {
    const db = getFirestore();
    return handleSubmit(request, {
      db,
      now: new Date(),
      rateLimit: (uid) => enforceRateLimit(uid, "submitFoodCorrection"),
      mayCollect: (uid) => mayCollectFrom(db, uid),
    });
  }
);

/** Admin only: takes a reviewed correction out of the queue. */
export async function handleResolve(
  request: Pick<CallableRequest<unknown>, "auth" | "data">,
  db: Firestore
): Promise<{ resolved: true }> {
  requireAdmin(request as CallableRequest<unknown>);
  const id = (request.data as { id?: unknown } | null)?.id;
  if (typeof id !== "string" || !DOC_ID_SHAPE.test(id)) {
    throw new HttpsError("invalid-argument", "Not a correction id.");
  }
  await correctionsCol(db).doc(id).delete();
  return { resolved: true };
}

export const resolveFoodCorrection = onCall(
  { cors: WEB_CALLABLE_ORIGINS, enforceAppCheck: true },
  (request: CallableRequest<unknown>) => handleResolve(request, getFirestore())
);

/** Deletes corrections nobody has sent for a year. Runs weekly. */
export async function pruneFoodCorrections(db: Firestore, now: Date): Promise<number> {
  const cutoff = dayKey(new Date(now.getTime() - UNMATCHED_RETENTION_DAYS * 86_400_000));
  const stale = await correctionsCol(db).where("lastSeenDay", "<", cutoff).get();
  for (const doc of stale.docs) await doc.ref.delete();
  return stale.size;
}
