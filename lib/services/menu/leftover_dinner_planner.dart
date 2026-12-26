// lib/services/menu/leftover_dinner_planner.dart

import 'dart:math';

import 'package:butlery/models/menu/leftover_wish.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/leftover_dinner_rules.dart';

/// Which evenings of a suggested week become leftovers from an earlier middag
/// of the same suggestion (BUT-2540). Pure.
class LeftoverDinnerPlanner {
  LeftoverDinnerPlanner._();

  /// The evenings, by day. [cooked] are the days whose middag may be cooked
  /// for two evenings, [open] the days that may become leftovers. Two days
  /// after the cooking goes before one, a middag gives at most one evening,
  /// and two leftover evenings never come in a row, those already in [week]
  /// counted. A [wish] that asks for evenings gets those and no others.
  static Map<DayOfWeek, Lunchbox> plan({
    required WeeklyMenuPlan week,
    required Set<DayOfWeek> cooked,
    required Set<DayOfWeek> open,
    required LeftoverDinnerRules rules,
    LeftoverWish wish = LeftoverWish.none,
  }) {
    if (wish.off) return const {};
    final placed = _Placed(week, cooked: cooked, open: open, rules: rules);
    for (final weekday in wish.days.toList()..sort()) {
      final to = DayOfWeek.values[weekday - 1];
      for (final gap in const [2, 1, 3]) {
        if (placed.tryPlace(to.index - gap, to.index, asked: true)) break;
      }
    }
    final evenings = wish.evenings(middagar: placed.middagar);
    if (evenings != null) {
      // Those the recipe is enough for first, then a bigger batch.
      placed
        ..sweep(asked: true, enoughOnly: true, limit: evenings)
        ..sweep(asked: true, limit: evenings);
    }
    if (!wish.asksForSome) placed.sweep(asked: false);
    return placed.boxes;
  }

  /// The evenings [wish] asked for that [boxes], what [plan] made of [week],
  /// did not give: the days it named, and how many it named no day for. A
  /// named day that already was leftovers is not missing.
  static ({Set<DayOfWeek> days, int count}) missing({
    required WeeklyMenuPlan week,
    required LeftoverWish wish,
    required Map<DayOfWeek, Lunchbox> boxes,
  }) {
    if (wish.off) return (days: const {}, count: 0);
    final named = {for (final d in wish.days) DayOfWeek.values[d - 1]};
    final already = named.intersection(week.leftoverEvenings.keys.toSet());
    final days = named.difference({...boxes.keys, ...already});
    final middagar = week.entries
        .where((e) => e.slot == MealSlot.middag)
        .length;
    final asked = wish.evenings(middagar: middagar) ?? 0;
    final met = boxes.length + already.length + days.length;
    return (days: days, count: max(0, asked - met));
  }
}

class _Placed {
  _Placed(
    this.week, {
    required this.cooked,
    required this.open,
    required this.rules,
  }) : _evenings = {...week.leftoverEvenings.keys};

  final WeeklyMenuPlan week;
  final Set<DayOfWeek> cooked;
  final Set<DayOfWeek> open;
  final LeftoverDinnerRules rules;

  final Map<DayOfWeek, Lunchbox> boxes = {};
  final Set<DayOfWeek> _evenings;

  int get middagar =>
      week.entries.where((e) => e.slot == MealSlot.middag).length;

  void sweep({
    required bool asked,
    bool enoughOnly = false,
    int limit = DateTime.daysPerWeek,
  }) {
    for (final from in DayOfWeek.values) {
      for (final gap in LeftoverDinnerRules.gaps) {
        if (boxes.length >= limit) return;
        if (tryPlace(
          from.index,
          from.index + gap,
          asked: asked,
          enoughOnly: enoughOnly,
        )) {
          break;
        }
      }
    }
  }

  bool tryPlace(
    int fromIndex,
    int toIndex, {
    required bool asked,
    bool enoughOnly = false,
  }) {
    if (fromIndex < 0 || toIndex >= DayOfWeek.values.length) return false;
    final from = DayOfWeek.values[fromIndex];
    final to = DayOfWeek.values[toIndex];
    if (!cooked.contains(from) || !open.contains(to)) return false;
    // A party is cooked for its guests, and is no evening of leftovers.
    if (week.isPartyOn(from) || week.isPartyOn(to)) return false;
    if (_evenings.contains(from) || _evenings.contains(to)) return false;
    if (_givesBoxes(to) || _givesEvening(from)) return false;
    if (_evenings.any((d) => (d.index - toIndex).abs() == 1)) return false;
    final portions = rules.portionsFor(
      week,
      from: from,
      to: to,
      asked: asked && !enoughOnly,
    );
    if (portions == null) return false;
    boxes[to] = Lunchbox(
      source: LunchboxSource.leftovers,
      fromDay: from,
      portions: portions,
      dinner: asked ? LeftoverDinner.asked : LeftoverDinner.suggested,
    );
    _evenings.add(to);
    return true;
  }

  /// A middag someone's box is made from has to be cooked.
  bool _givesBoxes(DayOfWeek day) =>
      _givesEvening(day) ||
      week.lunchboxes.values.any((b) => b.followsMiddag && b.fromDay == day);

  bool _givesEvening(DayOfWeek day) => [
    ...boxes.values,
    ...week.leftoverEvenings.values,
  ].any((b) => b.fromDay == day);
}
