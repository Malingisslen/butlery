// lib/services/menu/leftover_evening_copy.dart

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/leftover_dinner_rules.dart';

/// An evening of leftovers a copied or saved week had: [day] was made from
/// the middag that is now the entry [dishId]. [asked]: a bigger batch was
/// cooked for it.
typedef WantedEvening = ({DayOfWeek day, String dishId, bool asked});

/// Puts the evenings of leftovers of another week in this one (BUT-2540).
/// Pure. An evening is judged anew for those who eat in the new week, and one
/// that does not hold stays an open evening.
class LeftoverEveningCopy {
  LeftoverEveningCopy._();

  /// The evenings of [source] whose middag was copied, [copiedAs] being the
  /// new entry's id by the day of the middag.
  static List<WantedEvening> wantedFrom(
    WeeklyMenuPlan source, {
    required Map<DayOfWeek, String> copiedAs,
  }) => [
    for (final MapEntry(key: day, value: box)
        in source.leftoverEvenings.entries)
      if (copiedAs[box.fromDay] case final dishId?)
        (
          day: day,
          dishId: dishId,
          asked: box.dinner == LeftoverDinner.asked,
        ),
  ];

  /// [week] with those of [wanted] that hold there.
  static WeeklyMenuPlan place(
    WeeklyMenuPlan week,
    List<WantedEvening> wanted, {
    required LeftoverDinnerRules rules,
  }) {
    var next = week;
    for (final evening in [
      ...wanted,
    ]..sort((a, b) => a.day.index.compareTo(b.day.index))) {
      final from = _cookedOn(next, evening.dishId);
      if (from == null || next.isOccupied(evening.day, MealSlot.middag)) {
        continue;
      }
      final evenings = next.leftoverEvenings;
      if (evenings.values.any((b) => b.fromDay == from) ||
          evenings.keys.any(
            (d) => (d.index - evening.day.index).abs() == 1,
          )) {
        continue;
      }
      final portions = rules.portionsFor(
        next,
        from: from,
        to: evening.day,
        asked: evening.asked,
      );
      if (portions == null) continue;
      next = next.withBox(
        (day: evening.day, slot: MealSlot.middag),
        Lunchbox(
          source: LunchboxSource.leftovers,
          fromDay: from,
          portions: portions,
          dinner: evening.asked
              ? LeftoverDinner.asked
              : LeftoverDinner.suggested,
        ),
      );
    }
    return next;
  }

  /// The day [dishId] is the middag of, null when it is not one.
  static DayOfWeek? _cookedOn(WeeklyMenuPlan week, String dishId) {
    for (final day in DayOfWeek.values) {
      if (week.entryAt(day, MealSlot.middag)?.id == dishId) return day;
    }
    return null;
  }
}
