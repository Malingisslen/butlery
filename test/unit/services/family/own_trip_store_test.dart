// The person's own trip kept on this device (hushållet del 5b): per account,
// with its household, and gone on every sign-out.

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/family/household_trip.dart';
import 'package:butlery/services/auth/local_user_data_registry.dart';
import 'package:butlery/services/family/own_trip_store.dart';

void main() {
  const store = OwnTripStore();
  final trip = HouseholdTrip(
    uid: 'alice',
    from: DateTime(2026, 12, 22),
    to: DateTime(2027, 1, 3),
  );

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'a written copy reads back with its household, for that account only',
    () async {
      await store.write('alice', householdId: 'h1', trip: trip);

      final copy = await store.read('alice');
      expect(copy?.householdId, 'h1');
      expect(copy?.trip, trip);
      expect(await store.read('bob'), isNull);
    },
  );

  test('a second write replaces the first', () async {
    await store.write('alice', householdId: 'h1', trip: trip);
    final shorter = HouseholdTrip(
      uid: 'alice',
      from: DateTime(2026, 12, 22),
      to: DateTime(2026, 12, 23),
    );
    await store.write('alice', householdId: 'h2', trip: shorter);

    final copy = await store.read('alice');
    expect(copy?.householdId, 'h2');
    expect(copy?.trip, shorter);
  });

  test('clear takes one account\'s copy and leaves another\'s', () async {
    await store.write('alice', householdId: 'h1', trip: trip);
    await store.write('bob', householdId: 'h1', trip: trip);

    await store.clear('alice');

    expect(await store.read('alice'), isNull);
    expect(await store.read('bob'), isNotNull);
  });

  test('a damaged value reads as no copy', () async {
    SharedPreferences.setMockInitialValues({
      '${OwnTripStore.keyPrefix}alice': '{"householdId":"h1","from":"soon"}',
    });
    expect(await store.read('alice'), isNull);
  });

  test('clearAll takes every account\'s copy and nothing else', () async {
    SharedPreferences.setMockInitialValues({'unrelated': 'kept'});
    await store.write('alice', householdId: 'h1', trip: trip);
    await store.write('bob', householdId: 'h2', trip: trip);

    await OwnTripStore.clearAll();

    expect(await store.read('alice'), isNull);
    expect(await store.read('bob'), isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('unrelated'), 'kept');
  });

  for (final reason in DeviceCleanupReason.values) {
    test('a sign-out ($reason) clears every copy', () async {
      await store.write('alice', householdId: 'h1', trip: trip);
      await store.write('bob', householdId: 'h1', trip: trip);

      await LocalUserDataRegistry.clearDrafts(userId: 'alice', reason: reason);

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getKeys().where((k) => k.startsWith(OwnTripStore.keyPrefix)),
        isEmpty,
      );
    });
  }
}
