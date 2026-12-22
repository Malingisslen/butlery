import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/utils/text/ingredient_swap.dart';

/// Puts the swapped line back. False when it could not be saved, or when the
/// line has been changed again since the swap.
typedef IngredientSwapUndo = Future<bool> Function();

/// The line the user picked has moved or changed since it was shown, so
/// trying the same swap again cannot work.
class IngredientLineChanged implements Exception {}

/// Writes [swap] into line [index] of [recipe] and returns how to undo it, or
/// null when the save failed. Throws [IngredientLineChanged].
Future<IngredientSwapUndo?> applyIngredientSwap(
  UnifiedRecipeService service, {
  required Recipe recipe,
  required int index,
  required IngredientSubstitution swap,
}) async {
  if (index < 0 || index >= recipe.ingredients.length) {
    throw IngredientLineChanged();
  }
  final line = recipe.ingredients[index];
  final source = service.getRecipeById(recipe.id) ?? recipe;
  final swapped = swappedIngredientLine(line, swap);
  if (swapped == null ||
      index >= source.ingredients.length ||
      source.ingredients[index] != line) {
    throw IngredientLineChanged();
  }
  final structured = source.core.structuredIngredients;
  final entry = structured != null && index < structured.length
      ? structured[index]
      : null;
  if (!await service.updateIngredient(recipe.id, index, swapped)) return null;

  return () async {
    final current = service.getRecipeById(recipe.id);
    if (current != null &&
        (index >= current.ingredients.length ||
            current.ingredients[index] != swapped.trim())) {
      return false;
    }
    return service.restoreIngredient(recipe.id, index, line, entry);
  };
}
