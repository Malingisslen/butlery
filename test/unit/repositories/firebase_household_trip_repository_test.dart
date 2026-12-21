/// Hushållet del 5b: members' trips under `households/{hid}/household_away`.
/// What is proved here is the shape each write leaves (the one
/// `firestore.rules` accepts), the client-side refusals, and the permission
/// checks; the rules themselves are the emulator suite's
/// (`household-away-rules.test.ts`). FakeFirebaseFirestore ignores
/// `GetOptions(source:)`, so the server-only read is not proved here.
library;

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/models/family/household_trip.dart';
import 'package:butlery/repositories/firebase/firebase_household_trip_repository.dart';

import '../../infrastructure/mocks/production_mocks.dart';

const _hid = 'h1';
final _today = DateTime(2026, 12, 20, 10);

/// Offline, Firestore refuses a transaction with `unavailable`.
class _OfflineFirestore extends FakeFirebaseFirestore {
  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) => Future.error(
    FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
  );
}

FirebaseHouseholdTripRepository _as(FakeFirebaseFirestore f, String uid) {
  final auth = FakeAuthRepository();
  auth.setAuthState(
    user: FakeUser(uid: uid),
    userId: uid,
    isAuthenticated: true,
  );
  return FirebaseHouseholdTripRepository(firestore: f, authRepository: auth);
}

CollectionReference<Map<String, dynamic>> _trips(FakeFirebaseFirestore f) =>
    f.collection('households').doc(_hid).collection('household_away');

Future<void> _household(FakeFirebaseFirestore f) =>
    f.collection('households').doc(_hid).set({
      'memberUserIds': ['alice', 'bob', 'teen'],
    });

Future<void> _seed(
  FakeFirebaseFirestore f,
  String uid,
  String from,
  String to,
) => _trips(f).doc(uid).set({
  'uid': uid,
  'from': from,
  'to': to,
  'updatedAt': Timestamp.fromDate(DateTime(2026, 12, 1)),
});

void main() {
  late FakeFirebaseFirestore firestore;

  setUp(() async {
    firestore = FakeFirebaseFirestore();
    await _household(firestore);
  });

  Future<T> onToday<T>(Future<T> Function() body) =>
      withClock(Clock.fixed(_today), body);

  group('readTrips', () {
    test('returns every member\'s trip that has not ended', () async {
      await _seed(firestore, 'alice', '2026-12-22', '2026-12-24');
      // Ended yesterday: still counts, the sweep's margin.
      await _seed(firestore, 'bob', '2026-12-15', '2026-12-19');
      // Ended the day before yesterday: gone.
      await _seed(firestore, 'teen', '2026-12-10', '2026-12-18');

      final trips = await onToday(() => _as(firestore, 'bob').readTrips(_hid));

      expect({for (final t in trips) t.uid}, {'alice', 'bob'});
      final alice = trips.firstWhere((t) => t.uid == 'alice');
      expect(alice.from, DateTime(2026, 12, 22));
      expect(alice.to, DateTime(2026, 12, 24));
    });

    test('a malformed trip is skipped, not the whole read', () async {
      await _seed(firestore, 'alice', '2026-12-22', '2026-12-24');
      await _seed(firestore, 'bob', 'soon', '2026-12-24');

      final trips = await onToday(() => _as(firestore, 'bob').readTrips(_hid));

      expect(trips.map((t) => t.uid), ['alice']);
    });

    test('a teen member reads the household\'s trips', () async {
      await _seed(firestore, 'alice', '2026-12-22', '2026-12-24');
      final trips = await onToday(() => _as(firestore, 'teen').readTrips(_hid));
      expect(trips, hasLength(1));
    });
  });

  group('saveOwnTrip', () {
    test(
      'writes the caller\'s own document in exactly the rule\'s shape',
      () async {
        await _as(
          firestore,
          'teen',
        ).saveOwnTrip(_hid, DateTime(2026, 12, 22, 18), DateTime(2027, 1, 2));

        final docs = (await _trips(firestore).get()).docs;
        expect(docs.map((d) => d.id), ['teen']);
        final data = docs.single.data();
        expect(data.keys.toSet(), {'uid', 'from', 'to', 'updatedAt'});
        expect(data['uid'], 'teen');
        expect(data['from'], '2026-12-22');
        expect(data['to'], '2027-01-02');
        expect(data['updatedAt'], isA<Timestamp>());
      },
    );

    test('a second save replaces the first: one trip per person', () async {
      final repo = _as(firestore, 'alice');
      await repo.saveOwnTrip(
        _hid,
        DateTime(2026, 12, 22),
        DateTime(2026, 12, 24),
      );
      await repo.saveOwnTrip(
        _hid,
        DateTime(2026, 12, 22),
        DateTime(2026, 12, 30),
      );

      final docs = (await _trips(firestore).get()).docs;
      expect(docs, hasLength(1));
      expect(docs.single.data()['to'], '2026-12-30');
    });

    test('28 days counting both ends is written', () async {
      await _as(
        firestore,
        'alice',
      ).saveOwnTrip(_hid, DateTime(2026, 12, 22), DateTime(2027, 1, 18));
      expect((await _trips(firestore).doc('alice').get()).exists, isTrue);
    });

    test('29 days is refused before anything is sent', () async {
      await expectLater(
        _as(
          firestore,
          'alice',
        ).saveOwnTrip(_hid, DateTime(2026, 12, 22), DateTime(2027, 1, 19)),
        throwsArgumentError,
      );
      expect((await _trips(firestore).get()).docs, isEmpty);
    });

    test(
      'an end before the start is refused before anything is sent',
      () async {
        await expectLater(
          _as(
            firestore,
            'alice',
          ).saveOwnTrip(_hid, DateTime(2026, 12, 24), DateTime(2026, 12, 23)),
          throwsArgumentError,
        );
        expect((await _trips(firestore).get()).docs, isEmpty);
      },
    );

    test(
      'offline it fails as offline instead of waiting in the queue',
      () async {
        final offline = _OfflineFirestore();
        await _household(offline);
        await expectLater(
          _as(
            offline,
            'alice',
          ).saveOwnTrip(_hid, DateTime(2026, 12, 22), DateTime(2026, 12, 24)),
          throwsA(isA<HouseholdTripOfflineException>()),
        );
        expect((await _trips(offline).get()).docs, isEmpty);
      },
    );
  });

  group('deleteOwnTrip', () {
    test('deletes the caller\'s trip and leaves the others\'', () async {
      await _seed(firestore, 'alice', '2026-12-22', '2026-12-24');
      await _seed(firestore, 'bob', '2026-12-22', '2026-12-24');

      await _as(firestore, 'alice').deleteOwnTrip(_hid);

      final docs = (await _trips(firestore).get()).docs;
      expect(docs.map((d) => d.id), ['bob']);
    });

    test('offline it fails as offline and the trip stays', () async {
      final offline = _OfflineFirestore();
      await _household(offline);
      await _seed(offline, 'alice', '2026-12-22', '2026-12-24');
      await expectLater(
        _as(offline, 'alice').deleteOwnTrip(_hid),
        throwsA(isA<HouseholdTripOfflineException>()),
      );
      expect((await _trips(offline).doc('alice').get()).exists, isTrue);
    });
  });

  group('permissions', () {
    final ownTrip = HouseholdTrip(
      uid: 'alice',
      from: DateTime(2026, 12, 22),
      to: DateTime(2026, 12, 24),
    );

    test('a non-member is refused a read before anything is read', () async {
      await _seed(firestore, 'alice', '2026-12-22', '2026-12-24');
      await expectLater(
        onToday(() => _as(firestore, 'mallory').readTrips(_hid)),
        throwsA(isA<PermissionDeniedException>()),
      );
    });

    test('a non-member is refused a save and nothing is written', () async {
      await expectLater(
        _as(
          firestore,
          'mallory',
        ).saveOwnTrip(_hid, DateTime(2026, 12, 22), DateTime(2026, 12, 24)),
        throwsA(isA<PermissionDeniedException>()),
      );
      expect((await _trips(firestore).get()).docs, isEmpty);
    });

    test('a non-member is refused a delete', () async {
      await expectLater(
        _as(firestore, 'mallory').deleteOwnTrip(_hid),
        throwsA(isA<PermissionDeniedException>()),
      );
    });

    test('a household that does not exist reads as not a member', () async {
      await expectLater(
        onToday(() => _as(firestore, 'alice').readTrips('nope')),
        throwsA(isA<PermissionDeniedException>()),
      );
    });

    test('create and update are allowed for one\'s own trip only', () async {
      final alice = _as(firestore, 'alice');
      expect(await alice.validateCreatePermission('alice', ownTrip), isTrue);
      expect(await alice.validateCreatePermission('bob', ownTrip), isFalse);
      expect(
        await alice.validateUpdatePermission('alice', 'alice', ownTrip),
        isTrue,
      );
      expect(
        await alice.validateUpdatePermission('bob', 'alice', ownTrip),
        isFalse,
      );
      expect(
        await alice.validateUpdatePermission('alice', 'bob', ownTrip),
        isFalse,
      );
    });

    test('a trip too long is refused by the create check too', () async {
      final tooLong = HouseholdTrip(
        uid: 'alice',
        from: DateTime(2026, 12, 1),
        to: DateTime(2026, 12, 29),
      );
      expect(
        await _as(
          firestore,
          'alice',
        ).validateCreatePermission('alice', tooLong),
        isFalse,
      );
    });

    test('delete is allowed on one\'s own document only', () async {
      final alice = _as(firestore, 'alice');
      expect(await alice.validateDeletePermission('alice', 'alice'), isTrue);
      expect(await alice.validateDeletePermission('alice', 'bob'), isFalse);
    });

    test('read is allowed to every member, a teen included', () async {
      final repo = _as(firestore, 'alice');
      expect(await repo.validateReadPermission('teen', _hid, null), isTrue);
      expect(await repo.validateReadPermission('bob', _hid, null), isTrue);
      expect(await repo.validateReadPermission('mallory', _hid, null), isFalse);
    });

    test('signed out, every operation refuses', () async {
      final auth = FakeAuthRepository();
      final repo = FirebaseHouseholdTripRepository(
        firestore: firestore,
        authRepository: auth,
      );
      await expectLater(
        repo.readTrips(_hid),
        throwsA(isA<AuthenticationException>()),
      );
      await expectLater(
        repo.saveOwnTrip(_hid, DateTime(2026, 12, 22), DateTime(2026, 12, 24)),
        throwsA(isA<AuthenticationException>()),
      );
      await expectLater(
        repo.deleteOwnTrip(_hid),
        throwsA(isA<AuthenticationException>()),
      );
      expect((await _trips(firestore).get()).docs, isEmpty);
    });
  });
}
