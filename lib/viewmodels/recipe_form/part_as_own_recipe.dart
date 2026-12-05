import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/recipe_form/missing_part_resolution.dart';

/// "Spara X som eget recept?" (BUT-2518/2519 del 5c): a part the user typed
/// in becomes a recipe of its own through the ordinary create path. The dish
/// keeps its own copy of the rows; the type Grundrecept follows with del 7,
/// until then the part takes the dish's meal type.
class PartAsOwnRecipe {
  const PartAsOwnRecipe._();

  static Future<bool> save(
    UnifiedRecipeService service,
    TypedPartDraft draft, {
    required Recipe dish,
  }) async {
    final now = DateTime.now();
    final recipe = Recipe(
      core: RecipeCore(
        title: draft.heading,
        description: '',
        ingredients: draft.ingredientLines,
        instructions: draft.stepLines,
        mealType: dish.core.mealType,
        createdBy: service.currentUserId,
        createdAt: now,
        updatedAt: now,
      ),
      type: RecipeType.personal,
    );
    try {
      final result = await service.personal.addUnifiedRecipe(recipe);
      return result.isSuccess;
    } catch (e) {
      AppLogger.warning('Saving a typed-in part as its own recipe failed: $e');
      return false;
    }
  }
}
