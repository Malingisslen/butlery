/// BUT-2490: [WeeklyMenuPlanViewModel.isFixedDayBroken] answers for a dish on
/// the week on screen from the saved fixed days: a nut dish on a "utan
/// nötter" day is marked, a free dish and an unwired view model are not.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/own_recipes_only.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

class _FakeWeeklyMenuPlan extends Fake implements WeeklyMenuPlan {}

_MockRecipes _quietRecipes() {
  final recipes = _MockRecipes();
  when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
  return recipes;
}

UserProfile _profile(String uid) => UserProfile(
  uid: uid,
  displayName: 'Test',
  email: 't@example.com',
  joinedAt: DateTime(2026, 1, 1),
  lastActiveAt: DateTime(2026, 1, 1),
);

Recipe _dish(String id, {required TriState nuts}) {
  final base = RecipeFactory.build(id: id, title: id, mealType: 'middag');
  return Recipe(
    core: base.core.copyWith(
      tagResult: TagResult(
        tags: const {},
        allergenStatus: {'nötter': nuts},
        dietaryStatus: const {},
        coverage: 1.0,
        generatedAt: DateTime(2026),
        generatorVersion: kTagGeneratorVersion,
      ),
    ),
    type: base.type,
  );
}

void main() {
  final mon = DateTime(2026, 4, 6);
  final nutDish = _dish('nutdish', nuts: TriState.contains);
  final soup = _dish('soup', nuts: TriState.free);
  final entries = [
    WeeklyMenuPlanEntry.create(
      day: DayOfWeek.mon,
      slot: MealSlot.middag,
      recipeId: 'nutdish',
      recipeTitle: 'nutdish',
    ),
    WeeklyMenuPlanEntry.create(
      day: DayOfWeek.tue,
      slot: MealSlot.middag,
      recipeId: 'nutdish',
      recipeTitle: 'nutdish',
    ),
  ];
  final soupEntry = WeeklyMenuPlanEntry.create(
    day: DayOfWeek.mon,
    slot: MealSlot.lunch,
    recipeId: 'soup',
    recipeTitle: 'soup',
  );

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
    when(() => userService.currentUserProfile).thenReturn(_profile('u'));
    when(() => repo.save(any())).thenAnswer((_) async {});
    when(
      () => repo.fetchForWeek(
        userId: any(named: 'userId'),
        weekStart: any(named: 'weekStart'),
      ),
    ).thenAnswer(
      (_) async => WeeklyMenuPlan.empty(
        userId: 'u',
        date: mon,
      ).copyWith(entries: [...entries, soupEntry]),
    );
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: 'u');
    service = WeeklyMenuPlanService(repository: repo, userService: userService);
  });

  tearDown(() => service.onDispose());

  Future<WeeklyMenuPlanViewModel> loaded({required bool wired}) async {
    final recipes = _quietRecipes();
    when(() => recipes.getRecipeById('nutdish')).thenReturn(nutDish);
    when(() => recipes.getRecipeById('soup')).thenReturn(soup);
    final vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
      readDislikes: () async => const {},
      fixedDayRules: wired
          ? () => [
              RecurringDayRule(
                day: DayOfWeek.mon,
                meal: MealSlot.middag,
                text: 'utan nötter',
              ),
              RecurringDayRule(
                day: DayOfWeek.mon,
                meal: MealSlot.lunch,
                text: 'utan nötter',
              ),
            ]
          : null,
      fixedDayLexicon: wired ? () => const CodeLexiconProvider().load() : null,
    );
    addTearDown(vm.dispose);
    await vm.loadWeek(mon);
    await Future<void>.delayed(Duration.zero);
    return vm;
  }

  test('a nut dish on a no-nuts day is marked; the same dish on a day with '
      'no rule and a free dish on a no-nuts day are not', () async {
    final vm = await loaded(wired: true);
    expect(vm.isFixedDayBroken(vm.plan!.entries[0].id), isTrue);
    expect(vm.isFixedDayBroken(vm.plan!.entries[1].id), isFalse);
    expect(vm.isFixedDayBroken(soupEntry.id), isFalse);
  });

  test('control: without the fixed days wired nothing is marked', () async {
    final vm = await loaded(wired: false);
    expect(vm.isFixedDayBroken(vm.plan!.entries[0].id), isFalse);
  });
}
