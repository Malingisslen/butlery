/// A name of one long word never runs under the marks in the corner of its
/// cell, such as the order number of a suggested week.
library;

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
  String? meta,
  bool today = false,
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
          child: CalendarTodayScope(
            isToday: today,
            child: CalendarDishCell(
              title: title,
              marks: marks,
              meta: meta,
              semanticsLabel: 'Visa',
              onTap: () {},
              selectionMode: selectionMode,
            ),
          ),
        ),
      ),
    ),
  ),
);

/// The glyph box of the first line as the name is drawn, in global
/// coordinates. The Text's own rect is as wide as its widest line.
Rect _firstLine(WidgetTester tester, String title) {
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: find.text(title), matching: find.byType(RichText)),
  );
  // A trailing space has a box but no ink.
  final boxes = [
    for (var i = 0; i < title.length; i++)
      if (title[i] != ' ')
        ...paragraph.getBoxesForSelection(
          TextSelection(baseOffset: i, extentOffset: i + 1),
        ),
  ];
  final top = boxes.map((b) => b.top).reduce(math.min);
  final first = boxes
      .where((b) => b.top < top + 1)
      .map((b) => b.toRect())
      .reduce((a, b) => a.expandToInclude(b));
  return first.shift(paragraph.localToGlobal(Offset.zero));
}

void main() {
  setUpAll(_loadButlerySans);

  const onlyNew = CalendarCellMarks(isNew: true);
  final dot = find.byKey(CalendarNewDot.dotKey);
  final cell = find.byType(CalendarDishCell);

  for (final title in [
    'Grönsakssoppa',
    'Korvstroganoff',
    'Chili con carne',
    'Ugnspannkaka',
  ]) {
    for (final width in [74.0, 88.0, 104.0]) {
      for (final textScale in [1.0, 1.3, 2.0]) {
        for (final today in [false, true]) {
          testWidgets('the new dot clears $title ($width dp, x$textScale, '
              'today $today)', (tester) async {
            await _pump(
              tester,
              onlyNew,
              width: width,
              textScale: textScale,
              title: title,
              meta: '2 äter',
              today: today,
            );

            final line = _firstLine(tester, title);
            final mark = tester.getRect(dot);
            expect(tester.takeException(), isNull);
            expect(dot, findsOneWidget);
            expect(
              line.overlaps(mark),
              isFalse,
              reason: 'first line $line, dot $mark',
            );
          });
        }
      }
    }
  }

  // Across widths, so the measured line and the drawn one are compared on
  // both sides of the point where they meet.
  testWidgets(
    'the dot moves exactly when the drawn first line would reach it',
    (
      tester,
    ) async {
      const title = 'Chili con carne';
      var corner = 0;
      var moved = 0;
      for (var width = 60.0; width <= 130; width += 0.5) {
        await _pump(
          tester,
          onlyNew,
          width: width,
          textScale: 1,
          title: title,
          meta: '2 äter',
        );
        final line = _firstLine(tester, title);
        // The cell's padding and edge, then the dot, from the right.
        final dotLeft =
            tester.getRect(cell).right -
            AppDimensions.space8 -
            1 -
            CalendarNewDot.size;
        final inCorner = tester.getRect(dot).top < line.center.dy;
        inCorner ? corner++ : moved++;
        expect(
          inCorner,
          line.right <= dotLeft + 0.1,
          reason: 'width $width, line $line, dot would start at $dotLeft',
        );
      }
      expect(corner, greaterThan(0));
      expect(moved, greaterThan(0));
    },
  );

  testWidgets('a short first line keeps the dot in the corner', (tester) async {
    for (final title in ['Soppa', 'Ris med kycklinggryta']) {
      await _pump(
        tester,
        onlyNew,
        width: 104,
        textScale: 1,
        title: title,
        meta: '2 äter',
      );
      expect(
        tester.getRect(dot).top,
        lessThan(_firstLine(tester, title).center.dy),
        reason: title,
      );
    }
  });

  testWidgets('a cell with a second line is no taller for the dot', (
    tester,
  ) async {
    for (final title in ['Grönsakssoppa', 'Korvstroganoff', 'Soppa']) {
      for (final width in [74.0, 88.0, 104.0]) {
        Future<double> height(CalendarCellMarks marks) async {
          await _pump(
            tester,
            marks,
            width: width,
            textScale: 1,
            title: title,
            meta: '2 äter',
          );
          return tester.getSize(cell).height;
        }

        final bare = await height(const CalendarCellMarks());
        expect(await height(onlyNew), bare, reason: '$title $width');
      }
    }
  });

  testWidgets('with no meta the moved dot has the second row to itself', (
    tester,
  ) async {
    await _pump(
      tester,
      onlyNew,
      width: 88,
      textScale: 1,
      title: 'Grönsakssoppa',
    );
    expect(
      tester.getRect(dot).top,
      greaterThanOrEqualTo(
        tester.getRect(find.text('Grönsakssoppa')).bottom,
      ),
    );
  });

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
