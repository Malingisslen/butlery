import 'dart:math';

import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/menu/novelty_wish.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/meal_slot_mapper.dart';
import 'package:butlery/services/menu/menu_draw.dart';
import 'package:butlery/services/menu/menu_scoring.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/viewmodels/menu/menu_generator/menu_pool_models.dart';
import 'package:butlery/viewmodels/menu/menu_generator/swap_candidates.dart';

/// Swaps one dish for another of the same meal.
class RecipeSwap {
  RecipeSwap({
    required this.current,
    required this.category,
    required this.menu,
    required this.wish,
    this.scope,
  });

  final Recipe current;
  final String category;
  final Map<String, List<Recipe>> menu;

  /// A swap keeps the wish the menu was made from (BUT-2628).
  final WeekWish wish;
  final MenuWeekScope? scope;

  /// The dishes of [available] that may take [current]'s place.
  List<Recipe> eligible(List<Recipe> available) {
    final taken = <String>{
      for (final recipes in menu.values) ...recipes.map((r) => r.id),
      ...?scope?.excludeRecipeIds,
    };
    final meal = mapMealTypeToSlot(category);
    return SwapCandidates.filterEligible(available, taken, category)
        .where((r) => wish.fits(r, meal) && (scope?.admits?.call(r) ?? true))
        .toList();
  }

  /// The menu's other dishes, whose brand new ones count toward the week's.
  List<Recipe> get others => [
    for (final recipes in menu.values)
      for (final r in recipes)
        if (r.id != current.id) r,
  ];

  /// The dish that takes [current]'s place. A replacement nobody at home
  /// dislikes (BUT-1625), that was not used in the last two weeks and keeps to
  /// the week's limit on brand new dishes comes first; the rest stay as the
  /// fallback, so none of it ever exhausts the swap.
  SwapResult pick(
    List<Recipe> eligible, {
    required Set<String> recentIds,
    required MenuScoringContext context,
    required bool smart,
  }) {
    if (eligible.isEmpty) {
      AppLogger.warning(
        'No eligible recipes found for swap in category: $category',
      );
      return SwapResult(
        recipe: null,
        alternativesRemaining: 0,
        exhaustedMessage: AppLocale.current.menuSwapExhausted,
      );
    }
    final random = Random();
    final candidates = MenuDraw(
      random: random,
      recentlyUsedIds: recentIds,
      context: context,
      wish: wish.requests.firstOrNull?.novelty ?? NoveltyWish.none,
    ).firstChoices(eligible);
    return SwapResult(
      recipe: smart
          ? SwapCandidates.scoreAndPickBest(candidates, current)
          : candidates[random.nextInt(candidates.length)],
      alternativesRemaining: eligible.length - 1,
    );
  }
}
