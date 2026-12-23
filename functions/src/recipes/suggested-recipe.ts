/**
 * The recipe a `recipe_suggestions` row proposes. The app stores it as
 * `RealtimeRecipe.toFirestore()`, with the recipe under `recipe`, and reads a
 * map without that key as the recipe itself. The rules bound `suggestion` to
 * any map, so nothing inside it can be trusted.
 */

import { Data, isData } from "./invited-recipe-copy";

export function suggestedRecipe(row: Data): Data | null {
  const { suggestion } = row;
  if (!isData(suggestion)) return null;
  return isData(suggestion.recipe) ? suggestion.recipe : suggestion;
}
