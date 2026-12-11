/// Källtext (Malin 2026-12-09): a link import's page text is written to the
/// owner's `users/{uid}/recipe_source_texts/{recipeId}` after the recipe, as
/// a step of its own, never onto the recipe document. A recipe without text
/// leaves a stored one alone, and a refused text write never fails the save.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/exceptions/repository_exception.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/firebase/firebase_recipe_repository.dart';
import 'package:butlery/repositories/firebase/modules/recipe_source_text_operations.dart';
import 'package:butlery/services/offline/deleted_source_texts_store.dart';

import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../test_support/base_unit_test.dart';

const _uid = 'test-user-123';
const _page = 'Laxpudding\n600 g potatis\nSkiva potatisen.';
final _t0 = DateTime(2026, 12, 9, 12);

/// Allows the recipe and refuses the page text, as rules from before this
/// change do (no block for the collection).
const _rulesWithoutTextBlock = '''
service cloud.firestore {
  match /databases/{database}/documents {
    match /users/{uid}/recipes/{id} {
      allow read, write: if true;
    }
  }
}
''';

void main() {
  late FakeFirebaseFirestore fake;
  late FirebaseRecipeRepository repository;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  FirebaseRecipeRepository repoOn(FakeFirebaseFirestore firestore) {
    final auth = FakeAuthRepository()
      ..setAuthState(user: FakeUser(), userId: _uid, isAuthenticated: true);
    return FirebaseRecipeRepository(firestore: firestore, authRepository: auth);
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await DeletedSourceTextsStore.clearAll();
    fake = FakeFirebaseFirestore();
    repository = repoOn(fake);
  });

  DocumentReference<Map<String, dynamic>> recipeDoc([String id = 'r1']) =>
      fake.collection('users').doc(_uid).collection('recipes').doc(id);
  DocumentReference<Map<String, dynamic>> textDoc([String id = 'r1']) => fake
      .collection('users')
      .doc(_uid)
      .collection('recipe_source_texts')
      .doc(id);

  Recipe recipe(String title, {String? text, int? rev}) {
    final built = RecipeFactory.build(
      id: 'r1',
      title: title,
      createdBy: _uid,
      createdAt: _t0,
      updatedAt: _t0,
    );
    return Recipe(
      core: built.core.copyWith(sourceText: text, updatedAt: _t0),
      type: built.type,
      rev: rev,
    );
  }

  Future<T> at<T>(Future<T> Function() body) =>
      withClock(Clock.fixed(_t0), body);

  // The text is written unawaited after the recipe; let it land.
  Future<void> settle() => pumpEventQueue();

  Future<String?> storedText([String id = 'r1']) async =>
      (await textDoc(id).get()).data()?['text'] as String?;

  group('create', () {
    test('a recipe with text writes both documents, the text apart', () async {
      await at(() => repository.create(recipe('Laxpudding', text: _page)));
      await settle();

      final data = (await recipeDoc().get()).data()!;
      expect((data['core'] as Map).containsKey('sourceText'), isFalse);
      expect(data.containsKey('sourceText'), isFalse);
      expect(await storedText(), _page);
      final text = (await textDoc().get()).data()!;
      expect(text.keys.toSet(), {'text', 'updatedAt'});
    });

    test('a recipe without text writes the recipe only', () async {
      await at(() => repository.create(recipe('Laxpudding')));
      await settle();
      expect((await recipeDoc().get()).exists, isTrue);
      expect((await textDoc().get()).exists, isFalse);
    });

    test('the queue\'s create writes the text after the recipe', () async {
      expect(
        await at(() => repository.createOnce(recipe('Lax', text: _page))),
        0,
      );
      await settle();
      expect(await storedText(), _page);
    });
  });

  group('update', () {
    test('an update with text writes it again', () async {
      await at(() => repository.create(recipe('Lax', text: 'Gammal')));
      await settle();
      await at(() => repository.update(recipe('Lax', text: _page)));
      await settle();
      expect(await storedText(), _page);
    });

    test('an update without text leaves the stored one', () async {
      await at(() => repository.create(recipe('Lax', text: _page)));
      await settle();
      await at(() => repository.update(recipe('Lax med dill')));
      await at(
        () => repository.updateAtRevision(
          recipe('Lax med citron'),
          expectedRev: 1,
        ),
      );
      await settle();
      expect(await storedText(), _page);
      expect(
        (await recipeDoc().get()).data()!['core']['title'],
        'Lax med citron',
      );
    });

    test('the queue\'s update writes the text it carries', () async {
      await at(() => repository.create(recipe('Lax')));
      await at(
        () => repository.updateAtRevision(
          recipe('Lax', text: _page),
          expectedRev: 0,
        ),
      );
      await settle();
      expect(await storedText(), _page);
    });

    test(
      'a revision conflict writes neither the recipe nor the text',
      () async {
        await recipeDoc().set({
          ...recipe('Från andra enheten').toFirestore(),
          'rev': 4,
        });
        await expectLater(
          at(
            () => repository.updateAtRevision(
              recipe('Min', text: _page),
              expectedRev: 3,
            ),
          ),
          throwsA(isA<RecipeRevisionConflictException>()),
        );
        await settle();
        expect((await textDoc().get()).exists, isFalse);
      },
    );
  });

  group('a refused text write', () {
    test('never fails or holds up the recipe save', () async {
      final ruled = FakeFirebaseFirestore(
        securityRules: _rulesWithoutTextBlock,
      );
      final repo = repoOn(ruled);
      // Premise: these rules do refuse the text path.
      await expectLater(
        ruled
            .collection('users')
            .doc(_uid)
            .collection('recipe_source_texts')
            .doc('probe')
            .set({'text': 'x'}),
        throwsA(anything),
      );

      await at(() => repo.create(recipe('Lax', text: _page)));
      expect(
        await at(() => repo.createOnce(recipe('Lax', text: _page))),
        0,
      );
      await at(() => repo.update(recipe('Lax 2', text: _page)));
      await settle();

      final saved = await ruled
          .collection('users')
          .doc(_uid)
          .collection('recipes')
          .doc('r1')
          .get();
      expect(saved.data()!['core']['title'], 'Lax 2');
    });
  });

  group('readSourceText', () {
    test('gives the stored text', () async {
      await textDoc().set(RecipeSourceTextOperations.writeMap(_page));
      expect(await repository.readSourceText('r1'), _page);
    });

    test('gives null when there is none', () async {
      expect(await repository.readSourceText('r1'), isNull);
    });

    test('reads only the signed-in user\'s path', () async {
      await fake
          .collection('users')
          .doc('someone-else')
          .collection('recipe_source_texts')
          .doc('r1')
          .set({'text': 'Deras text'});
      expect(await repository.readSourceText('r1'), isNull);
    });

    test('a recipient reading a recipe shared with them gets null', () async {
      // The owner's recipe names the signed-in user as a member, and the
      // owner's text is stored; the recipient still reads nothing.
      final owner = fake.collection('users').doc('owner-uid');
      await owner.collection('recipes').doc('shared-r').set({
        ...RecipeFactory.build(
          id: 'shared-r',
          createdBy: 'owner-uid',
        ).toFirestore(),
        'socialData': {
          'memberPermissions': {_uid: 'view'},
        },
      });
      await owner
          .collection('recipe_source_texts')
          .doc('shared-r')
          .set(RecipeSourceTextOperations.writeMap(_page));

      expect(await repository.readSourceText('shared-r'), isNull);
    });
  });

  group('deleteSourceText', () {
    test('removes the stored text and leaves the recipe', () async {
      await at(() => repository.create(recipe('Lax', text: _page)));
      await settle();
      expect(await storedText(), _page);

      expect(await repository.deleteSourceText('r1'), isTrue);

      expect((await textDoc().get()).exists, isFalse);
      expect((await recipeDoc().get()).exists, isTrue);
    });

    test('leaves another user\'s text under the same recipe id', () async {
      final theirs = fake
          .collection('users')
          .doc('someone-else')
          .collection('recipe_source_texts')
          .doc('r1');
      await theirs.set({'text': 'Deras text'});
      await textDoc().set(RecipeSourceTextOperations.writeMap(_page));

      expect(await repository.deleteSourceText('r1'), isTrue);

      expect((await textDoc().get()).exists, isFalse);
      expect((await theirs.get()).data()?['text'], 'Deras text');
    });

    test('a refused delete returns false instead of throwing', () async {
      final ruled = FakeFirebaseFirestore(
        securityRules: _rulesWithoutTextBlock,
      );
      final repo = repoOn(ruled);
      // Premise: these rules refuse a delete on the text path.
      await expectLater(
        ruled
            .collection('users')
            .doc(_uid)
            .collection('recipe_source_texts')
            .doc('r1')
            .delete(),
        throwsA(anything),
      );

      expect(await repo.deleteSourceText('r1'), isFalse);
      // A refused delete keeps its id: no text is written for it meanwhile.
      expect(
        await const DeletedSourceTextsStore().contains(_uid, 'r1'),
        isTrue,
      );
    });

    test('a send that carried the text while the delete is unanswered does '
        'not write it', () async {
      await at(() => repository.create(recipe('Lax', text: _page)));
      await settle();
      // The delete was asked for and the server has not answered it yet.
      await const DeletedSourceTextsStore().add(_uid, 'r1');

      await at(() => repository.update(recipe('Lax', text: 'Gammal', rev: 0)));
      await settle();

      expect(await storedText(), _page);
    });

    group('an id left from an earlier process', () {
      late RecipeSourceTextOperations ops;
      Future<void> Function() settled = () async {};

      setUp(() {
        settled = () async {};
        ops = RecipeSourceTextOperations(
          firestore: fake,
          requireCurrentUserId: () => _uid,
          waitForPendingWrites: () => settled(),
        );
      });

      Future<void> leftFromEarlierProcess() async {
        SharedPreferences.setMockInitialValues({
          '${DeletedSourceTextsStore.keyPrefix}$_uid': ['r1'],
        });
      }

      Future<bool> listed() =>
          const DeletedSourceTextsStore().contains(_uid, 'r1');

      test('stays while the server still holds the text', () async {
        await textDoc().set({'text': _page});
        await leftFromEarlierProcess();

        await ops.writeAfterRecipe(recipe('Lax', text: 'Gammal'));

        expect(await storedText(), _page);
        expect(await listed(), isTrue);
      });

      test('is dropped once the server copy is gone', () async {
        await leftFromEarlierProcess();

        await ops.writeAfterRecipe(recipe('Lax', text: 'Ny text'));

        expect(await storedText(), 'Ny text');
        expect(await listed(), isFalse);
      });

      test('stays while a write of this device is still waiting', () async {
        settled = () async => throw TimeoutException('pending');
        await leftFromEarlierProcess();

        await ops.writeAfterRecipe(recipe('Lax', text: 'Gammal'));

        expect((await textDoc().get()).exists, isFalse);
        expect(await listed(), isTrue);
      });

      test(
        'stays when a delete is asked for while the server is read',
        () async {
          await leftFromEarlierProcess();
          settled = () => const DeletedSourceTextsStore().add(_uid, 'r1');

          await ops.writeAfterRecipe(recipe('Lax', text: 'Gammal'));

          expect((await textDoc().get()).exists, isFalse);
          expect(await listed(), isTrue);
        },
      );
    });

    test('a delete asked for while the list is read stops the write', () async {
      final racing = RecipeSourceTextOperations(
        firestore: fake,
        requireCurrentUserId: () => _uid,
        deletedStore: _DeletesWhileRead(),
      );

      await racing.writeAfterRecipe(recipe('Lax', text: 'Gammal'));

      expect((await textDoc().get()).exists, isFalse);
    });

    test('an id this process put on the list holds even when the server '
        'copy is gone', () async {
      await at(() => repository.create(recipe('Lax', text: _page)));
      await settle();
      await textDoc().delete();
      await const DeletedSourceTextsStore().add(_uid, 'r1');

      await at(() => repository.update(recipe('Lax', text: 'Gammal', rev: 0)));
      await settle();

      expect((await textDoc().get()).exists, isFalse);
      expect(
        await const DeletedSourceTextsStore().contains(_uid, 'r1'),
        isTrue,
      );
    });

    test('a delete the server answered leaves no entry behind', () async {
      await at(() => repository.create(recipe('Lax', text: _page)));
      await settle();
      expect(await at(() => repository.deleteSourceText('r1')), isTrue);
      await settle();

      expect(
        await const DeletedSourceTextsStore().contains(_uid, 'r1'),
        isFalse,
      );
    });

    test(
      'a new text is kept again once the server answered the delete',
      () async {
        await at(() => repository.create(recipe('Lax', text: _page)));
        await settle();
        expect(await at(() => repository.deleteSourceText('r1')), isTrue);
        await settle();

        await at(
          () => repository.update(recipe('Lax', text: 'Ny text', rev: 0)),
        );
        await settle();

        expect(await storedText(), 'Ny text');
      },
    );
  });
}

class _DeletesWhileRead extends DeletedSourceTextsStore {
  _DeletesWhileRead();

  @override
  Future<bool> contains(String userId, String recipeId) async {
    await add(userId, recipeId);
    return false;
  }
}
