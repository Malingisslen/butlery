import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/notifications/thaw_reminder_schedule.dart';
import 'package:butlery/services/notifications/thaw_rule.dart';

/// Which dinners in this week and the next need something taken out of the
/// freezer. Everything comes in as closures, so the planner reads exactly what
/// its caller lets it: the pantry once, the two weeks, and recipes only from
/// memory, so a plan costs three Firestore reads and none for recipes.
class ThawReminderPlanner {
  const ThawReminderPlanner({
    required this.freezerItems,
    required this.readWeek,
    required this.ingredientNames,
  });

  /// Names of what the pantry keeps in the freezer; null when it could not be
  /// read, which plans nothing (an unknown freezer is not an empty one).
  final Future<List<String>?> Function() freezerItems;

  final Future<WeeklyMenuPlanRead> Function(DateTime weekMonday) readWeek;

  /// The ingredient names of a dish as it is cooked, swaps made; null when its
  /// recipe is not held in memory.
  final List<String>? Function(WeeklyMenuPlanEntry entry) ingredientNames;

  /// Null when nothing could be read, so the caller keeps what it has.
  /// [ThawPlan.complete] is false when a planned dinner's recipe was not in
  /// memory yet (the app just started), so the caller asks again soon.
  Future<ThawPlan?> candidates({required DateTime now}) async {
    final freezer = await freezerItems();
    if (freezer == null) return null;
    final byKind = ThawRule.freezerByKind(freezer);

    final thisWeek = IsoWeekUtils.weekStartOf(now);
    final nextWeek = DateTime(thisWeek.year, thisWeek.month, thisWeek.day + 7);
    final today = DateTime(now.year, now.month, now.day);
    final found = <ThawCandidate>[];
    var complete = true;
    for (final monday in [thisWeek, nextWeek]) {
      final read = await readWeek(monday);
      if (read.readFailed) return null;
      complete &= _inWeek(monday, read.plan, byKind, today, found);
    }
    return ThawPlan(found, complete: complete);
  }

  /// Adds the week's candidates to [found]; false when a recipe was missing.
  bool _inWeek(
    DateTime monday,
    WeeklyMenuPlan plan,
    Map<ThawKind, String> byKind,
    DateTime today,
    List<ThawCandidate> found,
  ) {
    DateTime dateOf(DayOfWeek d) =>
        DateTime(monday.year, monday.month, monday.day + d.index);
    var complete = true;
    for (final entry in plan.entries) {
      final day = dateOf(entry.day);
      if (entry.slot != MealSlot.middag || !day.isAfter(today)) continue;
      final names = ingredientNames(entry);
      if (names == null) {
        complete = false;
        continue;
      }
      final item = ThawRule.freezerItemFor(
        ingredientNames: names,
        freezerByKind: byKind,
      );
      if (item == null) continue;
      found.add(
        ThawCandidate(
          day: day,
          dishTitle: entry.recipeTitle,
          freezerItem: item,
        ),
      );
    }
    for (final MapEntry(key: slot, value: box) in plan.lunchboxes.entries) {
      final day = dateOf(slot.day);
      if (box.mealBoxLocation != MealBoxLocation.freezer ||
          !day.isAfter(today)) {
        continue;
      }
      final title = box.recipeTitle;
      if (title == null || title.isEmpty) continue;
      found.add(ThawCandidate(day: day, dishTitle: title));
    }
    return complete;
  }
}

class ThawPlan {
  const ThawPlan(this.candidates, {required this.complete});

  final List<ThawCandidate> candidates;
  final bool complete;
}
