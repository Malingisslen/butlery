// lib/viewmodels/menu/leftover_judge.dart

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/leftover_dinner_rules.dart';
import 'package:butlery/services/menu/meal_dislikes.dart';
import 'package:butlery/viewmodels/menu/stock_lunch_fill.dart';

/// Whether a dish suits those who eat a middag, for every path that puts an
/// evening of leftovers in a week (BUT-2540): the suggestion, a copied week,
/// a saved week and the edits that touch one.
class LeftoverJudge {
  const LeftoverJudge({
    required this.recipeFor,
    required this.prefsAt,
    required this.householdSize,
    this.dislikesFor,
    this.overlaid = asIs,
  });

  final Recipe? Function(String recipeId) recipeFor;

  /// What the middag of a day has to avoid; null when that is not known, and
  /// then nothing is safe.
  final UserAllergenPreferences? Function(WeeklyMenuPlan week, DayOfWeek day)
  prefsAt;

  final int? Function(WeeklyMenuPlan week) householdSize;
  final MealDislikes? Function(WeeklyMenuPlan week)? dislikesFor;

  /// The week with the household's trips laid over it.
  final WeeklyMenuPlan Function(WeeklyMenuPlan week) overlaid;

  /// This judge answering for another week, whose people [prefsAt] knows.
  LeftoverJudge withPrefs(
    UserAllergenPreferences? Function(WeeklyMenuPlan week, DayOfWeek day)
    prefsAt,
  ) => LeftoverJudge(
    recipeFor: recipeFor,
    prefsAt: prefsAt,
    householdSize: householdSize,
    dislikesFor: dislikesFor,
    overlaid: overlaid,
  );

  static WeeklyMenuPlan asIs(WeeklyMenuPlan week) => week;

  /// [dislikes] stands in for [dislikesFor]; [allowedAt] is asked besides.
  LeftoverDinnerRules rules({
    MealDislikes? Function(WeeklyMenuPlan week)? dislikes,
    bool Function(Recipe, DayOfWeek, MealSlot)? allowedAt,
  }) => LeftoverDinnerRules(
    recipeFor: recipeFor,
    eatersAt: (week, day) => LeftoverEaters.at(
      overlaid(week),
      day,
      householdSize: householdSize(week),
    ),
    isSafeAt: (recipe, week, day) =>
        (allowedAt?.call(recipe, day, MealSlot.middag) ?? true) &&
        isSafe(recipe, week, day, dislikes: dislikes),
  );

  bool isSafe(
    Recipe recipe,
    WeeklyMenuPlan week,
    DayOfWeek day, {
    MealDislikes? Function(WeeklyMenuPlan week)? dislikes,
  }) {
    final prefs = prefsAt(week, day);
    return prefs != null &&
        StockLunchFill.isRecipeSafe(
          recipe,
          day,
          prefs: prefs,
          dislikes: (dislikes ?? dislikesFor)?.call(week) ?? MealDislikes.none,
          slot: MealSlot.middag,
        );
  }
}
