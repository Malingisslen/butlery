/// A weekday stays one line at 200 % text (BUT-2855), in the week grid and in
/// the overview of who is home. Real fonts: the test font's letters are wider.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/menu/calendar/calendar_week_grid.dart';
import 'package:butlery/widgets/menu/calendar/presence_overview.dart';

Future<void> _loadButlerySans() async {
  final loader = FontLoader('ButlerySans');
  for (final face in ['Regular', 'Semibold', 'Bold']) {
    final bytes = File(
      'assets/fonts/ButlerySans-0.626-$face.ttf',
    ).readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Locale locale = const Locale('sv'),
}) async {
  tester.view
    ..physicalSize = const Size(360, 1600)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: AppTheme.lightTheme,
      home: MediaQuery.withClampedTextScaling(
        minScaleFactor: 2,
        maxScaleFactor: 2,
        child: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: child,
          ),
        ),
      ),
    ),
  );
}

int _lines(WidgetTester tester, String text) {
  final paragraph = tester.renderObject<RenderParagraph>(find.text(text));
  expect(paragraph.textScaler.scale(10), 20, reason: 'premise: 200 %');
  return {
    for (final box in paragraph.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: text.length),
    ))
      box.top,
  }.length;
}

void main() {
  setUpAll(_loadButlerySans);

  testWidgets('who is home: every weekday is one line inside its column', (
    tester,
  ) async {
    await _pump(
      tester,
      PresenceOverview(
        roster: [
          HouseholdRosterMember.fromUser(userId: 'u1', displayName: 'Malin'),
        ],
        plan: WeeklyMenuPlan(
          id: 'u1_2026-W16',
          userId: 'u1',
          weekStartDate: DateTime.utc(2026, 4, 13),
          entries: const [],
          createdAt: DateTime.utc(2026, 4, 13),
          updatedAt: DateTime.utc(2026, 4, 13),
        ),
        expanded: true,
        onToggleExpanded: () {},
      ),
    );

    var end = 0.0;
    for (final day in DayOfWeek.values) {
      expect(_lines(tester, day.displayLabel), 1, reason: day.displayLabel);
      final drawn = tester.getRect(find.text(day.displayLabel));
      expect(drawn.left, greaterThan(end), reason: day.displayLabel);
      end = drawn.right;
    }
    expect(end, lessThanOrEqualTo(344));
  });

  for (final (locale, today) in [
    (const Locale('sv'), 'I DAG'),
    (const Locale('en'), 'TODAY'),
  ]) {
    testWidgets('the week grid: weekday, date and today\'s mark are one line '
        'each inside the day column ($locale)', (tester) async {
      await _pump(
        tester,
        CalendarWeekGrid(
          weekStart: DateTime.utc(2026, 4, 13),
          todayIndex: 0,
          markedDays: const {DayOfWeek.mon},
          cellBuilder: (_, _, _) => const SizedBox(height: 60),
        ),
        locale: locale,
      );

      // The day column is 48 wide and follows the text scale up to 1.6.
      const columnEnd = 16 + 48 * 1.6;
      for (final text in [
        for (final day in DayOfWeek.values) day.displayLabel.toUpperCase(),
        for (var date = 13; date < 20; date++) '$date',
        today,
      ]) {
        expect(_lines(tester, text), 1, reason: text);
        expect(
          tester.getRect(find.text(text)).right,
          lessThanOrEqualTo(columnEnd + 0.01),
          reason: text,
        );
      }
      expect(tester.takeException(), isNull);
    });
  }
}
