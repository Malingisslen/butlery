/// Hushållet del 6b: the dish wish service the app resolves follows the
/// registered week service, so a saved household week deletes the known
/// wishes whose dish stands in it; a person's own week deletes none.
library;

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/modules/content_module.dart';
import 'package:butlery/models/household_dish_wish.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/household_dish_wish_repository.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/family/household_dish_wish_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';

import '../../../../infrastructure/di/test_service_locator.dart';
import '../../../../infrastructure/mocks/production_mocks.dart';
import '../../../../test_support/base_unit_test.dart';
import '../../../../test_support/own_recipes_only.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockWishRepo extends Mock implements HouseholdDishWishRepository {}

class _MockUserService extends Mock implements UserService {}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

class _FakeWeeklyMenuPlan extends Fake implements WeeklyMenuPlan {}

WeeklyMenuPlan _week({String? householdId}) => WeeklyMenuPlan(
  id: '${householdId ?? 'u'}_2026-W15',
  userId: householdId ?? 'u',
  householdId: householdId,
  weekStartDate: DateTime(2026, 4, 6),
  entries: const [
    WeeklyMenuPlanEntry(
      id: 'e1',
      day: DayOfWeek.mon,
      slot: MealSlot.middag,
      recipeId: 'r1',
      recipeTitle: 'R1',
      recipeOwnerId: 'u',
    ),
  ],
  createdAt: DateTime(2026, 4, 1),
  updatedAt: DateTime(2026, 4, 1),
);

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    registerFallbackValue(_FakeWeeklyMenuPlan());
    registerFallbackValue(<String>[]);
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  test('a saved household week deletes its standing wish; an own week '
      'deletes none', () async {
    // The base service's auth pre-flight reads the registered repository.
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: 'u');
    SharedPreferences.setMockInitialValues({});
    final container = GetIt.asNewInstance();
    addTearDown(container.reset);
    await ContentModule().configure(container);

    final repo = _MockRepo();
    when(() => repo.save(any())).thenAnswer((_) async {});
    final users = _MockUserService();
    when(() => users.currentUserProfile).thenReturn(
      UserProfile(
        uid: 'u',
        displayName: 'Test',
        email: 't@example.com',
        joinedAt: DateTime(2026, 1, 1),
        lastActiveAt: DateTime(2026, 1, 1),
      ),
    );
    final wishRepo = _MockWishRepo();
    when(() => wishRepo.list('hh1')).thenAnswer(
      (_) async => [
        HouseholdDishWish(
          id: 'u_r1',
          recipeId: 'r1',
          recipeOwnerId: 'u',
          recipeTitle: 'R1',
          votedInBy: const ['bob'],
          createdAt: DateTime(2026, 4, 2),
        ),
      ],
    );
    when(() => wishRepo.deleteWishes(any(), any())).thenAnswer((_) async {});
    container
      ..allowReassignment = true
      ..registerSingleton<WeeklyMenuPlanRepository>(repo)
      ..registerSingleton<UserService>(users)
      ..registerSingleton<UnifiedRecipeService>(_MockRecipes())
      ..registerSingleton<MenuShoppingListGenerator>(_MockShopping())
      ..registerSingleton<HouseholdDishWishRepository>(wishRepo);

    WeeklyMenuPlan before(String? householdId) =>
        _week(householdId: householdId).copyWith(entries: const []);
    WeeklyMenuPlan? stored;
    when(
      () => repo.fetchForWeek(
        userId: any(named: 'userId'),
        weekStart: any(named: 'weekStart'),
      ),
    ).thenAnswer((_) async => stored);

    fakeAsync((async) {
      container<HouseholdDishWishService>().list('hh1');
      final weeks = container<WeeklyMenuPlanService>();
      async.flushMicrotasks();

      void saveDishIn(String? householdId) {
        final week = stored = before(householdId).nextRevision();
        weeks.readWeek(DateTime(2026, 4, 6));
        async.flushMicrotasks();
        weeks.saveRevision(
          week.copyWith(entries: _week().entries).nextRevision(),
        );
        async.elapse(const Duration(minutes: 1));
      }

      saveDishIn(null);
      verifyNever(() => wishRepo.deleteWishes(any(), any()));

      saveDishIn('hh1');
      final ids =
          verify(
                () => wishRepo.deleteWishes('hh1', captureAny()),
              ).captured.single
              as Iterable<String>;
      expect(ids.toSet(), {'u_r1'});
    }, initialTime: DateTime(2026, 4, 6));
  });
}
