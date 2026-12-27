/// "Jag placerar själv" (Placera själv = A, Malin 2026-12-07): the suggestion
/// goes into the overflow tray, not onto a page of its own.
///
/// Pins:
/// - the dishes go into the tray, each with its own meal, and nothing is
///   written to the week until one is placed;
/// - a free place is lit only for a meal a tray dish has, from today on;
/// - placing goes through the drop path: the dish leaves the tray in the
///   same save that puts it in the week;
/// - a dish the household's allergen-safe pool does not hold never reaches
///   the tray, and a pool that cannot be read changes nothing;
/// - "Ersätt" from the dish sheet keeps the tray in placing mode.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/own_recipes_only.dart';

class _MockService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();

  // BUT-2215: the week menu listens from its constructor.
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

class _FakeRecipe extends Fake implements Recipe {}

final _monday = DateTime(2026, 4, 13);

/// The Wednesday of [_monday]'s week: Monday and Tuesday have passed.
final _wednesday = DateTime(2026, 4, 15, 12);

void wedTest(String name, Future<void> Function() body) =>
    test(name, () => withClock(Clock.fixed(_wednesday), body));

WeeklyMenuPlan _plan([List<WeeklyMenuPlanEntry> entries = const []]) {
  final ws = IsoWeekUtils.weekStartOf(_monday);
  return WeeklyMenuPlan(
    id: IsoWeekUtils.weekIdFor('malin', ws),
    userId: 'malin',
    weekStartDate: ws,
    entries: entries,
    createdAt: DateTime(2026, 4, 1),
    updatedAt: DateTime(2026, 4, 1),
  );
}

void main() {
  late _MockService service;
  late _MockRecipes recipes;
  final vms = <WeeklyMenuPlanViewModel>[];

  final pasta = RecipeFactory.build(id: 'a', title: 'Krämig svamppasta');
  final lax = RecipeFactory.build(id: 'b', title: 'Ugnsbakad lax');
  final soppa = RecipeFactory.build(id: 'c', title: 'Rostad sötpotatissoppa');
  final suggestion = {
    'Middag': [pasta, lax],
    'Lunch': [soppa],
  };
  final thursday = WeeklyMenuPlanEntry(
    id: 'e-thu',
    day: DayOfWeek.thu,
    slot: MealSlot.middag,
    recipeId: 'p-thu',
    recipeTitle: 'Tacos',
  );

  Future<WeeklyMenuPlanViewModel> week({
    Future<List<Recipe>> Function()? safePool,
  }) async {
    final vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
      safePool: safePool,
    );
    vms.add(vm);
    await vm.loadWeek(_monday);
    return vm;
  }

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(_FakePlan());
    registerFallbackValue(_FakeRecipe());
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.middag);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    service = _MockService();
    recipes = _MockRecipes();
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.getRecipeById(any())).thenReturn(null);
    when(() => service.overflowTrayOwnerId).thenReturn('malin');
    when(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    ).thenAnswer((_) async {});
    when(() => service.readWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(
        plan: _plan([thursday]),
        readFailed: false,
      ),
    );
    // The pure edits, as the real service makes them.
    when(
      () => service.addEntry(
        plan: any(named: 'plan'),
        day: any(named: 'day'),
        slot: any(named: 'slot'),
        recipe: any(named: 'recipe'),
      ),
    ).thenAnswer((inv) {
      final plan = inv.namedArguments[#plan] as WeeklyMenuPlan;
      final recipe = inv.namedArguments[#recipe] as Recipe;
      return plan.copyWith(
        entries: [
          ...plan.entries,
          WeeklyMenuPlanEntry(
            id: 'new-${recipe.id}',
            day: inv.namedArguments[#day] as DayOfWeek,
            slot: inv.namedArguments[#slot] as MealSlot,
            recipeId: recipe.id,
            recipeTitle: recipe.title,
          ),
        ],
      );
    });
    when(
      () => service.replaceEntryRecipe(
        plan: any(named: 'plan'),
        entryId: any(named: 'entryId'),
        recipeId: any(named: 'recipeId'),
        recipeTitle: any(named: 'recipeTitle'),
        recipeImageUrl: any(named: 'recipeImageUrl'),
      ),
    ).thenAnswer((inv) {
      final plan = inv.namedArguments[#plan] as WeeklyMenuPlan;
      final id = inv.namedArguments[#entryId] as String;
      return plan.copyWith(
        entries: [
          for (final e in plan.entries)
            e.id == id
                ? WeeklyMenuPlanEntry(
                    id: e.id,
                    day: e.day,
                    slot: e.slot,
                    recipeId: inv.namedArguments[#recipeId] as String,
                    recipeTitle: inv.namedArguments[#recipeTitle] as String,
                  )
                : e,
        ],
      );
    });
  });

  tearDown(() {
    for (final vm in vms) {
      vm.dispose();
    }
    vms.clear();
  });

  wedTest('the dishes go into the tray with their own meal, and nothing is '
      'written to the week', () async {
    final vm = await week();

    expect(await vm.trayForPlacingSelf(suggestion), 3);

    expect(vm.overflow.map((r) => r.id), ['a', 'b', 'c']);
    expect(vm.isPlacingSelf, isTrue);
    expect(vm.overflowSlotOf(soppa), MealSlot.lunch);
    expect(vm.overflowSlotOf(pasta), MealSlot.middag);
    expect((vm.overflowPlacedCount, vm.overflowTotal), (0, 3));
    expect(vm.overflowReason, isNull, reason: 'nothing failed to fit');
    verifyNever(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    );
  });

  wedTest('a free place is lit only for a meal a tray dish has, from today '
      'on', () async {
    final vm = await week();
    await vm.trayForPlacingSelf(suggestion);

    expect(vm.isPlaceSelfTarget(DayOfWeek.wed, MealSlot.middag), isTrue);
    expect(vm.isPlaceSelfTarget(DayOfWeek.sun, MealSlot.middag), isTrue);
    expect(vm.isPlaceSelfTarget(DayOfWeek.wed, MealSlot.lunch), isTrue);
    expect(
      vm.isPlaceSelfTarget(DayOfWeek.tue, MealSlot.middag),
      isFalse,
      reason: 'Tuesday has passed',
    );
    expect(
      vm.isPlaceSelfTarget(DayOfWeek.thu, MealSlot.middag),
      isFalse,
      reason: 'Thursday already has its middag',
    );
    expect(
      vm.isPlaceSelfTarget(DayOfWeek.wed, MealSlot.ovrigt),
      isFalse,
      reason: 'no tray dish is an övrigt dish',
    );
    expect(vm.trayDishesFor(MealSlot.middag), [pasta, lax]);
  });

  wedTest(
    'a tray left by a placement that did not fit lights nothing',
    () async {
      final vm = await week();
      when(
        () => service.distributeFromGeneratedMenu(
          generated: any(named: 'generated'),
          weekStart: any(named: 'weekStart'),
          existing: any(named: 'existing'),
          now: any(named: 'now'),
          dayPins: any(named: 'dayPins'),
        ),
      ).thenReturn(
        WeeklyMenuDistributionResult(
          plan: _plan([thursday]),
          overflow: [pasta],
          overflowMealTypes: const {'a': 'middag'},
          overflowReason: WeeklyMenuOverflowReason(weekStart: _monday),
        ),
      );
      await vm.applyGeneratedMenu({
        'middag': [pasta],
      });

      expect(vm.hasOverflow, isTrue, reason: 'premise: a tray');
      expect(vm.isPlacingSelf, isFalse);
      expect(vm.isPlaceSelfTarget(DayOfWeek.wed, MealSlot.middag), isFalse);
    },
  );

  wedTest('placing goes through the drop path: the dish leaves the tray in '
      'the save that puts it in the week', () async {
    final vm = await week();
    await vm.trayForPlacingSelf(suggestion);

    await vm.assignFromOverflow(
      recipe: lax,
      day: DayOfWeek.wed,
      slot: MealSlot.middag,
    );

    final saved =
        verify(
              () => service.saveRevision(
                captureAny(),
                previous: any(named: 'previous'),
              ),
            ).captured.single
            as WeeklyMenuPlan;
    expect(
      saved.entries.map((e) => (e.recipeId, e.day, e.slot)),
      contains(('b', DayOfWeek.wed, MealSlot.middag)),
    );
    expect(vm.overflow.map((r) => r.id), ['a', 'c']);
    expect((vm.overflowPlacedCount, vm.overflowTotal), (1, 3));
    expect(vm.isPlacingSelf, isTrue);
    expect(vm.isPlaceSelfTarget(DayOfWeek.wed, MealSlot.middag), isFalse);
  });

  wedTest('the last dish placed ends the placing', () async {
    final vm = await week();
    await vm.trayForPlacingSelf({
      'Lunch': [soppa],
    });

    await vm.assignFromOverflow(
      recipe: soppa,
      day: DayOfWeek.fri,
      slot: MealSlot.lunch,
    );

    expect(vm.hasOverflow, isFalse);
    expect(vm.isPlacingSelf, isFalse);
    expect(vm.isPlaceSelfTarget(DayOfWeek.sat, MealSlot.lunch), isFalse);
  });

  wedTest('a dish the household pool does not hold never reaches the tray, '
      'and the tray says how many were left out', () async {
    final vm = await week(safePool: () async => [pasta]);
    final dropped = <int>[];
    final sub = vm.trayDroppedAsUnsafe.listen(dropped.add);

    expect(await vm.trayForPlacingSelf(suggestion), 1);
    await pumpEventQueue();

    expect(vm.overflow, [pasta]);
    expect(dropped, [2]);
    await sub.cancel();
  });

  wedTest('a pool that cannot be read changes nothing', () async {
    final vm = await week(safePool: () async => throw StateError('offline'));
    final dropped = <int>[];
    final sub = vm.trayDroppedAsUnsafe.listen(dropped.add);

    expect(await vm.trayForPlacingSelf(suggestion), isNull);
    await pumpEventQueue();

    expect(vm.hasOverflow, isFalse);
    expect(vm.isPlacingSelf, isFalse);
    expect(dropped, isEmpty);
    await sub.cancel();
  });

  wedTest('no dish passing leaves the tray there was', () async {
    final vm = await week(safePool: () async => [pasta]);
    await vm.trayForPlacingSelf({
      'Middag': [pasta],
    });

    expect(
      await vm.trayForPlacingSelf({
        'Middag': [lax],
      }),
      0,
    );

    expect(vm.overflow, [pasta]);
    expect(vm.isPlacingSelf, isTrue);
  });

  wedTest(
    '"Ersätt" from the dish sheet keeps the tray in placing mode',
    () async {
      final vm = await week(safePool: () async => [pasta, lax, soppa]);
      await vm.trayForPlacingSelf(suggestion);

      final replaced = await vm.replaceWithTrayDish(
        entry: thursday,
        recipe: pasta,
      );

      expect(replaced, isNotNull, reason: 'premise: the replacement went in');
      expect(vm.overflow.map((r) => r.id), ['b', 'c']);
      expect(vm.isPlacingSelf, isTrue);
      expect(vm.isPlaceSelfTarget(DayOfWeek.wed, MealSlot.middag), isTrue);
    },
  );
}
