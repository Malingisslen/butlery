/// BUT-2540: an evening of leftovers follows a copied week only when its
/// middag was copied and it holds for those who eat in the week copied into.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/leftover_dinner_rules.dart';
import 'package:butlery/services/menu/leftover_evening_copy.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/user_service.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import 'leftover_dinner_fixtures.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

class _FakePlan extends Fake implements WeeklyMenuPlan {}

const _mon = DayOfWeek.mon;
const _tue = DayOfWeek.tue;
const _wed = DayOfWeek.wed;

final _next = leftoverMonday.add(const Duration(days: 7));

void main() {
  final recipes = {
    'stew': leftoverRecipe('stew', 'Linsgryta'),
    'soup': leftoverRecipe('soup', 'Linssoppa'),
    'fish': leftoverRecipe('fish', 'Stekt fisk'),
  };
  final source = leftoverWeek(
    middagar: {_mon: 'stew', _tue: 'soup'},
    boxes: {middagAt(_wed): eveningFrom(_mon)},
  );

  late _MockRepo repo;
  late WeeklyMenuPlanService service;
  late Map<DateTime, WeeklyMenuPlan> weeks;

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    registerFallbackValue(_FakePlan());
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    weeks = {leftoverMonday: source};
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
      final plan = i.positionalArguments.single as WeeklyMenuPlan;
      weeks[plan.weekStartDate] = plan;
    });
    when(
      () => repo.fetchForWeek(
        userId: any(named: 'userId'),
        weekStart: any(named: 'weekStart'),
      ),
    ).thenAnswer((i) async => weeks[i.namedArguments[#weekStart]]);
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: 'u');
    service = WeeklyMenuPlanService(repository: repo, userService: users);
  });

  tearDown(() => service.onDispose());

  Future<WeeklyMenuPlan> copied({
    Future<LeftoverDinnerRules?> Function(WeeklyMenuPlan week)? rules,
  }) async {
    final count = await service.copyWeek(
      fromWeekStart: leftoverMonday,
      toWeekStart: _next,
      leftoverRules: rules,
    );
    expect(count, greaterThan(0));
    return weeks[_next]!;
  }

  WeeklyMenuPlan target(DayOfWeek day, String recipeId) => WeeklyMenuPlan(
    id: 'u_2026-W16',
    userId: 'u',
    weekStartDate: _next,
    entries: [middagOf(day, recipeId)],
    createdAt: _next,
    updatedAt: _next,
  );

  test('the evening follows, and is judged for the week copied into', () async {
    final asked = <DateTime>[];

    final week = await copied(
      rules: (week) async {
        asked.add(week.weekStartDate);
        return leftoverRules(recipes, householdSize: 1);
      },
    );

    expect(asked, [_next]);
    final box = week.leftoverEvenings[_wed]!;
    expect(box.fromDay, _mon);
    expect(box.portions, 1, reason: 'those eating next week');
    expect(box.dinner, LeftoverDinner.suggested);
    expect(source.leftoverEvenings[_wed]!.portions, 2);
  });

  test('a dish that is not safe that evening leaves it open', () async {
    final week = await copied(
      rules: (_) async => leftoverRules(recipes, safe: (_, day) => day != _wed),
    );

    expect(week.lunchboxes, isEmpty);
    expect(week.entries, hasLength(2));
  });

  test('without rules, or when they cannot be read, the week is copied '
      'without the evening', () async {
    for (final rules in [
      null,
      (WeeklyMenuPlan _) async => null,
      (WeeklyMenuPlan _) async => throw StateError('household unreadable'),
    ]) {
      weeks.remove(_next);
      final week = await copied(rules: rules);

      expect(week.lunchboxes, isEmpty);
      expect(week.entries, hasLength(2));
    }
  });

  test('a middag that stood there already gives no evening', () async {
    weeks[_next] = target(_mon, 'stew');

    final week = await copied(rules: (_) async => leftoverRules(recipes));

    expect(week.lunchboxes, isEmpty);
  });

  test('a day with a dish of its own keeps it', () async {
    weeks[_next] = target(_wed, 'fish');

    final week = await copied(rules: (_) async => leftoverRules(recipes));

    expect(week.lunchboxes, isEmpty);
    expect(week.entryAt(_wed, MealSlot.middag)!.recipeId, 'fish');
  });

  group('place', () {
    WeeklyMenuPlan placed(
      WeeklyMenuPlan week,
      List<WantedEvening> wanted,
    ) => LeftoverEveningCopy.place(
      week,
      wanted,
      rules: leftoverRules(recipes),
    );
    const wanted = [(day: _wed, dishId: 'e-mon', asked: false)];

    test('puts the evening on a free day', () {
      final week = leftoverWeek(middagar: {_mon: 'stew'});

      expect(placed(week, wanted).leftoverEvenings.keys, [_wed]);
    });

    test('not beside another evening of leftovers', () {
      final week = leftoverWeek(
        middagar: {_mon: 'stew', _tue: 'soup'},
        boxes: {middagAt(DayOfWeek.thu): eveningFrom(_tue)},
      );

      expect(placed(week, wanted), same(week));
    });

    test('not a second evening of the same dish', () {
      final week = leftoverWeek(
        middagar: {_mon: 'stew'},
        boxes: {middagAt(DayOfWeek.thu): eveningFrom(_mon)},
      );

      expect(
        placed(week, const [
          (day: _tue, dishId: 'e-mon', asked: false),
        ]).leftoverEvenings.keys,
        [DayOfWeek.thu],
      );
    });

    test('not for a dish that does not reheat', () {
      final week = leftoverWeek(middagar: {_mon: 'fish'});

      expect(placed(week, wanted), same(week));
    });
  });
}
