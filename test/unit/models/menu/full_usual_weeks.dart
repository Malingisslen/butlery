import 'package:butlery/models/menu/usual_week_pattern.dart';
import 'package:butlery/models/menu/usual_weeks.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// As much as the usual weeks can hold at once, ids as long as the app's own.
UsualWeeks fullUsualWeeks() {
  String weekId(int i) => '${'f' * 35}$i';
  final people = {
    for (var i = 0; i < UsualWeeks.maxPeople; i++) '${'p' * 33}${100 + i}',
  };
  return UsualWeeks(
    weeks: [
      for (var i = 0; i < UsualWeeks.maxWeeks; i++)
        NamedUsualWeek(
          id: weekId(i),
          name: 'Å' * NamedUsualWeek.maxNameLength,
          dinnerDays: DayOfWeek.values.toSet(),
          lunchboxDays: DayOfWeek.values.toSet(),
          away: people,
          count: UsualWeeks.maxPeople,
        ),
    ],
    pattern: UsualWeekPattern(
      start: DateTime(2026, 9, 18),
      first: weekId(0),
      second: weekId(1),
    ),
    picks: {
      for (var i = 0; i < UsualWeeks.maxPicks; i++)
        '2026-W${30 + i}': weekId(3),
    },
    current: weekId(2),
    leftoverDinners: false,
  );
}
