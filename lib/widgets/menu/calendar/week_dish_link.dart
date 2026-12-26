/// The week's dish a recipe page was opened from, and whether it may still be
/// changed (BUT-2488).
library;

import 'package:clock/clock.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

/// Whether the dishes of [plan] may be changed by this person: not by a teen
/// on a household week, and nobody's once the week has passed.
bool mayChangeDishes(WeeklyMenuPlan plan, HouseholdWeekViewModel? household) {
  if (household?.isTeen ?? false) return false;
  final start = plan.weekStartDate;
  final after = DateTime(start.year, start.month, start.day + 7);
  return clock.now().isBefore(after);
}

class WeekDishLink {
  const WeekDishLink({
    required this.week,
    required this.entryId,
    this.household,
  });

  final WeeklyMenuPlanViewModel week;
  final String entryId;
  final HouseholdWeekViewModel? household;

  /// Null once the week on screen no longer holds the dish.
  WeeklyMenuPlanEntry? get entry => week.isDisposed
      ? null
      : week.plan?.entries.where((e) => e.id == entryId).firstOrNull;

  /// [entry]'s swaps for the recipe page, each on one person's portion with
  /// whose it is.
  List<EntryVariant>? variantsFor(Recipe recipe) => switch (entry) {
    final entry? => week.variantsToShow(entry, recipe: recipe),
    null => null,
  };

  bool get mayChange {
    if (entry == null) return false;
    return mayChangeDishes(week.plan!, household);
  }
}
