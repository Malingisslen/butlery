/// The part of the week on screen a suggestion may fill (BUT-2530): which
/// days get a middag, which day the week is counted from, and which dishes
/// the week already holds.
library;

import 'package:butlery/models/recipe_unified.dart';

class MenuWeekScope {
  const MenuWeekScope({
    required this.dinnerDays,
    required this.fromWeekday,
    this.excludeRecipeIds = const {},
  });

  /// ISO weekdays that get a middag. Empty means none, not every day: a week
  /// whose only open meals are lunchboxes gets no middag.
  final Set<int> dinnerDays;

  /// ISO weekday the week is counted from: today in this week, Monday in a
  /// later one, so a later week is not cut to the days left of this one.
  final int fromWeekday;

  /// Dishes already in the week. They leave the pool rather than the result,
  /// so the generator picks another dish instead of losing a place.
  final Set<String> excludeRecipeIds;

  List<Recipe> poolOf(List<Recipe> recipes) => excludeRecipeIds.isEmpty
      ? recipes
      : [
          for (final r in recipes)
            if (!excludeRecipeIds.contains(r.id)) r,
        ];
}
