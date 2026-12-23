import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';

/// Which recipes a suggested week may draw from when the person is invited to
/// some (BUT-2660). Those go on their own week only: nobody else in a household
/// can open them.
abstract final class OwnWeekLibrary {
  /// The library with invited recipes when [forOwnWeek] and the person plans in
  /// a week of their own; otherwise the user's own recipes. Whose week it is
  /// must be known: an answer that fails gives the own recipes.
  static Future<List<Recipe>> read(
    UnifiedRecipeService recipes, {
    required bool forOwnWeek,
  }) async {
    if (!forOwnWeek) return recipes.recipes;
    final library = recipes.libraryRecipes;
    if (library.every((r) => r.invitation == null)) return library;
    final userId = recipes.currentUserId;
    final scope = ServiceLocator.tryGet<HouseholdWeekScope>();
    if (userId == null || scope == null) return recipes.recipes;
    try {
      final householdId = await scope.householdIdFor(userId);
      return householdId == null ? library : recipes.recipes;
    } catch (e) {
      AppLogger.warning('Invited recipes left out: ${e.runtimeType}');
      return recipes.recipes;
    }
  }

  /// [menu] without the recipes the person is only invited to; [menu] itself
  /// when it holds none.
  static Map<String, List<Recipe>> withoutInvited(
    Map<String, List<Recipe>> menu,
  ) {
    bool invited(Recipe r) => r.invitation != null;
    if (!menu.values.any((dishes) => dishes.any(invited))) return menu;
    return {
      for (final e in menu.entries)
        e.key: [
          for (final r in e.value)
            if (!invited(r)) r,
        ],
    };
  }
}
