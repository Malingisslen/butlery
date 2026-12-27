import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/repositories/interfaces/fresh_week_reader.dart';
import 'package:butlery/repositories/interfaces/week_plan_store.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/repositories/week_plan_router.dart';

import 'fake_week_plan_watcher.dart';

class _FakePersonal implements WeeklyMenuPlanRepository {
  final calls = <String>[];
  int removeCount = 2;

  @override
  Future<WeeklyMenuPlan?> fetchForWeek({
    required String userId,
    required DateTime weekStart,
  }) async {
    calls.add('fetch:$userId');
    return WeeklyMenuPlan.empty(userId: userId, date: weekStart);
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
  }) async {
    calls.add('remove:$userId');
    return removeCount;
  }

  @override
  Future<int> deleteAllByUser(String userId) async {
    calls.add('delete:$userId');
    return 3;
  }

  @override
  Future<List<Map<String, dynamic>>> exportAllByUser(
    String userId, {
    int maxDocuments = 260,
  }) async {
    calls.add('export:$userId');
    return const [];
  }
}

class _FreshHousehold extends _FakeHousehold implements FreshWeekReader {
  bool answered = true;

  @override
  Future<FreshWeek> fetchFreshWeek({
    required String userId,
    required DateTime weekStart,
    bool copyOnly = false,
  }) async {
    calls.add(copyOnly ? 'copy:$userId' : 'fresh:$userId');
    _maybeFail();
    return (week: stored, fromServer: answered);
  }
}

class _FreshPersonal extends _FakePersonal implements FreshWeekReader {
  @override
  Future<FreshWeek> fetchFreshWeek({
    required String userId,
    required DateTime weekStart,
    bool copyOnly = false,
  }) async {
    calls.add(copyOnly ? 'copy:$userId' : 'fresh:$userId');
    return (week: null, fromServer: true);
  }
}

class _FakeHousehold implements WeekPlanStore {
  final calls = <String>[];
  WeeklyMenuPlan? stored;
  Object? failure;
  int removeCount = 5;

  void _maybeFail() {
    if (failure != null) throw failure!;
  }

  @override
  Future<WeeklyMenuPlan?> fetchForWeek({
    required String userId,
    required DateTime weekStart,
  }) async {
    calls.add('fetch:$userId');
    _maybeFail();
    return stored;
  }

  @override
  Future<void> save(WeeklyMenuPlan plan) async {
    calls.add('save:${plan.id}');
    _maybeFail();
  }

  @override
  Future<void> saveWithMealBoxTakes(
    WeeklyMenuPlan plan,
    List<MealBoxTake> takes,
  ) async {
    calls.add('saveTakes:${plan.id}');
    _maybeFail();
  }

  @override
  Future<int> removeRecipeFromAllPlans({
    required String userId,
    required String recipeId,
  }) async {
    calls.add('remove:$userId');
    _maybeFail();
    return removeCount;
  }
}

void main() {
  const uid = 'alice';
  const hid = 'hh1';
  // Early February 2026: ISO week 6, so the key must be zero-padded.
  final feb = DateTime(2026, 2, 3);

  late _FakePersonal personal;
  late _FakeHousehold household;
  late bool enabled;
  late int resolveCalls;
  late Future<String?> Function(String) resolver;
  late WeekPlanRouter router;

  setUp(() {
    personal = _FakePersonal();
    household = _FakeHousehold();
    enabled = true;
    resolveCalls = 0;
    resolver = (_) async => hid;
    router = WeekPlanRouter(
      personal: personal,
      household: household,
      scope: HouseholdWeekScope(
        enabled: () => enabled,
        resolve: (u) {
          resolveCalls++;
          return resolver(u);
        },
      ),
    );
  });

  WeeklyMenuPlan personalPlan() => WeeklyMenuPlan.empty(userId: uid, date: feb);
  WeeklyMenuPlan householdPlan() =>
      WeeklyMenuPlan.emptyHousehold(householdId: hid, date: feb);

  group('reads', () {
    test('no household: the person\'s own week, household untouched', () async {
      resolver = (_) async => null;
      final plan = await router.fetchForWeek(userId: uid, weekStart: feb);
      expect(plan!.userId, uid);
      expect(personal.calls, ['fetch:$uid']);
      expect(household.calls, isEmpty);
    });

    test(
      'household: read under the household id, personal untouched',
      () async {
        household.stored = householdPlan();
        final plan = await router.fetchForWeek(userId: uid, weekStart: feb);
        expect(household.calls, ['fetch:$hid']);
        expect(personal.calls, isEmpty);
        expect(plan!.householdId, hid);
      },
    );

    test(
      'an absent household week comes back stamped, zero-padded id',
      () async {
        final plan = await router.fetchForWeek(userId: uid, weekStart: feb);
        expect(plan, isNotNull);
        expect(plan!.householdId, hid);
        expect(plan.userId, hid);
        expect(plan.id, 'hh1_2026-W06');
      },
    );

    test('a scope that cannot be established fails the read', () async {
      resolver = (_) async => throw const HouseholdWeekScopeUnknownException();
      await expectLater(
        router.fetchForWeek(userId: uid, weekStart: feb),
        throwsA(isA<HouseholdWeekScopeUnknownException>()),
      );
      expect(personal.calls, isEmpty);
    });

    test('opening a week four times resolves the scope once', () async {
      for (var i = 0; i < 4; i++) {
        await router.fetchForWeek(userId: uid, weekStart: feb);
      }
      expect(resolveCalls, 1);
      expect(household.calls, hasLength(4));
    });
  });

  group('fresh reads (BUT-2761)', () {
    late _FreshHousehold shared;
    late _FreshPersonal own;
    setUp(() {
      shared = _FreshHousehold();
      own = _FreshPersonal();
      router = WeekPlanRouter(
        personal: own,
        household: shared,
        scope: HouseholdWeekScope(
          enabled: () => enabled,
          resolve: (u) {
            resolveCalls++;
            return resolver(u);
          },
        ),
      );
    });

    test('five recipes opened ask for the household once', () async {
      shared.stored = householdPlan();
      for (var i = 0; i < 5; i++) {
        final read = await router.fetchFreshWeek(userId: uid, weekStart: feb);
        expect(read.week!.householdId, hid);
        expect(read.fromServer, isTrue);
      }
      expect(resolveCalls, 1);
      expect(shared.calls, List.filled(5, 'fresh:$hid'));
      expect(own.calls, isEmpty);
    });

    test(
      'a copy asked for is asked for as one, own week or household',
      () async {
        await router.fetchFreshWeek(
          userId: uid,
          weekStart: feb,
          copyOnly: true,
        );
        expect(shared.calls, ['copy:$hid']);

        resolver = (_) async => null;
        final alone = WeekPlanRouter(
          personal: own,
          household: shared,
          scope: HouseholdWeekScope(enabled: () => true, resolve: resolver),
        );
        await alone.fetchFreshWeek(userId: uid, weekStart: feb, copyOnly: true);
        expect(own.calls, ['copy:$uid']);
      },
    );

    test('a copy is passed on as a copy', () async {
      shared.answered = false;
      final read = await router.fetchFreshWeek(userId: uid, weekStart: feb);
      expect(read.fromServer, isFalse);
    });

    test('an absent household week comes back stamped, read or copy', () async {
      for (final answered in [true, false]) {
        shared.answered = answered;
        final read = await router.fetchFreshWeek(userId: uid, weekStart: feb);
        expect(read.week?.householdId, hid);
        expect(read.week?.userId, hid);
        expect(read.week?.id, 'hh1_2026-W06');
        expect(read.week?.entries, isEmpty);
        expect(read.fromServer, answered);
      }
    });

    test('no household: the person\'s own week', () async {
      resolver = (_) async => null;
      final read = await router.fetchFreshWeek(userId: uid, weekStart: feb);
      expect(read.week, isNull);
      expect(read.fromServer, isTrue);
      expect(own.calls, ['fresh:$uid']);
      expect(shared.calls, isEmpty);
    });

    test('a refused read drops the scope and rethrows', () async {
      shared.failure = PermissionDeniedException('no');
      for (var i = 0; i < 2; i++) {
        await expectLater(
          router.fetchFreshWeek(userId: uid, weekStart: feb),
          throwsA(isA<PermissionDeniedException>()),
        );
      }
      expect(resolveCalls, 2);
    });
  });

  group('saves follow the plan, not the scope', () {
    test(
      'a personal plan goes to personal even when scope names a household',
      () async {
        await router.save(personalPlan());
        await router.saveWithMealBoxTakes(personalPlan(), const []);
        expect(personal.calls, hasLength(2));
        expect(household.calls, isEmpty);
      },
    );

    test('a household plan goes to household even with the flag off', () async {
      enabled = false;
      await router.save(householdPlan());
      await router.saveWithMealBoxTakes(householdPlan(), const []);
      expect(household.calls, hasLength(2));
      expect(personal.calls, isEmpty);
    });
  });

  group('refusals', () {
    PermissionDeniedException denied() =>
        PermissionDeniedException('no', resource: 'weeks');

    test('a refused household read drops the scope and rethrows', () async {
      household.failure = denied();
      await expectLater(
        router.fetchForWeek(userId: uid, weekStart: feb),
        throwsA(isA<PermissionDeniedException>()),
      );
      household.failure = null;
      await router.fetchForWeek(userId: uid, weekStart: feb);
      expect(resolveCalls, 2);
    });

    test('a refused household save drops the scope and rethrows', () async {
      await router.fetchForWeek(userId: uid, weekStart: feb);
      household.failure = denied();
      await expectLater(
        router.save(householdPlan()),
        throwsA(isA<PermissionDeniedException>()),
      );
      await expectLater(
        router.saveWithMealBoxTakes(householdPlan(), const []),
        throwsA(isA<PermissionDeniedException>()),
      );
      household.failure = null;
      await router.fetchForWeek(userId: uid, weekStart: feb);
      expect(resolveCalls, 2);
    });

    test('a conflict is rethrown and keeps the scope', () async {
      await router.fetchForWeek(userId: uid, weekStart: feb);
      household.failure = WeekPlanConflictException(householdPlan());
      await expectLater(
        router.save(householdPlan()),
        throwsA(isA<WeekPlanConflictException>()),
      );
      household.failure = null;
      await router.fetchForWeek(userId: uid, weekStart: feb);
      expect(resolveCalls, 1);
    });
  });

  group('removeRecipeFromAllPlans', () {
    test('sums personal and household counts', () async {
      final n = await router.removeRecipeFromAllPlans(
        userId: uid,
        recipeId: 'r1',
      );
      expect(n, 7);
      expect(household.calls, ['remove:$hid']);
    });

    test('without a household only the personal count', () async {
      resolver = (_) async => null;
      expect(
        await router.removeRecipeFromAllPlans(userId: uid, recipeId: 'r1'),
        2,
      );
      expect(household.calls, isEmpty);
    });

    test('a household failure still returns the personal count', () async {
      household.failure = StateError('boom');
      expect(
        await router.removeRecipeFromAllPlans(userId: uid, recipeId: 'r1'),
        2,
      );
    });

    test('an unknown scope still returns the personal count', () async {
      resolver = (_) async => throw const HouseholdWeekScopeUnknownException();
      expect(
        await router.removeRecipeFromAllPlans(userId: uid, recipeId: 'r1'),
        2,
      );
    });
  });

  group('watching (BUT-2561 del 2b)', () {
    late FakeWeekPlanWatcher watcher;
    late HouseholdWeekScope scope;

    setUp(() {
      watcher = FakeWeekPlanWatcher();
      scope = HouseholdWeekScope(
        enabled: () => enabled,
        resolve: (u) {
          resolveCalls++;
          return resolver(u);
        },
      );
      router = WeekPlanRouter(
        personal: personal,
        household: household,
        scope: scope,
        householdWatcher: watcher,
      );
    });

    test('a household member watches the household\'s week', () async {
      await router.watchWeek(userId: uid, weekStart: feb);
      expect(watcher.calls, ['watch:$hid']);
    });

    test('a person\'s own week is never watched', () async {
      resolver = (_) async => null;
      await router.watchWeek(userId: uid, weekStart: feb);
      expect(watcher.calls, ['stop']);
    });

    test('an unknown scope stops watching', () async {
      resolver = (_) async => throw const HouseholdWeekScopeUnknownException();
      await router.watchWeek(userId: uid, weekStart: feb);
      expect(watcher.calls, ['stop']);
    });

    test('the same household again keeps what was kept', () async {
      await router.fetchForWeek(userId: uid, weekStart: feb);
      scope.invalidate();
      await router.fetchForWeek(userId: uid, weekStart: feb);
      await router.watchWeek(userId: uid, weekStart: feb);
      expect(watcher.calls, ['watch:$hid']);
    });

    test('another household drops what was kept for the first', () async {
      await router.fetchForWeek(userId: uid, weekStart: feb);
      scope.invalidate();
      resolver = (_) async => 'hh2';
      await router.watchWeek(userId: uid, weekStart: feb);
      expect(watcher.calls, ['reset', 'watch:hh2']);
    });

    test('leaving the household drops what was kept for it', () async {
      await router.watchWeek(userId: uid, weekStart: feb);
      scope.invalidate();
      resolver = (_) async => null;
      await router.fetchForWeek(userId: uid, weekStart: feb);
      expect(watcher.calls, ['watch:$hid', 'reset']);
    });

    test('a first household after none is not a change', () async {
      resolver = (_) async => null;
      await router.fetchForWeek(userId: uid, weekStart: feb);
      scope.invalidate();
      resolver = (_) async => hid;
      await router.fetchForWeek(userId: uid, weekStart: feb);
      expect(watcher.calls, isEmpty);
    });

    test('a refused listener makes the next read ask for the scope', () async {
      await router.fetchForWeek(userId: uid, weekStart: feb);
      final errors = <Object>[];
      router.watchedWeeks.listen((_) {}, onError: errors.add);
      watcher.weeks.addError(PermissionDeniedException('no', resource: 'w'));
      await Future<void>.delayed(Duration.zero);
      expect(errors.single, isA<PermissionDeniedException>());
      await router.fetchForWeek(userId: uid, weekStart: feb);
      expect(resolveCalls, 2);
    });

    test('pause, resume, stop and kept revisions pass through', () {
      router
        ..pauseWatching()
        ..resumeWatching()
        ..stopWatching();
      expect(watcher.calls, ['pause', 'resume', 'stop']);
      final kept = householdPlan().nextRevision();
      watcher.keep(kept);
      expect(router.knownRevision(kept.id, kept.revId!), same(kept));
    });

    test('without a watcher nothing is watched and nothing throws', () async {
      final bare = WeekPlanRouter(
        personal: personal,
        household: household,
        scope: HouseholdWeekScope(
          enabled: () => true,
          resolve: (_) async => hid,
        ),
      );
      await bare.watchWeek(userId: uid, weekStart: feb);
      expect(await bare.watchedWeeks.isEmpty, isTrue);
      expect(bare.knownRevision('w', 'r'), isNull);
    });
  });

  test('GDPR deletion and export are the person\'s own weeks only', () async {
    await router.deleteAllByUser(uid);
    await router.exportAllByUser(uid);
    expect(personal.calls, ['delete:$uid', 'export:$uid']);
    expect(household.calls, isEmpty);
    expect(resolveCalls, 0);
  });
}
