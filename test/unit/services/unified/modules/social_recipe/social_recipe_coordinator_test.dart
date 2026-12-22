// Unit tests for SocialRecipeCoordinator
//
// Tests creation, membership, sharing, permissions, queries, and
// validation.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:get_it/get_it.dart';

import 'package:butlery/services/unified/modules/social_recipe/social_recipe_coordinator.dart';
import 'package:butlery/services/unified/modules/service_adapters/recipe_service_adapter.dart';
import 'package:butlery/repositories/firebase/firebase_shared_recipe_repository.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/shared_recipe.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;

import '../../../../../test_support/base_unit_test.dart';
import '../../../../../infrastructure/di/test_service_locator.dart';
import '../../../../../infrastructure/mocks/production_mocks.dart';
import '../../../../../infrastructure/factories/recipe_factory.dart';

class _MockSharedRecipeRepo extends Mock
    implements FirebaseSharedRecipeRepository {}

class _CapturingAdapter extends MockRecipeServiceAdapter {
  Recipe? created;

  @override
  Future<String?> createRecipe(Recipe recipe) async {
    created = recipe;
    return 'static-copy-1';
  }
}

void main() {
  group('SocialRecipeCoordinator', () {
    late SocialRecipeCoordinator coordinator;
    late FakeJsonCacheHelper mockCacheHelper;
    late MockRecipeServiceAdapter mockServiceAdapter;
    late _MockSharedRecipeRepo mockSharedRecipeRepo;
    late Map<String, Recipe> testRecipesMap;
    late String currentUserId;
    late String currentUserDisplayName;
    late int notifyCount;

    setUpAll(() async {
      await BaseUnitTest.setupUnit();
      registerFallbackValue(ResourcePermission.viewer);
      registerFallbackValue(RecipeFactory.build());
      registerFallbackValue(
        SharedRecipe.create(
          originalRecipeId: 'fallback',
          sharedByUserId: 'fallback',
          sharedByDisplayName: 'fallback',
          sharedToUserIds: const [],
          recipeSnapshot: RecipeFactory.build(),
        ),
      );
    });

    setUp(() async {
      await TestServiceLocator.initialize();
      production.ServiceLocator.initialize(DIContainer());

      currentUserId = 'test-user-123';
      currentUserDisplayName = 'Test User';
      notifyCount = 0;
      testRecipesMap = {};

      mockCacheHelper = FakeJsonCacheHelper();
      mockServiceAdapter = MockRecipeServiceAdapter();
      mockSharedRecipeRepo = _MockSharedRecipeRepo();

      // Build test recipes
      final recipe1 = Recipe(
        core: RecipeCore(
          id: 'recipe-1',
          title: 'Collaborative Recipe',
          description: 'Test',
          ingredients: ['Ingredient 1', 'Ingredient 2'],
          instructions: ['Step 1', 'Step 2'],
          mealType: 'Lunch',
          createdBy: currentUserId,
        ),
        type: RecipeType.collaborative,
        socialData: RecipeSocialData(
          ownerId: currentUserId,
          ownerDisplayName: currentUserDisplayName,
          memberPermissions: {
            currentUserId: ResourcePermission.admin,
            'user-2': ResourcePermission.editor,
            'user-3': ResourcePermission.viewer,
          },
        ),
      );

      final recipe2 = RecipeFactory.buildPersonal(
        id: 'recipe-2',
        title: 'Personal Recipe',
        createdBy: currentUserId,
      );

      testRecipesMap['recipe-1'] = recipe1;
      testRecipesMap['recipe-2'] = recipe2;

      coordinator = SocialRecipeCoordinator(
        filterShareRecipients: (ids) async => ids,
        getCacheHelper: () => mockCacheHelper,
        getCurrentUserId: () => currentUserId,
        getCurrentUserDisplayName: () => currentUserDisplayName,
        setError: (error) {},
        notifyListeners: () => notifyCount++,
        getRecipe: (id) async => testRecipesMap[id],
        saveRecipe: (recipe) async {
          testRecipesMap[recipe.id] = recipe;
          return true;
        },
        serviceAdapter: mockServiceAdapter as RecipeServiceAdapter,
        sharedRecipeRepository: mockSharedRecipeRepo,
        findFriendGroup: (_) => null,
      );
    });

    tearDown(() async {
      await TestServiceLocator.reset();
      BaseUnitTest.resetMocks();
    });

    test('shared recipes are read from the injected repository, not one in '
        'the locator', () async {
      final inLocator = _MockSharedRecipeRepo();
      TestServiceLocator.registerSingleton<FirebaseSharedRecipeRepository>(
        inLocator,
      );
      addTearDown(
        () => GetIt.instance.unregister<FirebaseSharedRecipeRepository>(),
      );
      when(
        () => mockSharedRecipeRepo.getSharedRecipe('shared-1'),
      ).thenAnswer((_) async => null);

      await coordinator.getSharedRecipeById('shared-1');

      verify(() => mockSharedRecipeRepo.getSharedRecipe('shared-1')).called(1);
      verifyNever(() => inLocator.getSharedRecipe(any()));
    });

    /// BUT-1508: a group share resolves members through the lookup the
    /// coordinator was built with. The share dialog calls this coordinator,
    /// so a link that stopped forwarding the lookup would make every group
    /// share fail with "no group members found".
    test('a group share reaches the members of the injected group', () async {
      when(
        () => mockSharedRecipeRepo.createSharedRecipe(
          any(),
          recipientIds: any(named: 'recipientIds'),
          groupIds: any(named: 'groupIds'),
        ),
      ).thenAnswer((_) async => 'shared-doc');
      final withGroups = SocialRecipeCoordinator(
        filterShareRecipients: (ids) async => ids,
        getCacheHelper: () => mockCacheHelper,
        getCurrentUserId: () => currentUserId,
        getCurrentUserDisplayName: () => currentUserDisplayName,
        setError: (error) {},
        notifyListeners: () {},
        getRecipe: (id) async => testRecipesMap[id],
        saveRecipe: (recipe) async {
          testRecipesMap[recipe.id] = recipe;
          return true;
        },
        serviceAdapter: mockServiceAdapter as RecipeServiceAdapter,
        sharedRecipeRepository: mockSharedRecipeRepo,
        findFriendGroup: (groupId) => groupId == 'grp-fam'
            ? FriendCategory(
                id: 'grp-fam',
                ownerId: currentUserId,
                name: 'Familj',
                friendUserIds: const ['mom-uid'],
              )
            : null,
      );

      final ok = await withGroups.shareRecipeWithGroups('recipe-2', [
        'grp-fam',
      ], ResourcePermission.viewer);

      expect(ok, isTrue);
      expect(testRecipesMap['recipe-2']!.socialData?.grants?['mom-uid'], [
        'group:grp-fam',
      ]);
      verify(
        () => mockSharedRecipeRepo.createSharedRecipe(
          any(),
          recipientIds: ['mom-uid'],
          groupIds: ['grp-fam'],
        ),
      ).called(1);
    });

    tearDownAll(() async {
      await BaseUnitTest.teardownUnit();
    });

    group('Initialization', () {
      test('should initialize with correct service name', () {
        expect(coordinator.serviceName, equals('SocialRecipeCoordinator'));
      });
    });

    group('Validation', () {
      test('should validate valid collaborative recipe data', () {
        final valid = coordinator.validateCollaborativeRecipeData(
          title: 'Familjerätt',
          ingredients: ['potatis', 'lök'],
          instructions: ['Skala', 'Koka'],
        );
        expect(valid, isTrue);
      });

      test('should reject empty title', () {
        final valid = coordinator.validateCollaborativeRecipeData(
          title: '',
          ingredients: ['potatis'],
          instructions: ['Koka'],
        );
        expect(valid, isFalse);
      });

      test('should reject empty ingredients', () {
        final valid = coordinator.validateCollaborativeRecipeData(
          title: 'Test',
          ingredients: [],
          instructions: ['Koka'],
        );
        expect(valid, isFalse);
      });

      test('should reject empty instructions', () {
        final valid = coordinator.validateCollaborativeRecipeData(
          title: 'Test',
          ingredients: ['potatis'],
          instructions: [],
        );
        expect(valid, isFalse);
      });
    });

    group('Result Helpers', () {
      test('should create success result', () {
        final result = coordinator.createSuccessResult('OK');
        expect(result.isSuccess, isTrue);
      });

      test('should create failure result', () {
        final result = coordinator.createFailureResult('Error');
        expect(result.isSuccess, isFalse);
      });
    });

    group('Status Cache', () {
      test('should default dismissed to false', () {
        expect(coordinator.isRecipeDismissed('unknown'), isFalse);
      });

      test('should default viewed to false', () {
        expect(coordinator.isRecipeViewed('unknown'), isFalse);
      });

      test('should default imported to false', () {
        expect(coordinator.isRecipeImported('unknown'), isFalse);
      });

      test('should update viewed status cache directly', () {
        coordinator.setViewedStatus('recipe-1', true);
        expect(coordinator.isRecipeViewed('recipe-1'), isTrue);
      });
    });

    group('Share With Friends', () {
      void stubRowWrite() {
        when(
          () => mockSharedRecipeRepo.createSharedRecipe(
            any(),
            recipientIds: any(named: 'recipientIds'),
          ),
        ).thenAnswer((_) async => 'invitation-1');
      }

      // BUT-2268: the row alone carries no ingredients or steps, so the friend
      // must also be able to read the recipe itself.
      test('grants the friend read on the recipe and writes the row', () async {
        stubRowWrite();

        final shared = await coordinator.shareRecipeWithFriends(
          recipeId: 'recipe-2',
          friendIds: ['friend-1'],
          message: 'Testa den här',
        );

        expect(shared, isTrue);
        expect(
          testRecipesMap['recipe-2']!
              .socialData
              ?.memberPermissions?['friend-1'],
          ResourcePermission.viewer,
        );
        final captured = verify(
          () => mockSharedRecipeRepo.createSharedRecipe(
            captureAny(),
            recipientIds: ['friend-1'],
          ),
        ).captured;
        final row = captured.single as SharedRecipe;
        expect(row.recipeTitle, 'Personal Recipe');
        expect(row.shareMessage, 'Testa den här');
      });

      test('collaboration grants edit', () async {
        stubRowWrite();

        await coordinator.shareRecipeWithFriends(
          recipeId: 'recipe-2',
          friendIds: ['friend-1'],
          allowCollaboration: true,
        );

        expect(
          testRecipesMap['recipe-2']!
              .socialData
              ?.memberPermissions?['friend-1'],
          ResourcePermission.editor,
        );
      });

      test('fails when the recipe is missing, writing no row', () async {
        final shared = await coordinator.shareRecipeWithFriends(
          recipeId: 'no-such-recipe',
          friendIds: ['friend-1'],
        );

        expect(shared, isFalse);
        verifyNever(
          () => mockSharedRecipeRepo.createSharedRecipe(
            any(),
            recipientIds: any(named: 'recipientIds'),
          ),
        );
      });
    });

    group('Join Shared Recipe', () {
      test('records the import so the card stops offering it', () async {
        when(() => mockSharedRecipeRepo.getSharedRecipe('shared-1')).thenAnswer(
          (_) async => SharedRecipe.create(
            originalRecipeId: 'recipe-2',
            sharedByUserId: 'friend-1',
            sharedByDisplayName: 'Friend',
            sharedToUserIds: [currentUserId],
            recipeSnapshot: testRecipesMap['recipe-2']!,
          ),
        );
        when(
          () => mockSharedRecipeRepo.markAsImported(
            any(),
            any(),
            copyId: any(named: 'copyId'),
          ),
        ).thenAnswer((_) async {});

        await coordinator.joinSharedRecipe(
          sharedRecipeId: 'shared-1',
          copyId: 'my-copy',
        );

        expect(coordinator.isRecipeImported('shared-1'), isTrue);
        verify(
          () => mockSharedRecipeRepo.markAsImported(
            'shared-1',
            currentUserId,
            copyId: 'my-copy',
          ),
        ).called(1);
      });
    });

    group('Start collaborative editing', () {
      test('the owner keeps a plain-titled copy marked isOwnerCopy', () async {
        when(() => mockSharedRecipeRepo.getSharedRecipe('shared-1')).thenAnswer(
          (_) async => SharedRecipe.create(
            originalRecipeId: 'recipe-2',
            sharedByUserId: currentUserId,
            sharedByDisplayName: currentUserDisplayName,
            sharedToUserIds: const ['friend-1'],
            recipeSnapshot: testRecipesMap['recipe-2']!,
          ),
        );
        when(() => mockSharedRecipeRepo.update(any())).thenAnswer((_) async {});
        final adapter = _CapturingAdapter();
        final owner = SocialRecipeCoordinator(
          filterShareRecipients: (ids) async => ids,
          getCacheHelper: () => mockCacheHelper,
          getCurrentUserId: () => currentUserId,
          getCurrentUserDisplayName: () => currentUserDisplayName,
          setError: (error) {},
          notifyListeners: () {},
          getRecipe: (id) async => testRecipesMap[id],
          saveRecipe: (recipe) async => true,
          serviceAdapter: adapter,
          sharedRecipeRepository: mockSharedRecipeRepo,
          findFriendGroup: (_) => null,
        );

        final result = await owner.startCollaborativeEditing(
          sharedRecipeId: 'shared-1',
        );

        expect(result, 'shared-1');
        expect(adapter.created, isNotNull);
        expect(adapter.created!.title, 'Personal Recipe');
        expect(adapter.created!.isOwnerCopy, isTrue);
      });
    });

    group('Dismiss Shared Recipe', () {
      test('should dismiss shared recipe', () async {
        when(
          () => mockSharedRecipeRepo.markAsDismissed(any(), any()),
        ).thenAnswer((_) async {});

        final result = await coordinator.dismissSharedRecipe('shared-1');
        expect(result, isTrue);
        verify(
          () => mockSharedRecipeRepo.markAsDismissed('shared-1', currentUserId),
        ).called(1);
      });

      test('should fail dismiss when not authenticated', () async {
        // Replace coordinator with unauthenticated one
        final unauthCoordinator = SocialRecipeCoordinator(
          filterShareRecipients: (ids) async => ids,
          getCacheHelper: () => mockCacheHelper,
          getCurrentUserId: () => null,
          getCurrentUserDisplayName: () => null,
          setError: (error) {},
          notifyListeners: () {},
          getRecipe: (id) async => null,
          saveRecipe: (recipe) async => false,
          serviceAdapter: mockServiceAdapter as RecipeServiceAdapter,
          sharedRecipeRepository: mockSharedRecipeRepo,
          findFriendGroup: (_) => null,
        );

        final result = await unauthCoordinator.dismissSharedRecipe('shared-1');
        expect(result, isFalse);
      });
    });

    group('Mark As Viewed', () {
      test('should mark recipe as viewed', () async {
        when(
          () => mockSharedRecipeRepo.markAsViewed(any(), any()),
        ).thenAnswer((_) async {});

        final result = await coordinator.markRecipeAsViewed('shared-1');
        expect(result, isTrue);
      });

      test('should fail when not authenticated', () async {
        final unauthCoordinator = SocialRecipeCoordinator(
          filterShareRecipients: (ids) async => ids,
          getCacheHelper: () => mockCacheHelper,
          getCurrentUserId: () => null,
          getCurrentUserDisplayName: () => null,
          setError: (error) {},
          notifyListeners: () {},
          getRecipe: (id) async => null,
          saveRecipe: (recipe) async => false,
          serviceAdapter: mockServiceAdapter as RecipeServiceAdapter,
          sharedRecipeRepository: mockSharedRecipeRepo,
          findFriendGroup: (_) => null,
        );

        final result = await unauthCoordinator.markRecipeAsViewed('shared-1');
        expect(result, isFalse);
      });
    });

    group('Get Shared Recipes', () {
      test('should get shared recipes for user', () async {
        when(
          () => mockSharedRecipeRepo.getSharedRecipesForUser(any()),
        ).thenAnswer((_) async => []);

        final recipes = await coordinator.getSharedRecipesForUser('user-1');
        expect(recipes, isEmpty);
      });

      test('should handle repository error gracefully', () async {
        when(
          () => mockSharedRecipeRepo.getSharedRecipesForUser(any()),
        ).thenThrow(Exception('Network error'));

        final recipes = await coordinator.getSharedRecipesForUser('user-1');
        expect(recipes, isEmpty);
      });
    });

    group('Get Shared Recipe By ID', () {
      test('should return null for non-existent shared recipe', () async {
        when(
          () => mockSharedRecipeRepo.getSharedRecipe(any()),
        ).thenAnswer((_) async => null);

        final recipe = await coordinator.getSharedRecipeById('nonexistent');
        expect(recipe, isNull);
      });
    });

    // BUT-2642: each press of Acceptera used to add another recipe.
    group('copyShareOnce', () {
      late Set<String> own;
      late int made;

      setUp(() {
        own = {};
        made = 0;
        when(
          () => mockSharedRecipeRepo.savedCopyId(any()),
        ).thenAnswer((_) async => null);
      });

      Future<String?> copy(
        String shareId, {
        Future<String?> Function()? makeCopy,
      }) => coordinator.copyShareOnce(
        shareId,
        makeCopy:
            makeCopy ??
            () async {
              final id = 'copy-${++made}';
              own.add(id);
              return id;
            },
        stillThere: (id) async => own.contains(id),
      );

      test('saving the same share again gives the copy it already gave, and '
          'another share gives its own', () async {
        expect(await copy('share-1'), 'copy-1');
        expect(await copy('share-1'), 'copy-1');
        expect(await copy('share-2'), 'copy-2');
      });

      test('two presses at once make one copy', () async {
        final ids = await Future.wait([copy('share-1'), copy('share-1')]);

        expect(ids, ['copy-1', 'copy-1']);
        expect(made, 1);
      });

      test('a copy the user has deleted is made again, once', () async {
        await copy('share-1');
        own.clear();

        final ids = await Future.wait([copy('share-1'), copy('share-1')]);

        expect(ids, ['copy-2', 'copy-2']);
      });

      test('a save that failed can be tried again', () async {
        expect(await copy('share-1', makeCopy: () async => null), isNull);
        await expectLater(
          copy('share-1', makeCopy: () async => throw StateError('offline')),
          throwsStateError,
        );

        expect(await copy('share-1'), 'copy-1');
      });

      test(
        'a press waiting on a save that fails makes the copy itself',
        () async {
          final slow = Completer<String?>();
          final first = copy('share-1', makeCopy: () => slow.future);
          final second = copy('share-1');
          slow.complete(null);

          expect(await first, isNull);
          expect(await second, 'copy-1');
        },
      );

      // After a restart nothing is remembered and only the mark is left.
      group('with only the import mark left', () {
        void stubMark(String copyId) => when(
          () => mockSharedRecipeRepo.savedCopyId('share-1'),
        ).thenAnswer((_) async => copyId);

        test('the copy the mark names is given back', () async {
          stubMark('before-restart');
          own.add('before-restart');

          final ids = await Future.wait([copy('share-1'), copy('share-1')]);

          expect(ids, ['before-restart', 'before-restart']);
          expect(made, 0);
        });

        test('a marked copy the user has deleted is made again', () async {
          stubMark('deleted');

          expect(await copy('share-1'), 'copy-1');
        });

        test('a mark that cannot be read does not stop the save', () async {
          when(
            () => mockSharedRecipeRepo.savedCopyId(any()),
          ).thenAnswer((_) async => throw StateError('offline'));

          expect(await copy('share-1'), 'copy-1');
        });

        test('a marked copy that cannot be looked up fails the save instead of '
            'making a second one', () async {
          stubMark('unknown');

          await expectLater(
            coordinator.copyShareOnce(
              'share-1',
              makeCopy: () async => 'copy-${++made}',
              stillThere: (_) async => throw StateError('offline'),
            ),
            throwsStateError,
          );
          expect(made, 0);
        });
      });

      test('another account on the same phone gets its own copy', () async {
        await copy('share-1');
        currentUserId = 'someone-else';

        expect(await copy('share-1'), 'copy-2');
      });
    });

    group('Notification Placeholders', () {
      test('should send collaboration invitations without error', () async {
        await coordinator.sendCollaborationInvitations('recipe-1', ['user-2']);
        // Placeholder method — just logs, no error
      });

      test('should send member addition notification without error', () async {
        await coordinator.sendMemberAdditionNotification('recipe-1', 'user-2');
      });

      test('should send sharing notifications without error', () async {
        await coordinator.sendRecipeSharingNotifications('recipe-1', [
          'user-2',
          'user-3',
        ]);
      });
    });
  });
}
