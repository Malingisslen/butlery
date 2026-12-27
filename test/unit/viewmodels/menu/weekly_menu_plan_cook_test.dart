/// Hushållet del 7: who cooks a dish on the household week. The service is
/// mocked for its I/O only; the edit runs through the real
/// `WeeklyMenuPlanService.setEntryCook`.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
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

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

class _FakePlan extends Fake implements WeeklyMenuPlan {}

final _monday = IsoWeekUtils.weekStartOf(DateTime(2026, 4, 13));

WeeklyMenuPlanEntry _dish(String id, {String? cookId}) => WeeklyMenuPlanEntry(
  id: id,
  day: DayOfWeek.tue,
  slot: MealSlot.middag,
  recipeId: 'r-$id',
  recipeTitle: 'Soppa $id',
  recipeImageUrl: 'img-$id.jpg',
  cookId: cookId,
);

WeeklyMenuPlan _household(List<WeeklyMenuPlanEntry> entries) =>
    WeeklyMenuPlan.emptyHousehold(
      householdId: 'hh1',
      date: _monday,
    ).copyWith(entries: entries);

WeeklyMenuPlan _personal(List<WeeklyMenuPlanEntry> entries) =>
    WeeklyMenuPlan.empty(
      userId: 'u1',
      date: _monday,
    ).copyWith(entries: entries);

void main() {
  final real = WeeklyMenuPlanService(
    repository: _MockRepo(),
    userService: _MockUserService(),
  );

  group('WeeklyMenuPlanService.setEntryCook', () {
    test('sets and clears the cook on a household week', () {
      final plan = _household([_dish('a'), _dish('b')]);

      final set = real.setEntryCook(plan: plan, entryId: 'a', cookId: 'erik');
      expect(set.entries.first.cookId, 'erik');
      expect(set.entries.last.cookId, isNull);

      final cleared = real.setEntryCook(plan: set, entryId: 'a', cookId: null);
      expect(cleared.entries.first.cookId, isNull);
    });

    test('returns the same plan when nothing changes', () {
      final plan = _household([_dish('a', cookId: 'erik')]);
      expect(
        identical(
          real.setEntryCook(plan: plan, entryId: 'a', cookId: 'erik'),
          plan,
        ),
        isTrue,
      );
      expect(
        identical(
          real.setEntryCook(plan: plan, entryId: 'missing', cookId: 'x'),
          plan,
        ),
        isTrue,
      );
    });

    test('never sets a cook on a personal week', () {
      final plan = _personal([_dish('a')]);
      expect(
        identical(
          real.setEntryCook(plan: plan, entryId: 'a', cookId: 'erik'),
          plan,
        ),
        isTrue,
      );
    });
  });

  group('WeeklyMenuPlanViewModel.setEntryCook', () {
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
      when(
        () => service.setEntryCook(
          plan: any(named: 'plan'),
          entryId: any(named: 'entryId'),
          cookId: any(named: 'cookId'),
        ),
      ).thenAnswer(
        (inv) => real.setEntryCook(
          plan: inv.namedArguments[#plan] as WeeklyMenuPlan,
          entryId: inv.namedArguments[#entryId] as String,
          cookId: inv.namedArguments[#cookId] as String?,
        ),
      );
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

    test('saves the dish with its cook and keeps every other field', () async {
      await load(_household([_dish('a'), _dish('b')]));

      final changed = await vm.setEntryCook('a', 'erik');

      expect(changed, isTrue);
      final week = saved.single;
      final dish = week.entries.firstWhere((e) => e.id == 'a');
      expect(dish.cookId, 'erik');
      expect(dish.recipeId, 'r-a');
      expect(dish.recipeTitle, 'Soppa a');
      expect(dish.recipeImageUrl, 'img-a.jpg');
      expect(dish.day, DayOfWeek.tue);
      expect(dish.slot, MealSlot.middag);
      expect(week.entries.firstWhere((e) => e.id == 'b').cookId, isNull);
      expect(vm.plan!.entries.first.cookId, 'erik');
    });

    test('Ingen än clears the cook', () async {
      await load(_household([_dish('a', cookId: 'erik')]));

      expect(await vm.setEntryCook('a', null), isTrue);
      expect(saved.single.entries.single.cookId, isNull);
    });

    test('the same cook again saves nothing', () async {
      await load(_household([_dish('a', cookId: 'erik')]));

      expect(await vm.setEntryCook('a', 'erik'), isFalse);
      expect(saved, isEmpty);
    });

    test('a personal week saves nothing', () async {
      await load(_personal([_dish('a')]));

      expect(await vm.setEntryCook('a', 'erik'), isFalse);
      expect(saved, isEmpty);
    });
  });
}
