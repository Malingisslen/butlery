/// BUT-2660: an invited recipe is its owner's. Its id and its content are the
/// owner's, so a save, a copy to the trash or a queued send of it must leave
/// the user's own collections as they were.
library;

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/firebase/firebase_recipe_repository.dart';
import 'package:butlery/repositories/firebase/firebase_trash_repository.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/invited_recipes.dart';

const _me = 'me';

bool _overwrites(String name) =>
    name.contains('update') || name.contains('trash');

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

  Recipe own() =>
      RecipeFactory.build(id: 'r1', title: 'min egen', createdBy: _me);

  Future<List<Object?>> stored(String uid, String collection) async => [
    for (final doc
        in (await fake
                .collection('users')
                .doc(uid)
                .collection(collection)
                .get())
            .docs)
      (doc.data()['core'] as Map? ?? doc.data())['title'],
  ];

  final writes = <String, Future<void> Function(Recipe)>{
    'create': (r) => recipes.create(r),
    'the queue\'s create': (r) => recipes.createOnce(r),
    'an import of several': (r) => recipes.addRecipes([r]),
    'update': (r) => recipes.update(r),
    'the queue\'s update': (r) => recipes.updateAtRevision(r, expectedRev: 0),
    'move to the trash': (r) => trash.moveRecipeToTrash(r),
  };
  for (final MapEntry(key: name, value: write) in writes.entries) {
    // One where the copy still says who owns it, and one where the owner's
    // name is lost and only the invitation tells it from the user's own.
    for (final owner in ['anna', _me]) {
      test('$name of one marked $owner writes nothing', () async {
        final recipe = invitedRecipe('r1').copyWith(createdBy: owner);
        expect(recipe.invitation, isNotNull);

        // Without a recipe of theirs under the id an update has nothing to
        // write to, and would fail whatever it was handed.
        final needsOwn = _overwrites(name);
        if (needsOwn) await recipes.create(own());

        await expectLater(write(recipe), throwsA(anything));
        expect(await stored('anna', 'recipes'), isEmpty);
        expect(await stored(_me, 'recipes'), [if (needsOwn) 'min egen']);
        expect(await stored(_me, 'trash'), isEmpty);
      });
    }

    test('$name of the user\'s own goes through', () async {
      if (_overwrites(name)) await recipes.create(own());
      await write(own());
      expect([
        ...await stored(_me, 'recipes'),
        ...await stored(_me, 'trash'),
      ], hasLength(1));
    });
  }
}
