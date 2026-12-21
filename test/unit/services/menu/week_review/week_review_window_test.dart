/// Hushållet del 8: which week "Hur gick veckan" settles, and whether it asks
/// or settles silently. `now` is local wall-clock time; the DST cases below
/// assert calendar behaviour on the two transition weekends and do not
/// depend on the host's zone being Europe/Stockholm.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/menu/week_review/week_review_window.dart';

void main() {
  // 2026-12-14 is a Monday.
  final mondayDec14 = DateTime(2026, 12, 14);
  final mondayDec7 = DateTime(2026, 12, 7);

  WeekReviewWindow at(DateTime now, {bool sundayCooked = false}) =>
      weekReviewWindow(now, sundayDinnerCooked: sundayCooked);

  group('Sunday', () {
    test('20:59 without the dinner cooked settles LAST week silently', () {
      final w = at(DateTime(2026, 12, 20, 20, 59));
      expect(w.mode, WeekReviewMode.auto);
      expect(w.weekStart, mondayDec7);
    });

    test('21:00 asks about THIS week (the one ending today)', () {
      final w = at(DateTime(2026, 12, 20, 21));
      expect(w.mode, WeekReviewMode.card);
      expect(w.weekStart, mondayDec14);
    });

    test('Sunday dinner marked cooked before 21:00 opens the card early', () {
      final w = at(DateTime(2026, 12, 20, 19, 30), sundayCooked: true);
      expect(w.mode, WeekReviewMode.card);
      expect(w.weekStart, mondayDec14);
    });

    test('the cooked flag is what decides before 21:00, not the clock', () {
      expect(at(DateTime(2026, 12, 20, 8)).mode, WeekReviewMode.auto);
      expect(
        at(DateTime(2026, 12, 20, 8), sundayCooked: true).mode,
        WeekReviewMode.card,
      );
    });
  });

  group('Monday to Wednesday ask about the week that ended', () {
    test('Monday 00:00', () {
      final w = at(DateTime(2026, 12, 21));
      expect(w.mode, WeekReviewMode.card);
      expect(w.weekStart, mondayDec14);
    });

    test('Wednesday 23:59 is the last minute of the card', () {
      final w = at(DateTime(2026, 12, 23, 23, 59));
      expect(w.mode, WeekReviewMode.card);
      expect(w.weekStart, mondayDec14);
    });

    test('the sunday flag changes nothing on a weekday', () {
      final w = at(DateTime(2026, 12, 22, 12), sundayCooked: true);
      expect(w.mode, WeekReviewMode.card);
      expect(w.weekStart, mondayDec14);
    });
  });

  group('Thursday to Saturday settle last week silently', () {
    test('Thursday 00:00 is the first minute of the silent path', () {
      final w = at(DateTime(2026, 12, 24));
      expect(w.mode, WeekReviewMode.auto);
      expect(w.weekStart, mondayDec14);
    });

    test('Saturday 23:59 still names the same week', () {
      final w = at(DateTime(2026, 12, 26, 23, 59));
      expect(w.mode, WeekReviewMode.auto);
      expect(w.weekStart, mondayDec14);
    });
  });

  test('Sunday 21:00 flips from "last week auto" to "this week card": the '
      'week the window names advances by exactly seven days', () {
    final before = at(DateTime(2026, 12, 20, 20, 59));
    final after = at(DateTime(2026, 12, 20, 21));
    expect(after.weekStart.difference(before.weekStart).inDays, 7);
  });

  group('across a DST change the window still names whole calendar weeks', () {
    void expectMondayMidnight(DateTime d) {
      expect(d.weekday, DateTime.monday);
      expect(d.hour, 0);
      expect(d.minute, 0);
    }

    test('spring forward: Sunday 2026-03-29 20:59 settles week of 03-16, '
        '21:00 asks about the week of 03-23', () {
      final auto = at(DateTime(2026, 3, 29, 20, 59));
      expect(auto.mode, WeekReviewMode.auto);
      expect(auto.weekStart, DateTime(2026, 3, 16));
      final card = at(DateTime(2026, 3, 29, 21));
      expect(card.mode, WeekReviewMode.card);
      expect(card.weekStart, DateTime(2026, 3, 23));
    });

    test('spring forward: Monday 2026-03-30 asks about the week of 03-23, '
        'the week the clock changed in', () {
      final w = at(DateTime(2026, 3, 30));
      expect(w.mode, WeekReviewMode.card);
      expect(w.weekStart, DateTime(2026, 3, 23));
      expectMondayMidnight(w.weekStart);
    });

    test(
      'spring forward: Thursday 2026-04-02 is silent for the week of 03-23',
      () {
        final w = at(DateTime(2026, 4, 2));
        expect(w.mode, WeekReviewMode.auto);
        expect(w.weekStart, DateTime(2026, 3, 23));
      },
    );

    test('fall back: Sunday 2026-10-25 21:00 asks about the week of 10-19', () {
      final w = at(DateTime(2026, 10, 25, 21));
      expect(w.mode, WeekReviewMode.card);
      expect(w.weekStart, DateTime(2026, 10, 19));
      expectMondayMidnight(w.weekStart);
    });

    test('fall back: Monday 2026-10-26 and Thursday 10-29 name the week of '
        '10-19, card then silent', () {
      final mon = at(DateTime(2026, 10, 26));
      final thu = at(DateTime(2026, 10, 29));
      expect(mon.mode, WeekReviewMode.card);
      expect(thu.mode, WeekReviewMode.auto);
      expect(mon.weekStart, DateTime(2026, 10, 19));
      expect(thu.weekStart, DateTime(2026, 10, 19));
      expectMondayMidnight(mon.weekStart);
    });
  });
}
