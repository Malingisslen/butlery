/// BUT-2857: what happens around the question before a tray dish is placed:
/// while the household's allergies are still being read, and while the
/// question is open and the week changes under it.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/calendar_drag.dart';
import 'package:butlery/widgets/menu/calendar/tray_dish_sheet.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../test_support/base_unit_test.dart';
import '../../test_support/party_fixtures.dart';
import '../../test_support/party_week_harness.dart';

const _mon = DayOfWeek.mon;
const _tue = DayOfWeek.tue;
const _middag = MealSlot.middag;
final _nextMonday = DateTime(
  partyMonday.year,
  partyMonday.month,
  partyMonday.day + 7,
);

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  late BuildContext context;

  /// A nut dish in the tray, a household that avoids nuts, and the middagar of
  /// Monday and Tuesday to drop it on. With [reading] the household is not
  /// read yet.
  Future<PartyWeek> pump(
    WidgetTester tester, {
    List<WeeklyMenuPlanEntry> entries = const [],
    bool reading = false,
  }) async {
    final week = PartyWeek(
      partyWeek(entries: entries),
      safePool: () async => partyRecipes.values.toList(),
    );
    addTearDown(week.dispose);
    week
      ..perMeal = true
      ..household = partyHousehold.copyWith(trackedAllergens: {'nötter'})
      ..earlier[_nextMonday] = WeeklyMenuPlan.empty(
        userId: 'u',
        date: _nextMonday,
      );
    if (reading) week.scopeAnswer = Completer<void>();
    await week.load();
    await week.vm.trayForPlacingSelf({
      'Middag': [nutDish],
    });
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (c) {
            context = c;
            return Column(
              children: [
                wrapAsDraggable(
                  context: c,
                  payload: OverflowPayload(nutDish),
                  child: const SizedBox(height: 40, child: Text('chip')),
                ),
                for (final day in [_mon, _tue])
                  wrapAsDropTarget(
                    context: c,
                    vm: week.vm,
                    day: day,
                    slot: _middag,
                    child: SizedBox(height: 80, child: Text(day.name)),
                  ),
              ],
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    return week;
  }

  Future<void> drop(WidgetTester tester, DayOfWeek day) async {
    final drag = await tester.startGesture(tester.getCenter(find.text('chip')));
    await tester.pump(const Duration(milliseconds: 600));
    await drag.moveTo(tester.getCenter(find.text(day.name)));
    await tester.pump();
    await drag.up();
    await tester.pump();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  final question = find.text('Lägg ändå?');

  testWidgets('a second drop while the first waits for the read asks nothing '
      'of its own', (tester) async {
    final week = await pump(tester, reading: true);

    await drop(tester, _mon);
    await drop(tester, _tue);
    expect(question, findsNothing, reason: 'premise: still reading');
    week.scopeAnswer!.complete();
    await tester.pumpAndSettle();

    expect(question, findsOneWidget);
    expect(
      find.text('Innehåller nötter för de som äter måndag middag.'),
      findsOneWidget,
    );
    await tapText(tester, 'Lägg ändå');
    expect(question, findsNothing);
    expect([for (final e in week.vm.plan!.entries) e.day], [_mon]);
  });

  testWidgets('after Avbryt the dish can be dropped again', (tester) async {
    await pump(tester);

    for (final day in [_mon, _tue]) {
      await drop(tester, day);
      await tester.pumpAndSettle();
      expect(question, findsOneWidget);
      await tapText(tester, 'Avbryt');
    }
  });

  testWidgets('another week on screen before the read lands: nothing is asked '
      'or placed', (tester) async {
    final week = await pump(tester, reading: true);

    await drop(tester, _mon);
    await week.vm.loadWeek(_nextMonday);
    week.scopeAnswer!.complete();
    await tester.pumpAndSettle();

    expect(week.vm.plan!.weekStartDate, _nextMonday, reason: 'premise');
    expect(question, findsNothing);
    expect(week.vm.plan!.entries, isEmpty);
    expect(week.saves, 0);
  });

  testWidgets('another week on screen while the question is open: nothing is '
      'placed', (tester) async {
    final week = await pump(tester);

    await drop(tester, _mon);
    await tester.pumpAndSettle();
    await week.vm.loadWeek(_nextMonday);
    await tapText(tester, 'Lägg ändå');

    expect(week.vm.plan!.entries, isEmpty);
    expect(week.saves, 0);
  });

  testWidgets('a place filled while the question is open keeps its dish', (
    tester,
  ) async {
    final week = await pump(tester);

    await drop(tester, _mon);
    await tester.pumpAndSettle();
    await week.vm.assignRecipe(day: _mon, slot: _middag, recipe: safeDish);
    await tapText(tester, 'Lägg ändå');

    expect(week.vm.plan!.entryAt(_mon, _middag)!.recipeId, 'safe');
    expect(week.vm.overflow.map((r) => r.id), ['nut']);
  });

  testWidgets('Ersätt leaves a dish that became another while the question '
      'was open', (tester) async {
    final week = await pump(tester, entries: [partyDish('roast', _mon)]);
    final entry = week.vm.plan!.entries.single;

    unawaited(
      showTrayDishActions(context, vm: week.vm, recipe: nutDish),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(TrayDishSheet.replaceKey(entry.id)));
    await tester.pumpAndSettle();
    expect(question, findsOneWidget);
    await week.vm.replaceEntryRecipe(
      entryId: entry.id,
      recipeId: 'safe',
      recipeTitle: 'safe',
    );
    await tapText(tester, 'Lägg ändå');

    expect(week.vm.plan!.entries.single.recipeId, 'safe');
    expect(week.vm.overflow.map((r) => r.id), ['nut']);
  });
}
