import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/menu_scoring.dart';
import 'package:butlery/services/menu_service.dart';

/// Draws one part of a menu again from [prompt]. Empty when nothing matched.
abstract final class SectionReroll {
  static Future<List<Recipe>> draw(
    MenuService menuService, {
    required String section,
    required String prompt,
    required List<Recipe> available,
    required Set<String> recentIds,
    required bool withRules,
    required Future<MenuScoringContext> Function(List<Recipe> pool) contextFor,
    MenuWeekScope? scope,
    void Function()? stopIfCancelled,
  }) async {
    // The scope keeps out dishes already in the week.
    final pool = scope?.poolOf(available) ?? available;
    // Built from scratch, against the live pantry and pooled stats (founder
    // decision 2026-07-12, reverting the BUT-1455 within-session cache): if
    // the cook marked ingredients used since generating, the re-roll shows it.
    final scoringContext = (await contextFor(pool)).within(scope);
    stopIfCancelled?.call();

    final menu = withRules
        ? await menuService.generateMenuFromPrompt(
            prompt,
            pool,
            recentlyUsedRecipeIds: recentIds,
            scoringContext: scoringContext,
            onlyMeal: section,
            // One week of a wish for two keeps its own part of the dishes.
            scope: scope?.pass == null ? null : scope,
          )
        : await menuService.generateMenuFromPromptWithoutRules(
            prompt,
            pool,
            recentlyUsedRecipeIds: recentIds,
            scoringContext: scoringContext,
            onlyMeal: section,
          );
    return [
      for (final MapEntry(:key, :value) in menu.entries)
        if (key.toLowerCase() == section.toLowerCase()) ...value,
    ];
  }
}
