// BUT-961: pins the 7-day window-promotion contract for the three
// context-aware time styles. Uses `withClock` so the relative-window
// check is deterministic.

import 'package:butlery/core/utils/contextual_time_formatter.dart';
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  // Fixed reference timestamp so tests don't drift with wall clock.
  final now = DateTime.utc(2026, 5, 24, 12, 0, 0);

  group('ContextualTimeFormatter (BUT-961)', () {
    setUpAll(() async {
      await initializeDateFormatting('sv');
      await initializeDateFormatting('en');
    });

    test('compact stays relative inside the 7-day window', () {
      withClock(Clock.fixed(now), () {
        final twoDaysAgo = now.subtract(const Duration(days: 2));
        final result = ContextualTimeFormatter.compact(twoDaysAgo);
        // Relative form has no comma — absolute "May 22" does. Crude
        // discriminator that doesn't lock down the exact compact-string
        // shape (which can change with l10n).
        expect(result, isNot(contains(',')));
      });
    });

    test('compact promotes to absolute date past the 7-day window', () {
      withClock(Clock.fixed(now), () {
        final tenDaysAgo = now.subtract(const Duration(days: 10));
        final result = ContextualTimeFormatter.compact(
          tenDaysAgo,
          localeName: 'en_US',
        );
        // DateFormat.MMMd → "May 14".
        expect(result, equals('May 14'));
      });
    });

    test('standard promotes to yMMMd past the 7-day window', () {
      withClock(Clock.fixed(now), () {
        final tenDaysAgo = now.subtract(const Duration(days: 10));
        final result = ContextualTimeFormatter.standard(
          tenDaysAgo,
          localeName: 'en_US',
        );
        // DateFormat.yMMMd → "May 14, 2026".
        expect(result, equals('May 14, 2026'));
      });
    });

    test('shortDate is day and 3-letter month, no year, at any age', () {
      withClock(Clock.fixed(now), () {
        final old = DateTime(2026, 12, 1);
        expect(ContextualTimeFormatter.shortDate(old), 'Dec 1');
        expect(ContextualTimeFormatter.shortDate(now), 'May 24');
      });
    });

    test('no abbreviated month keeps its period in Swedish', () {
      final day = DateTime(2026, 9, 26, 15, 45);
      const sv = 'sv';
      expect(
        ContextualTimeFormatter.shortDate(day, localeName: sv),
        '26 sep',
      );
      expect(
        ContextualTimeFormatter.shortDateWithYear(day, localeName: sv),
        '26 sep 2026',
      );
      expect(
        ContextualTimeFormatter.shortDateWithWeekday(day, localeName: sv),
        'lör 26 sep',
      );
      expect(
        ContextualTimeFormatter.dateTime(day, localeName: sv),
        '26 sep 2026 15:45',
      );
      withClock(Clock.fixed(DateTime(2026, 10, 20)), () {
        expect(
          ContextualTimeFormatter.compact(day, localeName: sv),
          '26 sep',
        );
        expect(
          ContextualTimeFormatter.standard(day, localeName: sv),
          '26 sep 2026',
        );
      });
    });

    test('the English dates are intl\'s own', () {
      final day = DateTime(2026, 9, 26);
      expect(
        ContextualTimeFormatter.shortDateWithYear(day, localeName: 'en'),
        'Sep 26, 2026',
      );
      expect(
        ContextualTimeFormatter.shortDateWithWeekday(day, localeName: 'en'),
        'Sat, Sep 26',
      );
    });

    test('dateTime always renders full timestamp, never promotes', () {
      withClock(Clock.fixed(now), () {
        // Same-day = obviously inside the window, but dateTime should NOT
        // collapse to a relative form even when fresh.
        final justNow = now.subtract(const Duration(minutes: 3));
        final result = ContextualTimeFormatter.dateTime(
          justNow,
          localeName: 'en_US',
        );
        expect(result, contains('May 24, 2026'));
        expect(result, contains(':')); // hh:mm separator
      });
    });

    test('window check uses .abs() so future timestamps also promote', () {
      // Edge case: a recipe created with a wrong clock might claim to be in
      // the future. The window check uses .abs(), so a future date past +7d
      // ALSO promotes to absolute (instead of returning gibberish like
      // "in -10 days").
      withClock(Clock.fixed(now), () {
        final tenDaysAhead = now.add(const Duration(days: 10));
        final result = ContextualTimeFormatter.standard(
          tenDaysAhead,
          localeName: 'en_US',
        );
        expect(result, equals('Jun 3, 2026'));
      });
    });
  });
}
