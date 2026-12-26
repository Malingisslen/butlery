/**
 * What the people a recipe is shared with read of it (BUT-2651).
 *
 * The owner's document at `users/{uid}/recipes/{id}` holds the owner's rating,
 * tags, note, source and cook history, and rules cannot hide one field. The
 * members read `users/{uid}/member_recipes/{id}` instead, in the same nested
 * shape as the recipe so the app reads both with one parser. Everything here
 * is pure.
 */

import { Collections } from "../shared/collections";
import { coreOf, embeddedPartList } from "./public-recipe-copy";

type Data = Record<string, unknown>;

export const MEMBER_RECIPES = Collections.memberRecipes;

/**
 * `core` keys a member reads, copied as stored but for what
 * [withoutHousehold] takes off `tagResult`. `tagResult` and the
 * corrections are among them, so the copy never looks safer than the recipe.
 * A new key in `RecipeCore.toFirestore` goes here or in [OWNER_ONLY_CORE_KEYS];
 * a test fails until it does.
 */
export const MEMBER_CORE_KEYS = [
  "id",
  "title",
  "titleLower",
  "description",
  "portions",
  "yieldText",
  "timeMinutes",
  "prepTimeMinutes",
  "cookTimeMinutes",
  "ingredients",
  "structuredIngredients",
  "ingredientsNormalized",
  "instructions",
  "instructionSections",
  "mealType",
  "cuisine",
  "difficulty",
  "sourceUrl",
  "sourceAuthor",
  "imageUrls",
  "thumbnailUrl",
  "isOwnerCopy",
  "isPublic",
  "ratingPoolKey",
  "ratingCount",
  "averageRating",
  "ratingDistribution",
  "lastRatedAt",
  "dataChecksum",
  "tagResult",
  "nutritionInfo",
  "schemaVersion",
  "createdAt",
  "updatedAt",
] as const;

/** `core` keys the copy rebuilds rather than copies. */
export const REBUILT_CORE_KEYS = ["createdBy", "embeddedParts", "tagOverrides"] as const;

/** `core` keys no member reads. */
export const OWNER_ONLY_CORE_KEYS = [
  "rating",
  "familyAverage",
  "familyRatingCount",
  "familyLowest",
  "ownLatestStars",
  "personalTags",
  "personalTagIds",
  "personalTagVersion",
  "relatedRecipeIds",
  "heirloom",
  "sourceArtefact",
  "sourceText",
  "showOnProfile",
  "showOnProfileChangedAt",
  "isFavorite",
  "cookCount",
  "lastCookedAt",
  "undoneCookEventId",
  "nextWeekAt",
] as const;

/** `socialData` keys a member reads. `grants` says how each got in: the owner's. */
export const MEMBER_SOCIAL_KEYS = [
  "ownerDisplayName",
  "memberPermissions",
  "allowGuestViewing",
  "allowMemberInvites",
  "categoryIds",
  "descriptionCollaborative",
] as const;

function isData(value: unknown): value is Data {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function pick(from: Data, keys: readonly string[]): Data {
  const out: Data = {};
  for (const key of keys) {
    if (from[key] !== undefined) out[key] = from[key];
  }
  return out;
}

/**
 * The corrections as members read them, `TagOverrides.splitForSharing` in the
 * app: every allergen correction, and a diet correction only where it says
 * CONTAINS. The owner's other diet judgements and tag edits stay the owner's.
 */
export function memberTagOverrides(value: unknown): Data | null {
  if (!isData(value)) return null;
  const diets = isData(value.dietaryOverrides) ? value.dietaryOverrides : {};
  const contains: Data = {};
  for (const [diet, state] of Object.entries(diets)) {
    if (state === "contains") contains[diet] = state;
  }
  const allergens = isData(value.allergenOverrides) ? value.allergenOverrides : {};
  if (Object.keys(contains).length === 0 && Object.keys(allergens).length === 0) return null;
  return {
    allergenOverrides: allergens,
    dietaryOverrides: contains,
    addedTags: [],
    removedTags: [],
    ...pick(value, ["allergenEditedAt", "lastEditedAt", "lastEditedBy"]),
  };
}

/**
 * [tagResult] without the reading made with the household's own answers about
 * unknown ingredients (BUT-2483), as `TagResult.withoutHousehold` in the app.
 * Those answers are the household's: nobody outside it is shown a "free from"
 * that rests on them, or what they were.
 */
export function withoutHousehold(tagResult: unknown): unknown {
  if (!isData(tagResult) || !("household" in tagResult)) return tagResult;
  const rest = { ...tagResult };
  delete rest.household;
  return rest;
}

/** The `core` another person may read of [ownerId]'s recipe [doc]. */
export function buildMemberCore(ownerId: string, doc: Data): Data {
  const core = coreOf(doc) ?? {};
  const copy: Data = {
    ...pick(core, MEMBER_CORE_KEYS),
    // Whose collection it lies in decides whose recipe it is (BUT-2607).
    createdBy: ownerId,
    tagOverrides: memberTagOverrides(core.tagOverrides),
  };
  if ("tagResult" in copy) copy.tagResult = withoutHousehold(copy.tagResult);
  const parts = embeddedPartList(core.embeddedParts);
  if (parts !== null) copy.embeddedParts = parts;
  return copy;
}

/** The people besides [ownerId] the recipe is shared with. */
export function otherMembers(ownerId: string, doc: Data | null | undefined): string[] {
  const social = doc?.socialData;
  const members = isData(social) ? social.memberPermissions : null;
  return isData(members) ? Object.keys(members).filter((m) => m !== ownerId) : [];
}

/** The members' copy of [doc], or null when it is shared with nobody. */
export function buildMemberCopy(
  ownerId: string,
  doc: Data | null | undefined,
): Data | null {
  if (!doc || otherMembers(ownerId, doc).length === 0) return null;
  return {
    core: buildMemberCore(ownerId, doc),
    type: doc.type ?? null,
    socialData: { ...pick(doc.socialData as Data, MEMBER_SOCIAL_KEYS), ownerId },
  };
}

/** Sorted keys, so two reads of one map compare equal. */
function canonical(value: unknown): unknown {
  if (Array.isArray(value)) return value.map(canonical);
  if (isData(value) && Object.getPrototypeOf(value) === Object.prototype) {
    return Object.fromEntries(
      Object.keys(value)
        .sort()
        .map((k) => [k, canonical(value[k])]),
    );
  }
  return value;
}

/**
 * Whether a write changes what members read. `updatedAt` alone does not count:
 * a cook mark or the owner's star moves it, and members see neither.
 */
export function memberCopyChanged(
  ownerId: string,
  before: Data | null,
  after: Data | null,
): boolean {
  return !sameMemberCopy(buildMemberCopy(ownerId, before), buildMemberCopy(ownerId, after));
}

/** Whether two copies show members the same, their save times aside. */
export function sameMemberCopy(a: Data | null, b: Data | null): boolean {
  const shape = (copy: Data | null): string => {
    if (!copy) return "none";
    const { core, type, socialData } = copy;
    return JSON.stringify(
      canonical({ core: { ...(core as Data), updatedAt: null }, type, socialData }),
    );
  };
  return shape(a) === shape(b);
}
