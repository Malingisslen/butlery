// Hushållet del 5b, Vägval B: "Min resa" reads and saves the person's own
// week (`weekly_menu_plans`) through the one router, whatever household the
// scope names. The router is real; its two stores are recording fakes, so
// the assertions name the store each call reached.

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/repositories/week_plan_router.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/user_service.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../test_support/base_unit_test.dart';
import 'fake_week_plan_watcher.dart';

class _Store implements WeeklyMenuPlanRepository {
  _Store(this.name);

  final String name;
  final calls = <String>[];
  WeeklyMenuPlan? stored;

  @override
  Future<WeeklyMenuPlan?> fetchForWeek({
    required String userId,
    required DateTime weekStart,
  }) async {
    calls.add('fetch:$userId');
    return stored;
  }

  @override
  Future<void> save(WeeklyMenuPlan plan) async => calls.add('save:${plan.id}');

  @override
  Future<void> saveWithMealBoxTakes(
    WeeklyMenuPlan plan,
    List<MealBoxTake> takes,
  ) async => calls.add('saveTakes:${plan.id}');

  @override
  Future<int> removeRecipeFromAllPlans({
    required String userId,
    required String recipeId,
  }) async => 0;

  @override
  Future<int> deleteAllByUser(String userId) async => 0;

  @override
  Future<List<Map<String, dynamic>>> exportAllByUser(
    String userId, {
    int maxDocuments = 260,
  }) async => const [];
}

class _MockUserService extends Mock implements UserService {}

void main() {
  const uid = 'erik';
  const hid = 'hh1';
  final monday = DateTime(2026, 12, 21);

  late _Store personal;
  late _Store household;
  late FakeWeekPlanWatcher watcher;
  late int resolveCalls;
  late WeekPlanRouter router;

  setUp(() {
    personal = _Store('personal');
    household = _Store('household')
      ..stored = WeeklyMenuPlan.emptyHousehold(householdId: hid, date: monday);
    watcher = FakeWeekPlanWatcher();
    resolveCalls = 0;
    router = WeekPlanRouter(
      personal: personal,
      household: household,
      householdWatcher: watcher,
      scope: HouseholdWeekScope(
        enabled: () => true,
        resolve: (_) async {
          resolveCalls++;
          return hid;
        },
      ),
    );
  });

  group('WeekPlanRouter own scope', () {
    test('reads the own week while the household week is active', () async {
      // Premise: the scope names the household, so a plain read goes there.
      final shared = await router.fetchForWeek(userId: uid, weekStart: monday);
      expect(shared?.householdId, hid);
      expect(household.calls, ['fetch:$hid']);

      final own = await router.fetchOwnWeek(userId: uid, weekStart: monday);

      expect(personal.calls, ['fetch:$uid']);
      expect(household.calls, ['fetch:$hid'], reason: 'no household read');
      // No stored own week: nothing comes back stamped with the household.
      expect(own, isNull);
    });

    test('asks nothing of the scope and leaves the listener alone', () async {
      await router.fetchOwnWeek(userId: uid, weekStart: monday);

      expect(resolveCalls, 0);
      expect(watcher.calls, isEmpty);
    });

    test('a stored own week comes back as it is stored', () async {
      personal.stored = WeeklyMenuPlan.empty(userId: uid, date: monday);

      final own = await router.fetchOwnWeek(userId: uid, weekStart: monday);

      expect(own?.householdId, isNull);
      expect(own?.userId, uid);
    });

    test('saving the own week goes to the person\'s own weeks', () async {
      final own = WeeklyMenuPlan.empty(userId: uid, date: monday);

      await router.save(own);
      await router.saveWithMealBoxTakes(own, const []);

      expect(personal.calls, ['save:${own.id}', 'saveTakes:${own.id}']);
      expect(household.calls, isEmpty);
    });
  });

  group('WeeklyMenuPlanService.readOwnWeek through the router', () {
    late WeeklyMenuPlanService service;

    setUpAll(() async {
      await BaseUnitTest.setupUnitWithProductionLocator();
    });

    tearDownAll(() async {
      await TestServiceLocator.reset();
      await BaseUnitTest.teardownUnit();
    });

    setUp(() {
      (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
          .setAuthState(userId: uid);
      final users = _MockUserService();
      when(() => users.currentUserProfile).thenReturn(
        UserProfile(
          uid: uid,
          displayName: 'Erik',
          email: 'erik@example.com',
          joinedAt: DateTime(2026, 1, 1),
          lastActiveAt: DateTime(2026, 1, 1),
        ),
      );
      service = WeeklyMenuPlanService(repository: router, userService: users);
    });

    test('reads the own week, readWeek the household\'s', () async {
      final own = await service.readOwnWeek(monday);
      final shared = await service.readWeek(monday);

      expect(own.readFailed, isFalse);
      expect(own.plan.householdId, isNull);
      expect(own.plan.userId, uid);
      expect(shared.plan.householdId, hid);
      expect(personal.calls, ['fetch:$uid']);
      expect(household.calls, ['fetch:$hid']);
    });

    test('the own week read there is saved to the own weeks', () async {
      final own = (await service.readOwnWeek(monday)).plan;

      await service.saveRevision(own.nextRevision());

      expect(personal.calls.last, 'save:${own.id}');
      expect(household.calls, isNot(contains(startsWith('save'))));
    });
  });
}
