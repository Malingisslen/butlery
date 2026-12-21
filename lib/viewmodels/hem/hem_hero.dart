// lib/viewmodels/hem/hem_hero.dart
//
// What the hero card on Hem shows and how the week decides it.
library;

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';

/// Where the week's plan is.
enum HemPlanStatus {
  /// The first read has not answered yet.
  loading,

  /// The plan was read (or is empty).
  ready,

  /// The read did not answer (#hemfel). The library stays.
  failed,
}

/// The dish the hero card shows (rows 1 to 3).
class HemHero {
  const HemHero({
    required this.entry,
    required this.isTonight,
    this.recipe,
    this.allInPantry = false,
  }) : forTonight = false;

  /// A row 3 suggestion out of the library; nothing is planned.
  const HemHero.suggestion({
    required Recipe this.recipe,
    this.allInPantry = false,
    this.forTonight = false,
  }) : entry = null,
       isTonight = false;

  /// A suggestion standing where tonight's dinner was, after "Inte i kväll"
  /// or "Stryk".
  final bool forTonight;

  /// The planned slot. Its identity is [WeeklyMenuPlanEntry.id]. Null for a
  /// suggestion.
  final WeeklyMenuPlanEntry? entry;

  /// Row 1: today's dinner. False for row 2, the next planned day, and for a
  /// suggestion.
  final bool isTonight;

  /// Row 3: a library recipe suggested because the week has no dinner left.
  bool get isSuggestion => entry == null;

  /// The recipe, when the library can answer for it. Null for a recipe that
  /// is gone or not loaded; the card then shows the planned title only.
  final Recipe? recipe;

  /// Every ingredient of the dish is in the pantry. False when that is not
  /// known: absence of data is never a claim.
  final bool allInPantry;
}

/// Rows 1 and 2 for [plan] on the day of [now]:
/// today's dinner, else the first dinner planned later in the week, else
/// null. Never an earlier day, and never a day outside [plan]'s week.
({WeeklyMenuPlanEntry entry, bool isTonight})? hemHeroEntry(
  WeeklyMenuPlan plan,
  DateTime now,
) {
  final today = DayOfWeek.values[now.weekday - 1];
  final weekStart = DateTime(
    plan.weekStartDate.year,
    plan.weekStartDate.month,
    plan.weekStartDate.day,
  );
  final day = DateTime(now.year, now.month, now.day);
  final offset = day.difference(weekStart).inDays;
  if (offset < 0 || offset > 6) return null;

  WeeklyMenuPlanEntry? dinnerOn(DayOfWeek d) {
    for (final e in plan.entries) {
      if (e.day == d && e.slot == MealSlot.middag) return e;
    }
    return null;
  }

  final tonight = dinnerOn(today);
  if (tonight != null) return (entry: tonight, isTonight: true);
  for (var i = today.index + 1; i < DayOfWeek.values.length; i++) {
    final later = dinnerOn(DayOfWeek.values[i]);
    if (later != null) return (entry: later, isTonight: false);
  }
  return null;
}
