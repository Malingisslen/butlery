/// A shared menu laid out on the sender's week: which dish of the share sits
/// on which day and meal.
library;

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/shared_menu.dart';

class SharedWeekTable {
  const SharedWeekTable._(this._cells, this._placedIds);

  final Map<(DayOfWeek, MealSlot), List<Recipe>> _cells;
  final Set<String> _placedIds;

  List<Recipe> at(DayOfWeek day, MealSlot slot) =>
      _cells[(day, slot)] ?? const [];

  bool isPlaced(String recipeId) => _placedIds.contains(recipeId);

  /// Null when no dish of [menu] has a place, which is every share made
  /// before the days were sent: such a share is shown as a list.
  ///
  /// A place is shown only for a dish still in the share, and with the
  /// share's own dish, so a dish taken out of the share is not drawn.
  static SharedWeekTable? of(SharedMenu menu) {
    if (menu.isWeekTemplate || menu.templateEntries.isEmpty) return null;
    final dishById = <String, Recipe>{};
    for (final dishes in menu.menuSnapshot.values) {
      for (final dish in dishes) {
        dishById.putIfAbsent(dish.id, () => dish);
      }
    }
    final cells = <(DayOfWeek, MealSlot), List<Recipe>>{};
    final placed = <String>{};
    for (final entry in menu.templateEntries) {
      final dish = dishById[entry.recipeId];
      if (dish == null) continue;
      (cells[(entry.day, entry.slot)] ??= []).add(dish);
      placed.add(dish.id);
    }
    if (cells.isEmpty) return null;
    return SharedWeekTable._(cells, placed);
  }
}
