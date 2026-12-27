/// BUT-1928 PRODUCER coverage: the `readFailed` sentinel itself.
///
/// The consumer half (poll-close refusing to save on a failed read) is pinned
/// in the messaging suites against a stubbed `readWeek`. Nothing pinned the
/// side that MINTS the flag. The two `readWeek` groups below enter the real
/// wrapper, which means they need the DI `ServiceLocator` wired with an
/// authenticated `AuthRepository` — without it `executeServiceOperation`'s auth pre-flight
/// short-circuits and the wrapped closure never runs.
library;

// ignore_for_file: subtype_of_sealed_class

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/l10n/app_localizations_en.dart';
import 'package:butlery/models/menu/group_weekly_menu_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/fresh_week_reader.dart';
import 'package:butlery/repositories/interfaces/group_weekly_menu_plan_repository.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/group_weekly_menu_plan_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/user_service.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockFreshRepo extends Mock
    implements WeeklyMenuPlanRepository, FreshWeekReader {}

class _MockGroupRepo extends Mock implements GroupWeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

UserProfile _profile(String uid) => UserProfile(
  uid: uid,
  displayName: 'Test',
  email: 't@example.com',
  joinedAt: DateTime(2026, 1, 1),
  lastActiveAt: DateTime(2026, 1, 1),
);

void main() {
  // Wednesday of ISO week 16, 2026 — deliberately not a Monday, so the
  // normalization inside readWeek is exercised too.
  final date = DateTime(2026, 4, 15);
  final weekStart = DateTime(2026, 4, 13);

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  void authenticateAs(String? userId) {
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: userId);
  }

  group('WeeklyMenuPlanService.readWeekFromServer (BUT-2761)', () {
    late _MockFreshRepo repo;
    late WeeklyMenuPlanService service;

    setUp(() {
      repo = _MockFreshRepo();
      final userService = _MockUserService();
      when(() => userService.currentUserProfile).thenReturn(_profile('u'));
      authenticateAs('u');
      service = WeeklyMenuPlanService(
        repository: repo,
        userService: userService,
      );
    });

    void answers(
      Future<FreshWeek> Function() read, {
      bool copyOnly = false,
    }) => when(
      () => repo.fetchFreshWeek(
        userId: any(named: 'userId'),
        weekStart: any(named: 'weekStart'),
        copyOnly: copyOnly,
      ),
    ).thenAnswer((_) => read());

    for (final fromServer in [true, false]) {
      test(
        'no week from the ${fromServer ? 'server is no week' : 'cache is '
                  'an unread week'}',
        () async {
          answers(() async => (week: null, fromServer: fromServer));

          final read = await service.readWeekFromServer(date);

          expect(read.readFailed, !fromServer);
          expect(read.plan.entries, isEmpty);
          verifyNever(
            () => repo.fetchForWeek(
              userId: any(named: 'userId'),
              weekStart: any(named: 'weekStart'),
            ),
          );
        },
      );
    }

    test('a copy comes with the plan and says it was not read', () async {
      final copy = WeeklyMenuPlan.empty(userId: 'u', date: weekStart);
      answers(() async => (week: copy, fromServer: false));

      final read = await service.readWeekFromServer(date);

      expect(identical(read.plan, copy), isTrue);
      expect(read.readFailed, isTrue);
    });

    test(
      'readWeekCopy asks for the copy only, and never calls it read',
      () async {
        final copy = WeeklyMenuPlan.empty(userId: 'u', date: weekStart);
        answers(() async => (week: copy, fromServer: false), copyOnly: true);

        final read = await service.readWeekCopy(date);

        expect(identical(read.plan, copy), isTrue);
        expect(read.readFailed, isTrue);
      },
    );

    test('a read that throws is an unread week', () async {
      answers(() async => throw Exception('offline'));

      expect((await service.readWeekFromServer(date)).readFailed, isTrue);
    });
  });

  group('WeeklyMenuPlanService.readWeek mints readFailed', () {
    late _MockRepo repo;
    late _MockUserService userService;
    late WeeklyMenuPlanService service;

    setUp(() {
      repo = _MockRepo();
      userService = _MockUserService();
      when(() => userService.currentUserProfile).thenReturn(_profile('u'));
      authenticateAs('u');
      service = WeeklyMenuPlanService(
        repository: repo,
        userService: userService,
      );
    });

    test('a throwing repository reports readFailed: true with an empty plan '
        '— the state the caller must refuse to save on', () async {
      when(
        () => repo.fetchForWeek(
          userId: any(named: 'userId'),
          weekStart: any(named: 'weekStart'),
        ),
      ).thenThrow(Exception('offline'));

      final read = await service.readWeek(date);

      expect(read.readFailed, isTrue);
      expect(read.plan.entries, isEmpty);
    });

    test('a persisted week reports readFailed: false and hands back THAT plan '
        '— not a rebuilt empty one', () async {
      final existing = WeeklyMenuPlan.empty(userId: 'u', date: weekStart)
          .copyWith(
            entries: [
              WeeklyMenuPlanEntry.create(
                day: DayOfWeek.tue,
                slot: MealSlot.middag,
                recipeId: 'r-1',
                recipeTitle: 'Köttbullar',
              ),
            ],
          );
      when(
        () => repo.fetchForWeek(
          userId: any(named: 'userId'),
          weekStart: any(named: 'weekStart'),
        ),
      ).thenAnswer((_) async => existing);

      final read = await service.readWeek(date);

      expect(read.readFailed, isFalse);
      expect(read.plan, same(existing));
      verify(
        () => repo.fetchForWeek(userId: 'u', weekStart: weekStart),
      ).called(1);
    });

    test('a week with nothing saved reports readFailed: false with a built '
        'empty plan — a genuine empty week is still safe to save', () async {
      when(
        () => repo.fetchForWeek(
          userId: any(named: 'userId'),
          weekStart: any(named: 'weekStart'),
        ),
      ).thenAnswer((_) async => null);

      final read = await service.readWeek(date);

      expect(read.readFailed, isFalse);
      expect(read.plan.entries, isEmpty);
      expect(read.plan.userId, 'u');
    });

    test('a failed auth pre-flight reports readFailed: true without ever '
        'reaching the repository', () async {
      authenticateAs(null);

      final read = await service.readWeek(date);

      expect(read.readFailed, isTrue);
      verifyNever(
        () => repo.fetchForWeek(
          userId: any(named: 'userId'),
          weekStart: any(named: 'weekStart'),
        ),
      );
    });

    test('getWeek answers a FAILED read with an empty plan instead of '
        'throwing', () async {
      when(
        () => repo.fetchForWeek(
          userId: any(named: 'userId'),
          weekStart: any(named: 'weekStart'),
        ),
      ).thenThrow(Exception('offline'));

      final plan = await service.getWeek(date);

      expect(plan.entries, isEmpty);
      expect(plan.weekStartDate, weekStart);
      // Without this the assertions above are also satisfied by a harness whose
      // DI locator lost its authenticated user: the wrapper would short-circuit
      // on the auth pre-flight and the throw would never be reached.
      verify(
        () => repo.fetchForWeek(
          userId: any(named: 'userId'),
          weekStart: any(named: 'weekStart'),
        ),
      ).called(1);
    });

    test('getWeek hands back the persisted plan — the fallback above is a '
        'failure path, not the only path', () async {
      final existing = WeeklyMenuPlan.empty(userId: 'u', date: weekStart)
          .copyWith(
            entries: [
              WeeklyMenuPlanEntry.create(
                day: DayOfWeek.fri,
                slot: MealSlot.middag,
                recipeId: 'r-2',
                recipeTitle: 'Tacos',
              ),
            ],
          );
      when(
        () => repo.fetchForWeek(
          userId: any(named: 'userId'),
          weekStart: any(named: 'weekStart'),
        ),
      ).thenAnswer((_) async => existing);

      expect(await service.getWeek(date), same(existing));
    });
  });

  group('GroupWeeklyMenuPlanService.readWeek mints readFailed', () {
    late _MockGroupRepo repo;
    late GroupWeeklyMenuPlanService service;

    const groupId = 'fam-abc';
    const creatorId = 'user-alpha';

    setUp(() {
      repo = _MockGroupRepo();
      authenticateAs(creatorId);
      service = GroupWeeklyMenuPlanService(repository: repo);
    });

    test(
      'a throwing repository reports readFailed: true with a null plan',
      () async {
        when(
          () => repo.fetchForWeek(
            groupId: any(named: 'groupId'),
            weekStart: any(named: 'weekStart'),
          ),
        ).thenThrow(Exception('offline'));

        final read = await service.readWeek(groupId: groupId, date: date);

        expect(read.readFailed, isTrue);
        expect(read.plan, isNull);
      },
    );

    test(
      'a persisted week reports readFailed: false and hands back THAT plan',
      () async {
        final existing = GroupWeeklyMenuPlan.empty(
          groupId: groupId,
          creatorId: creatorId,
          date: weekStart,
        );
        when(
          () => repo.fetchForWeek(
            groupId: any(named: 'groupId'),
            weekStart: any(named: 'weekStart'),
          ),
        ).thenAnswer((_) async => existing);

        final read = await service.readWeek(groupId: groupId, date: date);

        expect(read.readFailed, isFalse);
        expect(read.plan, same(existing));
        verify(
          () => repo.fetchForWeek(groupId: groupId, weekStart: weekStart),
        ).called(1);
      },
    );

    test(
      'a week with nothing saved reports readFailed: false with a null plan',
      () async {
        when(
          () => repo.fetchForWeek(
            groupId: any(named: 'groupId'),
            weekStart: any(named: 'weekStart'),
          ),
        ).thenAnswer((_) async => null);

        final read = await service.readWeek(groupId: groupId, date: date);

        expect(read.readFailed, isFalse);
        expect(read.plan, isNull);
      },
    );

    test('readOrBuildWeek refuses to build on a FAILED read — the whole point '
        'of BUT-1928, since the built plan carries the same doc id', () async {
      when(
        () => repo.fetchForWeek(
          groupId: any(named: 'groupId'),
          weekStart: any(named: 'weekStart'),
        ),
      ).thenThrow(Exception('offline'));

      final read = await service.readOrBuildWeek(
        groupId: groupId,
        creatorId: creatorId,
        date: date,
      );

      expect(read.readFailed, isTrue);
      expect(read.plan, isNull);
    });

    test('readOrBuildWeek DOES build on a genuinely empty week', () async {
      when(
        () => repo.fetchForWeek(
          groupId: any(named: 'groupId'),
          weekStart: any(named: 'weekStart'),
        ),
      ).thenAnswer((_) async => null);

      final read = await service.readOrBuildWeek(
        groupId: groupId,
        creatorId: creatorId,
        date: date,
      );

      expect(read.readFailed, isFalse);
      expect(read.plan, isNotNull);
      expect(read.plan!.groupId, groupId);
    });
  });

  group('weeklyPlanReadFailedMessage', () {
    // Two tests, two different failure modes.
    //
    // The routing test asserts against ENGLISH, under an explicitly initialised
    // locale, because a Swedish-only assertion cannot see a revert to a
    // hardcoded Dart literal carrying the same text — both sides would resolve
    // Swedish and move together. English is also the case that matters in
    // production: a hardcoded Swedish literal serves Swedish to an English
    // user, which is the whole reason the string moved into the ARB files.
    setUp(() => AppLocale.initialize(const Locale('sv')));

    // Every consumer suite matches this message through the SYMBOL, so without
    // a spelled-out assertion somewhere the text could become anything at all
    // with the whole suite green. BUT-1984 moved the text from a Dart constant
    // into `app_sv.arb`; this pin moved with it rather than being deleted, so
    // the hole it closed stays closed — a reworded ARB entry reddens here.
    test('is the Swedish refusal, spelled out', () {
      expect(
        weeklyPlanReadFailedMessage,
        'Kunde inte läsa in veckan – försök igen',
      );
    });

    test('follows the ACTIVE locale, so it cannot be a Dart literal', () {
      addTearDown(() => AppLocale.initialize(const Locale('sv')));
      AppLocale.initialize(const Locale('en'));

      expect(
        weeklyPlanReadFailedMessage,
        AppLocalizationsEn().weeklyPlanReadFailed,
      );
      expect(
        weeklyPlanReadFailedMessage,
        isNot('Kunde inte läsa in veckan – försök igen'),
      );
    });
  });
}
