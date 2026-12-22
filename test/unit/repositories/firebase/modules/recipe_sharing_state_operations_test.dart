/// BUT-2607: the transaction that turns "Samarbete" on and off. Every field's
/// round trip is in `firebase_recipe_repository_sharing_test.dart`; here is
/// what the transaction itself promises: the recipe and the owner's kept part
/// change together or not at all, and only for the owner.
///
/// fake_cloud_firestore runs a transaction's body straight through and
/// enforces no rules.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/firebase/modules/recipe_sharing_state_operations.dart';

import '../../../../infrastructure/factories/recipe_factory.dart';

const _uid = 'owner';
const _social = RecipeSocialData(
  ownerId: _uid,
  memberPermissions: {
    _uid: ResourcePermission.admin,
    'friend': ResourcePermission.editor,
  },
);

void main() {
  late FakeFirebaseFirestore firestore;
  late DocumentReference<Map<String, dynamic>> ref;
  late DocumentReference<Map<String, dynamic>> kept;
  late RecipeSharingStateOperations operations;
  late List<Recipe> checked;
  late bool isOwner;

  setUp(() {
    firestore = FakeFirebaseFirestore();
    ref = firestore
        .collection('users')
        .doc(_uid)
        .collection('recipes')
        .doc(
          'r1',
        );
    kept = RecipeSharingStateOperations.keptRef(firestore, _uid, 'r1');
    checked = [];
    isOwner = true;
    operations = RecipeSharingStateOperations(
      firestore: firestore,
      toFirestore: (recipe) => recipe.toFirestore(),
      checkOwner: (existing) async {
        checked.add(existing);
        if (!isOwner) throw PermissionDeniedException('not the owner');
      },
    );
  });

  Future<void> seed({double? rating = 4, int? rev}) => ref.set({
    ...RecipeFactory.build(
          id: 'r1',
          title: 'Gryta',
          createdBy: _uid,
        )
        .copyWith(rating: rating, personalTagIds: null, personalTags: null)
        .toFirestore(),
    'rev': ?rev,
  });

  Future<Map<String, dynamic>?> stored(
    DocumentReference<Map<String, dynamic>> doc,
  ) async => (await doc.get()).data();

  test('the kept part lies in the owner\'s own settings', () {
    expect(kept.path, 'users/owner/settings/shared_recipe_r1');
  });

  group('share', () {
    test('writes the recipe, its people and the kept part', () async {
      await seed(rev: 3);

      final written = await operations.share(ref, _uid, _social);

      expect(written.type, RecipeType.collaborative);
      expect(written.rating, isNull);
      expect(written.rev, 4);
      final recipe = (await stored(ref))!;
      expect(recipe['rev'], 4);
      expect(recipe['core']['rating'], isNull);
      expect(
        (recipe['socialData']['memberPermissions'] as Map).keys,
        unorderedEquals([_uid, 'friend']),
      );
      expect(await stored(kept), {
        'recipeId': 'r1',
        'core': {'rating': 4.0},
      });
    });

    test('checks the server\'s copy', () async {
      await seed();

      await operations.share(ref, _uid, _social);

      expect(checked.single.title, 'Gryta');
    });

    test('with nothing to keep writes no kept part', () async {
      await seed(rating: null);

      await operations.share(ref, _uid, _social);

      expect(await stored(kept), isNull);
    });

    test('keeps what an earlier round left, under the newer', () async {
      await seed();
      await kept.set({
        'recipeId': 'r1',
        'core': {'rating': 1.0, 'familyAverage': 3.5},
      });

      await operations.share(ref, _uid, _social);

      expect((await stored(kept))!['core'], {
        'rating': 4.0,
        'familyAverage': 3.5,
      });
    });

    test(
      'refuses a recipe that is already shared, and changes nothing',
      () async {
        await seed();
        await operations.share(ref, _uid, _social);
        final before = (await stored(ref), await stored(kept));

        await expectLater(
          operations.share(ref, _uid, _social),
          throwsA(isA<StateError>()),
        );

        expect((await stored(ref), await stored(kept)).toString(), '$before');
      },
    );
  });

  group('unshare', () {
    test('puts the kept part back and removes it', () async {
      await seed();
      await operations.share(ref, _uid, _social);

      final written = await operations.unshare(ref, _uid);

      expect(written.type, RecipeType.personal);
      expect(written.rating, 4);
      expect(written.rev, 2);
      expect(written.socialData, isNull);
      expect((await stored(ref))!['core']['rating'], 4);
      expect((await kept.get()).exists, isFalse);
    });

    test('works without a kept part', () async {
      await seed(rating: null);
      await operations.share(ref, _uid, _social);

      final written = await operations.unshare(ref, _uid);

      expect(written.type, RecipeType.personal);
      expect(written.rating, isNull);
      expect((await kept.get()).exists, isFalse);
    });
  });

  final changes = <String, Future<Recipe> Function()>{
    'share': () => operations.share(ref, _uid, _social),
    'unshare': () => operations.unshare(ref, _uid),
  };
  for (final MapEntry(key: name, value: change) in changes.entries) {
    test('$name on a recipe that is gone writes nothing', () async {
      await expectLater(change(), throwsA(isA<ResourceNotFoundException>()));

      expect(checked, isEmpty);
      expect((await ref.get()).exists, isFalse);
      expect((await kept.get()).exists, isFalse);
    });

    test('$name by someone else changes neither document', () async {
      await seed();
      if (name == 'unshare') await operations.share(ref, _uid, _social);
      final before = (await stored(ref), await stored(kept));
      isOwner = false;

      await expectLater(change(), throwsA(isA<PermissionDeniedException>()));

      expect((await stored(ref), await stored(kept)).toString(), '$before');
    });
  }

  group('keptIn', () {
    test('reads the stored part, and an absent or odd one as empty', () async {
      expect(RecipeSharingStateOperations.keptIn(await kept.get()), isEmpty);

      await kept.set({'core': 'odd'});
      expect(RecipeSharingStateOperations.keptIn(await kept.get()), isEmpty);

      await kept.set({
        'core': {'rating': 2.0},
      });
      expect(RecipeSharingStateOperations.keptIn(await kept.get()), {
        'rating': 2.0,
      });
    });
  });
}
