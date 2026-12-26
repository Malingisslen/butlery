/// The recipe page opened from a dish on the week, which reads the recipe with
/// that dish's chosen alternatives (BUT-2483).
library;

import 'package:flutter/widgets.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/widgets/common/layout/detail_pane.dart';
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
    'weekVariants': entry?.variants ?? const <EntryVariant>[],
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

  /// [shown] with its dish's choices as [plan] holds them now. Null when they
  /// are unchanged, or when [shown] was not opened from a dish [plan] still
  /// holds. A dish that now opens another recipe leaves the shown one without
  /// choices.
  static RouteSettings? refreshed(RouteSettings? shown, WeeklyMenuPlan? plan) {
    final args = shown?.arguments;
    if (args is! Map<String, dynamic> || plan == null) return null;
    final entryId = args[_entryId];
    if (entryId == null) return null;
    final entry = plan.entries.where((e) => e.id == entryId).firstOrNull;
    if (entry == null) return null;
    final recipe = args['recipe'];
    final now = recipe is Recipe && recipe.id == entry.recipeId
        ? entry.variants
        : const <EntryVariant>[];
    final before = args['weekVariants'];
    if (before is List<EntryVariant> && _sameChoices(before, now)) return null;
    return RouteSettings(
      name: shown!.name,
      arguments: {...args, 'weekVariants': now},
    );
  }

  /// Rebuilds the page [pane] shows beside the week when its dish's choices
  /// in [plan] have changed, after this frame.
  static void refreshPane(DetailPaneController? pane, WeeklyMenuPlan? plan) {
    if (pane == null || refreshed(pane.selected, plan) == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final shown = refreshed(pane.selected, plan);
      if (shown != null) pane.replaceShown(shown);
    });
  }

  static bool _sameChoices(List<EntryVariant> a, List<EntryVariant> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].ingredientIndex != b[i].ingredientIndex ||
          a[i].lineHash != b[i].lineHash ||
          a[i].chosen != b[i].chosen ||
          a[i].kind != b[i].kind ||
          a[i].personId != b[i].personId) {
        return false;
      }
    }
    return true;
  }
}
