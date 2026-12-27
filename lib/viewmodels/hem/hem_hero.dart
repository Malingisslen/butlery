// lib/viewmodels/hem/hem_hero.dart
//
// What the hero card on Hem shows and how the week decides it.
library;

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/menu/leftover_evening_view.dart';
import 'package:butlery/viewmodels/menu/weekly_allergen_marks.dart';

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
    this.variants,
    this.allInPantry = false,
  }) : forTonight = false,
       leftover = null;

  /// Leftovers of an earlier middag (BUT-2540). It has no [entry], so nothing
  /// that moves, strikes or cooks a planned dish acts on the one that was
  /// cooked then.
  HemHero.leftovers(
    LeftoverEveningView this.leftover, {
    required this.isTonight,
  }) : entry = null,
       recipe = leftover.recipe,
       variants = null,
       allInPantry = false,
       forTonight = false;

  /// A row 3 suggestion out of the library; nothing is planned.
  const HemHero.suggestion({
    required Recipe this.recipe,
    this.allInPantry = false,
    this.forTonight = false,
  }) : entry = null,
       leftover = null,
       variants = null,
       isTonight = false;

  /// A suggestion standing where tonight's dinner was, after "Inte i kväll"
  /// or "Stryk".
  final bool forTonight;

  /// The planned slot. Its identity is [WeeklyMenuPlanEntry.id]. Null for a
  /// suggestion and for leftovers.
  final WeeklyMenuPlanEntry? entry;

  final LeftoverEveningView? leftover;

  /// The dish's swaps with whose portion each is on; null until the recipe is
  /// loaded.
  final List<EntryVariant>? variants;

  /// The day the leftovers were cooked; null for any other dish.
  DayOfWeek? get leftoverFrom => leftover?.fromDay;

  /// Whether those eating the leftovers can; null for any other dish.
  LunchboxVerdict? get leftoverVerdict => leftover?.verdict;

  /// Row 1: today's dinner. False for row 2, the next planned day, and for a
  /// suggestion.
  final bool isTonight;

  /// Row 3: a library recipe suggested because the week has no dinner left.
  bool get isSuggestion => entry == null && leftover == null;

  /// The recipe, when the library can answer for it. Null for a recipe that
  /// is gone or not loaded; the card then shows the planned title only.
  final Recipe? recipe;

  /// Every ingredient of the dish is in the pantry. False when that is not
  /// known: absence of data is never a claim.
  final bool allInPantry;
}

/// Whether the dish the card shows for tonight has been cooked today:
/// [recipe]'s last cook, or the household week's mark on the planned dish,
/// which another member may have set. Never for leftovers or a later day.
bool hemCookedTonight(
  HemHero? hero, {
  required WeeklyMenuPlan? plan,
  required Recipe? recipe,
  required DateTime now,
}) {
  if (hero == null || hero.leftover != null) return false;
  final entry = hero.entry;
  if (entry != null) {
    if (!hero.isTonight) return false;
    if (plan?.cooked.isCooked(entry.id) ?? false) return true;
  }
  final last = recipe?.lastCookedAt;
  return last != null &&
      last.year == now.year &&
      last.month == now.month &&
      last.day == now.day;
}

/// The day of [now] in [plan]'s week, or null when it is outside it.
DayOfWeek? hemTodayIn(WeeklyMenuPlan plan, DateTime now) {
  final weekStart = DateTime(
    plan.weekStartDate.year,
    plan.weekStartDate.month,
    plan.weekStartDate.day,
  );
  final day = DateTime(now.year, now.month, now.day);
  final offset = day.difference(weekStart).inDays;
  return offset < 0 || offset > 6 ? null : DayOfWeek.values[now.weekday - 1];
}

/// Rows 1 and 2 for [plan] on the day of [now]:
/// today's dinner, else the first dinner planned later in the week, else
/// null. Never an earlier day, and never a day outside [plan]'s week.
/// For an evening of leftovers `entry` is
/// [WeeklyMenuPlanLunchboxes.leftoverDishAt], which is not in the week.
({WeeklyMenuPlanEntry entry, bool isTonight, bool isLeftovers})? hemHeroEntry(
  WeeklyMenuPlan plan,
  DateTime now,
) {
  final today = hemTodayIn(plan, now);
  if (today == null) return null;

  for (final d in DayOfWeek.values.skip(today.index)) {
    final planned = plan.entries
        .where((e) => e.day == d && e.slot == MealSlot.middag)
        .firstOrNull;
    final dinner = planned ?? plan.leftoverDishAt(d);
    if (dinner != null) {
      return (
        entry: dinner,
        isTonight: d == today,
        isLeftovers: planned == null,
      );
    }
  }
  return null;
}
