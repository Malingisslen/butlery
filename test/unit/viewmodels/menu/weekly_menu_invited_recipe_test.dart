/// BUT-2660: an invited recipe on the week the person has open. On their own
/// week it is a dish like any other. A household's week gets none from a
/// suggestion; one put there by hand stands under its owner's name, so the
/// other members are told whose it is and nobody is taken for its owner.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/own_preferences_stub.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/invited_recipes.dart';
import '../../services/menu/household_week_merge_fixtures.dart';

class _MockService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();

  @override
  Stream<String?> get weekWrites => const Stream.empty();

  @override
  Stream<LateWeekConflict> get lateConflicts => const Stream.empty();
}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

class _MockPlans extends Mock implements WeeklyMenuPlanRepository {}

class _FakePlan extends Fake implements WeeklyMenuPlan {}

final _monday = DateTime(2026, 12, 7);

void main() {
  late _MockService service;
  late MockUnifiedRecipeService recipes;
  late WeeklyMenuPlanViewModel vm;

  final own = RecipeFactory.build(id: 'own', title: 'Pannkakor');
  final invited = invitedRecipe('r1', title: 'Annas lasagne');
  final dish = mergeDish('e1', DayOfWeek.thu, MealSlot.middag, 'r1');
  final ownDish = mergeDish('e2', DayOfWeek.fri, MealSlot.middag, 'own');
  final householdWeek = mergeWeek([dish, ownDish]);
  final ownWeek = WeeklyMenuPlan.empty(
    userId: mergeMe,
    date: _monday,
  ).copyWith(entries: [dish, ownDish]);

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(_FakePlan());
    registerFallbackValue(DateTime(2026));
  });

  Future<void> open(WeeklyMenuPlan week) async {
    when(() => service.readWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(plan: week, readFailed: false),
    );
    await vm.loadWeek(_monday);
    expect(vm.plan, isNotNull);
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    service = _MockService();
    when(() => service.overflowTrayOwnerId).thenReturn('hh1');
    recipes = MockUnifiedRecipeService()
      ..setRecipeState(
        recipes: [own],
        currentUserId: mergeMe,
        isInitialized: true,
      )
      ..setLibraryRecipes([own, invited]);
    vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
    );
    addTearDown(vm.dispose);
  });

  test('their own week may be filled from the invited recipes too', () async {
    await open(ownWeek);
    expect(vm.weekLibrary.map((r) => r.id), ['own', 'r1']);
    expect(vm.invitedOwnerIdOf(dish), isNull);
  });

  test('the household\'s week may not, and names who invited the person to '
      'one already there', () async {
    await open(householdWeek);
    expect(vm.weekLibrary.map((r) => r.id), ['own']);
    expect(vm.invitedOwnerIdOf(dish), 'anna');
    expect(vm.invitedOwnerIdOf(ownDish), isNull);
  });

  group('a suggestion placed on', () {
    Future<List<Recipe>> placed(WeeklyMenuPlan week) => withClock(
      Clock.fixed(DateTime(2026, 12, 7, 12)),
      () async {
        await open(week);
        final sent = <Map<String, List<Recipe>>>[];
        when(
          () => service.distributeFromGeneratedMenu(
            generated: any(named: 'generated'),
            weekStart: any(named: 'weekStart'),
            existing: any(named: 'existing'),
            now: any(named: 'now'),
            dayPins: any(named: 'dayPins'),
          ),
        ).thenAnswer((call) {
          sent.add(
            call.namedArguments[#generated] as Map<String, List<Recipe>>,
          );
          return WeeklyMenuDistributionResult(plan: week, overflow: const []);
        });
        await vm.applyGeneratedMenu({
          'middag': [own, invited],
        });
        return sent.single['middag']!;
      },
    );

    test('the person\'s own week keeps the invited dish', () async {
      expect(await placed(ownWeek), [own, invited]);
    });

    test('the household\'s week loses it', () async {
      expect(await placed(householdWeek), [own]);
    });
  });

  group('swapping a dish for the invited recipe', () {
    late WeeklyMenuPlanService real;

    setUp(() {
      final users = MockUserService();
      stubOwnPreferences(users, UserAllergenPreferences.defaults, uid: mergeMe);
      real = WeeklyMenuPlanService(
        repository: _MockPlans(),
        userService: users,
        recipeById: recipes.libraryRecipeById,
      );
    });

    String? ownerAfter(
      WeeklyMenuPlan week, {
      required WeeklyMenuPlanEntry swapped,
      required String to,
    }) => real
        .replaceEntryRecipe(
          plan: week,
          entryId: swapped.id,
          recipeId: to,
          recipeTitle: to,
        )
        .entries
        .firstWhere((e) => e.id == swapped.id)
        .recipeOwnerId;

    test('names its owner on the household\'s week', () {
      expect(ownerAfter(householdWeek, swapped: ownDish, to: 'r1'), 'anna');
      expect(ownerAfter(householdWeek, swapped: dish, to: 'own'), mergeMe);
    });

    test('names nobody on the person\'s own', () {
      expect(ownerAfter(ownWeek, swapped: ownDish, to: 'r1'), isNull);
    });
  });
}
