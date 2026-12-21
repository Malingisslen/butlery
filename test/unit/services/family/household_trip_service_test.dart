// The trips service (hushållet del 5b): the trips are read fresh and a failed
// read counts everyone home; the own trip is the device copy, kept in step
// with the saves, deletes and reads, and thrown away when it has ended, is
// another household's, or the household no longer applies.

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/models/family/household_trip.dart';
import 'package:butlery/repositories/interfaces/household_trip_repository.dart';
import 'package:butlery/services/family/household_trip_service.dart';
import 'package:butlery/services/family/own_trip_store.dart';

class _FakeTrips implements HouseholdTripRepository {
  Object? readError;
  Object? writeError;
  List<HouseholdTrip> stored = [];
  int reads = 0;

  @override
  Future<List<HouseholdTrip>> readTrips(String householdId) async {
    reads++;
    if (readError case final e?) throw e;
    return [...stored];
  }

  @override
  Future<void> saveOwnTrip(
    String householdId,
    DateTime from,
    DateTime to,
  ) async {
    if (writeError case final e?) throw e;
    stored = [
      for (final t in stored)
        if (t.uid != 'alice') t,
      HouseholdTrip(uid: 'alice', from: from, to: to),
    ];
  }

  @override
  Future<void> deleteOwnTrip(String householdId) async {
    if (writeError case final e?) throw e;
    stored = [
      for (final t in stored)
        if (t.uid != 'alice') t,
    ];
  }
}

void main() {
  const store = OwnTripStore();
  late _FakeTrips repo;
  late String? uid;
  late HouseholdTripService service;

  HouseholdTrip aliceTrip({int fromDay = 22, int toDay = 24}) => HouseholdTrip(
    uid: 'alice',
    from: DateTime(2026, 12, fromDay),
    to: DateTime(2026, 12, toDay),
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    repo = _FakeTrips();
    uid = 'alice';
    service = HouseholdTripService(repository: repo, currentUserId: () => uid);
  });

  group('readTrips', () {
    test(
      'a failed read is answered with no trips, so all count as home',
      () async {
        repo.readError = StateError('offline');
        expect(await service.readTrips('h1'), isEmpty);
      },
    );

    test('reads again every time: no session cache', () async {
      repo.stored = [aliceTrip()];
      expect(await service.readTrips('h1'), hasLength(1));
      repo.stored = [];
      expect(await service.readTrips('h1'), isEmpty);
      expect(repo.reads, 2);
    });

    test('a trip saved on another phone becomes the device copy', () async {
      repo.stored = [
        aliceTrip(),
        HouseholdTrip(
          uid: 'bob',
          from: DateTime(2026, 12, 21),
          to: DateTime(2026, 12, 21),
        ),
      ];
      await service.ensureLoaded();
      await service.readTrips('h1');

      expect(
        onTodaySync(() => service.ownTrip(householdId: 'h1')),
        aliceTrip(),
      );
      final copy = await store.read('alice');
      expect(copy?.householdId, 'h1');
      expect(copy?.trip, aliceTrip());
    });

    test(
      'a trip deleted on another phone takes the device copy with it',
      () async {
        await store.write('alice', householdId: 'h1', trip: aliceTrip());
        await service.ensureLoaded();
        repo.stored = [];

        await service.readTrips('h1');

        expect(onTodaySync(() => service.ownTrip(householdId: 'h1')), isNull);
        expect(await store.read('alice'), isNull);
      },
    );

    test('a failed read leaves the device copy alone', () async {
      await store.write('alice', householdId: 'h1', trip: aliceTrip());
      await service.ensureLoaded();
      repo.readError = StateError('offline');

      await service.readTrips('h1');

      expect(
        onTodaySync(() => service.ownTrip(householdId: 'h1')),
        aliceTrip(),
      );
    });

    test('a refused read (no longer a member) drops the copy', () async {
      await store.write('alice', householdId: 'h1', trip: aliceTrip());
      await service.ensureLoaded();
      repo.readError = PermissionDeniedException('not a member');

      expect(await service.readTrips('h1'), isEmpty);

      expect(onTodaySync(() => service.ownTrip(householdId: 'h1')), isNull);
      expect(await store.read('alice'), isNull);
    });
  });

  group('saveOwnTrip and deleteOwnTrip', () {
    test('a save updates the device copy and notifies', () async {
      var notified = 0;
      service.addListener(() => notified++);

      await service.saveOwnTrip(
        'h1',
        DateTime(2026, 12, 22),
        DateTime(2026, 12, 24),
      );

      expect(notified, greaterThan(0));
      expect(
        onTodaySync(() => service.ownTrip(householdId: 'h1')),
        aliceTrip(),
      );
      final copy = await store.read('alice');
      expect(copy?.householdId, 'h1');
      expect(copy?.trip, aliceTrip());
    });

    test('a refused save throws and leaves the copy as it was', () async {
      await store.write('alice', householdId: 'h1', trip: aliceTrip());
      await service.ensureLoaded();
      repo.writeError = const HouseholdTripOfflineException();

      await expectLater(
        service.saveOwnTrip(
          'h1',
          DateTime(2026, 12, 22),
          DateTime(2026, 12, 30),
        ),
        throwsA(isA<HouseholdTripOfflineException>()),
      );

      expect(
        onTodaySync(() => service.ownTrip(householdId: 'h1')),
        aliceTrip(),
      );
      expect((await store.read('alice'))?.trip, aliceTrip());
    });

    test('a delete clears the copy', () async {
      await service.saveOwnTrip(
        'h1',
        DateTime(2026, 12, 22),
        DateTime(2026, 12, 24),
      );
      await service.deleteOwnTrip('h1');

      expect(onTodaySync(() => service.ownTrip(householdId: 'h1')), isNull);
      expect(await store.read('alice'), isNull);
    });

    test('a refused delete throws and the copy stays', () async {
      await service.saveOwnTrip(
        'h1',
        DateTime(2026, 12, 22),
        DateTime(2026, 12, 24),
      );
      repo.writeError = const HouseholdTripOfflineException();

      await expectLater(
        service.deleteOwnTrip('h1'),
        throwsA(isA<HouseholdTripOfflineException>()),
      );
      expect(
        onTodaySync(() => service.ownTrip(householdId: 'h1')),
        aliceTrip(),
      );
    });

    test('signed out, a save is refused before anything is sent', () async {
      uid = null;
      await expectLater(
        service.saveOwnTrip(
          'h1',
          DateTime(2026, 12, 22),
          DateTime(2026, 12, 24),
        ),
        throwsStateError,
      );
      expect(repo.stored, isEmpty);
    });
  });

  group('ownTrip', () {
    test(
      'loads the device copy on first ask and notifies when it is there',
      () async {
        await store.write('alice', householdId: 'h1', trip: aliceTrip());
        var notified = 0;
        service.addListener(() => notified++);

        expect(onTodaySync(() => service.ownTrip(householdId: 'h1')), isNull);
        await service.ensureLoaded();

        expect(notified, 1);
        expect(
          onTodaySync(() => service.ownTrip(householdId: 'h1')),
          aliceTrip(),
        );
      },
    );

    test('a copy that ended before yesterday is thrown away', () async {
      await store.write(
        'alice',
        householdId: 'h1',
        trip: aliceTrip(fromDay: 10, toDay: 18),
      );
      await service.ensureLoaded();

      expect(onTodaySync(() => service.ownTrip(householdId: 'h1')), isNull);
      await pumpEventQueue();
      expect(await store.read('alice'), isNull);
    });

    test('a copy that ended yesterday still stands', () async {
      final yesterday = aliceTrip(fromDay: 15, toDay: 19);
      await store.write('alice', householdId: 'h1', trip: yesterday);
      await service.ensureLoaded();

      expect(
        onTodaySync(() => service.ownTrip(householdId: 'h1')),
        yesterday,
      );
    });

    test(
      'a copy from another household answers null and is thrown away',
      () async {
        await store.write('alice', householdId: 'h1', trip: aliceTrip());
        await service.ensureLoaded();

        expect(onTodaySync(() => service.ownTrip(householdId: 'h2')), isNull);
        await pumpEventQueue();
        expect(await store.read('alice'), isNull);
      },
    );

    test('another account on the same phone sees no copy', () async {
      await store.write('alice', householdId: 'h1', trip: aliceTrip());
      await service.ensureLoaded();
      expect(onTodaySync(() => service.ownTrip(householdId: 'h1')), isNotNull);

      uid = 'bob';
      expect(onTodaySync(() => service.ownTrip(householdId: 'h1')), isNull);
      await service.ensureLoaded();
      expect(onTodaySync(() => service.ownTrip(householdId: 'h1')), isNull);
    });
  });

  group('forgetHousehold', () {
    test('drops the copy on the device and notifies', () async {
      await store.write('alice', householdId: 'h1', trip: aliceTrip());
      await service.ensureLoaded();
      var notified = 0;
      service.addListener(() => notified++);

      service.forgetHousehold();
      await pumpEventQueue();

      expect(notified, 1);
      expect(onTodaySync(() => service.ownTrip(householdId: 'h1')), isNull);
      expect(await store.read('alice'), isNull);
    });

    test('before the copy is loaded it still goes, and the load does not '
        'bring it back', () async {
      await store.write('alice', householdId: 'h1', trip: aliceTrip());

      final load = service.ensureLoaded();
      service.forgetHousehold();
      await load;
      await pumpEventQueue();

      expect(onTodaySync(() => service.ownTrip(householdId: 'h1')), isNull);
      expect(await store.read('alice'), isNull);
    });
  });
}

T onTodaySync<T>(T Function() body) =>
    withClock(Clock.fixed(DateTime(2026, 12, 20, 9)), body);
