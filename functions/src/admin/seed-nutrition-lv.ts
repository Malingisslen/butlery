/**
 * Seeds Livsmedelsverket's portion weights into `admin_data/naring_lv`.
 *
 * The values have no open licence, so they never enter the repository or a
 * log: they arrive as the masked environment secret NUTRITION_LV_JSON (the JSON
 * list base64-encoded, so no fragment of it can escape masking), and the script
 * prints counts only. Run by `.github/workflows/seed-nutrition-lv.yml`.
 *
 *   NUTRITION_LV_JSON=<base64> npm run seed-nutrition-lv -- --project <id>
 */

import { FieldValue, Firestore, getFirestore } from "firebase-admin/firestore";
import { Collections } from "../shared/collections";
import { initializeAdminApp } from "./admin-init";

export const LV_DOC_PATH = `${Collections.adminData}/naring_lv`;
export const EXPECTED_LV_ROWS = 103;

export interface LvRef {
  name: string;
  sourceId: string;
  unit: "dl" | "st";
  grams: number;
  approx: boolean;
}

/** Thrown with a code only, so no value from the secret can reach a log. */
export class LvSeedError extends Error {}

// Ingredient ids hold spaces and Swedish letters ("namn-lättmjölk"); a map key
// only has to avoid a slash, control characters and Firestore's reserved `__x__`.
const ID = /^(?!__.*__$)[^\s/\u0000-\u001f](?:[^/\u0000-\u001f]{0,118}[^\s/\u0000-\u001f])?$/u;
const SOURCE_ID = /^lv[0-9]{1,6}$/;

/**
 * Parses the secret: base64 of a JSON list of objects with the columns of the
 * project file (`ingredient_id`, `source_id`, `source_name`, `approx`, `unit`, `grams`).
 */
export function parseLvRefs(raw: string | undefined, expected = EXPECTED_LV_ROWS): Record<string, LvRef> {
  if (!raw) throw new LvSeedError("missing-secret");
  if (!/^[A-Za-z0-9+/]+={0,2}$/.test(raw.trim())) throw new LvSeedError("not-base64");
  let rows: unknown;
  try {
    rows = JSON.parse(Buffer.from(raw.trim(), "base64").toString("utf8"));
  } catch {
    throw new LvSeedError("not-json");
  }
  if (!Array.isArray(rows)) throw new LvSeedError("not-a-list");
  const refs: Record<string, LvRef> = {};
  rows.forEach((row, i) => {
    if (typeof row !== "object" || row === null) throw new LvSeedError(`row-${i}-not-object`);
    const r = row as Record<string, unknown>;
    const id = r.ingredient_id;
    const sourceId = r.source_id;
    const name = r.source_name;
    const unit = r.unit;
    const approx = r.approx;
    if (typeof id !== "string" || !ID.test(id)) throw new LvSeedError(`row-${i}-ingredient_id`);
    if (typeof sourceId !== "string" || !SOURCE_ID.test(sourceId)) throw new LvSeedError(`row-${i}-source_id`);
    if (typeof name !== "string" || name.trim() === "" || name.length > 120) throw new LvSeedError(`row-${i}-source_name`);
    if (unit !== "dl" && unit !== "st") throw new LvSeedError(`row-${i}-unit`);
    if (typeof r.grams !== "string" && typeof r.grams !== "number") throw new LvSeedError(`row-${i}-grams`);
    const grams = Number(r.grams);
    if (!Number.isFinite(grams) || grams <= 0 || grams > 5000) throw new LvSeedError(`row-${i}-grams`);
    if (approx !== "" && approx !== "1") throw new LvSeedError(`row-${i}-approx`);
    if (Object.prototype.hasOwnProperty.call(refs, id)) throw new LvSeedError(`row-${i}-duplicate`);
    refs[id] = { name: name.trim(), sourceId, unit, grams, approx: approx === "1" };
  });
  const count = Object.keys(refs).length;
  if (count !== expected) throw new LvSeedError(`count-${count}`);
  return refs;
}

/** Writes the whole document, then reads it back and counts again. */
export async function seedLvRefs(
  db: Firestore,
  refs: Record<string, LvRef>,
  expected = EXPECTED_LV_ROWS,
): Promise<number> {
  const ref = db.doc(LV_DOC_PATH);
  await ref.set({ refs, count: Object.keys(refs).length, seededAt: FieldValue.serverTimestamp() });
  const back = (await ref.get()).get("refs");
  const count = back && typeof back === "object" ? Object.keys(back).length : 0;
  if (count !== expected) throw new LvSeedError(`readback-${count}`);
  return count;
}

/**
 * What the run may print about a failure: a code of ours, or the project
 * guard's refusal (it names project ids only); anything else could echo a value.
 */
export function reportCode(err: unknown): string {
  if (err instanceof LvSeedError) return err.message;
  const message = err instanceof Error ? err.message : "";
  return message.startsWith("REFUSED:") ? message : "write-failed";
}

async function main(): Promise<void> {
  try {
    const refs = parseLvRefs(process.env.NUTRITION_LV_JSON);
    initializeAdminApp();
    const count = await seedLvRefs(getFirestore(), refs);
    console.log(`Livsmedelsverket: ${count} rader i ${LV_DOC_PATH}.`);
  } catch (err) {
    console.error(`Seed misslyckades: ${reportCode(err)}`);
    process.exit(1);
  }
}

if (require.main === module) {
  void main();
}
