/// BUT-1611 acceptance criterion 5: "kopiera veckan carries presence forward".
///
/// This isolated file wires a DI `ServiceLocator` harness with an authenticated
/// `AuthRepository`, rather than bolting it onto the raw-mock service suite.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/user_service.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

class _FakeWeeklyMenuPlan extends Fake implements WeeklyMenuPlan {}

UserProfile _profile(String uid) => UserProfile(
  uid: uid,
  displayName: 'Test',
  email: 't@example.com',
  joinedAt: DateTime(2026, 1, 1),
  lastActiveAt: DateTime(2026, 1, 1),
);

void main() {
  final mon = DateTime(2026, 4, 6);

  late _MockRepo repo;
  late _MockUserService userService;
  late WeeklyMenuPlanService service;

  setUpAll(() async {
    // Wires the PRODUCTION ServiceLocator (not the injected repo).
    await BaseUnitTest.setupUnitWithProductionLocator();
    registerFallbackValue(_FakeWeeklyMenuPlan());
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    repo = _MockRepo();
    userService = _MockUserService();
    when(() => userService.currentUserProfile).thenReturn(_profile('u'));
    when(() => repo.save(any())).thenAnswer((_) async {});
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: 'u');
    service = WeeklyMenuPlanService(
      repository: repo,
      userService: userService,
    );
  });

  // BUT-1993. Signed out, `copyWeek` returned 0 before reading anything, and 0
  // is this method's word for "there was nothing to copy" — so an expired
  // session was reported to the user as "allt finns redan nästa vecka". The
  // second case is the control: a genuinely empty source week must KEEP that
  // message, which is what makes the first case a real distinction rather than
  // a blanket error.
  test(
    'copyWeek throws when signed out instead of reporting 0 copied',
    () async {
      (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
          .setAuthState(userId: null);
      when(() => userService.currentUserProfile).thenReturn(null);

      await expectLater(
        () => service.copyWeek(
          fromWeekStart: mon,
          toWeekStart: mon.add(const Duration(days: 7)),
        ),
        throwsA(isA<StateError>()),
      );
      verifyNever(
        () => repo.fetchForWeek(
          userId: any(named: 'userId'),
          weekStart: any(named: 'weekStart'),
        ),
      );
    },
  );

  test('a genuinely empty source week still returns 0, not a throw', () async {
    when(
      () => repo.fetchForWeek(
        userId: any(named: 'userId'),
        weekStart: any(named: 'weekStart'),
      ),
    ).thenAnswer((_) async => null);

    final copied = await service.copyWeek(
      fromWeekStart: mon,
      toWeekStart: mon.add(const Duration(days: 7)),
    );
    expect(copied, 0);
  });

  // BUT-1962: `copyWeek` kept its save INSIDE `executeServiceOperation` after
  // the other writes were moved out, so a refused copy came back as 0 — which
  // the UI renders as "everything was already there".
  test(
    'copyWeek propagates a refusal rather than reporting 0 copied',
    () async {
      final nextMon = mon.add(const Duration(days: 7));
      final source = WeeklyMenuPlan.empty(userId: 'u', date: mon).copyWith(
        entries: [
          WeeklyMenuPlanEntry.create(
            day: DayOfWeek.mon,
            slot: MealSlot.middag,
            recipeId: 'r-copy',
            recipeTitle: 'Tacos',
          ),
        ],
      );
      when(
        () => repo.fetchForWeek(
          userId: any(named: 'userId'),
          weekStart: any(named: 'weekStart'),
        ),
      ).thenAnswer(
        (inv) async => inv.namedArguments[#weekStart] == mon ? source : null,
      );
      when(
        () => repo.save(any()),
      ).thenThrow(StateError('refused by the repository'));

      await expectLater(
        () => service.copyWeek(fromWeekStart: mon, toWeekStart: nextMon),
        throwsA(isA<StateError>()),
      );
    },
  );

  // BUT-1972: the two READS were still inside `executeServiceOperation`, which
  // turns a throw into `null` — `copyWeek` then returned 0 and the view showed
  // "Inget kopierades – allt finns redan nästa vecka", a success message for a
  // week that was never read. The two reads are separate seams: the source read
  // decides whether there is anything to copy at all, the destination read
  // decides what is already there, and only the second one runs with a plan in
  // hand. A hoist that only moved the first would leave the second swallowing.
  test('a throwing SOURCE-week read reaches the caller', () async {
    final nextMon = mon.add(const Duration(days: 7));
    when(
      () => repo.fetchForWeek(
        userId: any(named: 'userId'),
        weekStart: any(named: 'weekStart'),
      ),
    ).thenAnswer((_) async => throw StateError('source read refused'));

    await expectLater(
      () => service.copyWeek(fromWeekStart: mon, toWeekStart: nextMon),
      throwsA(isA<StateError>()),
    );
    verifyNever(() => repo.save(any()));
  });

  test('a throwing DESTINATION-week read reaches the caller', () async {
    final nextMon = mon.add(const Duration(days: 7));
    final source = WeeklyMenuPlan.empty(userId: 'u', date: mon).copyWith(
      entries: [
        WeeklyMenuPlanEntry.create(
          day: DayOfWeek.mon,
          slot: MealSlot.middag,
          recipeId: 'r-copy',
          recipeTitle: 'Tacos',
        ),
      ],
    );
    // The SOURCE read succeeds; only the destination read throws.
    when(
      () => repo.fetchForWeek(
        userId: any(named: 'userId'),
        weekStart: any(named: 'weekStart'),
      ),
    ).thenAnswer((inv) async {
      if (inv.namedArguments[#weekStart] == mon) return source;
      throw StateError('destination read refused');
    });

    await expectLater(
      () => service.copyWeek(fromWeekStart: mon, toWeekStart: nextMon),
      throwsA(isA<StateError>()),
    );
    verifyNever(() => repo.save(any()));
  });

  // The ORDERING pin. An EMPTY source week short-circuits before the
  // destination is read at all, so a destination read that would throw is never
  // reached and the honest answer — 0, "inget att kopiera" — survives.
  //
  // Without it the emptiness check can drift below the destination fetch (it
  // did, during BUT-1972's hoist, and the `integration-reviewer` and
  // `code-reviewer` gates both caught it): the user then gets an ERROR for a
  // cleared week, which is the inverse of the defect BUT-1972 exists to fix.
  // The throw tests above cannot see that — their source week has entries, so
  // they reach the destination read either way.
  test('an EMPTY source week never reads the destination', () async {
    final nextMon = mon.add(const Duration(days: 7));
    final emptySource = WeeklyMenuPlan.empty(userId: 'u', date: mon);
    when(
      () => repo.fetchForWeek(
        userId: any(named: 'userId'),
        weekStart: any(named: 'weekStart'),
      ),
    ).thenAnswer((inv) async {
      if (inv.namedArguments[#weekStart] == mon) return emptySource;
      throw StateError('destination read must never be reached');
    });

    final copied = await service.copyWeek(
      fromWeekStart: mon,
      toWeekStart: nextMon,
    );

    expect(copied, 0);
    verifyNever(() => repo.save(any()));
    // The destination fetch is the thing under test: exactly one read.
    verify(
      () => repo.fetchForWeek(
        userId: any(named: 'userId'),
        weekStart: any(named: 'weekStart'),
      ),
    ).called(1);
  });

  // The control that must not regress (BUT-1961): offline, `fetchForWeek`
  // passes `acceptCachedAbsence`, so a `null` source week is a TRUE "nothing to
  // copy" — it must keep returning 0 and its success message, not throw.
  test(
    'a source week that reads as null still returns 0 and does not throw',
    () async {
      final nextMon = mon.add(const Duration(days: 7));
      when(
        () => repo.fetchForWeek(
          userId: any(named: 'userId'),
          weekStart: any(named: 'weekStart'),
        ),
      ).thenAnswer((_) async => null);

      final copied = await service.copyWeek(
        fromWeekStart: mon,
        toWeekStart: nextMon,
      );

      expect(copied, 0);
      verifyNever(() => repo.save(any()));
    },
  );

  test(
    'copyWeek carries the source week\'s presence into the new week',
    () async {
      final nextMon = mon.add(const Duration(days: 7));
      final source = WeeklyMenuPlan.empty(userId: 'u', date: mon).copyWith(
        entries: [
          WeeklyMenuPlanEntry.create(
            day: DayOfWeek.mon,
            slot: MealSlot.middag,
            recipeId: 'r1',
            recipeTitle: 'R1',
          ),
        ],
        presenceBySlot: {
          DayOfWeek.mon: {
            MealSlot.middag: ['m1'],
          },
        },
      );
      // copyWeek fetches the source week first, then the (empty) dest week.
      var fetchCall = 0;
      when(
        () => repo.fetchForWeek(
          userId: any(named: 'userId'),
          weekStart: any(named: 'weekStart'),
        ),
      ).thenAnswer((_) async => fetchCall++ == 0 ? source : null);

      await service.copyWeek(fromWeekStart: mon, toWeekStart: nextMon);

      final saved =
          verify(() => repo.save(captureAny())).captured.single
              as WeeklyMenuPlan;
      expect(saved.presentMemberIdsFor(DayOfWeek.mon, MealSlot.middag), ['m1']);
    },
  );

  test(
    'on a (day, slot) both weeks hold, the destination selection wins',
    () async {
      final nextMon = mon.add(const Duration(days: 7));
      // BOTH weeks carry an explicit Monday-lunch selection — the copy must NOT
      // overwrite the destination's. This is the assertion that pins the
      // dest-wins branch of _mergePresenceForward; a source that only added
      // non-overlapping slots would pass even if dest-wins were deleted.
      final source = WeeklyMenuPlan.empty(userId: 'u', date: mon).copyWith(
        entries: [
          WeeklyMenuPlanEntry.create(
            day: DayOfWeek.mon,
            slot: MealSlot.middag,
            recipeId: 'r1',
            recipeTitle: 'R1',
          ),
        ],
        presenceBySlot: {
          DayOfWeek.mon: {
            MealSlot.lunch: ['m1'], // conflicts with dest's lunch
            MealSlot.middag: ['m1'], // dest lacks this → should copy in
          },
        },
      );
      final dest = WeeklyMenuPlan.empty(userId: 'u', date: nextMon).copyWith(
        presenceBySlot: {
          DayOfWeek.mon: {
            MealSlot.lunch: ['m9'],
          },
        },
      );
      var fetchCall = 0;
      when(
        () => repo.fetchForWeek(
          userId: any(named: 'userId'),
          weekStart: any(named: 'weekStart'),
        ),
      ).thenAnswer((_) async => fetchCall++ == 0 ? source : dest);

      await service.copyWeek(fromWeekStart: mon, toWeekStart: nextMon);

      final saved =
          verify(() => repo.save(captureAny())).captured.single
              as WeeklyMenuPlan;
      // Overlapping slot: dest keeps its own selection.
      expect(saved.presentMemberIdsFor(DayOfWeek.mon, MealSlot.lunch), ['m9']);
      // Non-overlapping slot: source fills the gap.
      expect(saved.presentMemberIdsFor(DayOfWeek.mon, MealSlot.middag), ['m1']);
    },
  );

  test('presence-only source week (no menu yet) still carries forward', () async {
    // Acceptance criterion 5 edge: presence is set BEFORE any recipe is placed,
    // then the week is copied. The presence must survive even though the source
    // has zero entries.
    final nextMon = mon.add(const Duration(days: 7));
    final source = WeeklyMenuPlan.empty(userId: 'u', date: mon).copyWith(
      presenceBySlot: {
        DayOfWeek.tue: {
          MealSlot.lunch: ['m1'],
        },
      },
    );
    var fetchCall = 0;
    when(
      () => repo.fetchForWeek(
        userId: any(named: 'userId'),
        weekStart: any(named: 'weekStart'),
      ),
    ).thenAnswer((_) async => fetchCall++ == 0 ? source : null);

    await service.copyWeek(fromWeekStart: mon, toWeekStart: nextMon);

    final saved =
        verify(() => repo.save(captureAny())).captured.single as WeeklyMenuPlan;
    expect(saved.presentMemberIdsFor(DayOfWeek.tue, MealSlot.lunch), ['m1']);
  });
  group('"Vilka äter?" counts travel like presence', () {
    final nextMon = mon.add(const Duration(days: 7));

    WeeklyMenuPlanEntry dinner() => WeeklyMenuPlanEntry.create(
      day: DayOfWeek.mon,
      slot: MealSlot.middag,
      recipeId: 'r1',
      recipeTitle: 'R1',
    );

    void stubFetch(WeeklyMenuPlan source, WeeklyMenuPlan? dest) {
      var fetchCall = 0;
      when(
        () => repo.fetchForWeek(
          userId: any(named: 'userId'),
          weekStart: any(named: 'weekStart'),
        ),
      ).thenAnswer((_) async => fetchCall++ == 0 ? source : dest);
    }

    WeeklyMenuPlan savedPlan() =>
        verify(() => repo.save(captureAny())).captured.single as WeeklyMenuPlan;

    test('the source week\'s count reaches the new week', () async {
      stubFetch(
        WeeklyMenuPlan.empty(userId: 'u', date: mon).copyWith(
          entries: [dinner()],
          eaterCounts: {
            DayOfWeek.sat: {MealSlot.middag: 8},
          },
        ),
        null,
      );

      await service.copyWeek(fromWeekStart: mon, toWeekStart: nextMon);

      expect(savedPlan().eaterCountFor(DayOfWeek.sat, MealSlot.middag), 8);
    });

    test('on a (day, slot) both weeks count, the destination\'s own wins and '
        'the source fills the gap', () async {
      stubFetch(
        WeeklyMenuPlan.empty(userId: 'u', date: mon).copyWith(
          entries: [dinner()],
          eaterCounts: {
            DayOfWeek.sat: {MealSlot.middag: 8, MealSlot.lunch: 5},
          },
        ),
        WeeklyMenuPlan.empty(userId: 'u', date: nextMon).copyWith(
          eaterCounts: {
            DayOfWeek.sat: {MealSlot.middag: 3},
          },
        ),
      );

      await service.copyWeek(fromWeekStart: mon, toWeekStart: nextMon);

      final saved = savedPlan();
      expect(saved.eaterCountFor(DayOfWeek.sat, MealSlot.middag), 3);
      expect(saved.eaterCountFor(DayOfWeek.sat, MealSlot.lunch), 5);
    });

    test('who eats by the usual week is not copied: the new week has its '
        'own usual week', () async {
      UsualEaters eats(String who) => {
        DayOfWeek.sat: {
          MealSlot.middag: MealEaters.members([who]),
        },
      };
      stubFetch(
        WeeklyMenuPlan.empty(
          userId: 'u',
          date: mon,
        ).copyWith(
          entries: [dinner()],
          usualEaters: {
            ...eats('from'),
            DayOfWeek.sun: {
              MealSlot.middag: MealEaters.members(['from']),
            },
          },
        ),
        WeeklyMenuPlan.empty(
          userId: 'u',
          date: nextMon,
        ).copyWith(usualEaters: eats('to')),
      );

      await service.copyWeek(fromWeekStart: mon, toWeekStart: nextMon);

      expect(savedPlan().usualEaters, eats('to'));
    });

    test('a source week holding only counts still copies (saves, returns 0 '
        'new dishes)', () async {
      stubFetch(
        WeeklyMenuPlan.empty(userId: 'u', date: mon).copyWith(
          eaterCounts: {
            DayOfWeek.fri: {MealSlot.middag: 6},
          },
        ),
        null,
      );

      final copied = await service.copyWeek(
        fromWeekStart: mon,
        toWeekStart: nextMon,
      );

      expect(copied, 0);
      expect(savedPlan().eaterCountFor(DayOfWeek.fri, MealSlot.middag), 6);
    });

    test('a count the destination already holds, with no new dishes, saves '
        'nothing', () async {
      stubFetch(
        WeeklyMenuPlan.empty(userId: 'u', date: mon).copyWith(
          eaterCounts: {
            DayOfWeek.fri: {MealSlot.middag: 6},
          },
        ),
        WeeklyMenuPlan.empty(userId: 'u', date: nextMon).copyWith(
          eaterCounts: {
            DayOfWeek.fri: {MealSlot.middag: 2},
          },
        ),
      );

      await service.copyWeek(fromWeekStart: mon, toWeekStart: nextMon);

      verifyNever(() => repo.save(any()));
    });
  });

  // BUT-2561 del 3a: a dish copied into a household week keeps its recipe's
  // owner, so the recipe stays open to the household; a personal week never
  // carries one. The owner is not the signed-in user, so "the current user"
  // and "the source dish's owner" give different answers.
  group('copyWeek recipe owner', () {
    final nextMon = mon.add(const Duration(days: 7));

    WeeklyMenuPlan household(DateTime date, List<WeeklyMenuPlanEntry> e) =>
        WeeklyMenuPlan.emptyHousehold(
          householdId: 'hh1',
          date: date,
        ).copyWith(entries: e);

    final owned = WeeklyMenuPlanEntry.create(
      day: DayOfWeek.mon,
      slot: MealSlot.middag,
      recipeId: 'r1',
      recipeTitle: 'Soppa',
      recipeOwnerId: 'alice',
    );

    Future<WeeklyMenuPlan> copyInto(WeeklyMenuPlan dest) async {
      when(
        () => repo.fetchForWeek(userId: 'u', weekStart: mon),
      ).thenAnswer((_) async => household(mon, [owned]));
      when(
        () => repo.fetchForWeek(userId: 'u', weekStart: nextMon),
      ).thenAnswer((_) async => dest);
      expect(
        await service.copyWeek(fromWeekStart: mon, toWeekStart: nextMon),
        1,
      );
      return verify(() => repo.save(captureAny())).captured.single
          as WeeklyMenuPlan;
    }

    test('a household destination keeps the source dish owner', () async {
      final saved = await copyInto(household(nextMon, const []));
      expect(saved.entries.single.recipeOwnerId, 'alice');
    });

    test('a personal destination carries no owner', () async {
      final saved = await copyInto(
        WeeklyMenuPlan.empty(userId: 'u', date: nextMon),
      );
      expect(saved.entries.single.recipeOwnerId, isNull);
    });
  });

  // BUT-2546: a party is not copied. Its main dish comes along as an ordinary
  // one, without the count or the needs.
  group('copyWeek and a party', () {
    final nextMon = mon.add(const Duration(days: 7));
    const sat = DayOfWeek.sat;

    WeeklyMenuPlanEntry dish(String id, MealSlot slot, [PartyCourse? course]) =>
        WeeklyMenuPlanEntry(
          id: id,
          day: sat,
          slot: slot,
          recipeId: id,
          recipeTitle: id,
          course: course,
        );

    final source = WeeklyMenuPlan.empty(userId: 'u', date: mon).copyWith(
      entries: [
        dish('stek', MealSlot.middag),
        dish('soppa', MealSlot.ovrigt, PartyCourse.starter),
        dish('tarta', MealSlot.ovrigt, PartyCourse.dessert),
      ],
      parties: {
        sat: {'nötter'},
      },
      eaterCounts: {
        sat: {MealSlot.middag: 8},
      },
    );

    Future<WeeklyMenuPlan> copyInto(WeeklyMenuPlan dest) async {
      when(
        () => repo.fetchForWeek(userId: 'u', weekStart: mon),
      ).thenAnswer((_) async => source);
      when(
        () => repo.fetchForWeek(userId: 'u', weekStart: nextMon),
      ).thenAnswer((_) async => dest);
      await service.copyWeek(fromWeekStart: mon, toWeekStart: nextMon);
      return verify(() => repo.save(captureAny())).captured.single
          as WeeklyMenuPlan;
    }

    test('only the main dish comes, with no party, count or needs', () async {
      final saved = await copyInto(
        WeeklyMenuPlan.empty(userId: 'u', date: nextMon),
      );

      expect(saved.entries.map((e) => (e.recipeId, e.course)), [
        ('stek', null),
      ]);
      expect(saved.parties, isNull);
      expect(saved.eaterCountFor(sat, MealSlot.middag), isNull);
    });

    test('a party already in the next week keeps its own needs, so the copied '
        'dish is judged by them', () async {
      // The dates of this file are past by now, and a save ends passed needs.
      final saved = await withClock(
        Clock.fixed(mon),
        () => copyInto(
          WeeklyMenuPlan.empty(userId: 'u', date: nextMon).copyWith(
            parties: {
              sat: {'gluten'},
            },
          ),
        ),
      );

      expect(saved.parties, {
        sat: {'gluten'},
      });
      expect(saved.entryAt(sat, MealSlot.middag)?.recipeId, 'stek');
    });
  });
}
