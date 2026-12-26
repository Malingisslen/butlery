// lib/services/menu/leftover_dinner_rules.dart

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/reheat_rule.dart';

/// How many eat a middag, for leftovers (BUT-2540). Guessing low gives too
/// little food, so an answer nobody has given is null and makes no leftovers.
class LeftoverEaters {
  LeftoverEaters._();

  /// The "Vilka äter?" count, else the members ticked, else [householdSize].
  /// Null also when nobody is home.
  static int? at(
    WeeklyMenuPlan week,
    DayOfWeek day, {
    required int? householdSize,
  }) {
    final count = week.eaterCountFor(day, MealSlot.middag);
    if (count != null) return count > 0 ? count : null;
    final present = week.presentMemberIdsFor(day, MealSlot.middag);
    if (present != null) return present.isEmpty ? null : present.length;
    return householdSize == null || householdSize <= 0 ? null : householdSize;
  }
}

/// Whether the middag of one day can be eaten again as leftovers on another
/// (BUT-2540). Any doubt says no.
class LeftoverDinnerRules {
  const LeftoverDinnerRules({
    required this.recipeFor,
    required this.eatersAt,
    required this.isSafeAt,
  });

  final Recipe? Function(String recipeId) recipeFor;
  final int? Function(WeeklyMenuPlan week, DayOfWeek day) eatersAt;

  /// Whether everyone eating the middag of a day can eat the recipe.
  final bool Function(Recipe recipe, WeeklyMenuPlan week, DayOfWeek day)
  isSafeAt;

  /// How far after the cooking an evening the app places may be, best first.
  static const List<int> gaps = [2, 1];

  /// How far after the cooking an evening may be moved.
  static const int maxGap = 3;

  /// The portions the evening [to] takes from the middag of [from], or null
  /// when it cannot be leftovers from it: the dish does not reheat, is not
  /// safe for those eating then, was chosen with an alternative ingredient,
  /// or is not enough. An [asked] evening is cooked as a bigger batch, so for
  /// that one the recipe need not be enough.
  int? portionsFor(
    WeeklyMenuPlan week, {
    required DayOfWeek from,
    required DayOfWeek to,
    required bool asked,
  }) {
    final gap = to.index - from.index;
    if (gap < 1 || gap > maxGap) return null;
    final entry = week.entryAt(from, MealSlot.middag);
    // The leftovers are judged as the recipe is written, not as it is cooked
    // with the chosen margarine, so such a dish gives none.
    if (entry == null || entry.variants.isNotEmpty) return null;
    final recipe = recipeFor(entry.recipeId);
    final portions = recipe?.portions;
    if (recipe == null || portions == null || portions <= 0) return null;
    final first = eatersAt(week, from);
    final second = eatersAt(week, to);
    if (first == null || second == null) return null;
    if (!ReheatRule.suits(recipe) || !isSafeAt(recipe, week, to)) return null;
    if (asked) return second;
    final left = portions - first - otherPortionsFrom(week, from, except: to);
    return left >= second ? second : null;
  }

  /// The portions the week's other boxes take from the middag of [from].
  static int otherPortionsFrom(
    WeeklyMenuPlan week,
    DayOfWeek from, {
    required DayOfWeek except,
  }) => week.lunchboxes.entries.fold(
    0,
    (sum, e) =>
        e.value.followsMiddag &&
            e.value.fromDay == from &&
            e.key != (day: except, slot: MealSlot.middag)
        ? sum + e.value.portions
        : sum,
  );
}
