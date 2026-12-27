// lib/viewmodels/menu/leftover_evening_view.dart

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/weekly_allergen_marks.dart';

/// One evening of leftovers (BUT-2540) as a screen shows it, the same in the
/// calendar and on Hem.
class LeftoverEveningView {
  const LeftoverEveningView({
    required this.day,
    required this.fromDay,
    required this.portions,
    required this.reason,
    required this.verdict,
    this.dish,
    this.recipe,
  });

  final DayOfWeek day;

  /// The day the food was cooked.
  final DayOfWeek fromDay;

  final int portions;

  /// Whether the wish asked for the evening or the app suggested it.
  final LeftoverDinner reason;

  /// Whether those eating this evening can eat the dish. A screen says so for
  /// [LunchboxVerdict.unsafe] and for [LunchboxVerdict.unjudged] alike.
  final LunchboxVerdict verdict;

  /// [WeeklyMenuPlanLunchboxes.leftoverDishAt]: never saved.
  final WeeklyMenuPlanEntry? dish;

  /// Null while the library cannot answer for the dish.
  final Recipe? recipe;

  String? get title => dish?.titleFor(recipe);

  /// [day]'s evening of leftovers in [plan], or null when it has none. An
  /// evening whose middag or recipe is missing, or that [verdictAt] has no
  /// answer for, is unjudged.
  static LeftoverEveningView? of(
    WeeklyMenuPlan? plan,
    DayOfWeek day, {
    required Recipe? Function(String recipeId) recipeFor,
    required LunchboxVerdict? Function(BoxSlot at) verdictAt,
  }) {
    final box = plan?.leftoverEvenings[day];
    if (plan == null || box == null) return null;
    final dish = plan.leftoverDishAt(day);
    final recipe = dish == null ? null : recipeFor(dish.recipeId);
    return LeftoverEveningView(
      day: day,
      fromDay: box.fromDay!,
      portions: box.portions,
      reason: box.dinner!,
      verdict: recipe == null
          ? LunchboxVerdict.unjudged
          : verdictAt((day: day, slot: MealSlot.middag)) ??
                LunchboxVerdict.unjudged,
      dish: dish,
      recipe: recipe,
    );
  }

  /// [of], judged by [scope]; null is a scope that could not be read.
  static LeftoverEveningView? judgedBy(
    MealAllergenScope? scope,
    WeeklyMenuPlan? plan,
    DayOfWeek day, {
    required Recipe? Function(String recipeId) recipeFor,
  }) => of(
    plan,
    day,
    recipeFor: recipeFor,
    verdictAt: (at) {
      if (scope == null || plan == null) return null;
      final verdicts = scope.lunchboxVerdicts(plan, recipeFor);
      if (verdicts.unsafe.contains(at)) return LunchboxVerdict.unsafe;
      if (verdicts.unjudged.contains(at)) return LunchboxVerdict.unjudged;
      return LunchboxVerdict.safe;
    },
  );
}
