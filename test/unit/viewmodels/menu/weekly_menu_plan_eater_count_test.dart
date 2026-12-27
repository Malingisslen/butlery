/// "Vad vill du ändra?" (V-53): "vi blir 6 på lördag" changes the eater
/// count of one meal through `setEaterCount`, and nothing else on the week.
/// The service is mocked for its I/O only; the saved week is the one the
/// view model built.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../test_support/base_unit_test.dart';
import '../../../test_support/own_recipes_only.dart';

class _MockService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

class _FakePlan extends Fake implements WeeklyMenuPlan {}

final _monday = IsoWeekUtils.weekStartOf(DateTime(2026, 4, 13));

WeeklyMenuPlan _week({
  Map<DayOfWeek, Map<MealSlot, int>> counts = const {},
  String? householdId,
}) => WeeklyMenuPlan(
  id: IsoWeekUtils.weekIdFor('u1', _monday),
  userId: 'u1',
  weekStartDate: _monday,
  entries: const [
    WeeklyMenuPlanEntry(
      id: 'e-sat',
      day: DayOfWeek.sat,
      slot: MealSlot.middag,
      recipeId: 'r1',
      recipeTitle: 'Lasagne',
    ),
  ],
  presenceBySlot: const {
    DayOfWeek.sat: {
      MealSlot.middag: ['m1', 'm2'],
    },
  },
  awayBySlot: const {
    DayOfWeek.sat: {
      MealSlot.middag: ['m3'],
    },
  },
  eaterCounts: counts,
  householdId: householdId,
  createdAt: DateTime(2026, 4, 1),
  updatedAt: DateTime(2026, 4, 1),
);

void main() {
  late _MockService service;
  late List<WeeklyMenuPlan> saved;
  late WeeklyMenuPlanViewModel vm;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(_FakePlan());
  });

  setUp(() {
    service = _MockService();
    final recipes = _MockRecipes();
    saved = [];
    when(() => service.weekWrites).thenAnswer((_) => const Stream.empty());
    when(() => service.lateConflicts).thenAnswer((_) => const Stream.empty());
    when(() => service.overflowTrayOwnerId).thenReturn(null);
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.getRecipeById(any())).thenReturn(null);
    when(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    ).thenAnswer((inv) async {
      saved.add(inv.positionalArguments.first as WeeklyMenuPlan);
    });
    vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
    );
  });

  tearDown(() => vm.dispose());

  Future<void> load(WeeklyMenuPlan week) async {
    when(() => service.readWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(plan: week, readFailed: false),
    );
    await vm.loadWeek(_monday);
  }

  test('sets the count of that one meal in one save, and who is ticked or '
      'away stays as it was', () async {
    await load(
      _week(
        counts: {
          DayOfWeek.mon: {MealSlot.lunch: 2},
        },
      ),
    );

    final ok = await vm.setEaterCount(DayOfWeek.sat, MealSlot.middag, 6);

    expect(ok, isTrue);
    final week = saved.single;
    expect(week.eaterCountFor(DayOfWeek.sat, MealSlot.middag), 6);
    expect(week.eaterCountFor(DayOfWeek.mon, MealSlot.lunch), 2);
    expect(week.presentMemberIdsFor(DayOfWeek.sat, MealSlot.middag), [
      'm1',
      'm2',
    ]);
    expect(week.awayBySlot[DayOfWeek.sat]?[MealSlot.middag], ['m3']);
    expect(week.entries.single.recipeId, 'r1');
    expect(vm.eaterCountFor(DayOfWeek.sat, MealSlot.middag), 6);
  });

  test('null removes the count, so the meal follows the ticked members '
      'again', () async {
    await load(
      _week(
        counts: {
          DayOfWeek.sat: {MealSlot.middag: 6},
        },
      ),
    );

    final ok = await vm.setEaterCount(DayOfWeek.sat, MealSlot.middag, null);

    expect(ok, isTrue);
    expect(saved.single.eaterCountFor(DayOfWeek.sat, MealSlot.middag), isNull);
    expect(saved.single.eaterCounts, isEmpty);
  });

  test('a count outside 1..20 is not written', () async {
    await load(_week());

    expect(await vm.setEaterCount(DayOfWeek.sat, MealSlot.middag, 0), isFalse);
    expect(await vm.setEaterCount(DayOfWeek.sat, MealSlot.middag, 21), isFalse);
    expect(saved, isEmpty);
  });

  test('the same count, övrigt, or no week saves nothing', () async {
    expect(
      await vm.setEaterCount(DayOfWeek.sat, MealSlot.middag, 6),
      isFalse,
      reason: 'no week read yet',
    );
    await load(
      _week(
        counts: {
          DayOfWeek.sat: {MealSlot.middag: 6},
        },
      ),
    );

    expect(await vm.setEaterCount(DayOfWeek.sat, MealSlot.middag, 6), isFalse);
    expect(await vm.setEaterCount(DayOfWeek.sat, MealSlot.ovrigt, 4), isFalse);
    expect(saved, isEmpty);
  });

  test('a refused save returns false and puts the old count back on '
      'screen', () async {
    await load(
      _week(
        counts: {
          DayOfWeek.sat: {MealSlot.middag: 4},
        },
      ),
    );
    when(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    ).thenThrow(Exception('permission-denied'));

    final ok = await vm.setEaterCount(DayOfWeek.sat, MealSlot.middag, 6);

    expect(ok, isFalse);
    expect(vm.eaterCountFor(DayOfWeek.sat, MealSlot.middag), 4);
    expect(vm.hasError, isTrue);
  });

  test('a household week is saved with its household and the new '
      'count', () async {
    await load(_week(householdId: 'hh1'));

    final ok = await vm.setEaterCount(DayOfWeek.sat, MealSlot.middag, 8);

    expect(ok, isTrue);
    expect(saved.single.householdId, 'hh1');
    expect(saved.single.eaterCountFor(DayOfWeek.sat, MealSlot.middag), 8);
  });

  test('without allergen marks wired, the scope in memory is null', () async {
    await load(_week());

    expect(vm.allergenScopeNow, isNull);
  });
}
