/// BUT-2540: a saved week whose middag was leftovers on a later evening. The
/// evening is judged when the template is used, for those who eat then.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/week_template_entry.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/week_template_apply.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/week_template_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_allergen_marks.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/own_recipes_only.dart';
import 'leftover_dinner_vm_harness.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

class _FakePlan extends Fake implements WeeklyMenuPlan {}

const _wed = DayOfWeek.wed;
const _fill = WeekTemplateApplyMode.fillEmpty;

const _template = [
  WeekTemplateEntry(
    day: DayOfWeek.mon,
    slot: MealSlot.middag,
    recipeId: 'stew',
    recipeTitle: 'Linsgryta',
    leftoverDay: _wed,
  ),
];

void main() {
  late _MockRepo repo;
  late WeeklyMenuPlanService service;
  WeeklyMenuPlan? stored;
  late WeeklyMenuPlanViewModel calendar;

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    registerFallbackValue(_FakePlan());
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    stored = null;
    repo = _MockRepo();
    final users = _MockUserService();
    when(() => users.currentUserProfile).thenReturn(
      UserProfile(
        uid: 'u',
        displayName: 'Test',
        email: 't@example.com',
        joinedAt: DateTime(2026),
        lastActiveAt: DateTime(2026),
      ),
    );
    when(() => repo.save(any())).thenAnswer((i) async {
      stored = i.positionalArguments.single as WeeklyMenuPlan;
    });
    when(
      () => repo.fetchForWeek(
        userId: any(named: 'userId'),
        weekStart: any(named: 'weekStart'),
      ),
    ).thenAnswer((_) async => stored);
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: 'u');
    service = WeeklyMenuPlanService(repository: repo, userService: users);
  });

  tearDown(() => service.onDispose());

  Future<WeekTemplateViewModel> previewed({
    Recipe? recipe,
    MealAllergenScope? scope,
    bool on = true,
    bool wanted = true,
    Map<String, Set<String>> disliked = const {},
  }) async {
    final recipes = _MockRecipes();
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.getRecipeById(any())).thenReturn(null);
    when(() => recipes.getRecipeById('stew')).thenReturn(recipe ?? stew);
    calendar = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
      readDislikes: () async => const {},
    );
    final vm = WeekTemplateViewModel(
      calendar: calendar,
      weekService: service,
      recipes: recipes,
      currentUserId: () => 'u',
      allergenScope: (_) async =>
          scope ?? MealAllergenScope(household: avoidsNothing),
      readDislikes: () async => disliked,
      leftoverDinnersOn: () => on,
      wantsLeftoverDinners: () async => wanted,
      householdSize: (_) => 2,
    );
    addTearDown(vm.dispose);
    addTearDown(calendar.dispose);
    await vm.preview(_template, leftoverMon);
    return vm;
  }

  test('the preview shows the evening, the week gets it, and undo takes both '
      'away', () async {
    final vm = await previewed();

    final shown = vm.leftoverEveningsFor(_fill).single;
    expect(shown.day, _wed);
    expect(shown.title, 'Linsgryta');
    expect(shown.verdict, LunchboxVerdict.safe);

    final result = await vm.apply(_fill);
    final box = stored!.leftoverEvenings[_wed]!;
    expect(box.fromDay, DayOfWeek.mon);
    expect(box.portions, 2);
    expect(box.dinner, LeftoverDinner.suggested);

    expect(await vm.undo(result!), isTrue);
    expect(stored!.entries, isEmpty);
    expect(stored!.lunchboxes, isEmpty);
  });

  Future<void> expectNoEvening(WeekTemplateViewModel vm) async {
    expect(vm.leftoverEveningsFor(_fill), isEmpty);
    await vm.apply(_fill);
    expect(stored!.entries.single.recipeId, 'stew');
    expect(stored!.lunchboxes, isEmpty);
  }

  test('a dish someone eating that evening avoids leaves it open', () async {
    await expectNoEvening(
      await previewed(
        recipe: dish('stew', 'Linsgryta', gluten: TriState.contains),
        scope: MealAllergenScope(
          household: avoidsNothing,
          byMeal: {(_wed, MealSlot.middag): avoidsGluten},
        ),
      ),
    );
  });

  test('allergens nobody could read leave it open', () async {
    await expectNoEvening(
      await previewed(
        scope: MealAllergenScope(household: avoidsNothing, isComplete: false),
      ),
    );
  });

  test('a week changed after the preview gets none: other people may be home '
      'then', () async {
    final vm = await previewed();
    await calendar.assignRecipe(
      recipe: soup,
      day: DayOfWeek.fri,
      slot: MealSlot.middag,
    );

    await vm.apply(_fill);

    expect(stored!.entries, hasLength(2));
    expect(stored!.lunchboxes, isEmpty);
  });

  test('turned off by the flag or in the usual week leaves it open', () async {
    await expectNoEvening(await previewed(on: false));
    stored = null;
    await expectNoEvening(await previewed(wanted: false));
  });
}
