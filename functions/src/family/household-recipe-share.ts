/**
 * Hushållet del 3b: an adult shares their recipe collection with their
 * households. Pure helpers; the reads and writes live in
 * `household-recipe-share-store.ts` and `household-recipe-index-store.ts`.
 *
 * - `recipe_household_share/{ownerId}`: which households the owner shares
 *   with and who may read (`readers` per household, `readerIds` for the
 *   rules), plus the recipes changed since the index was last brought in step
 *   (`dirty`, `hasDirty`). Server-only.
 * - `recipe_household_index/{ownerId}`: one row per shared recipe, read by
 *   the household's adults for their suggestions. A row is a sub-map of the
 *   recipe document with the keys in [INDEX_ROW_CORE_KEYS] only, so the app
 *   reads it with the recipe's own deserialiser.
 *
 * The toggle's state is the households' `recipeSharerIds`; the share
 * document is derived from it and from the members' adult status.
 */

import { DocumentData, Timestamp } from "firebase-admin/firestore";
import { withoutHousehold } from "../recipes/member-recipe-copy";
import { memberIdsOf } from "./group-household";
import { isAccountAdult } from "./start-household-week";

export const SHARE_SCHEMA_VERSION = 1;
/** Bump when [INDEX_ROW_CORE_KEYS] or the row's shape changes: every index is rebuilt. */
export const INDEX_SCHEMA_VERSION = 1;
/** The most recipes one owner's index holds (the most recently updated). */
export const INDEX_RECIPE_CAP = 1000;
/**
 * Estimated bytes the rows may take. Firestore's document limit is 1 MiB,
 * and every member's listener reads the whole document on each change.
 */
export const INDEX_BYTE_BUDGET = 700_000;

/**
 * The recipe fields menu suggestions read: the allergen and diet verdicts
 * (`tagResult` with its `lineChoices` and generator version, `tagOverrides`,
 * the `embeddedParts` status, `ingredients` for choice lines), the wish's
 * word and dislike exclusions (`ingredients`), slot fit and swaps
 * (`mealType`), time limits (`timeMinutes`), scoring (`lastCookedAt`,
 * `rating`, `ratingCount`, `familyAverage`, `familyRatingCount`,
 * `familyLowest` as [lowRatingMark] writes it, `ratingPoolKey`,
 * `isFavorite`) and the dish as shown (`title`, `imageUrls`, `thumbnailUrl`). Cuisine is read from `tagResult.tags`, not `cuisine`.
 * Locked by `household-recipe-share.test.ts`.
 */
export const INDEX_ROW_CORE_KEYS = [
  "title",
  "ingredients",
  "mealType",
  "timeMinutes",
  "imageUrls",
  "thumbnailUrl",
  "tagResult",
  "tagOverrides",
  "embeddedParts",
  "ratingPoolKey",
  "rating",
  "ratingCount",
  "familyAverage",
  "familyRatingCount",
  "familyLowest",
  "lastCookedAt",
  "isFavorite",
] as const;

/**
 * What a row's `familyLowest` holds when someone gave the dish under three
 * stars: always this number, so the readers learn that the dish was not liked
 * and never who gave how much. Left out otherwise.
 *
 * Added without raising [INDEX_SCHEMA_VERSION]: a row without it reads as "not
 * known", and the first write of either field changes the recipe's row.
 */
export const LOW_RATING_MARK = 2;

/** [LOW_RATING_MARK] when the family's lowest or the owner's own latest is under three. */
function lowRatingMark(core: Data): number | null {
  const isLow = (v: unknown) => typeof v === "number" && v >= 1 && v < 3;
  return isLow(core.familyLowest) || isLow(core.ownLatestStars) ? LOW_RATING_MARK : null;
}

type Data = Record<string, unknown>;

function isData(v: unknown): v is Data {
  return v !== null && typeof v === "object" && !Array.isArray(v);
}

/** The `core` map, or the document itself for a recipe stored flat. */
function coreOf(doc: Data): Data {
  return isData(doc.core) ? doc.core : doc;
}

/**
 * A baked-in part keeps only its `status`: the app reads any status but
 * `ready` as missing, and the part's own rows belong to another recipe.
 */
function partsStatusOnly(raw: unknown): unknown {
  if (!Array.isArray(raw)) return raw;
  return raw.map((p) => (isData(p) ? { status: p.status ?? null } : null));
}

/**
 * One index field. The index has one document per owner, and its readers can
 * belong to another household than the one whose answers `tagResult.household`
 * rests on (BUT-2483), so the row never carries it.
 */
function indexValue(key: string, value: unknown): unknown {
  if (key === "embeddedParts") return partsStatusOnly(value);
  if (key === "tagResult") return withoutHousehold(value);
  return value;
}

/** The index row for a recipe document, or null when there is none. */
export function indexRowOf(doc: DocumentData | null | undefined): Data | null {
  if (!isData(doc)) return null;
  const core = coreOf(doc);
  const out: Data = {};
  for (const key of INDEX_ROW_CORE_KEYS) {
    if (key === "familyLowest") {
      const mark = lowRatingMark(core);
      if (mark !== null) out[key] = mark;
      continue;
    }
    if (!(key in core) || core[key] === undefined) continue;
    out[key] = indexValue(key, core[key]);
  }
  return { core: out };
}

function canonical(v: unknown): unknown {
  if (v instanceof Timestamp) return { __ts: v.toMillis() };
  if (Array.isArray(v)) return v.map(canonical);
  if (isData(v)) {
    const out: Data = {};
    for (const k of Object.keys(v).sort()) out[k] = canonical(v[k]);
    return out;
  }
  return v;
}

/** Whether two rows (or recipe documents' rows) are the same. */
export function sameRow(a: Data | null, b: Data | null): boolean {
  return JSON.stringify(canonical(a)) === JSON.stringify(canonical(b));
}

/** Estimated stored size of a row under its id. */
export function rowBytes(id: string, row: Data): number {
  return Buffer.byteLength(id) + Buffer.byteLength(JSON.stringify(canonical(row)));
}

/** When the recipe was last changed, for the cap's order; 0 when unknown. */
export function updatedAtMs(doc: DocumentData | null | undefined): number {
  if (!isData(doc)) return 0;
  const v = coreOf(doc).updatedAt;
  return v instanceof Timestamp ? v.toMillis() : 0;
}

/** The generator version a recipe's tags were computed with, or null. */
export function tagVersionOf(doc: DocumentData | null | undefined): string | null {
  if (!isData(doc)) return null;
  const tr = coreOf(doc).tagResult;
  const v = isData(tr) ? tr.generatorVersion : null;
  return typeof v === "string" && /^\d+(\.\d+)*$/.test(v) ? v : null;
}

/** Numeric compare of dotted versions ("2.4.10" > "2.4.9"). */
export function compareVersions(a: string, b: string): number {
  const pa = a.split(".").map(Number);
  const pb = b.split(".").map(Number);
  for (let i = 0; i < Math.max(pa.length, pb.length); i++) {
    const d = (pa[i] ?? 0) - (pb[i] ?? 0);
    if (d !== 0) return d < 0 ? -1 : 1;
  }
  return 0;
}

/** The newer of two versions; null counts as older than any version. */
export function newerVersion(a: string | null, b: string | null): string | null {
  if (a === null) return b;
  if (b === null) return a;
  return compareVersions(a, b) >= 0 ? a : b;
}

export interface IndexCandidate {
  id: string;
  row: Data;
  updatedAtMs: number;
  tagVersion: string | null;
}

export interface SelectedIndex {
  recipes: Record<string, Data>;
  count: number;
  truncated: boolean;
  tagVersion: string | null;
}

/**
 * The rows the index keeps: the most recently updated first, until either
 * [INDEX_RECIPE_CAP] recipes or [INDEX_BYTE_BUDGET] bytes. Ties break on id
 * so the same recipes give the same index.
 */
export function selectIndex(candidates: readonly IndexCandidate[]): SelectedIndex {
  const sorted = [...candidates].sort((a, b) =>
    b.updatedAtMs - a.updatedAtMs || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
  const recipes: Record<string, Data> = {};
  let bytes = 0;
  let count = 0;
  let truncated = false;
  let tagVersion: string | null = null;
  for (const c of sorted) {
    const size = rowBytes(c.id, c.row);
    if (count >= INDEX_RECIPE_CAP || bytes + size > INDEX_BYTE_BUDGET) {
      truncated = true;
      break;
    }
    recipes[c.id] = c.row;
    bytes += size;
    count++;
    tagVersion = newerVersion(tagVersion, c.tagVersion);
  }
  return { recipes, count, truncated, tagVersion };
}

/** Total estimated size of an index's rows. */
export function indexBytes(recipes: Record<string, Data>): number {
  return Object.entries(recipes).reduce((n, [id, row]) => n + rowBytes(id, row), 0);
}

export interface ShareReaders {
  householdIds: string[];
  /** Per household: its adult members other than the owner, sorted. */
  readers: Record<string, string[]>;
  readerIds: string[];
}

/**
 * Who reads an owner's shared collection: the adult members, other than the
 * owner, of each household the owner shares with and still belongs to.
 * [users] holds each member's `users/{uid}` document (undefined when absent),
 * so a member whose age is unknown is not a reader.
 */
export function shareReaders(
  ownerId: string,
  households: ReadonlyMap<string, DocumentData | undefined>,
  users: ReadonlyMap<string, DocumentData | undefined>,
  now: Date,
): ShareReaders {
  const householdIds: string[] = [];
  const readers: Record<string, string[]> = {};
  const all = new Set<string>();
  for (const hid of [...households.keys()].sort()) {
    const members = memberIdsOf(households.get(hid));
    if (!members.includes(ownerId)) continue;
    householdIds.push(hid);
    const adults = [...new Set(members)]
      .filter((m) => m !== ownerId && m.length > 0 && isAccountAdult(users.get(m), now))
      .sort();
    readers[hid] = adults;
    for (const a of adults) all.add(a);
  }
  return { householdIds, readers, readerIds: [...all].sort() };
}

/** Whether the stored share document already holds [next]'s readers. */
export function sameReaders(stored: DocumentData | undefined, next: ShareReaders): boolean {
  if (stored === undefined) return false;
  return JSON.stringify(canonical({
    householdIds: stored.householdIds ?? null,
    readers: stored.readers ?? null,
    readerIds: stored.readerIds ?? null,
  })) === JSON.stringify(canonical(next));
}
