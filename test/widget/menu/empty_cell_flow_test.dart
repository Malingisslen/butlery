/// What a tap on an empty dinner place offers: a wish field, three
/// suggestions, the lunchbox and the full search, and Ångra after a placement.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/empty_cell_flow.dart';
import 'package:butlery/widgets/menu/calendar/free_place_sheet.dart';

import '../../infrastructure/factories/recipe_factory.dart';

class _MockVm extends Mock implements WeeklyMenuPlanViewModel {}

void main() {
  late _MockVm vm;
  late Recipe fish;
  late Recipe pasta;
  final placed = <String>[];
  var lunchboxOpened = 0;
  late Future<List<Recipe>> Function() readPool;

  setUpAll(() {
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.middag);
  });

  setUp(() {
    placed.clear();
    lunchboxOpened = 0;
    vm = _MockVm();
    readPool = () async => [pasta, fish];
    fish = RecipeFactory.build(
      id: 'fish',
      title: 'Fiskgratäng',
      mealType: 'Middag',
    );
    pasta = RecipeFactory.build(
      id: 'pasta',
      title: 'Pasta',
      mealType: 'Middag',
    );
    when(() => vm.plan).thenReturn(
      WeeklyMenuPlan.empty(userId: 'u', date: DateTime(2026, 12, 7)),
    );
    when(() => vm.entriesAt(any(), any())).thenReturn([]);
  });

  Widget host(MealSlot slot) => MaterialApp(
    locale: const Locale('sv'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    theme: AppTheme.lightTheme,
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => showEmptyCellFlow(
            context,
            vm: vm,
            day: DayOfWeek.tue,
            slot: slot,
            place: (picked) async => placed.addAll(picked.map((r) => r.id)),
            openLunchbox: () async => lunchboxOpened++,
            readPool: () => readPool(),
          ),
          child: const Text('open'),
        ),
      ),
    ),
  );

  Future<void> open(WidgetTester tester, MealSlot slot) async {
    await tester.pumpWidget(host(slot));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  test('a wish ranks the recipes that match it and drops the rest', () {
    final ranked = rankByWish([pasta, fish], 'något med fisk');

    expect(ranked.map((r) => r.id), ['fish']);
    expect(rankByWish([pasta, fish], 'något med'), isEmpty);
  });

  test('the recipe matching most wish words comes first', () {
    final soup = RecipeFactory.build(id: 'soup', title: 'Fisksoppa');

    final ranked = rankByWish([fish, soup], 'fisk soppa');

    expect(ranked.map((r) => r.id), ['soup', 'fish']);
  });

  testWidgets('a tapped suggestion is placed and offers Ångra when it landed', (
    tester,
  ) async {
    await open(tester, MealSlot.middag);
    final entry = WeeklyMenuPlanEntry.create(
      day: DayOfWeek.tue,
      slot: MealSlot.middag,
      recipeId: 'pasta',
      recipeTitle: 'Pasta',
    );
    when(
      () => vm.entriesAt(DayOfWeek.tue, MealSlot.middag),
    ).thenReturn([entry]);
    when(() => vm.removeEntry(any())).thenAnswer((_) async => true);

    await tester.tap(find.byKey(const ValueKey('empty-cell-pick-pasta')));
    await tester.pumpAndSettle();

    expect(placed, ['pasta']);
    expect(find.textContaining('Pasta lades på'), findsOneWidget);

    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();

    verify(() => vm.removeEntry(entry.id)).called(1);
  });

  testWidgets('no Ångra when the dish did not land', (tester) async {
    await open(tester, MealSlot.middag);

    await tester.tap(find.byKey(const ValueKey('empty-cell-pick-pasta')));
    await tester.pumpAndSettle();

    expect(placed, ['pasta']);
    expect(find.text('Ångra'), findsNothing);
  });

  testWidgets('a wish narrows the suggestions, and a miss says so', (
    tester,
  ) async {
    await open(tester, MealSlot.middag);

    await tester.enterText(
      find.byKey(const ValueKey('empty-cell-wish')),
      'något med fisk',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('empty-cell-pick-fish')), findsOneWidget);
    expect(find.byKey(const ValueKey('empty-cell-pick-pasta')), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey('empty-cell-wish')),
      'kräftor',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(find.textContaining('Inget i dina recept matchade'), findsOneWidget);
    expect(find.byKey(const ValueKey('empty-cell-pick-pasta')), findsOneWidget);
  });

  testWidgets('a dinner place has no lunchbox row', (tester) async {
    await open(tester, MealSlot.middag);

    expect(find.text('Matlåda från kylen eller frysen'), findsNothing);
  });

  testWidgets('the lunchbox row on a lunch place opens the editor', (
    tester,
  ) async {
    await open(tester, MealSlot.lunch);
    await tester.tap(find.text('Matlåda från kylen eller frysen'));
    await tester.pumpAndSettle();

    expect(lunchboxOpened, 1);
  });

  testWidgets('at most three suggestions show, on open and after a wish', (
    tester,
  ) async {
    final many = [
      for (var i = 1; i <= 5; i++)
        RecipeFactory.build(id: 'f$i', title: 'Fisk $i', mealType: 'Middag'),
    ];
    readPool = () async => many;
    await open(tester, MealSlot.middag);

    expect(
      find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('empty-cell-pick-'),
      ),
      findsNWidgets(3),
    );

    await tester.enterText(
      find.byKey(const ValueKey('empty-cell-wish')),
      'fisk',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('empty-cell-pick-'),
      ),
      findsNWidgets(3),
    );
  });

  testWidgets('a failed pool read still leaves search and the wish field', (
    tester,
  ) async {
    readPool = () async => throw StateError('no pool');
    await open(tester, MealSlot.middag);

    expect(find.text('Sök bland alla recept'), findsOneWidget);
    expect(find.byKey(const ValueKey('empty-cell-wish')), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('empty-cell-pick-'),
      ),
      findsNothing,
    );
  });
}
