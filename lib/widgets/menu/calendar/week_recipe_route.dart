/// The recipe page opened from a dish on the week, which reads the recipe with
/// that dish's chosen alternatives (BUT-2483).
library;

import 'package:flutter/widgets.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/widgets/menu/calendar/week_dish_link.dart';

abstract final class WeekRecipeRoute {
  static const _entryId = 'weekEntryId';

  /// `Routes.recipeDetail` arguments for [recipe] opened from the dish
  /// [entry].
  static Map<String, Object> args(
    Recipe recipe, {
    WeeklyMenuPlanEntry? entry,
    int? presentServings,
    WeekDishLink? week,
    int? cookedPortions,
  }) => {
    'recipe': recipe,
    'presentServings': ?presentServings,
    'cookedPortions': ?cookedPortions,
    'weekVariants': entry == null
        ? const <EntryVariant>[]
        : week?.week.variantsToShow(entry, recipe: recipe) ?? entry.variants,
    _entryId: ?entry?.id,
    'weekDish': ?week,
  };

  /// The recipe page for [recipe] opened from the dish [entry].
  static RouteSettings settings(
    Recipe recipe, {
    WeeklyMenuPlanEntry? entry,
    WeekDishLink? week,
    int? cookedPortions,
  }) => RouteSettings(
    name: Routes.recipeDetail,
    arguments: args(
      recipe,
      entry: entry,
      week: week,
      cookedPortions: cookedPortions,
    ),
  );
}
