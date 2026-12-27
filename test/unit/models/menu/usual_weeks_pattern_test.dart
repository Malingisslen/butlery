import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/usual_week_pattern.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// The answer worked out another way: walk the calendar a day at a time from
/// the start and change week every time the change day comes round. Nothing is
/// divided or subtracted, so it cannot share a counting error with the code.
Map<String, ({String lunch, String middag})> _walked({
  required int year,
  required int month,
  required int day,
  required int days,
}) {
  final changeDay = DateTime(year, month, day).weekday;
  final out = <String, ({String lunch, String middag})>{};
  var now = 'A';
  var before = 'B';
  for (var i = 0; i < days; i++) {
    final date = DateTime(year, month, day + i);
    if (i > 0 && date.weekday == changeDay) {
      (now, before) = (before, now);
    }
    out['${date.year}-${date.month}-${date.day}'] = (
      lunch: date.weekday == changeDay ? before : now,
      middag: now,
    );
  }
  return out;
}

void main() {
  test('the two weeks take turns every day for two years, whatever the day '
      'they change on', () {
    // From autumn 2026, so that the walk passes week 53, new years, a leap
    // day (2028) and clock changes.
    for (var offset = 0; offset < 7; offset++) {
      final start = DateTime(2026, 9, 14 + offset);
      final pattern = UsualWeekPattern(start: start, first: 'A', second: 'B');
      final walked = _walked(year: 2026, month: 9, day: 14 + offset, days: 731);
      expect(walked, hasLength(731));
      for (var i = 0; i < 731; i++) {
        final date = DateTime(2026, 9, 14 + offset + i);
        final right = walked['${date.year}-${date.month}-${date.day}']!;
        for (final hour in [0, 2, 23]) {
          final at = DateTime(date.year, date.month, date.day, hour);
          expect(
            pattern.weekIdAt(at, MealSlot.lunch),
            right.lunch,
            reason: '$at',
          );
          expect(
            pattern.weekIdAt(at, MealSlot.middag),
            right.middag,
            reason: '$at',
          );
        }
      }
    }
  });

  test('week 53 does not give the same week twice in a row', () {
    // 2026 has 53 ISO weeks, so both week 53 and week 1 are odd.
    final pattern = UsualWeekPattern(
      start: DateTime(2026, 12, 21),
      first: 'A',
      second: 'B',
    );
    final week53 = DateTime(2026, 12, 28);
    final week1 = DateTime(2027, 1, 4);
    expect(IsoWeekUtils.weekKeyOf(week53), '2026-W53');
    expect(IsoWeekUtils.weekKeyOf(week1), '2027-W01');
    expect(pattern.weekIdAt(week53, MealSlot.middag), 'B');
    expect(pattern.weekIdAt(week1, MealSlot.middag), 'A');
  });

  test('the turns also go backwards from the start', () {
    final pattern = UsualWeekPattern(
      start: DateTime(2026, 9, 18),
      first: 'A',
      second: 'B',
    );
    String at(int day) =>
        pattern.weekIdAt(DateTime(2026, 9, day), MealSlot.middag);
    expect([at(4), at(10), at(11), at(17), at(18)], ['A', 'A', 'B', 'B', 'A']);
  });

  test(
    'a flipped week turns every day around, on both sides of the change',
    () {
      final pattern = UsualWeekPattern(
        start: DateTime(2026, 9, 18),
        first: 'A',
        second: 'B',
      );
      for (var day = 14; day <= 20; day++) {
        for (final slot in [MealSlot.lunch, MealSlot.middag]) {
          final date = DateTime(2026, 9, day);
          expect(
            {
              pattern.weekIdAt(date, slot),
              pattern.weekIdAt(date, slot, flipped: true),
            },
            {'A', 'B'},
          );
        }
      }
    },
  );

  test('the change day is the weekday of the start', () {
    final pattern = UsualWeekPattern(
      start: DateTime(2026, 9, 18, 21, 30),
      first: 'A',
      second: 'B',
    );
    expect(pattern.changeDay, DayOfWeek.fri);
    expect(pattern.start, DateTime.utc(2026, 9, 18));
  });
}
