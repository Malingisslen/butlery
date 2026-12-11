/// GDPR Article 15 coverage for `users/{uid}/recipe_source_texts` (källtext):
/// the real export repository over a fake Firestore, driven through the real
/// section manager, so the path, the ownership guard, the paging, the cap of
/// 2000 and its truncation signal are each pinned by something that would
/// redden.
library;

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/repositories/firebase/firebase_data_export_repository.dart';
import 'package:butlery/services/account/export/export_pagination_helper.dart';
import 'package:butlery/services/account/export/preferences_export_manager.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

void main() {
  group('FirebaseDataExportRepository recipe source texts (källtext)', () {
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

    Future<void> seed(String owner, String collection, String id) => firestore
        .collection(FirestoreCollections.users)
        .doc(owner)
        .collection(collection)
        .doc(id)
        .set({'text': '$owner/$collection/$id'});

    Future<void> seedTexts(int count) async {
      for (var i = 0; i < count; i++) {
        await seed(
          userId,
          FirestoreCollections.recipeSourceTexts,
          'r${i.toString().padLeft(4, '0')}',
        );
      }
    }

    test('the owner gets their texts, not another user\'s and not the '
        'recipes beside them', () async {
      await seed(userId, FirestoreCollections.recipeSourceTexts, 'r-a');
      await seed(userId, FirestoreCollections.recipeSourceTexts, 'r-b');
      await seed(other, FirestoreCollections.recipeSourceTexts, 'r-a');
      await seed(userId, FirestoreCollections.recipes, 'decoy');

      final rows = await repository.exportRecipeSourceTexts(userId);

      expect(rows.map((r) => r['id']).toSet(), {'r-a', 'r-b'});
      expect(
        rows.map((r) => (r['data'] as Map)['text']),
        everyElement(startsWith('$userId/recipe_source_texts/')),
      );
      await expectLater(
        () => repository.exportRecipeSourceTexts(other),
        throwsA(anything),
      );
    });

    test(
      'pages through the collection without repeating or losing a row',
      () async {
        await seedTexts(23);

        final rows = await repository.exportRecipeSourceTexts(
          userId,
          pageSize: 5,
        );

        expect(rows, hasLength(23));
        expect(rows.map((r) => r['id']).toSet(), hasLength(23));
      },
    );

    test('stops at maxDocuments across pages', () async {
      await seedTexts(12);

      final rows = await repository.exportRecipeSourceTexts(
        userId,
        maxDocuments: 7,
        pageSize: 5,
      );

      expect(rows, hasLength(7));
    });

    test('an empty collection is an empty list, not an error', () async {
      expect(await repository.exportRecipeSourceTexts(userId), isEmpty);
    });

    test('the cap is the recipes\' own, 2000', () {
      expect(
        ExportPaginationHelper.exportLimits['user_recipe_source_texts'],
        ExportPaginationHelper.exportLimits['recipes'],
      );
      expect(
        ExportPaginationHelper.exportLimits['user_recipe_source_texts'],
        2000,
      );
    });

    test('the section flags a read past 2000 as truncated', () async {
      await seedTexts(2001);
      final manager = PreferencesExportManager(
        dataExportRepository: repository,
      );

      final result = await manager.exportAccountSubcollections(userId);

      expect((result['recipe_source_texts'] as List), hasLength(2000));
      expect(result['recipe_source_texts_truncated'], isTrue);
      expect(result['recipe_source_texts_note'], contains('2000'));
    });

    test('exactly 2000 texts is a complete section', () async {
      await seedTexts(2000);
      final manager = PreferencesExportManager(
        dataExportRepository: repository,
      );

      final result = await manager.exportAccountSubcollections(userId);

      expect((result['recipe_source_texts'] as List), hasLength(2000));
      expect(result.containsKey('recipe_source_texts_truncated'), isFalse);
    });
  });
}
