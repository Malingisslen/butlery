import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/day_suggestion_picker.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/services/menu/week_wishes.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/menu/menu_generator/menu_scoring_reads.dart';

/// What [plan]'s week was asked to be. A week with no dishes left follows no
/// wish: it was emptied by hand, and nothing on screen would explain why some
/// recipes are missing.
Future<WeekWish> weekWishOf(WeeklyMenuPlan? plan) async {
  if (plan == null || plan.isEmpty) return WeekWish.none;
  final wishes = ServiceLocator.tryGet<WeekWishes>();
  return await wishes?.of(plan.weekStartDate) ?? WeekWish.none;
}

/// The dishes of [plan] whose recipes are in memory, without the entry
/// [replacing].
List<Recipe> weekDishesOf(
  WeeklyMenuPlan? plan, {
  Iterable<Recipe> pool = const [],
  String? replacing,
}) {
  final ids = {
    for (final e in plan?.entries ?? const <WeeklyMenuPlanEntry>[])
      if (e.id != replacing) e.recipeId,
  };
  if (ids.isEmpty) return const [];
  final library =
      ServiceLocator.tryGet<UnifiedRecipeService>()?.libraryRecipes ??
      const <Recipe>[];
  return {
    for (final r in [...library, ...pool])
      if (ids.contains(r.id)) r.id: r,
  }.values.toList();
}

/// What a suggestion for a place in [plan] would rather be, from the week's
/// [wish] and its other dishes.
Future<DayPreference> dayPreferenceOf(
  WeeklyMenuPlan? plan,
  WeekWish wish, {
  required List<Recipe> pool,
  String? replacing,
}) async {
  final others = weekDishesOf(plan, pool: pool, replacing: replacing);
  return DayPreference.beside(
    others,
    thrift: wish.thrift,
    freshFoodsById: others.isEmpty
        ? const {}
        : await MenuScoringReads.freshFoods([...pool, ...others]),
  );
}
