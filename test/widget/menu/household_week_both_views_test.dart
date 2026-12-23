/// A dish another household member put in the week shows in both of the week
/// menu's views, Kalender and Lista, for an adult and for a teen (BUT-2561).
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/widgets/menu/week_list/week_meal_list.dart';

import '../../test_support/base_unit_test.dart';
import 'household_week_harness.dart';

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(hhWeek(const []));
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  final erikDish = WeeklyMenuPlanEntry(
    id: 'e',
    day: DayOfWeek.mon,
    slot: MealSlot.middag,
    recipeId: 'r-e',
    recipeTitle: 'Fiskgratäng',
    recipeOwnerId: 'erik',
    changed: ChangeStamp(
      by: 'erik',
      at: hhNow.subtract(const Duration(hours: 1)),
    ),
  );
  final plan = hhWeek([erikDish, hhDish('m', DayOfWeek.tue, 'Pannkakor')]);

  Finder inListRow(DayOfWeek day, String text) => find.descendant(
    of: find.byKey(ValueKey('week-list-${day.name}')),
    matching: find.text(text),
  );

  for (final adult in [true, false]) {
    testWidgets('${adult ? 'an adult' : 'a teen'} sees the other member\'s '
        'dish in Kalender and in Lista', (tester) async {
      await withClock(Clock.fixed(hhNow), () async {
        await pumpHouseholdCalendar(tester, plan, adult: adult);
        expect(find.byType(WeekMealList), findsNothing);
        expect(find.text('Fiskgratäng'), findsOneWidget);
        expect(find.byTooltip('Ändrad av Erik i dag'), findsOneWidget);
        expect(find.text('Pannkakor'), findsOneWidget);
        await hhLeave(tester);

        await pumpHouseholdCalendar(tester, plan, adult: adult, asList: true);
        expect(find.byType(WeekMealList), findsOneWidget);
        expect(inListRow(DayOfWeek.mon, 'Fiskgratäng'), findsOneWidget);
        expect(inListRow(DayOfWeek.tue, 'Pannkakor'), findsOneWidget);
        await hhLeave(tester);
      });
    });
  }

  testWidgets('Lista says in words who cooks and who changed a dish (V-162)', (
    tester,
  ) async {
    await withClock(Clock.fixed(hhNow), () async {
      await pumpHouseholdCalendar(
        tester,
        hhWeek([
          WeeklyMenuPlanEntry(
            id: erikDish.id,
            day: erikDish.day,
            slot: erikDish.slot,
            recipeId: erikDish.recipeId,
            recipeTitle: erikDish.recipeTitle,
            changed: erikDish.changed,
            cookId: 'erik',
          ),
        ]),
        asList: true,
      );
      expect(
        inListRow(DayOfWeek.mon, '· Erik lagar'),
        findsOneWidget,
      );
      expect(
        inListRow(DayOfWeek.mon, '· Ändrad av Erik i dag'),
        findsOneWidget,
      );
      await hhLeave(tester);
    });
  });
}
