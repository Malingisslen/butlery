/// What a tap on a planned dish offers (meny-inkop step 5d): the rows, the
/// move sheet and Ångra after a move.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/meal_actions.dart';

class _MockVm extends Mock implements WeeklyMenuPlanViewModel {}

class _FakeEntry extends Fake implements WeeklyMenuPlanEntry {}

void main() {
  late _MockVm vm;
  late WeeklyMenuPlanEntry soppa;
  final calls = <String>[];

  setUpAll(() {
    registerFallbackValue(_FakeEntry());
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.middag);
    registerFallbackValue(<BoxSlot, Lunchbox>{});
  });

  setUp(() {
    calls.clear();
    vm = _MockVm();
    soppa = WeeklyMenuPlanEntry.create(
      day: DayOfWeek.mon,
      slot: MealSlot.middag,
      recipeId: 'r-soppa',
      recipeTitle: 'Soppa',
    );
    when(
      () => vm.entriesAt(DayOfWeek.mon, MealSlot.middag),
    ).thenReturn([soppa]);
    when(() => vm.entriesAt(DayOfWeek.mon, MealSlot.lunch)).thenReturn([]);
    when(() => vm.entryTitle(any())).thenReturn('Soppa');
    when(() => vm.boxesMadeFrom(any())).thenReturn(const {});
    when(
      () => vm.moveEntry(
        entryId: any(named: 'entryId'),
        toDay: any(named: 'toDay'),
        toSlot: any(named: 'toSlot'),
      ),
    ).thenAnswer((_) async => true);
  });

  Widget host({bool family = false, DayOfWeek day = DayOfWeek.mon}) =>
      MaterialApp(
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showMealActions(
                context,
                vm: vm,
                day: day,
                slot: MealSlot.middag,
                openPresence: family
                    ? (d, s) => calls.add('presence-${d.name}')
                    : null,
                openRecipe: (id, {presentServings}) => calls.add(id),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('a household of one sees Visa receptet and Flytta only', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    await open(tester);

    expect(find.text('Visa receptet'), findsOneWidget);
    expect(find.text('Byt rätt'), findsOneWidget);
    expect(find.text('Flytta'), findsOneWidget);
    expect(find.text('Ta bort'), findsOneWidget);
    expect(find.text('Vilka äter?'), findsNothing);
  });

  testWidgets('a family also sees Vilka äter? and it opens who is eating', (
    tester,
  ) async {
    await tester.pumpWidget(host(family: true));
    await open(tester);
    await tester.tap(find.text('Vilka äter?'));
    await tester.pumpAndSettle();

    expect(calls, ['presence-mon']);
  });

  testWidgets('Visa receptet opens the recipe', (tester) async {
    await tester.pumpWidget(host());
    await open(tester);
    await tester.tap(find.text('Visa receptet'));
    await tester.pumpAndSettle();

    expect(calls, ['r-soppa']);
  });

  testWidgets('a meal with no dish opens nothing', (tester) async {
    await tester.pumpWidget(host(day: DayOfWeek.tue));
    when(() => vm.entriesAt(DayOfWeek.tue, MealSlot.middag)).thenReturn([]);
    await open(tester);

    expect(find.text('Visa receptet'), findsNothing);
  });

  testWidgets('Flytta moves the dish to the chosen day and meal, and Ångra '
      'moves it back', (tester) async {
    await tester.pumpWidget(host());
    await open(tester);
    await tester.tap(find.text('Flytta'));
    await tester.pumpAndSettle();

    final confirm = find.ancestor(
      of: find.text('Flytta'),
      matching: find.bySubtype<ButtonStyleButton>(),
    );
    expect(
      tester.widget<ButtonStyleButton>(confirm).onPressed,
      isNull,
      reason: 'nothing changed yet',
    );
    await tester.tap(find.text('tor'));
    await tester.pump();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Lunch'));
    await tester.pump();
    await tester.tap(confirm);
    await tester.pumpAndSettle();

    verify(
      () => vm.moveEntry(
        entryId: soppa.id,
        toDay: DayOfWeek.thu,
        toSlot: MealSlot.lunch,
      ),
    ).called(1);
    expect(
      find.textContaining('Soppa flyttad till tor, Lunch'),
      findsOneWidget,
    );

    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();

    verify(
      () => vm.moveEntry(
        entryId: soppa.id,
        toDay: DayOfWeek.mon,
        toSlot: MealSlot.middag,
      ),
    ).called(1);
  });

  testWidgets('a move that did not happen shows no receipt and no Ångra', (
    tester,
  ) async {
    when(
      () => vm.moveEntry(
        entryId: any(named: 'entryId'),
        toDay: any(named: 'toDay'),
        toSlot: any(named: 'toSlot'),
      ),
    ).thenAnswer((_) async => false);
    await tester.pumpWidget(host());
    await open(tester);
    await tester.tap(find.text('Flytta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('tor'));
    await tester.pump();
    await tester.tap(
      find.ancestor(
        of: find.text('Flytta'),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
    );
    await tester.pumpAndSettle();

    verify(
      () => vm.moveEntry(
        entryId: soppa.id,
        toDay: DayOfWeek.thu,
        toSlot: MealSlot.middag,
      ),
    ).called(1);
    expect(find.textContaining('flyttad'), findsNothing);
    expect(find.text('Ångra'), findsNothing);
  });
  testWidgets('Ta bort takes the dish off at once and Ångra puts the same '
      'dish back with the leftovers made from it', (tester) async {
    final boxes = {
      BoxSlots.lunch(DayOfWeek.tue): const Lunchbox(
        source: LunchboxSource.leftovers,
        fromDay: DayOfWeek.mon,
      ),
    };
    var removed = false;
    when(() => vm.boxesMadeFrom(soppa)).thenAnswer(
      (_) => removed ? const {} : boxes,
    );
    when(() => vm.removeEntry(any())).thenAnswer((_) async {
      removed = true;
      return true;
    });
    when(
      () => vm.restoreEntry(any(), lunchboxes: any(named: 'lunchboxes')),
    ).thenAnswer((_) async => true);
    await tester.pumpWidget(host());
    await open(tester);
    await tester.tap(find.text('Ta bort'));
    await tester.pumpAndSettle();

    verify(() => vm.removeEntry(soppa.id)).called(1);
    expect(find.textContaining('Soppa borttagen'), findsOneWidget);

    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();

    verify(() => vm.restoreEntry(soppa, lunchboxes: boxes)).called(1);
  });

  testWidgets('a removal that did not happen shows no receipt and no Ångra', (
    tester,
  ) async {
    when(() => vm.removeEntry(any())).thenAnswer((_) async => false);
    await tester.pumpWidget(host());
    await open(tester);
    await tester.tap(find.text('Ta bort'));
    await tester.pumpAndSettle();

    verify(() => vm.removeEntry(soppa.id)).called(1);
    expect(find.textContaining('borttagen'), findsNothing);
    expect(find.text('Ångra'), findsNothing);
  });
}
