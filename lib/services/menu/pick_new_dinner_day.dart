// lib/services/menu/pick_new_dinner_day.dart
//
// "Inte i kväll": which day tonight's dinner moves to. Pure, so the choice is
// the same on every phone and costs no read.
library;

import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// Where tonight's dinner goes: [day], trading places with the dish of
/// [swapWithEntryId] when that day already has a dinner.
class NewDinnerDay {
  const NewDinnerDay({required this.day, this.swapWithEntryId});

  final DayOfWeek day;
  final String? swapWithEntryId;
}

/// The first free dinner later in the week; with none, the first later day
/// whose dish is not fixed. Null when the week has no such day (a Sunday, or
/// every later day fixed), so the caller says so rather than guessing.
///
/// A fixed day is never taken over, empty or not: its rule decides what is
/// cooked there.
NewDinnerDay? pickNewDinnerDay({
  required WeeklyMenuPlan plan,
  required DayOfWeek today,
  required Set<DayOfWeek> fixedDays,
}) {
  final later = [
    for (final d in DayOfWeek.values)
      if (d.index > today.index && !fixedDays.contains(d)) d,
  ];
  WeeklyMenuPlanEntry? dinnerOn(DayOfWeek d) {
    for (final e in plan.entries) {
      if (e.day == d && e.slot == MealSlot.middag) return e;
    }
    return null;
  }

  for (final d in later) {
    if (dinnerOn(d) == null && !plan.hasBoxAt(d, MealSlot.middag)) {
      return NewDinnerDay(day: d);
    }
  }
  for (final d in later) {
    final occupant = dinnerOn(d);
    if (occupant != null) {
      return NewDinnerDay(day: d, swapWithEntryId: occupant.id);
    }
  }
  return null;
}
