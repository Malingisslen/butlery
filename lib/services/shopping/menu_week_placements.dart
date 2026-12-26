// lib/services/shopping/menu_week_placements.dart

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/services/menu/dish_portions.dart';
import 'package:butlery/services/shopping/cooked_portions.dart';
import 'package:butlery/services/shopping/lunchbox_shopping_portions.dart';
import 'package:butlery/services/shopping/menu_shopping_aggregator.dart';

/// A week's dishes and lunchboxes as the shopping list aggregates them. Pure:
/// the recipes come in already resolved.
class MenuWeekPlacements {
  const MenuWeekPlacements._({
    required this.placements,
    required this.slots,
    required this.choices,
    required this.scaledMeals,
  });

  final List<ScaledRecipe> placements;

  /// The day and meal of the placement at the same index.
  final List<ShoppingPlacementSlot> slots;

  /// BUT-2483: the dish's variants for the placement at the same index; a
  /// box cooked as its own dish has none. A swap on one person's portion
  /// (BUT-2488) carries how much of the dish it is, and is left out when
  /// nobody at the meal needs it.
  final List<List<EntryVariant>> choices;

  /// How many dishes are scaled away from their authored portions.
  final int scaledMeals;

  /// BUT-1613: each recipe resolved once, but scaled and aggregated PER
  /// PLACEMENT. The same recipe planned at two (day, slot) cells contributes
  /// its ingredients twice, each scaled to that meal's present count. A dish
  /// whose recipe is not in [recipeById] is left out. [household] says who
  /// gets a swap on their own portion.
  static MenuWeekPlacements of(
    WeeklyMenuPlan plan,
    Map<String, Recipe> recipeById,
    LunchboxShoppingPortions boxes, {
    PortionHousehold household = PortionHousehold.off,
  }) {
    var scaledMeals = 0;
    final placements = <ScaledRecipe>[];
    final slots = <ShoppingPlacementSlot>[];
    final choices = <List<EntryVariant>>[];
    for (final entry in plan.entries) {
      final recipe = recipeById[entry.recipeId];
      if (recipe == null) continue;
      if (cooksNothing(plan, entry)) {
        scaledMeals++;
        continue;
      }
      if (_presenceFactor(plan, entry, recipe) != 1.0) scaledMeals++;
      final cooked = cookedPortionsFor(plan, entry, recipe, boxes);
      placements.add((
        recipe: recipe,
        factor: cooked == null ? 1.0 : cooked / recipe.portions!,
      ));
      slots.add((day: entry.day, meal: _mealOf(entry.meal)));
      choices.add(
        household.portionsAt(plan, entry, recipe, total: cooked).shown,
      );
    }
    placements.addAll(boxes.placements);
    slots.addAll([
      for (final day in boxes.placementDays)
        (day: day, meal: ShoppingOriginMeal.lunchbox),
    ]);
    choices.addAll([for (final _ in boxes.placements) const <EntryVariant>[]]);
    return MenuWeekPlacements._(
      placements: List.unmodifiable(placements),
      slots: List.unmodifiable(slots),
      choices: List.unmodifiable(choices),
      scaledMeals: scaledMeals,
    );
  }

  /// BUT-1613: the presence-derived scale factor for one plan entry. Returns
  /// 1.0 (no scaling — buy/cook the authored amount) when:
  /// - the slot is övrigt with no "Vilka äter?" count (snacks/baking are eaten
  ///   by the whole household regardless of who's home — the BUT-1611→BUT-1625
  ///   exemption, applied to quantities here rather than candidate scoping);
  /// - the recipe has no usable authored serving count (can't form a ratio —
  ///   the same guard cooking mode uses, BUT-1322); or
  /// - presence is unset/empty, so [WeeklyMenuPlan.servingsFor] falls back to
  ///   the recipe's own portions (→ factor 1.0). A dish [cooksNothing] leaves
  ///   out never gets here.
  /// Otherwise factor = [WeeklyMenuPlan.servingsFor] / authored portions.
  /// Without the boxes, so "Mängderna följer vilka som är hemma" stays about
  /// presence.
  static double _presenceFactor(
    WeeklyMenuPlan plan,
    WeeklyMenuPlanEntry entry,
    Recipe recipe,
  ) {
    final counted = plan.eaterCountFor(entry.day, entry.meal) != null;
    if (entry.meal.isMulti && !counted) return 1.0; // övrigt
    final portions = recipe.portions;
    if (portions == null || portions <= 0) return 1.0;
    final servings = plan.servingsFor(
      entry.day,
      entry.meal,
      fallback: portions,
    );
    return servings / portions;
  }

  static ShoppingOriginMeal _mealOf(MealSlot slot) => switch (slot) {
    MealSlot.lunch => ShoppingOriginMeal.lunch,
    MealSlot.middag => ShoppingOriginMeal.middag,
    MealSlot.ovrigt => ShoppingOriginMeal.ovrigt,
  };
}
