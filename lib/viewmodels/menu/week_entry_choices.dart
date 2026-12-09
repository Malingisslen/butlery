// lib/viewmodels/menu/week_entry_choices.dart

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/entry_choice_writer.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';

/// BUT-2483: the week view-model's hand on [EntryChoiceWriter]. What each
/// meal avoids comes from the allergen scope already in memory, so a week
/// shown before any scope has been read gets no choices and its dishes read
/// as the recipe is written.
class WeekEntryChoices {
  const WeekEntryChoices({
    required Recipe? Function(String recipeId) recipeFor,
    required MealAllergenScope? Function(WeeklyMenuPlan plan) scopeFor,
  }) : _recipeFor = recipeFor,
       _scopeFor = scopeFor;

  final Recipe? Function(String recipeId) _recipeFor;
  final MealAllergenScope? Function(WeeklyMenuPlan plan) _scopeFor;

  /// [next] as it is to be shown and saved, with choices on the dishes that
  /// are new since [previous] or have another recipe there.
  WeeklyMenuPlan apply(WeeklyMenuPlan next, WeeklyMenuPlan? previous) {
    final scope = _scopeFor(next);
    if (scope == null) return next;
    return EntryChoiceWriter.apply(
      next,
      previous: previous,
      recipeFor: _recipeFor,
      avoidedAt: scope.prefsAt,
    );
  }

  /// See [EntryChoiceWriter.withoutChoice].
  WeeklyMenuPlan withoutChoice(
    WeeklyMenuPlan plan,
    String entryId,
    int ingredientIndex,
  ) => EntryChoiceWriter.withoutChoice(plan, entryId, ingredientIndex);
}
