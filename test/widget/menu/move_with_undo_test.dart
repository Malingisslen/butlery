/// What a finished move says: a plain move names the new place, a move onto
/// an occupied place says the two dishes swapped, and Ångra moves the dish
/// back. The same call serves the move sheet and a finished drag.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/move_with_undo.dart';

class _MockVm extends Mock implements WeeklyMenuPlanViewModel {}

void main() {
  late _MockVm vm;
  late WeeklyMenuPlanEntry soup;
  late WeeklyMenuPlanEntry pasta;

  setUpAll(() {
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.middag);
    registerFallbackValue(
      WeeklyMenuPlanEntry.create(
        day: DayOfWeek.mon,
        slot: MealSlot.middag,
        recipeId: 'x',
        recipeTitle: 'X',
      ),
    );
  });

  setUp(() {
    vm = _MockVm();
    when(
      () => vm.guestDishesOfMove(
        any(),
        toDay: any(named: 'toDay'),
        toSlot: any(named: 'toSlot'),
      ),
    ).thenReturn(const []);
    soup = WeeklyMenuPlanEntry.create(
      day: DayOfWeek.mon,
      slot: MealSlot.middag,
      recipeId: 'soup',
      recipeTitle: 'Soppa',
    );
    pasta = WeeklyMenuPlanEntry.create(
      day: DayOfWeek.tue,
      slot: MealSlot.middag,
      recipeId: 'pasta',
      recipeTitle: 'Pasta',
    );
    when(() => vm.entryTitle(any())).thenAnswer(
      (i) => (i.positionalArguments.first as WeeklyMenuPlanEntry).recipeTitle,
    );
    when(
      () => vm.moveEntry(
        entryId: any(named: 'entryId'),
        toDay: any(named: 'toDay'),
        toSlot: any(named: 'toSlot'),
        whenShown: any(named: 'whenShown'),
        takingBack: any(named: 'takingBack'),
      ),
    ).thenAnswer((_) async => true);
  });

  Future<void> run(
    WidgetTester tester,
    List<WeeklyMenuPlanEntry> entries, {
    MealSlot toSlot = MealSlot.middag,
  }) async {
    when(() => vm.plan).thenReturn(
      WeeklyMenuPlan.empty(
        userId: 'u',
        date: DateTime(2026, 12, 7),
      ).copyWith(entries: entries),
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => moveDishWithUndo(
                context,
                vm,
                entry: soup,
                title: 'Soppa',
                toDay: DayOfWeek.tue,
                toSlot: toSlot,
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
  }

  testWidgets('a move to an empty place names the place and Ångra moves back', (
    tester,
  ) async {
    await run(tester, [soup]);

    expect(find.textContaining('Soppa flyttad till'), findsOneWidget);

    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();

    verify(
      () => vm.moveEntry(
        entryId: soup.id,
        toDay: DayOfWeek.mon,
        toSlot: MealSlot.middag,
        takingBack: true,
      ),
    ).called(1);
  });

  testWidgets('a move onto an occupied place says the two dishes swapped', (
    tester,
  ) async {
    await run(tester, [soup, pasta]);

    expect(find.text('Soppa och Pasta bytte plats'), findsOneWidget);
    expect(find.textContaining('flyttad till'), findsNothing);
  });

  testWidgets('a move into övrigt joins the dishes there and swaps nothing', (
    tester,
  ) async {
    final side = WeeklyMenuPlanEntry.create(
      day: DayOfWeek.tue,
      slot: MealSlot.ovrigt,
      recipeId: 'bread',
      recipeTitle: 'Bröd',
    );
    await run(tester, [soup, side], toSlot: MealSlot.ovrigt);

    expect(find.textContaining('Soppa flyttad till'), findsOneWidget);
    expect(find.textContaining('bytte plats'), findsNothing);
  });

  testWidgets('a refused move shows no notice', (tester) async {
    when(
      () => vm.moveEntry(
        entryId: any(named: 'entryId'),
        toDay: any(named: 'toDay'),
        toSlot: any(named: 'toSlot'),
        whenShown: any(named: 'whenShown'),
        takingBack: any(named: 'takingBack'),
      ),
    ).thenAnswer((_) async => false);

    await run(tester, [soup]);

    expect(find.textContaining('flyttad till'), findsNothing);
    expect(find.text('Ångra'), findsNothing);
  });
}
