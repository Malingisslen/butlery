/// What an edit of the week puts before guests with needs (BUT-2546), for the
/// question that comes before it.
library;

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/menu/manual_add_check.dart';

/// A dish on its way to a day with guests, and what the food there must be.
typedef GuestDish = ({PlacedDish dish, Set<String> needs});

/// The dishes and boxes that [after] gives the guests and [before] did not.
/// [also] are entry ids asked about whatever they were in [before].
List<GuestDish> newGuestDishes({
  required WeeklyMenuPlan before,
  required WeeklyMenuPlan after,
  required Recipe? Function(String recipeId) recipeFor,
  Set<String> also = const {},
}) {
  final asked = {
    for (final e in after.newGuestDishesSince(before)) e.id,
    ...also,
  };
  return [
    for (final e in after.entries)
      if (asked.contains(e.id) && after.needsOn(e.day).isNotEmpty)
        (
          dish: PlacedDish.ofEntry(e, recipeFor),
          needs: after.needsOn(e.day),
        ),
    for (final at in after.newGuestBoxesSince(before))
      (
        dish: PlacedDish.ofBox(after.lunchboxes[at]!, after, recipeFor),
        needs: after.needsOn(at.day),
      ),
  ];
}
