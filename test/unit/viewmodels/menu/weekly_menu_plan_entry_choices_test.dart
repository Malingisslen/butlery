/// BUT-2483: the week view-model puts the app's choice ("margarin" on "smör
/// eller margarin") on a dish before the week is shown, on each path that
/// shows a week before saving it, and "byt tillbaka" takes it away for good.
///
/// Placement runs through the real [WeeklyMenuPlanService]; only the
/// repository and the recipe list are faked.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../services/menu/entry_choice_fixtures.dart';
import '../../../test_support/own_recipes_only.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

class _FakeWeeklyMenuPlan extends Fake implements WeeklyMenuPlan {}

const _avoidsMilk = UserAllergenPreferences(
  trackedAllergens: {'mjölk'},
  trackedDietary: {},
);

final _margarin = EntryVariant(
  ingredientIndex: 0,
  lineHash: LineChoices.hashOf(smorEllerMargarin),
  chosen: 'margarin',
  reasonKey: 'mjölk',
  auto: true,
);

void main() {
  // Monday of week 15, 2026: not the current week, so placement starts on
  // Monday whatever day the suite runs.
  final mon = DateTime(2026, 4, 6);
  final kaka = butterOrMargarine();
  final kaka2 = butterOrMargarine(id: 'kaka2');

  late _MockRepo repo;
  late WeeklyMenuPlanService service;

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    registerFallbackValue(_FakeWeeklyMenuPlan());
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    repo = _MockRepo();
    final userService = _MockUserService();
    when(() => userService.currentUserProfile).thenReturn(
      UserProfile(
        uid: 'u',
        displayName: 'Test',
        email: 't@example.com',
        joinedAt: DateTime(2026, 1, 1),
        lastActiveAt: DateTime(2026, 1, 1),
      ),
    );
    when(() => repo.save(any())).thenAnswer((_) async {});
    when(
      () => repo.fetchForWeek(
        userId: any(named: 'userId'),
        weekStart: any(named: 'weekStart'),
      ),
    ).thenAnswer((_) async => null);
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: 'u');
    service = WeeklyMenuPlanService(repository: repo, userService: userService);
  });

  tearDown(() => service.onDispose());

  WeeklyMenuPlanViewModel viewModel({
    Future<MealAllergenScope> Function(WeeklyMenuPlan plan)? scope,
    bool scopeOn = false,
  }) {
    final recipes = _MockRecipes();
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.getRecipeById(any())).thenAnswer(
      (i) => {'kaka': kaka, 'kaka2': kaka2}[i.positionalArguments.single],
    );
    final vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
      readDislikes: () async => const {},
      allergenScope: scope,
      allergenScopeOn: () => scopeOn,
    );
    addTearDown(vm.dispose);
    return vm;
  }

  Future<MealAllergenScope> householdAvoidsMilk(WeeklyMenuPlan _) async =>
      MealAllergenScope(household: _avoidsMilk);

  WeeklyMenuPlan lastSaved() =>
      verify(() => repo.save(captureAny())).captured.last as WeeklyMenuPlan;

  Future<WeeklyMenuPlanViewModel> withKakaAssigned() async {
    final vm = viewModel(scope: householdAvoidsMilk);
    await vm.loadWeek(mon);
    await pumpEventQueue();
    final saved = await vm.assignRecipe(
      day: DayOfWeek.mon,
      slot: MealSlot.middag,
      recipe: kaka,
    );
    expect(saved, isTrue, reason: 'premise: the dish was placed and saved');
    return vm;
  }

  group('a dish added by hand', () {
    test('is shown and saved with its choice', () async {
      final vm = await withKakaAssigned();

      expect(vm.plan!.entries.single.variants, [_margarin]);
      expect(lastSaved().entries.single.variants, [_margarin]);
    });

    test(
      'gets no choice while the allergen scope read has not landed',
      () async {
        final pending = Completer<MealAllergenScope>();
        final vm = viewModel(scope: (_) => pending.future);
        await vm.loadWeek(mon);
        await pumpEventQueue();

        final saved = await vm.assignRecipe(
          day: DayOfWeek.mon,
          slot: MealSlot.middag,
          recipe: kaka,
        );

        expect(saved, isTrue);
        expect(vm.plan!.entries.single.variants, isEmpty);
        expect(lastSaved().entries.single.variants, isEmpty);
      },
    );

    test('gets no choice when no allergen scope is wired', () async {
      final vm = viewModel();
      await vm.loadWeek(mon);
      await vm.assignRecipe(
        day: DayOfWeek.mon,
        slot: MealSlot.middag,
        recipe: kaka,
      );

      expect(vm.plan!.entries.single.variants, isEmpty);
    });
  });

  group('applyGeneratedMenu', () {
    test('a placed dish is shown and saved with its choice', () async {
      final vm = viewModel(scope: householdAvoidsMilk);
      await vm.loadWeek(mon);
      await pumpEventQueue();

      await vm.applyGeneratedMenu({
        'middag': [kaka],
      }, now: mon);

      expect(vm.plan!.entries.single.variants, [_margarin]);
      expect(lastSaved().entries.single.variants, [_margarin]);
    });

    test('a meal where nobody eating it avoids milk gets no choice', () async {
      // The kid who avoids milk is away at Thursday middag; that is the one
      // meal the guard lets the dish into.
      final vm = viewModel(
        scope: (_) async => MealAllergenScope(
          household: _avoidsMilk,
          byMeal: {
            (DayOfWeek.thu, MealSlot.middag): UserAllergenPreferences.none,
          },
        ),
        scopeOn: true,
      );
      await vm.loadWeek(mon);
      await pumpEventQueue();

      await vm.applyGeneratedMenu({
        'middag': [kaka],
      }, now: mon);

      final entry = vm.plan!.entries.single;
      expect(entry.day, DayOfWeek.thu, reason: 'premise: the guard placed it');
      expect(entry.variants, isEmpty);
    });
  });

  group('placeOverflowInNextWeek', () {
    test('the dish placed in the next week is saved with its choice', () async {
      // Only Thursday middag takes a milk dish this week, so the second one
      // waits in the tray.
      final vm = viewModel(
        scope: (_) async => MealAllergenScope(
          household: _avoidsMilk,
          byMeal: {
            (DayOfWeek.thu, MealSlot.middag): UserAllergenPreferences.none,
          },
        ),
        scopeOn: true,
      );
      await vm.loadWeek(mon);
      await pumpEventQueue();
      await vm.applyGeneratedMenu({
        'middag': [kaka, kaka2],
      }, now: mon);
      expect(vm.overflow.map((r) => r.id), ['kaka2'], reason: 'premise');

      final moved = await vm.placeOverflowInNextWeek(now: mon);

      expect(moved, 1);
      final saved = lastSaved();
      expect(saved.weekStartDate, mon.add(const Duration(days: 7)));
      // A week other than the one on screen is judged for the whole
      // household, which avoids milk.
      expect(saved.entries.single.recipeId, 'kaka2');
      expect(saved.entries.single.variants, [_margarin]);
    });
  });

  group('useOriginalLine', () {
    test(
      'takes the choice away, and a later save does not put it back',
      () async {
        final vm = await withKakaAssigned();
        final entryId = vm.plan!.entries.single.id;

        expect(await vm.useOriginalLine(entryId, 0), isTrue);
        expect(vm.plan!.entries.single.variants, isEmpty);
        expect(lastSaved().entries.single.variants, isEmpty);

        await vm.assignRecipe(
          day: DayOfWeek.tue,
          slot: MealSlot.middag,
          recipe: kaka2,
        );
        final byRecipe = {for (final e in lastSaved().entries) e.recipeId: e};
        expect(byRecipe['kaka']!.variants, isEmpty);
        expect(byRecipe['kaka2']!.variants, [_margarin]);
      },
    );

    test('marks the dish unsafe at once when the original line carries what '
        'the household avoids (V-52)', () async {
      final vm = await withKakaAssigned();
      final entryId = vm.plan!.entries.single.id;
      expect(
        vm.isAllergenUnsafe(entryId),
        isFalse,
        reason: 'premise: the margarin choice frees the dish',
      );

      expect(await vm.useOriginalLine(entryId, 0), isTrue);

      // Read straight after the await, with no pump: the mark must follow the
      // plan the same turn, not arrive with a later scope read.
      expect(vm.isAllergenUnsafe(entryId), isTrue);
    });

    test('is false when the dish has no choice on that line', () async {
      final vm = await withKakaAssigned();

      expect(await vm.useOriginalLine(vm.plan!.entries.single.id, 1), isFalse);
      expect(vm.plan!.entries.single.variants, [_margarin]);
    });
  });

  group('restoreChoice', () {
    test('puts back the choice useOriginalLine took, and saves it', () async {
      final vm = await withKakaAssigned();
      final entryId = vm.plan!.entries.single.id;
      expect(await vm.useOriginalLine(entryId, 0), isTrue);

      expect(await vm.restoreChoice(entryId, _margarin), isTrue);
      expect(vm.plan!.entries.single.variants, [_margarin]);
      expect(lastSaved().entries.single.variants, [_margarin]);
    });

    test('is false when the dish is gone', () async {
      final vm = await withKakaAssigned();

      expect(await vm.restoreChoice('no-such-dish', _margarin), isFalse);
      expect(vm.error, isNull);
      expect(vm.plan!.entries.single.variants, [_margarin]);
    });
  });
}
