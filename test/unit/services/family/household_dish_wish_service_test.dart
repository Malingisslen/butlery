/// Hushållet del 6b: the service both the wishes page and the suggestion's
/// placement read through. It hides wishes older than 28 days, lets the
/// offline and cap refusals reach the caller as themselves, and after a
/// saved week deletes only the known wishes that save fulfilled.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/household_dish_wish.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/household_dish_wish_repository.dart';
import 'package:butlery/services/family/household_dish_wish_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart'
    show SavedHouseholdWeek;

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

  group('followSavedWeeks', () {
    late StreamController<SavedHouseholdWeek> saves;

    setUp(() {
      // Sync, so the save is heard inside each fakeAsync zone.
      saves = StreamController<SavedHouseholdWeek>(sync: true);
    });

    /// Runs [body] with the wishes [known] to the service, which follows
    /// [saves].
    void following(
      List<HouseholdDishWish> known,
      void Function(FakeAsync async) body,
    ) => fakeAsync((async) {
      when(() => repo.list(_hid)).thenAnswer((_) async => known);
      unawaited(service.list(_hid));
      async.flushMicrotasks();
      service.followSavedWeeks(saves.stream);
      body(async);
      unawaited(service.dispose());
      async.flushMicrotasks();
    }, initialTime: _now);

    void save(
      List<WeeklyMenuPlanEntry> entries, {
      List<WeeklyMenuPlanEntry>? added,
    }) => saves.add((week: _savedWeek(entries), added: added ?? entries));

    Set<String> deleted() =>
        (verify(() => repo.deleteWishes(_hid, captureAny())).captured.single
                as Iterable<String>)
            .toSet();

    test('deletes only the known wishes whose dish, owner and recipe, the '
        'save put in the week, once Ångra is past', () {
      following(
        [_wish('alice', 'r1'), _wish('bob', 'r2'), _wish('carol', 'r3')],
        (async) {
          save([
            _dish('r1', 'alice'),
            // Same recipe id, another owner: not the wished dish.
            _dish('r2', 'carol'),
            _dish('r3', null),
          ]);
          async.elapse(const Duration(seconds: 29));
          verifyNever(() => repo.deleteWishes(any(), any()));
          async.elapse(const Duration(seconds: 1));
          expect(deleted(), {'alice_r1'});
        },
      );
    });

    test('a dish that already stood in the week keeps its wish '
        '(BUT-2541)', () {
      following([_wish('alice', 'tonight')], (async) {
        save([_dish('tonight', 'alice'), _dish('x', 'bob')], added: const []);
        async.elapse(const Duration(minutes: 1));
        verifyNever(() => repo.deleteWishes(any(), any()));
      });
    });

    test('a suggestion taken back within the wait keeps its wishes', () {
      following([_wish('alice', 'r1'), _wish('bob', 'r2')], (async) {
        save([_dish('r1', 'alice'), _dish('r2', 'bob')]);
        async.elapse(const Duration(seconds: 5));
        save([_dish('r2', 'bob')], added: const []);
        async.elapse(const Duration(minutes: 1));
        expect(deleted(), {'bob_r2'});
      });
    });

    test('a dish wished for after the save keeps its wish', () {
      when(
        () => repo.addMyHeart(_hid, any()),
      ).thenAnswer((_) async => DishWishHeartOutcome.created);
      following(const [], (async) {
        save([_dish('r1', 'alice')]);
        unawaited(service.create(_hid, _lasagne));
        async.elapse(const Duration(minutes: 1));
        verifyNever(() => repo.deleteWishes(any(), any()));
      });
    });

    test('a wish this session hearted counts too, and with none known '
        'nothing is written', () {
      when(
        () => repo.addMyHeart(_hid, any()),
      ).thenAnswer((_) async => DishWishHeartOutcome.created);
      following(const [], (async) {
        save([_dish('r1', 'alice')]);
        async.elapse(const Duration(minutes: 1));
        verifyNever(() => repo.deleteWishes(any(), any()));

        unawaited(service.create(_hid, _lasagne));
        async.flushMicrotasks();
        save([_dish('r1', 'alice')]);
        async.elapse(const Duration(minutes: 1));
        expect(deleted(), {'alice_r1'});
      });
    });

    test('a failed delete is logged, never thrown, and the wish stays known '
        'for the next save', () {
      following([_wish('alice', 'r1')], (async) {
        when(
          () => repo.deleteWishes(any(), any()),
        ).thenThrow(Exception('offline'));
        save([_dish('r1', 'alice')]);
        async.elapse(const Duration(minutes: 1));
        expect(deleted(), {'alice_r1'});

        when(() => repo.deleteWishes(any(), any())).thenAnswer((_) async {});
        save([_dish('r1', 'alice')]);
        async.elapse(const Duration(minutes: 1));
        expect(deleted(), {'alice_r1'});
      });
    });
  });

  test('an undo that found no heart of mine does not make the wish known', () {
    fakeAsync((async) {
      when(
        () => repo.removeMyHeart(_hid, any()),
      ).thenAnswer((_) async => DishWishHeartOutcome.unchanged);
      final saves = StreamController<SavedHouseholdWeek>(sync: true);
      service.followSavedWeeks(saves.stream);
      unawaited(service.removeMyHeart(_hid, _lasagne));
      async.flushMicrotasks();
      final entries = [_dish('r1', 'alice')];
      saves.add((week: _savedWeek(entries), added: entries));
      async.elapse(const Duration(minutes: 1));
      verifyNever(() => repo.deleteWishes(any(), any()));
    });
  });

  group('fulfilledIn', () {
    // _now is a Tuesday in week 2026-W53; the wishes are a day old.
    final thisWeek = DateTime(2026, 12, 28);
    final nextWeek = DateTime(2027, 1, 4);

    Future<Set<String>> fulfilled(
      HouseholdDishWish wish,
      DateTime week, {
      String? proposedBy,
      DateTime? changedAt,
    }) {
      when(() => repo.dishesInSavedWeeksFrom(_hid, any())).thenAnswer(
        (_) async => [
          (
            wishId: wish.id,
            weekStart: week,
            proposedBy: proposedBy,
            changedAt: changedAt,
          ),
        ],
      );
      return service.fulfilledIn(_hid, [wish], now: _now);
    }

    HouseholdDishWish wish({String? proposedBy = 'bob', DateTime? hearted}) =>
        HouseholdDishWish(
          id: 'alice_r1',
          recipeId: 'r1',
          recipeOwnerId: 'alice',
          recipeTitle: 'Lasagne',
          proposedBy: proposedBy,
          votedInBy: const ['bob'],
          createdAt: _now.subtract(const Duration(days: 1)),
          updatedAt: hearted,
        );

    test('asks from the week of now on; a later week has taken it', () async {
      expect(await fulfilled(wish(), nextWeek), {'alice_r1'});
      verify(() => repo.dishesInSavedWeeksFrom(_hid, '2026-W53')).called(1);
    });

    test('a dish that stood there before it was wished for has not taken '
        'it', () async {
      expect(await fulfilled(wish(), thisWeek), isEmpty);
      expect(
        await fulfilled(
          wish(),
          nextWeek,
          changedAt: _now.subtract(const Duration(days: 2)),
        ),
        isEmpty,
      );
    });

    test('in the week it was wished in, moving the dish that stood there has '
        'not taken it, a suggestion made from the wish has', () async {
      final later = _now.subtract(const Duration(hours: 1));
      expect(await fulfilled(wish(), thisWeek, changedAt: later), isEmpty);
      expect(
        await fulfilled(
          wish(),
          thisWeek,
          changedAt: later,
          proposedBy: 'bob',
        ),
        {'alice_r1'},
      );
    });

    test(
      'a heart given after the dish was planned asks for it again',
      () async {
        expect(
          await fulfilled(
            wish(hearted: _now),
            nextWeek,
            changedAt: _now.subtract(const Duration(hours: 1)),
          ),
          isEmpty,
        );
      },
    );

    test('a failed read is no dishes, never a thrown suggestion', () async {
      when(
        () => repo.dishesInSavedWeeksFrom(_hid, any()),
      ).thenThrow(Exception('offline'));
      expect(await service.fulfilledIn(_hid, [wish()], now: _now), isEmpty);
    });
  });

  test('wishFor hides a wish older than 28 days', () async {
    when(
      () => repo.wishFor(_hid, recipeOwnerId: 'alice', recipeId: 'r1'),
    ).thenAnswer((_) async => _wish('alice', 'r1', ageDays: 29));
    final wish = await withClock(
      Clock.fixed(_now),
      () => service.wishFor(_hid, recipeOwnerId: 'alice', recipeId: 'r1'),
    );
    expect(wish, isNull);
  });
}
