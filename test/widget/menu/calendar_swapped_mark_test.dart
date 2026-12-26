/// "Bytt från": the calendar cell of a dish that replaced another with
/// "Byt rätt" carries a small swap mark whose words name the replaced dish,
/// decided by the same rule as the week list's row.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/calendar_cells.dart';
import 'package:butlery/widgets/menu/calendar/calendar_markers.dart';
import 'package:butlery/widgets/menu/calendar/calendar_slot_cells.dart';

import '../../infrastructure/helpers/widget_test_app.dart';
import '../../test_support/base_unit_test.dart';
import '../../test_support/own_recipes_only.dart';
import 'adapt/adapt_harness.dart' show swapOn;

class _MockService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();

  @override
  Stream<String?> get weekWrites => const Stream.empty();

  @override
  Stream<LateWeekConflict> get lateConflicts => const Stream.empty();
}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

class _FakePlan extends Fake implements WeeklyMenuPlan {}

final _monday = DateTime(2026, 4, 13);

WeeklyMenuPlanEntry _entry(
  MealSlot slot, {
  String? previousId,
  String? previousTitle,
}) => WeeklyMenuPlanEntry(
  id: 'e-${slot.name}',
  day: DayOfWeek.mon,
  slot: slot,
  recipeId: 'now-${slot.name}',
  recipeTitle: 'Nuvarande ${slot.name}',
  previousRecipeId: previousId,
  previousRecipeTitle: previousTitle,
);

void main() {
  final sv = AppLocalizationsSv();
  const mark = CalendarSwappedMark.markKey;

  late _MockService service;
  late _MockRecipes recipes;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(_FakePlan());
  });

  setUp(() {
    service = _MockService();
    recipes = _MockRecipes();
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => service.overflowTrayOwnerId).thenReturn(null);
    when(() => recipes.getRecipeById(any())).thenReturn(null);
  });

  Future<void> pumpMonday(
    WidgetTester tester,
    List<WeeklyMenuPlanEntry> entries, {
    double textScale = 1,
  }) async {
    final plan = WeeklyMenuPlan(
      id: 'u1_2026-W16',
      userId: 'u1',
      weekStartDate: _monday,
      entries: entries,
      createdAt: DateTime(2026, 4, 1),
      updatedAt: DateTime(2026, 4, 1),
    );
    when(() => service.readWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
    );
    final vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
    );
    addTearDown(vm.dispose);
    await vm.loadWeek(_monday);

    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScrollView: true,
        child: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: ListenableBuilder(
              listenable: vm,
              builder: (_, _) => CalendarWeekTable(
                vm: vm,
                plan: vm.plan!,
                todayIndex: -1,
                onTapEmptySlot: (_, _) {},
                onTapRecipe: (_, {presentServings}) {},
                onTapOvrigt: (_) {},
                onTapLunchbox: (_, _) {},
                roster: [
                  HouseholdRosterMember.fromUser(userId: 'a', displayName: 'A'),
                ],
                onTapPresence: (_, _) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('a swapped dish is marked and the words name the old dish', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpMonday(tester, [
      _entry(MealSlot.middag, previousId: 'old', previousTitle: 'Gammal gryta'),
    ]);

    expect(find.byKey(mark), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(sv.weeklyMenuSwappedFrom('Gammal gryta'))),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('a dish cooked with a swapped food carries the mark and one '
      'legend line', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpMonday(tester, [
      WeeklyMenuPlanEntry(
        id: 'e-swapped',
        day: DayOfWeek.mon,
        slot: MealSlot.middag,
        recipeId: 'r-gryta',
        recipeTitle: 'Lasagne',
        variants: [swapOn(0, '2 dl havregrädde')],
      ),
    ]);

    expect(find.byKey(mark), findsOneWidget);
    expect(find.text(sv.calendarLegendDishSwap), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(sv.calendarLegendDishSwap)),
      findsWidgets,
    );
    handle.dispose();
  });

  testWidgets('a dish that replaced nothing carries no mark', (tester) async {
    await pumpMonday(tester, [
      _entry(MealSlot.middag),
      _entry(MealSlot.lunch),
    ]);

    // Positive control: the cells rendered.
    expect(find.text('Nuvarande middag'), findsOneWidget);
    expect(find.byKey(mark), findsNothing);
  });

  testWidgets('a swap undone clears the previous dish and the mark', (
    tester,
  ) async {
    // "Byt tillbaka" stores null for both fields (replaceEntryRecipe).
    await pumpMonday(tester, [_entry(MealSlot.middag)]);
    expect(find.byKey(mark), findsNothing);
  });

  testWidgets('a previous id without a stored name is not marked, as in the '
      'list row', (tester) async {
    await pumpMonday(tester, [_entry(MealSlot.middag, previousId: 'old')]);

    expect(find.text('Nuvarande middag'), findsOneWidget);
    expect(find.byKey(mark), findsNothing);
  });

  testWidgets('only the swapped meal of the day is marked', (tester) async {
    await pumpMonday(tester, [
      _entry(MealSlot.lunch),
      _entry(MealSlot.middag, previousId: 'old', previousTitle: 'Gammal'),
    ]);

    expect(find.byKey(mark), findsOneWidget);
    final m = tester.getCenter(find.byKey(mark));
    expect(
      (m - tester.getCenter(find.text('Nuvarande middag'))).distance,
      lessThan((m - tester.getCenter(find.text('Nuvarande lunch'))).distance),
    );
  });

  testWidgets('an övrigt place with a swapped dish is marked', (tester) async {
    await pumpMonday(tester, [
      _entry(MealSlot.ovrigt, previousId: 'old', previousTitle: 'Gammal'),
    ]);

    expect(find.byKey(mark), findsOneWidget);
  });

  for (final scale in [1.0, 1.15, 1.2]) {
    testWidgets('the mark does not shrink the title at text x$scale', (
      tester,
    ) async {
      // The same long name in a swapped and a plain cell: WholeWordText
      // shrinks a name through its textScaler when a word does not fit.
      const name = 'Krämig svamppasta';
      WeeklyMenuPlanEntry named(MealSlot slot, {bool swapped = false}) =>
          WeeklyMenuPlanEntry(
            id: 'n-${slot.name}',
            day: DayOfWeek.mon,
            slot: slot,
            recipeId: 'r-${slot.name}',
            recipeTitle: name,
            previousRecipeId: swapped ? 'old' : null,
            previousRecipeTitle: swapped ? 'Gammal' : null,
          );
      await pumpMonday(tester, [
        named(MealSlot.lunch, swapped: true),
        named(MealSlot.ovrigt),
      ], textScale: scale);

      expect(find.byKey(mark), findsOneWidget);
      final scalers = tester
          .widgetList<Text>(find.text(name))
          .map((t) => t.textScaler)
          .toList();
      expect(scalers, hasLength(2));
      expect(scalers.first, scalers.last);
    });
  }

  for (final scale in [1.0, 1.15, 1.2]) {
    testWidgets('the mark sits under the title, inside its cell, at text '
        'x$scale', (tester) async {
      await pumpMonday(tester, [
        for (final slot in MealSlot.values)
          WeeklyMenuPlanEntry(
            id: 'g-${slot.name}',
            day: DayOfWeek.mon,
            slot: slot,
            recipeId: 'r-${slot.name}',
            recipeTitle: 'Ugnsbakad lax med dill',
            previousRecipeId: 'old',
            previousRecipeTitle: 'Gammal',
          ),
      ], textScale: scale);

      final marks = find.byKey(mark);
      expect(marks, findsNWidgets(MealSlot.values.length));
      for (final m in marks.evaluate()) {
        final icon = tester.getRect(find.byElementPredicate((e) => e == m));
        final cell = find.ancestor(
          of: find.byElementPredicate((e) => e == m),
          matching: find.byType(CalendarDishCell),
        );
        final title = tester.getRect(
          find.descendant(
            of: cell,
            matching: find.text('Ugnsbakad lax med dill'),
          ),
        );
        expect(icon.top, greaterThanOrEqualTo(title.bottom - 0.5));
        expect(icon.right, lessThanOrEqualTo(tester.getRect(cell).right));
      }
    });
  }

  for (final scale in [1.15, 1.2]) {
    testWidgets('the mark fits the narrow column at text x$scale', (
      tester,
    ) async {
      await pumpMonday(tester, [
        for (final slot in MealSlot.values)
          _entry(slot, previousId: 'old', previousTitle: 'Gammal gryta'),
      ], textScale: scale);

      expect(find.byKey(mark), findsNWidgets(MealSlot.values.length));
      expect(tester.takeException(), isNull);
    });
  }
}
