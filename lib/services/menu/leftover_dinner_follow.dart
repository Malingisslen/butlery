// lib/services/menu/leftover_dinner_follow.dart

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/leftover_dinner_rules.dart';

/// Keeps the app's leftover evenings true after an edit of the week
/// (BUT-2540). Runs after [LunchboxFollow], which moves a box along with its
/// middag. Pure.
class LeftoverDinnerFollow {
  LeftoverDinnerFollow._();

  /// [after] with each evening the edit of [before] touched judged again:
  /// its portions follow who eats, and one that no longer holds is taken out
  /// and listed in [opened] with the box it had. An untouched evening is left
  /// as it is, so an edit elsewhere never costs one, and so is one on a day
  /// that [hasPassed].
  static ({WeeklyMenuPlan plan, Map<DayOfWeek, Lunchbox> opened}) apply({
    required WeeklyMenuPlan before,
    required WeeklyMenuPlan after,
    required LeftoverDinnerRules rules,
    required bool Function(DayOfWeek day) hasPassed,
  }) {
    final boxes = {...after.lunchboxes};
    final opened = <DayOfWeek, Lunchbox>{};
    var changed = false;
    for (final MapEntry(key: day, value: box)
        in after.leftoverEvenings.entries) {
      if (hasPassed(day) || !_touched(before, after, day, box, rules)) {
        continue;
      }
      final at = (day: day, slot: MealSlot.middag);
      final portions = rules.portionsFor(
        after,
        from: box.fromDay!,
        to: day,
        asked: box.dinner == LeftoverDinner.asked,
      );
      if (portions == box.portions) continue;
      changed = true;
      if (portions == null) {
        boxes.remove(at);
        opened[day] = before.leftoverEvenings[day] ?? box;
      } else {
        boxes[at] = box.withLeftovers(portions: portions);
      }
    }
    return (
      plan: changed ? after.copyWith(lunchboxes: boxes) : after,
      opened: opened,
    );
  }

  /// [merged] without the evenings that stand otherwise than either member
  /// saved them: another dish on the middag they come from, or other people
  /// eating. A merge has nobody to judge them for.
  static WeeklyMenuPlan afterMerge(
    WeeklyMenuPlan merged, {
    required WeeklyMenuPlan mine,
    required WeeklyMenuPlan theirs,
  }) {
    final gone = {
      for (final MapEntry(key: day, value: box)
          in merged.leftoverEvenings.entries)
        if (![mine, theirs].any((week) => _sameEvening(week, merged, day, box)))
          (day: day, slot: MealSlot.middag),
    };
    if (gone.isEmpty) return merged;
    return merged.copyWith(
      lunchboxes: {...merged.lunchboxes}
        ..removeWhere((at, _) => gone.contains(at)),
    );
  }

  /// [after] without the evenings an edit of [before] changed, for a writer
  /// that has no [LeftoverDinnerRules] to judge them by.
  static WeeklyMenuPlan withoutChanged(
    WeeklyMenuPlan after, {
    required WeeklyMenuPlan before,
  }) => afterMerge(after, mine: before, theirs: before);

  static bool _sameEvening(
    WeeklyMenuPlan week,
    WeeklyMenuPlan merged,
    DayOfWeek day,
    Lunchbox box,
  ) {
    final was = week.leftoverEvenings[day];
    final from = box.fromDay!;
    final dish = merged.entryAt(from, MealSlot.middag);
    final dishWas = week.entryAt(from, MealSlot.middag);
    return was != null &&
        was.fromDay == from &&
        was.portions == box.portions &&
        dish != null &&
        dish.recipeId == dishWas?.recipeId &&
        dish.variants.isEmpty &&
        _boxes(week, from, day) == _boxes(merged, from, day) &&
        [from, day].every(
          (d) =>
              week.eaterCountFor(d, MealSlot.middag) ==
                  merged.eaterCountFor(d, MealSlot.middag) &&
              _whoEats(week, d) == _whoEats(merged, d),
        );
  }

  static bool _touched(
    WeeklyMenuPlan before,
    WeeklyMenuPlan after,
    DayOfWeek day,
    Lunchbox box,
    LeftoverDinnerRules rules,
  ) {
    final was = before.leftoverEvenings[day];
    if (was == null || was.fromDay != box.fromDay) return true;
    final from = box.fromDay!;
    final dishWas = before.entryAt(from, MealSlot.middag);
    final dish = after.entryAt(from, MealSlot.middag);
    if (dish?.recipeId != dishWas?.recipeId) return true;
    if ((dish?.variants.isNotEmpty ?? false) !=
        (dishWas?.variants.isNotEmpty ?? false)) {
      return true;
    }
    if (_boxes(before, from, day) != _boxes(after, from, day)) return true;
    return [from, day].any((d) {
      return rules.eatersAt(before, d) != rules.eatersAt(after, d) ||
          _whoEats(before, d) != _whoEats(after, d);
    });
  }

  static int _boxes(WeeklyMenuPlan week, DayOfWeek from, DayOfWeek evening) =>
      LeftoverDinnerRules.otherPortionsFrom(week, from, except: evening);

  /// Who is home and away, since another person may avoid another food.
  static String _whoEats(WeeklyMenuPlan week, DayOfWeek day) {
    final home = week.presentMemberIdsFor(day, MealSlot.middag);
    final away = week.allergenAwayIdsFor(day, MealSlot.middag).toList()..sort();
    return '${home == null ? null : ([...home]..sort())}|$away';
  }
}
