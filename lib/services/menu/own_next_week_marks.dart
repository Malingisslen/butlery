import 'package:butlery/models/recipe/recipe_ownership.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/next_week_takes.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';

/// [NextWeekMarks] over the recipes the app holds in memory (BUT-2541).
class OwnNextWeekMarks implements NextWeekMarks {
  const OwnNextWeekMarks(this._recipes);

  final UnifiedRecipeService Function() _recipes;

  /// Whether [recipe] is [userId]'s own to mark: not one they are invited to
  /// or read as a member of.
  static bool isOwn(Recipe recipe, String? userId) {
    if (recipe.invitation != null || recipe.isReadOnlyCopy) return false;
    final owner = recipe.ownerUid;
    return owner == null || owner == userId;
  }

  @override
  DateTime? markedAt(String recipeId) =>
      _recipes().getRecipeById(recipeId)?.nextWeekAt;

  @override
  void show(String recipeId, DateTime? at) {
    final recipe = _recipes().getRecipeById(recipeId);
    if (recipe == null || recipe.nextWeekAt == at) return;
    _recipes().optimisticUpdate(
      recipe.copyWith(nextWeekAt: at, updatedAt: recipe.updatedAt),
    );
  }
}
