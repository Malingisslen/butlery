/// BUT-2725: the week is drawn before the household is read, with a swap on one
/// portion shown as somebody's. The answer must reach the screen, also when it
/// is that nobody gets a swap.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/dish_portions.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/portion_household_reader.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/own_recipes_only.dart';

class _Plans extends Mock implements WeeklyMenuPlanRepository {}

class _User extends Mock implements UserService {}

class _Recipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _Shopping extends Mock implements MenuShoppingListGenerator {}

class _Reader extends Mock implements PortionHouseholdReader {}

const _row = '600 g falukorv';
final _monday = DateTime(2100, 1, 4);

final _swap = EntryVariant(
  ingredientIndex: 0,
  lineHash: LineChoices.hashOf(_row),
  chosen: '600 g vegetarisk korv',
  kind: EntryVariantKind.portionSwap,
  reasonKey: 'vegetarisk',
);

PortionHousehold _home(String name) => PortionHousehold(
  on: true,
  readAt: DateTime(2100),
  eaters: [
    PortionEater(
      memberId: 'elsa',
      allergens: const {},
      diets: const {'vegetarisk'},
      name: name,
    ),
  ],
  people: const {
    'malin': UserAllergenPreferences.none,
    'elsa': UserAllergenPreferences.none,
  },
);

void main() {
  late _Reader reader;
  late WeeklyMenuPlanViewModel vm;
  late Completer<PortionHousehold?> answer;
  PortionHousehold? known;
  var redrawn = 0;
  var scopes = 0;

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    registerFallbackValue(WeeklyMenuPlan.empty(userId: 'u', date: _monday));
  });
  tearDownAll(BaseUnitTest.teardownUnit);

  /// The week on screen with the household still to be read.
  Future<void> open({
    List<EntryVariant>? variants,
    WeeklyMenuPlan Function(WeeklyMenuPlan)? shape,
  }) async {
    final plans = _Plans();
    when(
      () => plans.fetchForWeek(
        userId: any(named: 'userId'),
        weekStart: any(named: 'weekStart'),
      ),
    ).thenAnswer((_) async {
      final week = WeeklyMenuPlan.empty(userId: 'u', date: _monday).copyWith(
        entries: [
          WeeklyMenuPlanEntry(
            id: 'e1',
            day: DayOfWeek.mon,
            slot: MealSlot.middag,
            recipeId: 'd1',
            recipeTitle: 'Korv',
            variants: variants ?? [_swap],
          ),
        ],
      );
      return shape?.call(week) ?? week;
    });
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: 'u');
    final user = _User();
    when(() => user.currentUserProfile).thenReturn(
      UserProfile(
        uid: 'u',
        displayName: 'Test',
        email: 't@example.com',
        joinedAt: DateTime(2026),
        lastActiveAt: DateTime(2026),
      ),
    );
    final recipes = _Recipes();
    final Recipe dish = RecipeFactory.build(
      id: 'd1',
      title: 'Korv',
      portions: 4,
      ingredients: const [_row],
    );
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.getRecipeById(any())).thenReturn(dish);
    reader = _Reader();
    answer = Completer();
    when(() => reader.latest(any())).thenAnswer((_) => known);
    when(() => reader.isOn).thenReturn(false);
    when(() => reader.forPlan(any())).thenAnswer((_) => answer.future);
    final service = WeeklyMenuPlanService(repository: plans, userService: user);
    addTearDown(service.onDispose);
    scopes = 0;
    vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _Shopping(),
      readDislikes: () async => const {},
      allergenScope: (_) async {
        scopes++;
        return MealAllergenScope(household: UserAllergenPreferences.none);
      },
      allergenScopeOn: () => false,
      portionHousehold: reader,
    );
    await vm.loadWeek(_monday);
    await pumpEventQueue();
    redrawn = 0;
    scopes = 0;
    vm.addListener(() => redrawn++);
  }

  Future<void> read(PortionHousehold? home) async {
    known = home ?? known;
    answer.complete(home);
    await pumpEventQueue();
  }

  List<EntryVariant> shown() => vm.variantsToShow(vm.plan!.entries.single);

  setUp(() => known = null);

  test('that nobody gets the swap takes it off the screen', () async {
    await open();
    addTearDown(vm.dispose);
    expect(shown().single.share, isNull, reason: 'premise: still shown');

    await read(PortionHousehold.off);

    expect(redrawn, greaterThan(0));
    expect(shown(), isEmpty);
  });

  test('a lunch box cooked with the middag counts, as the shopping list counts '
      'it, so a swap the list buys is shown', () async {
    WeeklyMenuPlan oneEats(WeeklyMenuPlan week) => week.copyWith(
      eaterCounts: {
        DayOfWeek.mon: {MealSlot.middag: 1},
      },
    );
    known = _home('Elsa');
    await open(shape: oneEats);
    expect(shown(), isEmpty, reason: 'premise: one portion, not apart');
    vm.dispose();

    await open(
      shape: (week) => oneEats(week).withLunchbox(
        DayOfWeek.tue,
        const Lunchbox(
          source: LunchboxSource.leftovers,
          fromDay: DayOfWeek.mon,
          portions: 2,
        ),
      ),
    );
    addTearDown(vm.dispose);

    expect(shown().single.share!.names, ['Elsa']);
    expect(shown().single.share!.total, 3);
  });

  test('a week without such a swap is not redrawn for that', () async {
    await open(variants: const []);
    addTearDown(vm.dispose);
    await read(PortionHousehold.off);
    expect(redrawn, 0);
  });

  test('another answer than the one shown redraws and judges the dishes '
      'again', () async {
    known = _home('Elsa');
    await open();
    addTearDown(vm.dispose);
    expect(shown().single.share!.names, ['Elsa']);

    await read(_home('Liv'));

    expect(redrawn, greaterThan(0));
    expect(shown().single.share!.names, ['Liv']);
    expect(scopes, greaterThan(0));
  });

  test('a household that could not be read, or is as before, changes '
      'nothing', () async {
    for (final same in [false, true]) {
      known = _home('Elsa');
      await open();
      await read(same ? known : null);
      expect(redrawn, 0);
      expect(shown().single.share!.names, ['Elsa']);
      vm.dispose();
    }
  });

  test('an answer after the week was closed is dropped', () async {
    await open();
    vm.dispose();
    await read(PortionHousehold.off);
    expect(redrawn, 0);
  });
}
