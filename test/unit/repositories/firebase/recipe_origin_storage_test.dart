/// BUT-2660: a kept copy's origin is written by a create and a restore, and no
/// ordinary save touches it, so a phone that has not heard of an erasure does
/// not put the uid back.
library;

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/firebase/firebase_recipe_repository.dart';
import 'package:butlery/repositories/firebase/firebase_trash_repository.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

const _me = 'me';
const _origin = {
  'invitedFromId': 'malins-recipe',
  'copiedFromUserId': 'malin-uid',
  'copiedFromRecipeId': 'malins-public-recipe',
};

void main() {
  late FakeFirebaseFirestore fake;
  late FirebaseRecipeRepository recipes;
  late FirebaseTrashRepository trash;

  setUpAll(BaseUnitTest.setupUnit);

  setUp(() {
    fake = FakeFirebaseFirestore();
    final auth = FakeAuthRepository()
      ..setAuthState(
        user: FakeUser(uid: _me),
        userId: _me,
        isAuthenticated: true,
      );
    recipes = FirebaseRecipeRepository(firestore: fake, authRepository: auth);
    trash = FirebaseTrashRepository(firestore: fake, authRepository: auth);
  });

  DocumentReference<Map<String, dynamic>> doc(String collection) =>
      fake.collection('users').doc(_me).collection(collection).doc('r1');

  Recipe kept() => Recipe.fromMap('r1', {
    ...RecipeFactory.build(id: 'r1', createdBy: _me).toFirestore(),
    'rev': 0,
    ..._origin,
  });

  Future<Map<String, dynamic>> origin([
    String collection = 'recipes',
  ]) async => {
    for (final MapEntry(:key, :value) in (await doc(
      collection,
    ).get()).data()!.entries)
      if (_origin.containsKey(key)) key: value,
  };

  Future<void> seed([Map<String, dynamic> extra = _origin]) =>
      doc('recipes').set({...kept().toFirestore(), 'rev': 0, ...extra});

  final creates = <String, Future<void> Function(Recipe)>{
    'a create': (r) => recipes.create(r),
    'the queue\'s create': (r) => recipes.createOnce(r),
    'a batch create': (r) => recipes.addRecipes([r]),
  };
  for (final MapEntry(key: name, value: create) in creates.entries) {
    test('$name writes both, and neither when there is none', () async {
      await create(kept());
      expect(await origin(), _origin);

      await doc('recipes').delete();
      await create(RecipeFactory.build(id: 'r1', createdBy: _me));
      final stored = (await doc('recipes').get()).data()!;
      expect(stored.keys.toSet().intersection(_origin.keys.toSet()), isEmpty);
    });
  }

  test('the queue\'s create sent twice counts as done, also when the uid has '
      'been erased in between', () async {
    final queued = kept();
    // A save stamps the time it normalizes the ingredients.
    Future<int> send() => withClock(
      Clock.fixed(DateTime(2026, 12, 23)),
      () => recipes.createOnce(queued),
    );
    await send();
    await doc('recipes').update({
      'copiedFromUserId': FieldValue.delete(),
      'copiedFromRecipeId': FieldValue.delete(),
    });

    expect(await send(), 0);
    expect(await origin(), {'invitedFromId': 'malins-recipe'});
  });

  final saves = <String, Future<void> Function(Recipe)>{
    'an ordinary save': (r) => recipes.update(r),
    'the queue\'s save': (r) => recipes.updateAtRevision(r, expectedRev: 0),
    'sharing it': (r) => recipes.startSharing(
      'r1',
      const RecipeSocialData(ownerId: _me, ownerDisplayName: 'Jag'),
    ),
  };
  for (final MapEntry(key: name, value: save) in saves.entries) {
    test('$name leaves both as the server has them', () async {
      await seed();
      await save(kept().copyWith(title: 'Ny'));
      expect(await origin(), _origin);

      await seed(const {});
      await save(kept().copyWith(title: 'Ny'));
      expect(await origin(), isEmpty, reason: 'nothing erased comes back');
    });
  }

  test(
    'sharing and unsharing gives back a recipe that still has them',
    () async {
      await seed();
      final shared = await recipes.startSharing(
        'r1',
        const RecipeSocialData(ownerId: _me, ownerDisplayName: 'Jag'),
      );
      expect(shared.core.origin?.toMap(), _origin);

      final private = await recipes.stopSharing('r1');

      expect(private.core.origin?.toMap(), _origin);
      expect(await origin(), _origin);
    },
  );

  group('trash and restore', () {
    test('keep both', () async {
      await seed();
      await trash.moveRecipeToTrash(kept());
      expect((await doc('recipes').get()).exists, isFalse, reason: 'premise');

      final restored = await trash.restoreRecipe(
        (await trash.listTrash()).single,
      );

      expect(await origin(), _origin);
      expect(restored.core.origin?.toMap(), _origin);
    });

    test('an erasure while it lay in the trash holds after the restore, from '
        'a screen opened before it', () async {
      await seed();
      await trash.moveRecipeToTrash(kept());
      final onScreen = (await trash.listTrash()).single;
      await doc(
        'trash',
      ).update({
        'payload.copiedFromUserId': FieldValue.delete(),
        'payload.copiedFromRecipeId': FieldValue.delete(),
      });

      final restored = await trash.restoreRecipe(onScreen);

      expect(await origin(), {'invitedFromId': 'malins-recipe'});
      expect(restored.core.origin?.copiedFromUserId, isNull);
    });
  });
}
