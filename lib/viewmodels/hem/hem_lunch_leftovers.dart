// lib/viewmodels/hem/hem_lunch_leftovers.dart
//
// The leftover lunchboxes a moved or struck dinner no longer feeds.
library;

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// The boxes of [before] made from the dinner [entryId] on [dinnerDay] that
/// in [after] were given another middag or taken out. A box that followed
/// its dinner to the new day is not among them.
Map<BoxSlot, Lunchbox> hemLostLeftovers(
  Map<BoxSlot, Lunchbox> before,
  WeeklyMenuPlan after, {
  required String entryId,
  required DayOfWeek dinnerDay,
}) {
  bool stillFed(BoxSlot at) {
    final now = after.lunchboxes[at];
    if (now == null || !now.followsMiddag) return false;
    return after.entryAt(now.fromDay!, MealSlot.middag)?.id == entryId;
  }

  return {
    for (final MapEntry(key: at, value: box) in before.entries)
      if (box.followsMiddag && box.fromDay == dinnerDay && !stillFed(at))
        at: box,
  };
}
