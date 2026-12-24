/** What the saved copy of a reported recipe suggestion holds (BUT-2660). */

import { recipePhotoPath } from "../cleanup/storage-path-guard";
import { suggestedRecipe } from "../recipes/suggested-recipe";

type Data = Record<string, unknown>;

/** Older recipes are stored flat, without `core`; the app reads both. */
export function recipeCore(recipe: Data): Data {
  return typeof recipe.core === "object" && recipe.core !== null ? recipe.core as Data : recipe;
}

/** The name of the app's file for a suggested photo, as in `cleanup/suggestion-photos.ts`. */
const SUGGESTED_PHOTO = /\/suggestion_[^/]*$/;

function strings(value: unknown): string[] {
  return Array.isArray(value) ? value.filter((v): v is string => typeof v === "string") : [];
}

/** What a suggestion says it changes, as the app reads it (`changedFields` beside the recipe). */
function suggestionLists(row: Data, field: string): boolean {
  return strings((row.suggestion as Data | undefined)?.changedFields).includes(field);
}

/** The names of a recipe's parts, over its steps and its ingredient rows. */
function headings(core: Data): string[] {
  const rows: unknown[] = Array.isArray(core.structuredIngredients) ? core.structuredIngredients : [];
  const sections = rows.map((row) =>
    typeof row === "object" && row !== null ? (row as Data).section : null);
  return [...new Set([...strings(sections), ...strings(core.instructionSections)])]
    .filter((heading) => heading !== "");
}

/**
 * The suggested text, headings, tags and source. The tags are copied as they were
 * written, also those the app would not have shown. A source the suggestion
 * does not change is the recipe owner's, so it is left out.
 */
export function suggestionText(row: Data): Data | undefined {
  const recipe = suggestedRecipe(row);
  if (!recipe) return undefined;
  const { tagChanges } = row.suggestion as Data;
  const tags = typeof tagChanges === "object" && tagChanges !== null ? tagChanges as Data : {};
  const core = recipeCore(recipe);
  const orNone = (rows: string[]) => rows.length > 0 ? rows : undefined;
  return {
    ...core,
    headings: orNone(headings(core)),
    sourceUrl: suggestionLists(row, "sourceUrl") && core.sourceUrl ? core.sourceUrl : undefined,
    tagsAdded: orNone(strings(tags.added)),
    tagsRemoved: orNone(strings(tags.removed)),
  };
}

/** Whether [row] suggests a photo. Pictures are never copied, so the moderator is told there was one. */
export function suggestsPhoto(row: Data, suggesterId: string): boolean {
  const recipe = suggestedRecipe(row);
  if (!recipe || !suggestionLists(row, "imageUrls")) return false;
  return strings(recipeCore(recipe).imageUrls)
    .some((url) => SUGGESTED_PHOTO.test(recipePhotoPath(url, suggesterId) ?? ""));
}
