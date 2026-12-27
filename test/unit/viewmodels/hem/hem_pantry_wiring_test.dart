/// BUT-2638: Hem as the app builds it, with a pantry stored the way the app
/// stores it: a Swedish name and a registry id that differs from it.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/dish_portions.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';
import 'package:butlery/viewmodels/menu/portion_household_reader.dart';

import '../../../infrastructure/builders/recipe_builder.dart';
import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/helpers/own_preferences_stub.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/pantry_rows.dart';

const _uid = 'test_user';

// Friday 10 July 2026: the day rotation over three recipes picks the second.
final _day = DateTime(2026, 7, 10, 18);

class _Plans extends Mock implements WeeklyMenuPlanService {
  final saves = StreamController<void>.broadcast();

  @override
  Stream<void> get savedOrWritten => saves.stream;
}

class _Pantry extends Mock implements PantryService {}

class _Reader extends Mock implements PortionHouseholdReader {}

class _Permissions extends Mock implements PermissionService {}

Recipe _recipe(String id, String line, String cleanedName) {
  final recipe =
      (RecipeBuilder()
            ..id = id
            ..title = 'Recept $id'
            ..ingredients = [line])
          .build();
  recipe.core.ingredientsNormalized = [cleanedName];
  return recipe;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Pantry pantry;
  late _Plans plans;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();
    prod.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(DateTime(2026));
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    prod.ServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    final users = MockUserService();
    stubOwnPreferences(
      users,
      UserAllergenPreferences.none,
      uid: _uid,
      useHouseholdAllergens: false,
    );
    final recipes = MockFactory.createUnifiedRecipeService()
      ..setRecipeState(
        recipes: [
          _recipe('flour', '2 dl vetemjöl', 'vetemjöl'),
          _recipe('milk', '5 dl mjölk', 'mjölk'),
          _recipe('mushroom', '400 g svamp', 'svamp'),
        ],
        currentUserId: _uid,
        currentUserDisplayName: 'T',
        isInitialized: true,
        isLoading: false,
        error: null,
      );
    plans = _Plans();
    when(() => plans.readWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(
        plan: WeeklyMenuPlan.empty(userId: _uid, date: _day),
        readFailed: false,
      ),
    );
    final permissions = _Permissions();
    when(() => permissions.currentUserId).thenReturn(_uid);
    pantry = _Pantry();
    TestServiceLocator.registerMock<UserService>(users);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);
    TestServiceLocator.registerMock<WeeklyMenuPlanService>(plans);
    TestServiceLocator.registerMock<PermissionService>(permissions);
    TestServiceLocator.registerMock<PantryService>(pantry);
  });

  Future<HemHero?> shown(List<PantryItem> atHome) async {
    when(() => pantry.getAll(_uid)).thenAnswer((_) async => atHome);
    final vm = HemViewModel.fromServices();
    addTearDown(vm.dispose);
    await withClock(Clock.fixed(_day), vm.load);
    return vm.hero;
  }

  test('a week saved elsewhere is read again', () async {
    await shown(const []);
    clearInteractions(plans);

    plans.saves.add(null);
    await Future<void>.delayed(const Duration(milliseconds: 1300));

    verify(() => plans.readWeek(any())).called(1);
  });

  test('what expires soon is suggested first and is "allt i skafferiet", '
      'for one pantry read', () async {
    expect((await shown(const []))?.recipe?.id, 'milk', reason: 'premise');
    clearInteractions(pantry);

    final hero = await shown([
      pantryRow(
        'svamp',
        ingredientId: 'champinjon_raw',
        expiry: DateTime(2026, 7, 11, 12),
      ),
    ]);

    expect(hero?.recipe?.id, 'mushroom');
    expect(hero?.allInPantry, isTrue);
    verify(() => pantry.getAll(_uid)).called(1);
  });

  test('a planned dish with a swapped row is "allt i skafferiet" for the '
      'substitute, not for what the recipe says', () async {
    final plan = WeeklyMenuPlan.empty(userId: _uid, date: _day).copyWith(
      entries: [
        WeeklyMenuPlanEntry(
          id: 'e1',
          day: DayOfWeek.fri,
          slot: MealSlot.middag,
          recipeId: 'milk',
          recipeTitle: 'Recept milk',
          variants: [
            EntryVariant(
              kind: EntryVariantKind.swap,
              ingredientIndex: 0,
              lineHash: LineChoices.hashOf('5 dl mjölk'),
              chosen: '5 dl havredryck',
            ),
          ],
        ),
      ],
    );
    when(() => plans.readWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
    );

    // Dated against the day Hem is asked on.
    PantryItem atHome(String name) =>
        pantryRow(name, expiry: DateTime(2026, 7, 20));

    final withSubstitute = await shown([atHome('havredryck')]);
    expect(withSubstitute?.recipe?.id, 'milk', reason: 'premise: planned');
    expect(withSubstitute?.allInPantry, isTrue);
    expect((await shown([atHome('mjölk')]))?.allInPantry, isFalse);
  });

  test('a swap on one portion asks the registered reader about the week, and '
      'an unread household is never "allt i skafferiet"', () async {
    final plan = WeeklyMenuPlan.empty(userId: _uid, date: _day).copyWith(
      entries: [
        WeeklyMenuPlanEntry(
          id: 'e1',
          day: DayOfWeek.fri,
          slot: MealSlot.middag,
          recipeId: 'milk',
          recipeTitle: 'Recept milk',
          variants: [
            EntryVariant(
              kind: EntryVariantKind.portionSwap,
              ingredientIndex: 0,
              lineHash: LineChoices.hashOf('5 dl mjölk'),
              chosen: '5 dl havredryck',
              reasonKey: 'mjölk',
            ),
          ],
        ),
      ],
    );
    when(() => plans.readWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
    );
    registerFallbackValue(plan);
    final reader = _Reader();
    PortionHousehold? home;
    when(() => reader.forPlan(any())).thenAnswer((_) async => home);
    TestServiceLocator.registerMock<PortionHouseholdReader>(reader);
    final stock = [
      for (final name in ['mjölk', 'havredryck'])
        pantryRow(name, expiry: DateTime(2026, 7, 20)),
    ];

    expect((await shown(stock))?.allInPantry, isFalse);
    verify(() => reader.forPlan(plan)).called(greaterThan(0));

    home = PortionHousehold.off;
    expect((await shown(stock))?.allInPantry, isTrue, reason: 'control');
  });
}
