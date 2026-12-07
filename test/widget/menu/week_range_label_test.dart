/// The date range under a week's number: "13 apr–19 apr".
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/widgets/menu/calendar/week_range_label.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

void main() {
  Future<String> rangeFor(
    WidgetTester tester,
    DateTime weekStart, {
    bool compact = false,
  }) async {
    late String label;
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) {
            label = compact
                ? formatWeekRangeCompact(context, weekStart)
                : formatWeekRange(context, weekStart);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    return label;
  }

  testWidgets('writes the Monday and the Sunday with Swedish months', (
    tester,
  ) async {
    expect(await rangeFor(tester, DateTime(2026, 4, 13)), '13 apr–19 apr');
  });

  testWidgets('a week that crosses the new year names both months', (
    tester,
  ) async {
    expect(await rangeFor(tester, DateTime(2026, 12, 28)), '28 dec–3 jan');
  });

  testWidgets('the compact range names the month once inside a month', (
    tester,
  ) async {
    expect(
      await rangeFor(tester, DateTime(2026, 12, 7), compact: true),
      '7–13 dec',
    );
  });

  testWidgets('the compact range names both months across two', (
    tester,
  ) async {
    expect(
      await rangeFor(tester, DateTime(2026, 11, 30), compact: true),
      '30 nov–6 dec',
    );
    expect(
      await rangeFor(tester, DateTime(2026, 12, 28), compact: true),
      '28 dec–3 jan',
    );
  });
}
