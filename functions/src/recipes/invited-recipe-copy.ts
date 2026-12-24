/**
 * The copy an invited person reads, `users/{me}/invited_recipes/{owner}_{recipe}`,
 * and the private recipe it becomes when the invitation ends. Everything here
 * is pure.
 *
 * The copy is what `buildMemberCore` gives the people a recipe is shared with,
 * with three differences: no ratings (with one rater the average IS the
 * owner's rating), no photos from a scan, and the recipe's own tag edits,
 * because an invited person suggests tag changes against them.
 */

import { coreOf, isPhotoScan } from "./public-recipe-copy";
import { buildMemberCore } from "./member-recipe-copy";

export type Data = Record<string, unknown>;

/** `buildMemberCore` keys an invited person does not get. */
export const NOT_INVITED_CORE_KEYS = [
  "ratingPoolKey",
  "ratingCount",
  "averageRating",
  "ratingDistribution",
  "lastRatedAt",
] as const;

/**
 * Tag names that state an allergen or a diet. The owner's judgement on those
 * travels only as a correction, where the app decides what it may count for,
 * so a tag must not say it a second way.
 */
const ALLERGEN_AND_DIET_WORDS = new Set([
  "alkohol", "blötdjur", "fisk", "fläsk", "gluten", "jordnötter", "kräftdjur",
  "kött", "laktos", "lupin", "mjölk", "nötkött", "nötter", "selleri", "senap",
  "sesam", "skaldjur", "soja", "sulfiter", "trädnötter", "ägg",
  "aip-vänlig", "barnvänlig", "graviditetssäker", "halalanpassad",
  "kosheranpassad", "nötkötsfri", "pescetarian", "vegansk", "vegetarisk",
]);

const STATES_FREEDOM =
  /(fri|fria|fritt)$|^(utan|innehåller|ej|inte)\s|^(vegan|vegetar|vego|pesc|halal|kosher|aip)|\bfree\b/;

export function isAllergenOrDietTag(tag: string): boolean {
  const name = tag.trim().toLowerCase();
  return ALLERGEN_AND_DIET_WORDS.has(name) || STATES_FREEDOM.test(name);
}

export function isData(value: unknown): value is Data {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function plainTags(value: unknown): string[] {
  if (!Array.isArray(value)) return [];
  return value.filter((t): t is string => typeof t === "string" && !isAllergenOrDietTag(t));
}

/** The `core` an invited person may read of [ownerId]'s recipe [doc]. */
export function buildInvitedCore(ownerId: string, doc: Data): Data {
  const core = buildMemberCore(ownerId, doc);
  for (const key of NOT_INVITED_CORE_KEYS) delete core[key];
  const stored = coreOf(doc)?.tagOverrides;
  const addedTags = plainTags(isData(stored) ? stored.addedTags : null);
  const removedTags = plainTags(isData(stored) ? stored.removedTags : null);
  if (isData(core.tagOverrides)) {
    core.tagOverrides = { ...core.tagOverrides, addedTags, removedTags };
  } else if (addedTags.length > 0 || removedTags.length > 0) {
    core.tagOverrides = { allergenOverrides: {}, dietaryOverrides: {}, addedTags, removedTags };
  }
  if (isPhotoScan(doc)) {
    core.imageUrls = [];
    core.thumbnailUrl = null;
  }
  return core;
}

/** Sorted keys, so two reads of one map compare equal. */
function canonical(value: unknown): unknown {
  if (Array.isArray(value)) return value.map(canonical);
  if (isData(value) && Object.getPrototypeOf(value) === Object.prototype) {
    return Object.fromEntries(Object.keys(value).sort().map((k) => [k, canonical(value[k])]));
  }
  return value;
}

/** Equal for two readings of the same content, whenever it was saved. */
export function contentKey(core: Data): string {
  return JSON.stringify(canonical({ ...core, updatedAt: null }));
}

/**
 * Whether a write changes what an invited person reads. `updatedAt` alone does
 * not count: a cook mark or a rating moves it.
 */
export function invitedContentChanged(
  ownerId: string,
  before: Data | null,
  after: Data | null,
): boolean {
  // A new recipe has nobody invited yet, except one restored from the trash,
  // whose copies are marked `trashed`; that is one read to find out.
  if (!before || !after) return true;
  return contentKey(buildInvitedCore(ownerId, before)) !== contentKey(buildInvitedCore(ownerId, after));
}

/** What an invited person keeps for themselves on the copy. */
export interface InvitedMine {
  isFavorite: boolean;
  personalTagIds: string[];
  personalTags: Data[];
  cookCount: number;
  lastCookedAt: unknown;
}

export function emptyMine(): InvitedMine {
  return { isFavorite: false, personalTagIds: [], personalTags: [], cookCount: 0, lastCookedAt: null };
}

/** [value] as the rules let it be written, anything else read as empty. */
export function readMine(value: unknown): InvitedMine {
  if (!isData(value)) return emptyMine();
  const count = value.cookCount;
  return {
    isFavorite: value.isFavorite === true,
    personalTagIds: Array.isArray(value.personalTagIds)
      ? value.personalTagIds.filter((t): t is string => typeof t === "string")
      : [],
    personalTags: Array.isArray(value.personalTags) ? value.personalTags.filter(isData) : [],
    cookCount: typeof count === "number" && Number.isInteger(count) && count > 0 ? count : 0,
    lastCookedAt: value.lastCookedAt ?? null,
  };
}

/** Everything the finished recipe needs besides the content it is made from. */
export interface ConversionInput {
  newRecipeId: string;
  userId: string;
  ownerId: string;
  /** From `buildInvitedCore`, on the newest version that could be read. */
  core: Data;
  mine: InvitedMine;
  /** Photo links by the owner's link; a missing or null one is dropped. */
  photos: ReadonlyMap<string, string | null>;
  sourceRecipeId: string;
  now: unknown;
}

/**
 * The ordinary private recipe the invited person keeps. The owner's "free
 * from" stays visible but undated, so it counts for nothing until the new
 * owner confirms it (BUT-2607); "contains" counts for everyone.
 */
export function buildConvertedRecipe(input: ConversionInput): Data {
  const { core, mine, photos } = input;
  const kept: Data = { ...core };
  delete kept.isOwnerCopy;
  if (isData(kept.tagOverrides)) {
    const overrides: Data = { ...kept.tagOverrides };
    delete overrides.allergenEditedAt;
    delete overrides.lastEditedBy;
    kept.tagOverrides = overrides;
  }
  const link = (url: unknown): string | null =>
    typeof url === "string" ? photos.get(url) ?? null : null;
  return {
    core: {
      ...kept,
      id: input.newRecipeId,
      createdBy: input.userId,
      createdAt: input.now,
      updatedAt: input.now,
      isPublic: false,
      showOnProfile: false,
      imageUrls: (Array.isArray(core.imageUrls) ? core.imageUrls : [])
        .map(link)
        .filter((u): u is string => u !== null),
      thumbnailUrl: link(core.thumbnailUrl),
      isFavorite: mine.isFavorite,
      personalTagIds: mine.personalTagIds,
      personalTags: mine.personalTags,
      ...(mine.cookCount > 0 ? { cookCount: mine.cookCount } : {}),
      lastCookedAt: mine.lastCookedAt,
    },
    type: 0,
    socialData: null,
    realtimeData: null,
    rev: 0,
    // How the person's own weeks and cook history find the recipe again.
    invitedFromId: input.sourceRecipeId,
    // Whose name the app shows after "Från". The uid and never the name:
    // `eraseCopiedFrom` finds it by its value when the owner is erased. Beside
    // `core`, so no copy made for someone else carries it.
    copiedFromUserId: input.ownerId,
  };
}

/** Every photo link [core] shows, once each. */
export function photoLinks(core: Data): string[] {
  const links = Array.isArray(core.imageUrls) ? [...core.imageUrls] : [];
  links.push(core.thumbnailUrl);
  return [...new Set(links.filter((u): u is string => typeof u === "string" && u.length > 0))];
}
