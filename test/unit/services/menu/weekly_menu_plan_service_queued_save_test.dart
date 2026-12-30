/// BUT-2289: a week save from outside the calendar returns once Firestore has
/// it on the device, and a conflict reported after that still reaches the
/// week menu instead of the log.
library;

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/firebase/queued_write.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/user_service.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

class _FakeWeeklyMenuPlan extends Fake implements WeeklyMenuPlan {}

WeeklyMenuPlan _week(String revId) => WeeklyMenuPlan(
  id: 'u_2026-W42',
  userId: 'u',
  weekStartDate: DateTime(2026, 10, 12),
  entries: const [],
  createdAt: DateTime(2026, 10, 1),
  updatedAt: DateTime(2026, 10, 1),
  revId: revId,
);

void main() {
  setUpAll(() => registerFallbackValue(_FakeWeeklyMenuPlan()));

  late _MockRepo repo;
  late WeeklyMenuPlanService service;
  late Completer<void> serverAnswer;

  setUp(() {
    repo = _MockRepo();
    service = WeeklyMenuPlanService(
      repository: repo,
      userService: _MockUserService(),
    );
  });

  // Created inside each fakeAsync zone: a future made outside it settles on
  // the real microtask queue, which flushMicrotasks never reaches.
  void serverNeverAnswersYet() {
    serverAnswer = Completer<void>();
    when(() => repo.save(any())).thenAnswer((_) => serverAnswer.future);
  }

  test('save returns after the patience when the server never answers, and '
      'tells weekWrites', () {
    fakeAsync((async) {
      serverNeverAnswersYet();
      final written = <String?>[];
      service.weekWrites.listen(written.add);
      var returned = false;
      service.save(_week('rev-1')).then((_) => returned = true);

      async.elapse(queuedWritePatience - const Duration(milliseconds: 1));
      expect(returned, isFalse);
      async.elapse(const Duration(milliseconds: 1));
      expect(returned, isTrue);
      expect(written, ['u_2026-W42']);
    });
  });

  test('saveRevisionQueued returns after the patience', () {
    fakeAsync((async) {
      serverNeverAnswersYet();
      var returned = false;
      service
          .saveRevisionQueued(_week('rev-1').nextRevision())
          .then((_) => returned = true);
      async.elapse(queuedWritePatience);
      expect(returned, isTrue);
    });
  });

  test('a conflict inside the patience is thrown to the caller, not put on '
      'lateConflicts', () {
    fakeAsync((async) {
      serverNeverAnswersYet();
      final late = <Object>[];
      service.lateConflicts.listen(late.add);
      Object? thrown;
      service.save(_week('rev-1')).catchError((Object e) => thrown = e);

      serverAnswer.completeError(WeekPlanConflictException(_week('rev-other')));
      async.flushMicrotasks();

      expect(thrown, isA<WeekPlanConflictException>());
      expect(late, isEmpty);
    });
  });

  test('a conflict after the patience goes to lateConflicts with the week '
      'that was sent', () {
    fakeAsync((async) {
      serverNeverAnswersYet();
      final late = <LateWeekConflict>[];
      service.lateConflicts.listen(late.add);
      Object? thrown;
      service.save(_week('rev-1')).catchError((Object e) => thrown = e);
      async.elapse(queuedWritePatience);

      final remote = _week('rev-other');
      serverAnswer.completeError(WeekPlanConflictException(remote));
      async.flushMicrotasks();

      expect(thrown, isNull);
      expect(late, hasLength(1));
      final sent =
          verify(() => repo.save(captureAny())).captured.single
              as WeeklyMenuPlan;
      expect(late.single.sent, same(sent));
      expect(late.single.remote, same(remote));
    });
  });

  test(
    'any other refusal after the patience is not reported as a conflict',
    () {
      fakeAsync((async) {
        serverNeverAnswersYet();
        final late = <Object>[];
        service.lateConflicts.listen(late.add);
        Object? thrown;
        service.save(_week('rev-1')).catchError((Object e) => thrown = e);
        async.elapse(queuedWritePatience);

        serverAnswer.completeError(StateError('permission-denied'));
        async.flushMicrotasks();

        expect(thrown, isNull);
        expect(late, isEmpty);
      });
    },
  );

  group('savedWeeks (kärnflöde 8B: the week\'s shopping list follows)', () {
    test('saveRevisionQueued tells which week it saved once the save is on '
        'the device, not before', () {
      fakeAsync((async) {
        serverNeverAnswersYet();
        final saved = <DateTime>[];
        service.savedWeeks.listen(saved.add);
        final own = <DateTime>[];
        final shared = <DateTime>[];
        service.savesForList(ownWeek: true).listen(own.add);
        service.savesForList(ownWeek: false).listen(shared.add);

        service.saveRevisionQueued(_week('rev-1').nextRevision());
        async.elapse(queuedWritePatience - const Duration(milliseconds: 1));
        expect(saved, isEmpty);

        async.elapse(const Duration(milliseconds: 1));
        expect(saved, [DateTime(2026, 10, 12)]);
        expect(own, saved);
        expect(shared, isEmpty);
      });
    });

    test('save tells too, which is the week menu\'s own edits', () {
      fakeAsync((async) {
        serverNeverAnswersYet();
        final saved = <DateTime>[];
        service.savedWeeks.listen(saved.add);

        service.save(_week('rev-1'));
        async.elapse(queuedWritePatience);

        expect(saved, [DateTime(2026, 10, 12)]);
      });
    });

    test('saveRevision tells once the repository has the week', () async {
      when(() => repo.save(any())).thenAnswer((_) async {});
      final saved = <DateTime>[];
      final sub = service.savedWeeks.listen(saved.add);

      await service.saveRevision(_week('rev-1').nextRevision());
      await pumpEventQueue();

      expect(saved, [DateTime(2026, 10, 12)]);
      await sub.cancel();
    });

    test('a refused save tells nobody, so the list does not follow a week '
        'that was not saved', () async {
      when(
        () => repo.save(any()),
      ).thenAnswer((_) async => throw WeekPlanConflictException(_week('x')));
      final saved = <DateTime>[];
      final sub = service.savedWeeks.listen(saved.add);

      await expectLater(
        service.saveRevision(_week('rev-1').nextRevision()),
        throwsA(isA<WeekPlanConflictException>()),
      );
      await pumpEventQueue();

      expect(saved, isEmpty);
      await sub.cancel();
    });
  });

  // What Hem listens to: a save through either of the two streams reaches it.
  test('savedOrWritten passes on both weekWrites and savedWeeks', () async {
    when(() => repo.save(any())).thenAnswer((_) async {});
    var events = 0;
    final sub = service.savedOrWritten.listen((_) => events++);

    // The week menu's own edit: savedWeeks only.
    await service.saveRevision(_week('rev-1').nextRevision());
    await pumpEventQueue();
    expect(events, 1);

    // A save from elsewhere: savedWeeks and weekWrites.
    await service.save(_week('rev-2'));
    await pumpEventQueue();
    expect(events, 3);
    await sub.cancel();
  });

  group('savedHouseholdWeeks (hushållet del 6b: the saved week takes its '
      'wished dishes)', () {
    WeeklyMenuPlan household(String revId) => WeeklyMenuPlan(
      id: 'h1_2026-W42',
      userId: 'h1',
      householdId: 'h1',
      weekStartDate: DateTime(2026, 10, 12),
      entries: const [],
      createdAt: DateTime(2026, 10, 1),
      updatedAt: DateTime(2026, 10, 1),
      revId: revId,
    );

    test('saveRevision tells the household week it saved, once the server '
        'has it', () async {
      when(() => repo.save(any())).thenAnswer((_) async {});
      final saved = <SavedHouseholdWeek>[];
      final sub = service.savedHouseholdWeeks.listen(saved.add);

      final week = household('rev-1').nextRevision();
      await service.saveRevision(week);
      await pumpEventQueue();

      expect(saved.single.week, week);
      await sub.cancel();
    });

    test('a person\'s own week, a refused save and a queued save tell '
        'nobody', () async {
      final saved = <SavedHouseholdWeek>[];
      final sub = service.savedHouseholdWeeks.listen(saved.add);

      when(() => repo.save(any())).thenAnswer((_) async {});
      await service.saveRevision(_week('rev-1').nextRevision());
      await service.saveRevisionQueued(household('rev-2').nextRevision());
      when(
        () => repo.save(any()),
      ).thenAnswer((_) async => throw WeekPlanConflictException(_week('x')));
      await expectLater(
        service.saveRevision(household('rev-3').nextRevision()),
        throwsA(isA<WeekPlanConflictException>()),
      );
      await pumpEventQueue();

      expect(saved, isEmpty);
      await sub.cancel();
    });
  });

  group(
    'plannedWeeks (the planning reminder drops for a week with dishes)',
    () {
      WeeklyMenuPlan withDish() => _week('rev-1').copyWith(
        entries: const [
          WeeklyMenuPlanEntry(
            id: 'e1',
            day: DayOfWeek.mon,
            slot: MealSlot.middag,
            recipeId: 'r1',
            recipeTitle: 'Köttfärssås',
          ),
        ],
      );

      test('a week saved with a dish is announced', () async {
        when(() => repo.save(any())).thenAnswer((_) async {});
        final planned = <DateTime>[];
        final sub = service.plannedWeeks.listen(planned.add);

        await service.saveRevision(withDish().nextRevision());
        await pumpEventQueue();

        expect(planned, [DateTime(2026, 10, 12)]);
        await sub.cancel();
      });

      test('an emptied week is not: it still needs planning', () async {
        when(() => repo.save(any())).thenAnswer((_) async {});
        final planned = <DateTime>[];
        final sub = service.plannedWeeks.listen(planned.add);

        await service.saveRevision(_week('rev-1').nextRevision());
        await pumpEventQueue();

        expect(planned, isEmpty);
        await sub.cancel();
      });

      test('a refused save announces nothing', () async {
        when(
          () => repo.save(any()),
        ).thenAnswer((_) async => throw WeekPlanConflictException(_week('x')));
        final planned = <DateTime>[];
        final sub = service.plannedWeeks.listen(planned.add);

        await expectLater(
          service.saveRevision(withDish().nextRevision()),
          throwsA(isA<WeekPlanConflictException>()),
        );
        await pumpEventQueue();

        expect(planned, isEmpty);
        await sub.cancel();
      });
    },
  );
}
