/// Tests for FirebaseRecipeRepository.readSharedRecipe (cross-user read path).
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:butlery/repositories/firebase/firebase_recipe_repository.dart';

import '../../test_support/base_unit_test.dart';
import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/mocks/production_mocks.dart';

void main() {
  group('FirebaseRecipeRepository.readSharedRecipe', () {
    late FirebaseRecipeRepository repository;
    late FakeFirebaseFirestore fakeFirestore;
    late FakeAuthRepository mockAuthRepo;
    late FakeUser mockUser;

    const callerId = 'caller-user';
    const ownerId = 'owner-user';

    setUpAll(() async {
      await BaseUnitTest.setupUnit();
    });

    setUp(() {
      fakeFirestore = FakeFirebaseFirestore();
      mockAuthRepo = FakeAuthRepository();
      mockUser = FakeUser();
      mockAuthRepo.setAuthState(
        user: mockUser,
        userId: callerId,
        isAuthenticated: true,
      );
      repository = FirebaseRecipeRepository(
        firestore: fakeFirestore,
        authRepository: mockAuthRepo,
      );
    });

    tearDown(() async {
      BaseUnitTest.resetMocks();
      await TestServiceLocator.reset();
    });

    test(
      'returns the recipe when the doc exists under the owner collection',
      () async {
        // Arrange: seed a recipe owned by ownerId using the real toFirestore()
        // shape so deserialization is faithful.
        final seedRecipe = RecipeFactory.build(
          id: 'r1',
          title: 'Pannkakor',
          createdBy: ownerId,
        );
        await fakeFirestore
            .collection('users')
            .doc(ownerId)
            .collection('recipes')
            .doc('r1')
            .set(seedRecipe.toFirestore());

        // Act
        final result = await repository.readSharedRecipe(
          ownerId: ownerId,
          recipeId: 'r1',
        );

        // Assert
        expect(result, isNotNull);
        expect(result!.id, 'r1');
        expect(result.title, 'Pannkakor');
      },
    );

    test('is the recipe of whoever owns the collection, whatever the document '
        'claims (BUT-2607)', () async {
      await fakeFirestore
          .collection('users')
          .doc(ownerId)
          .collection('recipes')
          .doc('r1')
          .set(
            RecipeFactory.build(id: 'r1', createdBy: callerId).toFirestore(),
          );

      final read = await repository.readSharedRecipe(
        ownerId: ownerId,
        recipeId: 'r1',
      );
      final watched = await repository
          .watchSharedRecipe(ownerId: ownerId, recipeId: 'r1')
          .first;

      expect(read!.createdBy, ownerId);
      expect(watched!.createdBy, ownerId);
    });

    test('returns null when the doc does not exist', () async {
      // Act — no seed, doc is absent
      final result = await repository.readSharedRecipe(
        ownerId: ownerId,
        recipeId: 'missing',
      );

      // Assert
      expect(result, isNull);
    });
  });

  group('FirebaseRecipeRepository.watchSharedRecipe', () {
    late FirebaseRecipeRepository repository;
    late FakeFirebaseFirestore fakeFirestore;
    late FakeAuthRepository auth;

    const callerId = 'caller-user';
    const ownerId = 'owner-user';

    setUpAll(() async {
      await BaseUnitTest.setupUnit();
    });

    setUp(() {
      fakeFirestore = FakeFirebaseFirestore();
      auth = FakeAuthRepository();
      auth.setAuthState(
        user: FakeUser(),
        userId: callerId,
        isAuthenticated: true,
      );
      repository = FirebaseRecipeRepository(
        firestore: fakeFirestore,
        authRepository: auth,
      );
    });

    tearDown(() async {
      BaseUnitTest.resetMocks();
      await TestServiceLocator.reset();
    });

    DocumentReference<Map<String, dynamic>> recipeDoc(String uid) =>
        fakeFirestore
            .collection('users')
            .doc(uid)
            .collection('recipes')
            .doc('r1');

    Recipe sharedWithCaller(ResourcePermission role) => RecipeFactory.build(
      id: 'r1',
      title: 'Pannkakor',
      createdBy: ownerId,
      socialData: RecipeSocialData(
        ownerId: ownerId,
        ownerDisplayName: 'Olle',
        memberPermissions: {callerId: role},
        allowGuestViewing: false,
        allowMemberInvites: false,
      ),
    );

    test('watches the owner\'s document, follows changes, and ends in null '
        'when it is gone', () async {
      await recipeDoc(ownerId).set(
        sharedWithCaller(ResourcePermission.editor).toFirestore(),
      );
      // A decoy at the caller's own path: reading it would give viewer.
      await recipeDoc(callerId).set(
        sharedWithCaller(ResourcePermission.viewer).toFirestore(),
      );

      final roles = repository
          .watchSharedRecipe(ownerId: ownerId, recipeId: 'r1')
          .map((r) => r?.socialData?.memberPermissions?[callerId]);
      final expectation = expectLater(
        roles,
        emitsInOrder([
          ResourcePermission.editor,
          ResourcePermission.viewer,
          isNull,
        ]),
      );

      await Future<void>.delayed(Duration.zero);
      await recipeDoc(ownerId).set(
        sharedWithCaller(ResourcePermission.viewer).toFirestore(),
      );
      await Future<void>.delayed(Duration.zero);
      await recipeDoc(ownerId).delete();
      await expectation;
    });

    test('a member reads the copy, live and once, and the owner the recipe '
        '(BUT-2651)', () async {
      await recipeDoc(ownerId).set(
        sharedWithCaller(ResourcePermission.editor).toFirestore(),
      );
      final copy = sharedWithCaller(ResourcePermission.editor).toFirestore();
      (copy['core'] as Map)['title'] = 'Kopian';
      await fakeFirestore
          .collection('users')
          .doc(ownerId)
          .collection('member_recipes')
          .doc('r1')
          .set(copy);

      final once = await repository.readSharedRecipe(
        ownerId: ownerId,
        recipeId: 'r1',
      );
      final live = await repository
          .watchSharedRecipe(ownerId: ownerId, recipeId: 'r1')
          .first;

      expect(once!.title, 'Kopian');
      expect(live!.title, 'Kopian');
      expect(live.createdBy, ownerId);
      expect(
        live.socialData?.memberPermissions?[callerId],
        ResourcePermission.editor,
      );

      auth.setAuthState(
        user: FakeUser(uid: ownerId),
        userId: ownerId,
        isAuthenticated: true,
      );
      final ownOnce = await repository.readSharedRecipe(
        ownerId: ownerId,
        recipeId: 'r1',
      );
      final ownLive = await repository
          .watchSharedRecipe(ownerId: ownerId, recipeId: 'r1')
          .first;
      expect(ownOnce!.title, 'Pannkakor');
      expect(ownLive!.title, 'Pannkakor');
    });
  });
}
