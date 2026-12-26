// lib/services/shopping/lunchbox_shopping_portions.dart

import 'dart:math';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/shopping/menu_shopping_aggregator.dart';

/// BUT-2486: what a week's lunchboxes add to its shopping list. Pure: the
/// recipes come from [LunchboxShoppingPortions.of]'s lookup, never a read.
class LunchboxShoppingPortions {
  const LunchboxShoppingPortions._({
    required this.extraMiddagPortions,
    required this.placements,
    required this.placementDays,
    required this.portions,
  });

  static const empty = LunchboxShoppingPortions._(
    extraMiddagPortions: {},
    placements: [],
    placementDays: [],
    portions: 0,
  );

  /// Boxes of same-week leftovers, by the day whose middag is cooked bigger.
  /// Only days whose middag can be scaled (a recipe with portions) are here.
  final Map<DayOfWeek, int> extraMiddagPortions;

  /// Boxes cooked as their own dish (prep day, the app's suggestion), one
  /// placement per box.
  final List<ScaledRecipe> placements;

  /// BUT-2485: the day of the box at the same index in [placements].
  final List<DayOfWeek> placementDays;

  /// The portions this adds to the list, for "N extra portioner till lunch".
  /// A box that adds nothing is not counted, nor is a leftover evening.
  final int portions;

  bool get isEmpty => extraMiddagPortions.isEmpty && placements.isEmpty;

  /// The recipe ids [plan]'s boxes need looked up besides its entries.
  static Set<String> recipeIdsOf(WeeklyMenuPlan plan) => {
    for (final box in plan.lunchboxes.values)
      if (_buysOwnDish(box) && box.recipeIdIn(plan) != null)
        box.recipeIdIn(plan)!,
  };

  /// [householdSize] is how many eat a middag whose day says nothing about
  /// it; see [_eveningExtra].
  static LunchboxShoppingPortions of(
    WeeklyMenuPlan plan,
    Recipe? Function(String recipeId) recipeFor, {
    int? householdSize,
  }) {
    if (plan.lunchboxes.isEmpty) return empty;
    final extra = <DayOfWeek, int>{};
    final placements = <ScaledRecipe>[];
    final days = <DayOfWeek>[];
    final boughtAsWritten = <String>{};
    var portions = 0;
    // Cooked with the evening they are leftovers of, not as extra boxes.
    final evenings = {
      for (final box in plan.leftoverEvenings.values)
        if (plan.eaterCountFor(box.fromDay!, MealSlot.middag) == null &&
            (plan.presentMemberIdsFor(box.fromDay!, MealSlot.middag) ?? [])
                .isEmpty)
          box.fromDay!,
    };
    for (final day in evenings) {
      final middag = plan.entryAt(day, MealSlot.middag);
      final authored = _portionsOf(
        middag == null ? null : recipeFor(middag.recipeId),
      );
      if (authored == null) continue;
      final added = _eveningExtra(
        plan,
        day,
        authored: authored,
        householdSize: householdSize,
      );
      if (added == 0) continue;
      extra[day] = added;
      portions += min(added, _lunchPortionsFrom(plan, day));
    }
    for (final MapEntry(key: at, value: box) in plan.lunchboxes.entries) {
      if (box.followsMiddag) {
        if (evenings.contains(box.fromDay)) continue;
        final middag = plan.entryAt(box.fromDay!, MealSlot.middag);
        final recipe = middag == null ? null : recipeFor(middag.recipeId);
        if (_portionsOf(recipe) == null) continue;
        extra.update(
          box.fromDay!,
          (n) => n + box.portions,
          ifAbsent: () => box.portions,
        );
        if (box.dinner == null) portions += box.portions;
      } else if (_buysOwnDish(box)) {
        final id = box.recipeIdIn(plan);
        final recipe = id == null ? null : recipeFor(id);
        if (recipe == null) continue;
        portions += box.portions;
        final authored = _portionsOf(recipe);
        // Without a portion count the recipe is bought as written, once for
        // all its boxes: how many boxes one batch fills is not known.
        if (authored == null && !boughtAsWritten.add(recipe.id)) continue;
        placements.add((
          recipe: recipe,
          factor: authored == null ? 1.0 : box.portions / authored,
        ));
        days.add(at.day);
      }
      // Leftovers from the previous week were cooked then: nothing to buy.
    }
    return LunchboxShoppingPortions._(
      extraMiddagPortions: Map.unmodifiable(extra),
      placements: List.unmodifiable(placements),
      placementDays: List.unmodifiable(days),
      portions: portions,
    );
  }

  static int _lunchPortionsFrom(WeeklyMenuPlan plan, DayOfWeek day) =>
      plan.lunchboxes.values.fold(
        0,
        (sum, box) =>
            box.dinner == null && box.followsMiddag && box.fromDay == day
            ? sum + box.portions
            : sum,
      );

  /// BUT-2540: what [day]'s middag needs beyond the recipe when an evening of
  /// leftovers comes from it and nobody has said how many eat. Such a middag
  /// is bought as the recipe is written, so the leftovers and boxes in it are
  /// bought only as far as they do not fit: none for a recipe that is enough
  /// for both evenings, the missing portions for a bigger batch.
  static int _eveningExtra(
    WeeklyMenuPlan plan,
    DayOfWeek day, {
    required int authored,
    required int? householdSize,
  }) {
    var taken = 0;
    var eaters = householdSize ?? 0;
    for (final MapEntry(key: at, value: box) in plan.lunchboxes.entries) {
      if (!box.followsMiddag || box.fromDay != day) continue;
      taken += box.portions;
      // Without a household size the leftover evening is the best measure of
      // how many eat the first one.
      if (at.slot == MealSlot.middag && box.dinner != null) {
        eaters = max(eaters, box.portions);
      }
    }
    return max(0, eaters + taken - authored);
  }

  /// Boxes whose dish is cooked for the box alone.
  static bool _buysOwnDish(Lunchbox box) => switch (box.source) {
    LunchboxSource.prepDay || LunchboxSource.suggestion => true,
    LunchboxSource.leftovers => false,
  };

  static int? _portionsOf(Recipe? recipe) {
    final portions = recipe?.portions;
    return portions == null || portions <= 0 ? null : portions;
  }
}
