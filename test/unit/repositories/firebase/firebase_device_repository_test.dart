/// `cleanupOldDevices` switches off the devices a person no longer uses, and
/// `retireOtherRowsOfToken` the other rows holding this phone's token.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/repositories/firebase/firebase_device_repository.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late FirebaseDeviceRepository repo;
  final cutoff = DateTime.utc(2026, 5);

  setUp(() {
    firestore = FakeFirebaseFirestore();
    repo = FirebaseDeviceRepository(
      firestore: firestore,
      authRepository: FakeAuthRepository()
        ..setAuthState(userId: 'me', isAuthenticated: true),
    );
  });

  Future<void> seed(String id, String userId, DateTime lastSeen) =>
      firestore.collection('user_fcm_tokens').doc(id).set({
        'userId': userId,
        'isActive': true,
        'lastSeen': Timestamp.fromDate(lastSeen),
      });

  Future<Object?> field(String id, String name) async =>
      (await firestore.collection('user_fcm_tokens').doc(id).get())
          .data()![name];

  test('an unused device is switched off, others are left', () async {
    await seed('me_old', 'me', DateTime.utc(2026, 1));
    await seed('me_new', 'me', DateTime.utc(2026, 6));
    await seed('you_old', 'you', DateTime.utc(2026, 1));

    await repo.cleanupOldDevices('me', cutoff);

    expect(await field('me_old', 'isActive'), isFalse);
    expect(await field('me_new', 'isActive'), isTrue);
    expect(await field('you_old', 'isActive'), isTrue);
  });

  test('devices already switched off do not use up the page', () async {
    for (var i = 0; i < 100; i++) {
      final id = 'me_off_${'$i'.padLeft(3, '0')}';
      await seed(id, 'me', DateTime.utc(2025));
      await firestore.collection('user_fcm_tokens').doc(id).update({
        'isActive': false,
      });
    }
    await seed('me_old', 'me', DateTime.utc(2026, 1));

    await repo.cleanupOldDevices('me', cutoff);

    expect(await field('me_old', 'isActive'), isFalse);
  });

  test('a phone whose token never changes still counts as used', () async {
    await seed('me_phone', 'me', DateTime.utc(2026, 1));

    await repo.updateTokenTimestamp('me_phone');
    await repo.cleanupOldDevices('me', cutoff);

    expect(await field('me_phone', 'isActive'), isTrue);
  });

  test(
    'only the same user\'s other active rows with this token are retired',
    () async {
      Future<void> row(
        String id,
        String userId,
        String token, {
        bool isActive = true,
      }) => firestore.collection('user_fcm_tokens').doc(id).set({
        'userId': userId,
        'token': token,
        'isActive': isActive,
        'lastUpdated': Timestamp.fromDate(DateTime.utc(2026)),
      });
      await row('me_keep', 'me', 't1');
      await row('me_earlier', 'me', 't1');
      await row('me_other_phone', 'me', 't2');
      await row('me_already_off', 'me', 't1', isActive: false);
      await row('you_same_token', 'you', 't1');

      await repo.retireOtherRowsOfToken('me', 't1', keepDocId: 'me_keep');

      expect(await field('me_keep', 'isActive'), isTrue);
      expect(await field('me_earlier', 'isActive'), isFalse);
      expect(await field('me_other_phone', 'isActive'), isTrue);
      expect(await field('me_already_off', 'isActive'), isFalse);
      expect(await field('you_same_token', 'isActive'), isTrue);
    },
  );
}
