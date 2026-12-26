/// BUT-2483 del C1: the calendar's choice row ("margarin i stället för smör")
/// is wired to the week: tapping it takes that choice off the dish and saves,
/// and Ångra puts it back.
///
/// Drives the real [WeeklyMenuPlanViewModel] under [CalendarWeekTable] with a
/// mocked plan service, so the plan the service receives is the saved one.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/calendar_cells.dart';

import '../../infrastructure/helpers/widget_test_app.dart';
import '../../test_support/base_unit_test.dart';
import '../../unit/services/menu/entry_choice_fixtures.dart';
import '../../test_support/own_recipes_only.dart';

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

final _margarine = EntryVariant(
  ingredientIndex: 0,
  lineHash: LineChoices.hashOf(smorEllerMargarin),
  chosen: 'margarin',
);
final _oatCream = EntryVariant(
  ingredientIndex: 1,
  lineHash: LineChoices.hashOf(gradde),
  chosen: 'havregrädde',
);

WeeklyMenuPlanEntry _dish(
  Recipe recipe,
  List<EntryVariant> variants, {
  String id = 'e1',
  MealSlot slot = MealSlot.middag,
}) => WeeklyMenuPlanEntry(
  id: id,
  day: DayOfWeek.mon,
  slot: slot,
  recipeId: recipe.id,
  recipeTitle: recipe.id,
  variants: variants,
);

void main() {
  const noteKey = ValueKey('calendar-choice-note');
  const margarineNote = 'margarin i stället för smör';
  const creamNote = 'havregrädde i stället för grädde';

  late _MockService service;
  late _MockRecipes recipes;
  late List<WeeklyMenuPlan> saved;
  late WeeklyMenuPlanViewModel vm;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(_FakePlan());
  });

  setUp(() {
    service = _MockService();
    recipes = _MockRecipes();
    saved = [];
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => service.overflowTrayOwnerId).thenReturn(null);
    when(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    ).thenAnswer((i) async => saved.add(i.positionalArguments.first));
  });

  Future<void> pumpWeek(
    WidgetTester tester,
    List<WeeklyMenuPlanEntry> entries,
    Recipe recipe,
  ) async {
    when(() => recipes.getRecipeById(recipe.id)).thenReturn(recipe);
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
    vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
    );
    addTearDown(vm.dispose);
    await vm.loadWeek(_monday);

    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScrollView: true,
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
    );
    await tester.pump();
  }

  List<int> variantIndexes(WeeklyMenuPlan plan) => [
    for (final v in plan.entries.single.variants) v.ingredientIndex,
  ];

  testWidgets('a dish with a choice says which alternative it uses', (
    tester,
  ) async {
    final recipe = butterAndCream();
    await pumpWeek(tester, [
      _dish(recipe, [_margarine, _oatCream]),
    ], recipe);

    // The row names the first choice still in force and counts the other.
    expect(find.text(' +1'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Byt tillbaka till smör, ett val till'),
      findsOneWidget,
    );
    expect(find.text(margarineNote), findsOneWidget);
    expect(find.byKey(noteKey), findsOneWidget);
    expect(find.text(creamNote), findsNothing);
  });

  testWidgets('tapping the row takes only that choice back and saves it', (
    tester,
  ) async {
    final recipe = butterAndCream();
    await pumpWeek(tester, [
      _dish(recipe, [_margarine, _oatCream]),
    ], recipe);

    await tester.tap(find.text(margarineNote));
    await tester.pump();
    await tester.pump();

    expect(variantIndexes(vm.plan!), [1]);
    expect(saved, hasLength(1));
    expect(variantIndexes(saved.single), [1]);
    expect(find.text('Tillbaka till smör'), findsOneWidget);
    // The choice that stays is now the one the row reads.
    expect(find.text(margarineNote), findsNothing);
    expect(find.text(creamNote), findsOneWidget);
  });

  testWidgets('Ångra puts the choice back on the dish and the saved week', (
    tester,
  ) async {
    final recipe = butterAndCream();
    await pumpWeek(tester, [
      _dish(recipe, [_margarine, _oatCream]),
    ], recipe);

    await tester.tap(find.text(margarineNote));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Ångra'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(vm.plan!.entries.single.variants, contains(_margarine));
    expect(variantIndexes(vm.plan!), unorderedEquals([0, 1]));
    expect(saved, hasLength(2));
    expect(saved.last.entries.single.variants, contains(_margarine));
    expect(variantIndexes(saved.last), unorderedEquals([0, 1]));
    expect(find.text(margarineNote), findsOneWidget);
  });

  testWidgets('an övrigt dish shows its choice, and tapping it takes it back '
      'on the first dish only', (tester) async {
    final recipe = butterAndCream();
    await pumpWeek(tester, [
      _dish(recipe, [_margarine, _oatCream], slot: MealSlot.ovrigt),
      _dish(recipe, [_margarine], id: 'e2', slot: MealSlot.ovrigt),
    ], recipe);

    expect(find.text(margarineNote), findsOneWidget);
    expect(
      find.bySemanticsLabel('Byt tillbaka till smör, ett val till'),
      findsOneWidget,
    );

    await tester.tap(find.text(margarineNote));
    await tester.pump();
    await tester.pump();

    List<int> indexes(WeeklyMenuPlan plan, String id) => [
      for (final v in plan.entries.singleWhere((e) => e.id == id).variants)
        v.ingredientIndex,
    ];
    expect(saved, hasLength(1));
    expect(indexes(saved.single, 'e1'), [1]);
    expect(indexes(saved.single, 'e2'), [0]);
    expect(find.text(creamNote), findsOneWidget);
  });

  testWidgets('a dish without choices shows no row', (tester) async {
    final recipe = butterAndCream();
    await pumpWeek(tester, [_dish(recipe, const [])], recipe);

    // Positive control: the dish itself is on screen.
    expect(find.text(recipe.id), findsOneWidget);
    expect(find.byKey(noteKey), findsNothing);
  });
}
