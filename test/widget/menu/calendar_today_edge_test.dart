/// Today's dishes carry the dark 1.5 edge; an empty place today stays unmarked.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_opacity.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/menu/calendar/calendar_cell_frame.dart';
import 'package:butlery/widgets/menu/calendar/calendar_week_grid.dart';

const _todayDish = Key('today-dish');
const _otherDish = Key('other-dish');
const _todayEmpty = Key('today-empty');

Widget _grid() => MaterialApp(
  locale: const Locale('sv'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  theme: AppTheme.lightTheme,
  home: Scaffold(
    body: SingleChildScrollView(
      child: CalendarWeekGrid(
        weekStart: DateTime.utc(2026, 4, 13),
        todayIndex: 0,
        cellBuilder: (context, day, slot) {
          if (slot == MealSlot.lunch && day == DayOfWeek.mon) {
            return const CalendarCellFrame(
              key: _todayDish,
              child: Text('Pannkakor'),
            );
          }
          if (slot == MealSlot.middag && day == DayOfWeek.mon) {
            return const CalendarCellFrame(
              key: _todayEmpty,
              empty: true,
              child: Text('Lägg till'),
            );
          }
          if (slot == MealSlot.lunch && day == DayOfWeek.tue) {
            return const CalendarCellFrame(
              key: _otherDish,
              child: Text('Köttbullar'),
            );
          }
          return const SizedBox.shrink();
        },
      ),
    ),
  ),
);

BoxDecoration _decorationOf(WidgetTester tester, Key key) {
  final container = tester.widget<Container>(
    find.descendant(of: find.byKey(key), matching: find.byType(Container)),
  );
  return container.decoration! as BoxDecoration;
}

void main() {
  testWidgets('today marks its dish, spares other days and the empty place', (
    tester,
  ) async {
    await tester.pumpWidget(_grid());
    final cs = Theme.of(tester.element(find.byKey(_todayDish))).colorScheme;

    final today = _decorationOf(tester, _todayDish).border! as Border;
    expect(today.top.color, cs.onSurface);
    expect(today.top.width, 1.5);
    expect(_decorationOf(tester, _todayDish).boxShadow, isNull);
    expect(_decorationOf(tester, _otherDish).boxShadow, isNotEmpty);

    final other = _decorationOf(tester, _otherDish).border! as Border;
    expect(other.top.color, Colors.transparent);
    expect(other.top.width, 1);

    final empty = _decorationOf(tester, _todayEmpty);
    expect((empty.border! as Border).top.color, Colors.transparent);
    final plate = tester
        .element(find.byKey(_todayEmpty))
        .modeColors
        .surfaceCard
        .withValues(alpha: AppOpacity.onInk60);
    expect(empty.color, plate);
  });
}
