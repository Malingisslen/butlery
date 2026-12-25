// The Firestore types are sealed; mocktail implements them for a staged refusal.
// ignore_for_file: subtype_of_sealed_class

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/repositories/firebase/firebase_public_recipe_repository.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

class _Firestore extends Mock implements FirebaseFirestore {}

class _Collection extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

class _Doc extends Mock implements DocumentReference<Map<String, dynamic>> {}

FirebasePublicRecipeRepository _repo(FirebaseFirestore firestore) =>
    FirebasePublicRecipeRepository(
      firestore: firestore,
      authRepository: FakeAuthRepository()
        ..setAuthState(
          user: FakeUser(uid: 'malin'),
          userId: 'malin',
          isAuthenticated: true,
        ),
    );

/// Every document read answers with [code].
FirebaseFirestore _failing(String code) {
  final firestore = _Firestore();
  final collection = _Collection();
  final doc = _Doc();
  when(() => firestore.collection(any())).thenReturn(collection);
  when(() => collection.doc(any())).thenReturn(doc);
  when(() => doc.collection(any())).thenReturn(collection);
  when(
    () => doc.get(any()),
  ).thenThrow(FirebaseException(plugin: 'cloud_firestore', code: code));
  when(
    () => doc.get(),
  ).thenThrow(FirebaseException(plugin: 'cloud_firestore', code: code));
  return firestore;
}

void main() {
  late FakeFirebaseFirestore firestore;

  setUp(() => firestore = FakeFirebaseFirestore());

  group('fetchPublicRecipe', () {
    test(
      'reads the copy on the profile, owned by whose profile it is',
      () async {
        await firestore.doc('users/anna/public_recipes/r1').set({
          'title': 'Soppa',
          'ownerId': 'malin',
          'ingredients': ['1 lök'],
          'instructions': ['Koka'],
        });

        final recipe = await _repo(
          firestore,
        ).fetchPublicRecipe(ownerId: 'anna', recipeId: 'r1');

        expect(recipe!.id, 'r1');
        expect(recipe.title, 'Soppa');
        expect(recipe.core.createdBy, 'anna');
        expect(recipe.showOnProfile, isFalse);
      },
    );

    test('is null for a recipe taken off the profile, never the private '
        'one', () async {
      await firestore.doc('users/anna/recipes/r1').set({
        'core': {'title': 'Privat'},
      });

      expect(
        await _repo(
          firestore,
        ).fetchPublicRecipe(ownerId: 'anna', recipeId: 'r1'),
        isNull,
      );
    });

    test('is null for ids that are not document ids', () async {
      final untouched = _Firestore();
      final repo = _repo(untouched);
      for (final (owner, id) in [('', 'r'), ('anna', ''), ('anna', 'r/x/y')]) {
        expect(
          await repo.fetchPublicRecipe(ownerId: owner, recipeId: id),
          isNull,
        );
      }
      verifyNever(() => untouched.collection(any()));
    });

    test('a refusal reads as gone', () async {
      expect(
        await _repo(
          _failing('permission-denied'),
        ).fetchPublicRecipe(ownerId: 'anna', recipeId: 'r1'),
        isNull,
      );
    });

    test('a missing connection is thrown', () async {
      await expectLater(
        _repo(
          _failing('unavailable'),
        ).fetchPublicRecipe(ownerId: 'anna', recipeId: 'r1'),
        throwsA(isA<FirebaseException>()),
      );
    });
  });

  group('fetchSaveCounts', () {
    test('reads the counts and drops what is no count', () async {
      await firestore.doc('users/malin/public_recipe_stats/saves').set({
        'r1': 3,
        'r2': 100,
        'noll': 0,
        'text': 'x',
      });

      expect(await _repo(firestore).fetchSaveCounts('malin'), {
        'r1': 3,
        'r2': 100,
      });
    });

    test('is empty when nothing has been counted', () async {
      expect(await _repo(firestore).fetchSaveCounts('malin'), isEmpty);
    });

    test('refuses someone else\'s', () async {
      await expectLater(
        _repo(firestore).fetchSaveCounts('anna'),
        throwsA(isA<PermissionDeniedException>()),
      );
    });
  });
}
