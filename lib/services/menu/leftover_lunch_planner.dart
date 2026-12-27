// lib/services/menu/leftover_lunch_planner.dart

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/lunchbox_follow.dart';
import 'package:butlery/services/menu/stock_lunch_planner.dart';

/// Fills the lunch days a person asked for, that the fridge and freezer did
/// not cover, with extra portions of a middag in the suggested week
/// (meny-inkop step 3c). Pure: the verdicts come from the caller.
class LeftoverLunchPlanner {
  LeftoverLunchPlanner._();

  /// One leftovers box per open day in [days], made from the middag
  /// [LunchboxFollow.sourceFor] picks. The middag must be cooked today or
  /// later, so an earlier middag is never taken, and [isSafe] must accept its
  /// dish as that day's lunch. [portionsFor] gives the number of boxes.
  static Map<DayOfWeek, Lunchbox> plan({
    required WeeklyMenuPlan week,
    required Set<DayOfWeek> days,
    required DateTime today,
    required bool Function(String recipeId) suitsLunchbox,
    required bool Function(WeeklyMenuPlanEntry middag, DayOfWeek day) isSafe,
    required int Function(DayOfWeek day) portionsFor,
    Recipe? Function(String recipeId)? recipeFor,
  }) {
    final earliest = _firstDayFrom(week, today);
    if (earliest == null) return const {};
    final placed = <DayOfWeek, Lunchbox>{};
    for (final day in StockLunchPlanner.openDays(
      week: week,
      days: days,
      today: today,
    )) {
      final from = LunchboxFollow.sourceFor(
        week,
        day,
        suitsLunchbox: suitsLunchbox,
        recipeFor: recipeFor,
        earliest: earliest,
      );
      if (from == null) continue;
      final middag = week.entryAt(from, MealSlot.middag)!;
      if (!isSafe(middag, day)) continue;
      final portions = portionsFor(day);
      placed[day] = Lunchbox(
        source: LunchboxSource.leftovers,
        fromDay: from,
        portions: portions < 1 ? 1 : portions,
      );
    }
    return placed;
  }

  /// [week] with two of its middagar swapped when that gives a lunch day in
  /// [days] a middag that suits a lunchbox within [LunchboxFollow.maxDaysBefore]
  /// days before it. Only middagar in [movableIds] move, each only where
  /// [canMoveTo] accepts it, never to or from a party, and only when more lunch days are served after
  /// the swap than before. The week itself when no swap helps.
  static WeeklyMenuPlan preferSuitableMiddags({
    required WeeklyMenuPlan week,
    required Set<DayOfWeek> days,
    required DateTime today,
    required Set<String> movableIds,
    required bool Function(String recipeId) suitsLunchbox,
    required bool Function(WeeklyMenuPlanEntry middag, DayOfWeek day) canMoveTo,
  }) {
    final earliest = _firstDayFrom(week, today);
    movableIds = {
      for (final e in week.entries)
        if (movableIds.contains(e.id) && !week.isPartyOn(e.day)) e.id,
    };
    if (earliest == null || movableIds.length < 2) return week;
    final lunchDays = StockLunchPlanner.openDays(
      week: week,
      days: days,
      today: today,
    );
    var current = week;
    for (final day in lunchDays) {
      if (_served(current, day, earliest, suitsLunchbox)) continue;
      final best = _bestSwapFor(
        current,
        day,
        earliest: earliest,
        lunchDays: lunchDays,
        movableIds: movableIds,
        suitsLunchbox: suitsLunchbox,
        canMoveTo: canMoveTo,
      );
      if (best != null) current = best;
    }
    return current;
  }

  static WeeklyMenuPlan? _bestSwapFor(
    WeeklyMenuPlan week,
    DayOfWeek day, {
    required DayOfWeek earliest,
    required List<DayOfWeek> lunchDays,
    required Set<String> movableIds,
    required bool Function(String recipeId) suitsLunchbox,
    required bool Function(WeeklyMenuPlanEntry middag, DayOfWeek day) canMoveTo,
  }) {
    final servedBefore = _servedCount(week, lunchDays, earliest, suitsLunchbox);
    final middagar = [
      for (final e in week.entries)
        if (e.slot == MealSlot.middag && movableIds.contains(e.id)) e,
    ];
    // Nearest first: the day before the lunch, then further back.
    for (
      var i = day.index - 1;
      i >= day.index - LunchboxFollow.maxDaysBefore && i >= earliest.index;
      i--
    ) {
      final target = DayOfWeek.values[i];
      final there = week.entryAt(target, MealSlot.middag);
      if (there == null || !movableIds.contains(there.id)) continue;
      for (final candidate in middagar) {
        if (candidate.id == there.id) continue;
        if (!suitsLunchbox(candidate.recipeId)) continue;
        if (!canMoveTo(candidate, target)) continue;
        if (!canMoveTo(there, candidate.day)) continue;
        final swapped = week.copyWith(
          entries: [
            for (final e in week.entries)
              if (e.id == candidate.id)
                e.copyWith(day: target)
              else if (e.id == there.id)
                e.copyWith(day: candidate.day)
              else
                e,
          ],
        );
        if (_servedCount(swapped, lunchDays, earliest, suitsLunchbox) >
            servedBefore) {
          return swapped;
        }
      }
    }
    return null;
  }

  static int _servedCount(
    WeeklyMenuPlan week,
    List<DayOfWeek> lunchDays,
    DayOfWeek earliest,
    bool Function(String recipeId) suitsLunchbox,
  ) => lunchDays.where((d) => _served(week, d, earliest, suitsLunchbox)).length;

  /// Whether a middag that suits a lunchbox is cooked within reach of [day].
  static bool _served(
    WeeklyMenuPlan week,
    DayOfWeek day,
    DayOfWeek earliest,
    bool Function(String recipeId) suitsLunchbox,
  ) {
    for (
      var i = day.index - 1;
      i >= day.index - LunchboxFollow.maxDaysBefore && i >= earliest.index;
      i--
    ) {
      final middag = week.entryAt(DayOfWeek.values[i], MealSlot.middag);
      if (middag != null && suitsLunchbox(middag.recipeId)) return true;
    }
    return false;
  }

  /// The first day of [week] that is today or later, or null for a week that
  /// is over.
  static DayOfWeek? _firstDayFrom(WeeklyMenuPlan week, DateTime today) {
    final todayDate = DateTime(today.year, today.month, today.day);
    for (final day in DayOfWeek.values) {
      final d = week.weekStartDate.add(Duration(days: day.index));
      if (!DateTime(d.year, d.month, d.day).isBefore(todayDate)) return day;
    }
    return null;
  }
}
