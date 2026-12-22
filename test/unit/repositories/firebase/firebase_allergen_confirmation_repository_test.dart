/// BUT-2607: the reader's own confirmations, one document in their settings.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/repositories/firebase/firebase_allergen_confirmation_repository.dart';

import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late FirebaseAllergenConfirmationRepository repository;

  DocumentReference<Map<String, dynamic>> doc(String uid) => firestore
      .collection('users')
      .doc(uid)
      .collection('settings')
      .doc('allergen_confirmations');

  setUpAll(() async => BaseUnitTest.setupUnit());

  setUp(() {
    firestore = FakeFirebaseFirestore();
    repository = FirebaseAllergenConfirmationRepository(
      firestore: firestore,
      authRepository: FakeAuthRepository()
        ..setAuthState(user: FakeUser(), userId: 'me', isAuthenticated: true),
    );
  });

  Future<void> confirm(String recipeId, String key, String? print) =>
      repository.set(
        userId: 'me',
        recipeId: recipeId,
        allergenKey: key,
        fingerprint: print,
      );

  test('each confirmation is added beside the others', () async {
    await confirm('r1', 'gluten', 'a');
    await confirm('r1', 'mjölk', 'b');
    await confirm('r2', 'gluten', 'c');

    expect(await repository.watch('me').first, {
      'r1': {'gluten': 'a', 'mjölk': 'b'},
      'r2': {'gluten': 'c'},
    });
  });

  test('taking one back leaves the rest', () async {
    await confirm('r1', 'gluten', 'a');
    await confirm('r1', 'mjölk', 'b');
    await confirm('r1', 'gluten', null);

    expect(await repository.watch('me').first, {
      'r1': {'mjölk': 'b'},
    });
  });

  test('no document, or one of another shape, is no confirmations', () async {
    expect(await repository.watch('me').first, isEmpty);

    await doc('me').set({
      'recipes': {
        'r1': 'gluten',
        'r2': {'gluten': true, 'mjölk': 'b'},
      },
    });
    expect(await repository.watch('me').first, {
      'r2': {'mjölk': 'b'},
    });
  });

  test("someone else's are neither read nor written", () async {
    await expectLater(
      repository.watch('friend').first,
      throwsA(isA<PermissionDeniedException>()),
    );
    await expectLater(
      repository.set(
        userId: 'friend',
        recipeId: 'r1',
        allergenKey: 'gluten',
        fingerprint: 'a',
      ),
      throwsA(isA<PermissionDeniedException>()),
    );
    expect((await doc('friend').get()).exists, isFalse);
  });
}
