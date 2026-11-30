// lib/viewmodels/menu/leftover_lunch_fill.dart

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/leftover_lunch_planner.dart';
import 'package:butlery/services/menu/meal_dislikes.dart';
import 'package:butlery/viewmodels/menu/stock_lunch_fill.dart';

/// What a suggested week placed as leftover lunches: the week, and the days
/// that got a box.
typedef LeftoverLunches = ({WeeklyMenuPlan plan, Set<DayOfWeek> days});

/// Step 3c: the chosen lunch days the fridge and freezer left open get extra
/// portions of a middag of the suggested week. Makes no reads: the household
/// is the one [StockLunchFill] read for the stock boxes.
class LeftoverLunchFill {
  LeftoverLunchFill._();

  /// [week] with leftovers on the open days of [lunchboxDays], each judged as
  /// strictly as a stock box ([StockLunchFill.isRecipeSafe]); none when the
  /// household was not read ([StockLunches.prefs] null). First two new
  /// middagar ([newIds]) may swap so one that suits a lunchbox lands before a
  /// lunch day, never on a day a wish or saved rule pinned ([dayPins]), nor
  /// where [allowedAt] or a dislike would not have put it.
  static LeftoverLunches place(
    WeeklyMenuPlan week, {
    required Set<DayOfWeek> lunchboxDays,
    required Set<String> newIds,
    required StockLunches stock,
    required List<DayPin> dayPins,
    required bool Function(Recipe, DayOfWeek, MealSlot)? allowedAt,
    required MealDislikes? Function(WeeklyMenuPlan plan) dislikesFor,
    required Recipe? Function(String recipeId) recipeFor,
    required bool Function(String recipeId) suitsLunchbox,
    required DateTime now,
  }) {
    final prefs = stock.prefs;
    if (lunchboxDays.isEmpty || prefs == null) {
      return (plan: week, days: const {});
    }
    final pinnedDays = {for (final pin in dayPins) pin.weekdayIndex - 1};
    final placedDislikes = dislikesFor(week);
    final swapped = LeftoverLunchPlanner.preferSuitableMiddags(
      week: week,
      days: lunchboxDays,
      today: now,
      movableIds: {
        for (final e in week.entries)
          if (newIds.contains(e.id) && !pinnedDays.contains(e.day.index)) e.id,
      },
      suitsLunchbox: suitsLunchbox,
      canMoveTo: (recipeId, day) {
        final recipe = recipeFor(recipeId);
        if (recipe == null) return false;
        if (!(allowedAt?.call(recipe, day, MealSlot.middag) ?? true)) {
          return false;
        }
        return !(placedDislikes?.avoids(recipe, day, MealSlot.middag) ?? false);
      },
    );
    final dislikes =
        dislikesFor(swapped) ??
        MealDislikes(dislikesByMember: const {}, plan: null);
    final boxes = LeftoverLunchPlanner.plan(
      week: swapped,
      days: lunchboxDays,
      today: now,
      suitsLunchbox: suitsLunchbox,
      isSafe: (recipeId, day) => StockLunchFill.isRecipeSafe(
        recipeFor(recipeId),
        day,
        prefs: prefs,
        dislikes: dislikes,
      ),
      portionsFor: (day) => swapped.eaterCountFor(day, MealSlot.lunch) ?? 1,
    );
    if (boxes.isEmpty) return (plan: swapped, days: const {});
    return (
      plan: swapped.copyWith(
        lunchboxes: {
          ...swapped.lunchboxes,
          for (final e in boxes.entries) BoxSlots.lunch(e.key): e.value,
        },
      ),
      days: Set.unmodifiable(boxes.keys),
    );
  }
}
