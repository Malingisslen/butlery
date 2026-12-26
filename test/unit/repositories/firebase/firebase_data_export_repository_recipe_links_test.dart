/// GDPR Article 15 coverage for `users/{uid}/recipe_links` (BUT-681): the real
/// export repository over a fake Firestore, driven through the section manager.
library;

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/repositories/firebase/firebase_data_export_repository.dart';
import 'package:butlery/services/account/export/preferences_export_manager.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

void main() {
  group('FirebaseDataExportRepository open recipe links (BUT-681)', () {
    late FirebaseDataExportRepository repository;
    late FakeFirebaseFirestore firestore;

    const userId = 'user-abc';
    const other = 'user-other';

    setUpAll(() async {
      await BaseUnitTest.setupUnit();
    });

    setUp(() {
      firestore = FakeFirebaseFirestore();
      final auth = FakeAuthRepository()
        ..setAuthState(
          user: FakeUser(uid: userId),
          userId: userId,
          isAuthenticated: true,
        );
      repository = FirebaseDataExportRepository(
        firestore: firestore,
        authRepository: auth,
      );
    });

    tearDown(() async {
      BaseUnitTest.resetMocks();
      await TestServiceLocator.reset();
    });

    Future<void> seed(String owner, String recipeId) => firestore
        .collection(FirestoreCollections.users)
        .doc(owner)
        .collection(FirestoreCollections.userRecipeLinks)
        .doc(recipeId)
        .set({
          'code': 'code-$owner-$recipeId',
          'open': true,
          'blockedBy': <String>[],
        });

    test('the section holds the owner\'s links and nobody else\'s', () async {
      await seed(userId, 'r-a');
      await seed(userId, 'r-b');
      await seed(other, 'r-c');

      final result = await PreferencesExportManager(
        dataExportRepository: repository,
      ).exportAccountSubcollections(userId);

      final rows = (result['recipe_links'] as List).cast<Map>();
      expect(rows.map((r) => r['id']).toSet(), {'r-a', 'r-b'});
      expect(
        rows.map((r) => (r['data'] as Map)['code']),
        containsAll(['code-$userId-r-a', 'code-$userId-r-b']),
      );
    });

    test('another user\'s links are refused', () async {
      await expectLater(
        () => repository.exportRecipeLinks(other),
        throwsA(anything),
      );
    });
  });
}
