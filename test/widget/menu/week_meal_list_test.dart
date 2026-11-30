/// The week's list (meny-inkop step 5c): one meal type at a time, seven day
/// rows, and a move only through a row's handle.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/week_list/week_meal_list.dart';

class _MockVm extends Mock implements WeeklyMenuPlanViewModel {}

WeeklyMenuPlanEntry _e(DayOfWeek d, MealSlot s, String t) =>
    WeeklyMenuPlanEntry.create(
      day: d,
      slot: s,
      recipeId: 'r-$t',
      recipeTitle: t,
    );

void main() {
  late _MockVm vm;
  late List<WeeklyMenuPlanEntry> entries;
  final taps = <String>[];

  setUp(() {
    taps.clear();
    vm = _MockVm();
    entries = [
      _e(DayOfWeek.mon, MealSlot.middag, 'Soppa'),
      _e(DayOfWeek.wed, MealSlot.middag, 'Pasta'),
      _e(DayOfWeek.tue, MealSlot.lunch, 'Sallad'),
    ];
    when(() => vm.entriesAt(any(), any())).thenAnswer((i) {
      final d = i.positionalArguments[0] as DayOfWeek;
      final s = i.positionalArguments[1] as MealSlot;
      return entries.where((e) => e.day == d && e.slot == s).toList();
    });
    when(() => vm.boxAt(any(), any())).thenReturn(null);
    when(() => vm.boxTitle(any(), any())).thenReturn(null);
    when(() => vm.entryTitle(any())).thenAnswer(
      (i) => (i.positionalArguments.first as WeeklyMenuPlanEntry).recipeTitle,
    );
    when(
      () => vm.moveEntry(
        entryId: any(named: 'entryId'),
        toDay: any(named: 'toDay'),
        toSlot: any(named: 'toSlot'),
      ),
    ).thenAnswer((_) async => true);
  });

  Widget host() => MaterialApp(
    locale: const Locale('sv'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    theme: AppTheme.lightTheme,
    home: Scaffold(
      body: SingleChildScrollView(
        child: WeekMealList(
          vm: vm,
          plan: WeeklyMenuPlan(
            id: 'u1_2026-W16',
            userId: 'u1',
            weekStartDate: DateTime.utc(2026, 4, 13),
            entries: entries,
            createdAt: DateTime.utc(2026, 4, 13),
            updatedAt: DateTime.utc(2026, 4, 13),
          ),
          onTapEmptySlot: (d, s) => taps.add('${d.name}-${s.name}'),
          onTapMeal: (d, s) => taps.add('meal-${d.name}-${s.name}'),
          onTapOvrigt: (d) => taps.add('ovrigt-${d.name}'),
          onTapBox: (d, s) => taps.add('box-${d.name}-${s.name}'),
        ),
      ),
    ),
  );

  setUpAll(() {
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.middag);
    registerFallbackValue(
      _e(DayOfWeek.mon, MealSlot.middag, 'x'),
    );
  });

  testWidgets('shows middag first with counts on the three buttons', (
    tester,
  ) async {
    await tester.pumpWidget(host());

    expect(find.text('Middag 2'), findsOneWidget);
    expect(find.text('Lunch 1'), findsOneWidget);
    expect(find.text('Övrigt 0'), findsOneWidget);
    expect(find.text('Soppa'), findsOneWidget);
    expect(find.text('Pasta'), findsOneWidget);
    expect(find.text('Sallad'), findsNothing);
    expect(find.text('Lägg till middag'), findsNWidgets(5));
  });

  testWidgets('a button switches the meal and keeps seven rows', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    await tester.tap(find.text('Lunch 1'));
    await tester.pump();

    expect(find.text('Sallad'), findsOneWidget);
    expect(find.text('Soppa'), findsNothing);
    expect(find.text('Lägg till lunch'), findsNWidgets(6));
  });

  testWidgets('tapping an empty row asks to add that meal', (tester) async {
    await tester.pumpWidget(host());
    await tester.tap(find.text('Lägg till middag').first);

    expect(taps, ['tue-middag']);
  });

  testWidgets('tapping a dish opens its actions', (tester) async {
    await tester.pumpWidget(host());
    await tester.tap(find.text('Soppa'));

    expect(taps, ['meal-mon-middag']);
  });

  testWidgets('tapping a row under Övrigt opens that day', (tester) async {
    await tester.pumpWidget(host());
    await tester.tap(find.text('Övrigt 0'));
    await tester.pump();
    await tester.tap(find.text('Lägg till övrigt').first);

    expect(taps, ['ovrigt-mon']);
  });

  /// Drags the handle of [dish] down by [rows] day rows and returns the
  /// captured (entryId, toDay, toSlot) of the one move that was asked for.
  Future<List<dynamic>> dragDown(
    WidgetTester tester,
    String dish,
    int rows,
  ) async {
    final pitch =
        tester.getTopLeft(find.byKey(const ValueKey('week-list-tue'))).dy -
        tester.getTopLeft(find.byKey(const ValueKey('week-list-mon'))).dy;
    final row = find.ancestor(
      of: find.text(dish),
      matching: find.byType(KeyedSubtree),
    );
    final handle = find.descendant(
      of: row.first,
      matching: find.byType(ReorderableDragStartListener),
    );
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 100));
    final steps = 10;
    for (var i = 0; i < steps; i++) {
      await gesture.moveBy(Offset(0, (pitch * rows + 2) / steps));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    return verify(
      () => vm.moveEntry(
        entryId: captureAny(named: 'entryId'),
        toDay: captureAny(named: 'toDay'),
        toSlot: captureAny(named: 'toSlot'),
      ),
    ).captured;
  }

  testWidgets('a day that holds a box shows it and opens it on tap', (
    tester,
  ) async {
    when(() => vm.boxAt(DayOfWeek.fri, MealSlot.middag)).thenReturn(
      const Lunchbox(source: LunchboxSource.leftovers, fromDay: DayOfWeek.mon),
    );
    when(
      () => vm.boxTitle(DayOfWeek.fri, MealSlot.middag),
    ).thenReturn('Gryta');
    await tester.pumpWidget(host());

    expect(find.text('Gryta'), findsOneWidget);
    expect(find.text('Lägg till middag'), findsNWidgets(4));
    expect(
      find.text('Middag 2'),
      findsOneWidget,
      reason: 'a box is not a dish',
    );

    await tester.tap(find.text('Gryta'));

    expect(taps, ['box-fri-middag']);
    expect(find.byType(ReorderableDragStartListener), findsNWidgets(2));
  });

  testWidgets('dragging a middag one row down moves it one day, as a middag', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    final captured = await dragDown(tester, 'Soppa', 1);

    expect(captured, [entries.first.id, DayOfWeek.tue, MealSlot.middag]);
  });

  testWidgets('dragging a lunch keeps it a lunch', (tester) async {
    await tester.pumpWidget(host());
    await tester.tap(find.text('Lunch 1'));
    await tester.pump();
    final captured = await dragDown(tester, 'Sallad', 1);

    expect(captured, [entries[2].id, DayOfWeek.wed, MealSlot.lunch]);
  });

  testWidgets('the handle says which dish it moves', (tester) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(host());

      expect(
        find.bySemanticsLabel(RegExp('Dra Soppa till en annan dag')),
        findsOneWidget,
      );
    } finally {
      handle.dispose();
    }
  });

  testWidgets('a dish under Övrigt opens the day, not the recipe', (
    tester,
  ) async {
    entries.add(_e(DayOfWeek.thu, MealSlot.ovrigt, 'Bröd'));
    await tester.pumpWidget(host());
    await tester.tap(find.text('Övrigt 1'));
    await tester.pump();
    await tester.tap(find.text('Bröd'));

    expect(taps, ['ovrigt-thu']);
  });

  testWidgets('a row without a dish has no handle to drag', (tester) async {
    await tester.pumpWidget(host());

    expect(find.byType(ReorderableDragStartListener), findsNWidgets(2));
  });
}
