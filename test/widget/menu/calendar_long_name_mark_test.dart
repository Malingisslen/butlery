/// A name of one long word never runs under the marks in the corner of its
/// cell, such as the order number of a suggested week.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/menu/calendar/calendar_markers.dart';
import 'package:butlery/widgets/menu/calendar/calendar_slot_cells.dart';
import 'package:butlery/widgets/menu/calendar/calendar_week_grid.dart';

const _title = 'Kycklingspenatlasagne';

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
  CalendarCellMarks marks, {
  required double width,
  required double textScale,
  String title = _title,
  bool selectionMode = false,
}) => tester.pumpWidget(
  MaterialApp(
    locale: const Locale('sv'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    theme: AppTheme.lightTheme,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: Center(
      child: SizedBox(
        width: width,
        child: CalendarCellWidth(
          width: width,
          child: CalendarDishCell(
            title: title,
            marks: marks,
            semanticsLabel: 'Visa',
            onTap: () {},
            selectionMode: selectionMode,
          ),
        ),
      ),
    ),
  ),
);

void main() {
  setUpAll(_loadButlerySans);

  testWidgets('a short word keeps the number beside it, a long one under it', (
    tester,
  ) async {
    const marks = CalendarCellMarks(placementOrder: 7, isNew: true);
    final number = find.byKey(const ValueKey('placement-order-7'));

    await _pump(tester, marks, width: 88, textScale: 1, title: 'Soppa');
    expect(
      tester.getTopLeft(find.text('Soppa')).dy,
      lessThan(tester.getBottomLeft(number).dy),
    );

    await _pump(tester, marks, width: 88, textScale: 1);
    expect(
      tester.getTopLeft(find.text(_title)).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(number).dy),
    );
  });

  testWidgets('while dishes are being chosen the name takes the whole cell', (
    tester,
  ) async {
    Future<double> nameWidth(CalendarCellMarks marks) async {
      await _pump(tester, marks, width: 88, textScale: 1, selectionMode: true);
      return tester.getSize(find.text(_title)).width;
    }

    final bare = await nameWidth(const CalendarCellMarks());
    expect(
      await nameWidth(const CalendarCellMarks(placementOrder: 7, isNew: true)),
      bare,
    );
  });

  testWidgets('a lunchbox dish with an allergen mark keeps its full type '
      'size on a 411 dp phone', (tester) async {
    tester.view.physicalSize = const Size(411, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.15)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => SingleChildScrollView(
              padding: AppDimensions.responsiveContentPadding(context),
              child: CalendarWeekGrid(
                weekStart: DateTime(2026, 12, 28),
                todayIndex: -1,
                days: const {DayOfWeek.mon},
                cellBuilder: (context, day, slot) => slot != MealSlot.lunch
                    ? const SizedBox.shrink()
                    : CalendarDishCell(
                        title: 'Pannkakor',
                        marks: const CalendarCellMarks(
                          lunchbox: true,
                          allergenUnsafe: true,
                        ),
                        edgeColor: Colors.grey,
                        semanticsLabel: 'Visa',
                        onTap: () {},
                      ),
              ),
            ),
          ),
        ),
      ),
    );

    final name = find.text('Pannkakor');
    expect(tester.widget<Text>(name).textScaler, isNull);
    for (final mark in [CalendarLunchboxMark, CalendarAllergenMark]) {
      expect(
        tester.getRect(name).overlaps(tester.getRect(find.byType(mark))),
        isFalse,
      );
    }
  });

  // 74 and 88 are the cells of a 320 and a 360 dp phone.
  for (final width in [74.0, 88.0, 104.0]) {
    for (final textScale in [1.0, 1.3, 2.0]) {
      for (final (what, marks, mark) in [
        (
          'the order number',
          const CalendarCellMarks(placementOrder: 7),
          find.byKey(const ValueKey('placement-order-7')),
        ),
        (
          'a two-digit order number of a new dish',
          const CalendarCellMarks(placementOrder: 14, isNew: true),
          find.byKey(const ValueKey('placement-order-14')),
        ),
        (
          'the allergen mark of a new dish',
          const CalendarCellMarks(allergenUnsafe: true, isNew: true),
          find.byType(CalendarAllergenMark),
        ),
        (
          'every mark a dish can carry at once',
          const CalendarCellMarks(
            allergenUnsafe: true,
            fixedDayBroken: true,
            cookName: 'Erik',
            placementOrder: 14,
            isNew: true,
          ),
          find.byKey(const ValueKey('placement-order-14')),
        ),
      ]) {
        testWidgets('a long word clears $what ($width dp, x$textScale)', (
          tester,
        ) async {
          await _pump(tester, marks, width: width, textScale: textScale);

          final name = tester.getRect(find.text(_title));
          final corner = tester.getRect(mark);
          expect(tester.takeException(), isNull);
          expect(
            name.overlaps(corner),
            isFalse,
            reason: 'name $name, mark $corner',
          );
        });
      }
    }
  }
}
