/// Hushållet del 6b: the service both the wishes page and the suggestion's
/// placement read through. It hides wishes older than 28 days, lets the
/// offline and cap refusals reach the caller as themselves, and after a
/// saved week deletes only the known wishes whose dish still stands in it.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/household_dish_wish.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/household_dish_wish_repository.dart';
import 'package:butlery/services/family/household_dish_wish_service.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

class _MockRepo extends Mock implements HouseholdDishWishRepository {}

const _hid = 'h1';
const DishWishRecipe _lasagne = (
  ownerId: 'alice',
  recipeId: 'r1',
  title: 'Lasagne',
);
final _now = DateTime(2026, 12, 29, 12);

HouseholdDishWish _wish(
  String owner,
  String recipe, {
  int ageDays = 1,
  List<String> votes = const ['bob'],
}) => HouseholdDishWish(
  id: HouseholdDishWish.idFor(owner, recipe),
  recipeId: recipe,
  recipeOwnerId: owner,
  recipeTitle: recipe,
  votedInBy: votes,
  createdAt: _now.subtract(Duration(days: ageDays)),
);

WeeklyMenuPlan _savedWeek(List<WeeklyMenuPlanEntry> entries) => WeeklyMenuPlan(
  id: '${_hid}_2027-W01',
  userId: _hid,
  householdId: _hid,
  weekStartDate: DateTime(2027, 1, 4),
  entries: entries,
  createdAt: _now,
  updatedAt: _now,
);

WeeklyMenuPlanEntry _dish(String recipeId, String? owner) =>
    WeeklyMenuPlanEntry(
      id: 'e-$recipeId',
      day: DayOfWeek.mon,
      slot: MealSlot.middag,
      recipeId: recipeId,
      recipeTitle: recipeId,
      recipeOwnerId: owner,
    );

void main() {
  late _MockRepo repo;
  late HouseholdDishWishService service;

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    registerFallbackValue(_lasagne);
    registerFallbackValue(<String>[]);
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    repo = _MockRepo();
    // The base service's auth pre-flight reads the registered repository.
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: 'bob');
    service = HouseholdDishWishService(repository: repo);
    when(() => repo.deleteWishes(any(), any())).thenAnswer((_) async {});
  });

  group('list', () {
    test('hides wishes older than 28 days and orders most hearts first, '
        'then the oldest', () async {
      when(() => repo.list(_hid)).thenAnswer(
        (_) async => [
          _wish('alice', 'new', ageDays: 2),
          _wish('alice', 'stale', ageDays: 29, votes: ['a', 'b', 'c']),
          _wish('alice', 'old', ageDays: 20),
          _wish('bob', 'loved', ageDays: 1, votes: ['a', 'b']),
        ],
      );
      final shown = await withClock(
        Clock.fixed(_now),
        () => service.list(_hid),
      );
      expect(shown.map((w) => w.recipeId), ['loved', 'old', 'new']);
      verify(() => repo.list(_hid)).called(1);
    });

    test('a failed read throws rather than showing an empty list', () async {
      when(() => repo.list(_hid)).thenThrow(Exception('boom'));
      await expectLater(service.list(_hid), throwsA(isA<StateError>()));
    });
  });

  group('heart writes', () {
    test('offline reaches the caller as DishWishOfflineException', () async {
      when(
        () => repo.toggleMyHeart(_hid, any()),
      ).thenThrow(const DishWishOfflineException());
      await expectLater(
        service.toggleMyHeart(_hid, _lasagne),
        throwsA(isA<DishWishOfflineException>()),
      );
    });

    test('a full household reaches the caller as '
        'DishWishCapReachedException', () async {
      when(
        () => repo.addMyHeart(_hid, any()),
      ).thenThrow(const DishWishCapReachedException());
      await expectLater(
        service.create(_hid, _lasagne),
        throwsA(isA<DishWishCapReachedException>()),
      );
    });

    test(
      'create never takes a heart off: it goes through addMyHeart',
      () async {
        when(
          () => repo.addMyHeart(_hid, any()),
        ).thenAnswer((_) async => DishWishHeartOutcome.unchanged);
        expect(
          await service.create(_hid, _lasagne),
          DishWishHeartOutcome.unchanged,
        );
        verifyNever(() => repo.toggleMyHeart(any(), any()));
      },
    );

    test('any other failure is a StateError', () async {
      when(
        () => repo.addChildHeart(_hid, any(), 'kid1'),
      ).thenThrow(Exception('refused'));
      await expectLater(
        service.addChildHeart(_hid, _lasagne, 'kid1'),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('deleteStandingIn', () {
    test('deletes only the known wishes whose dish, owner and recipe, '
        'stands in the saved week', () async {
      when(() => repo.list(_hid)).thenAnswer(
        (_) async => [
          _wish('alice', 'r1'),
          _wish('bob', 'r2'),
          _wish('carol', 'r3'),
        ],
      );
      await withClock(Clock.fixed(_now), () => service.list(_hid));
      final deleted = await service.deleteStandingIn(
        _savedWeek([
          _dish('r1', 'alice'),
          // Same recipe id, another owner: not the wished dish.
          _dish('r2', 'carol'),
          _dish('r3', null),
        ]),
      );
      expect(deleted, 1);
      final ids =
          verify(
                () => repo.deleteWishes(_hid, captureAny()),
              ).captured.single
              as Iterable<String>;
      expect(ids.toSet(), {'alice_r1'});
    });

    test('a wish this session hearted counts too, without a read', () async {
      when(
        () => repo.addMyHeart(_hid, any()),
      ).thenAnswer((_) async => DishWishHeartOutcome.created);
      await service.create(_hid, _lasagne);
      final deleted = await service.deleteStandingIn(
        _savedWeek([_dish('r1', 'alice')]),
      );
      expect(deleted, 1);
      verifyNever(() => repo.list(any()));
    });

    test('with no wishes known it neither reads nor writes', () async {
      final deleted = await service.deleteStandingIn(
        _savedWeek([_dish('r1', 'alice')]),
      );
      expect(deleted, 0);
      verifyNever(() => repo.list(any()));
      verifyNever(() => repo.deleteWishes(any(), any()));
    });

    test('a failed delete after a good save is logged, never thrown, and '
        'the wish stays known for the next try', () async {
      when(
        () => repo.list(_hid),
      ).thenAnswer((_) async => [_wish('alice', 'r1')]);
      await withClock(Clock.fixed(_now), () => service.list(_hid));
      when(
        () => repo.deleteWishes(any(), any()),
      ).thenThrow(Exception('offline'));
      final week = _savedWeek([_dish('r1', 'alice')]);
      expect(await service.deleteStandingIn(week), 0);

      when(() => repo.deleteWishes(any(), any())).thenAnswer((_) async {});
      expect(await service.deleteStandingIn(week), 1);
    });
  });

  test('followSavedWeeks deletes the standing wishes of each saved '
      'household week', () async {
    when(
      () => repo.list(_hid),
    ).thenAnswer((_) async => [_wish('alice', 'r1'), _wish('bob', 'r2')]);
    await withClock(Clock.fixed(_now), () => service.list(_hid));
    final saves = StreamController<WeeklyMenuPlan>();
    service.followSavedWeeks(saves.stream);

    saves.add(_savedWeek([_dish('r1', 'alice')]));
    await pumpEventQueue();

    final ids =
        verify(() => repo.deleteWishes(_hid, captureAny())).captured.single
            as Iterable<String>;
    expect(ids.toSet(), {'alice_r1'});
    await saves.close();
    await service.dispose();
  });

  group('standingInSavedWeeks', () {
    test('asks from the week of now on', () async {
      when(
        () => repo.dishesInSavedWeeksFrom(_hid, any()),
      ).thenAnswer((_) async => {'alice_r1'});
      final standing = await service.standingInSavedWeeks(_hid, now: _now);
      expect(standing, {'alice_r1'});
      verify(() => repo.dishesInSavedWeeksFrom(_hid, '2026-W53')).called(1);
    });

    test('a failed read is no dishes, never a thrown suggestion', () async {
      when(
        () => repo.dishesInSavedWeeksFrom(_hid, any()),
      ).thenThrow(Exception('offline'));
      expect(await service.standingInSavedWeeks(_hid, now: _now), isEmpty);
    });
  });
}
