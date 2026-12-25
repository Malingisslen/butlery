import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/admin/food_correction.dart';
import 'package:butlery/repositories/firebase/firebase_food_correction_repository.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

void main() {
  test('fetches from three submissions, most first, and skips a broken '
      'document', () async {
    final db = FakeFirebaseFirestore();
    final col = db
        .collection('analytics')
        .doc('ingredients')
        .collection('food_corrections');
    Map<String, dynamic> doc(int count) => {
      'name': 'vara $count',
      'kind': 'ingredient',
      'target': 'x',
      'count': count,
      'lastSeenDay': '2026-12-20',
    };
    await col.doc('two').set(doc(2));
    await col.doc('three').set(doc(3));
    await col.doc('nine').set(doc(9));
    await col.doc('broken').set({...doc(5), 'kind': 'other'});
    final auth = FakeAuthRepository()
      ..setAuthState(
        user: FakeUser(uid: 'admin'),
        userId: 'admin',
        isAuthenticated: true,
      );

    final queue = await FirebaseFoodCorrectionRepository(
      firestore: db,
      authRepository: auth,
    ).fetchQueue();

    expect([for (final c in queue) c.id], ['nine', 'three']);
  });

  test(
    'reading is for the signed-in account; no client writes a row',
    () async {
      final repository = FirebaseFoodCorrectionRepository(
        firestore: FakeFirebaseFirestore(),
        authRepository: FakeAuthRepository()
          ..setAuthState(
            user: FakeUser(uid: 'admin'),
            userId: 'admin',
            isAuthenticated: true,
          ),
      );
      final row = FoodCorrection.tryParse('x', {
        'name': 'vara',
        'kind': 'ingredient',
        'target': 'x',
        'count': 3,
        'lastSeenDay': '2026-12-20',
      })!;

      expect(
        await repository.validateReadPermission('admin', 'x', null),
        isTrue,
      );
      expect(
        await repository.validateReadPermission('other', 'x', null),
        isFalse,
      );
      expect(await repository.validateCreatePermission('admin', row), isFalse);
      expect(
        await repository.validateUpdatePermission('admin', 'x', row),
        isFalse,
      );
      expect(await repository.validateDeletePermission('admin', 'x'), isFalse);
    },
  );
}
