// Unit tests for SocialRecipeModule
//
// Tests the facade that delegates to SocialRecipeCoordinator.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/services/unified/modules/social_recipe_module.dart';
import 'package:butlery/services/unified/modules/service_adapters/recipe_service_adapter.dart';
import 'package:butlery/repositories/firebase/firebase_shared_recipe_repository.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/shared_recipe.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;

import '../../../../test_support/base_unit_test.dart';
import '../../../../infrastructure/di/test_service_locator.dart';
import '../../../../infrastructure/mocks/production_mocks.dart';
import '../../../../infrastructure/factories/recipe_factory.dart';

class _MockSharedRecipeRepo extends Mock
    implements FirebaseSharedRecipeRepository {}

void main() {
  group('SocialRecipeModule', () {
    late SocialRecipeModule module;
    late FakeJsonCacheHelper mockCacheHelper;
    late MockRecipeServiceAdapter mockServiceAdapter;
    late _MockSharedRecipeRepo mockSharedRecipeRepo;
    late Map<String, Recipe> recipeDatabase;

    String? currentUserId;
    String? currentUserDisplayName;
    int notifyListenersCalled = 0;

    setUpAll(() async {
      await BaseUnitTest.setupUnit();
      registerFallbackValue(RecipeFactory.build());
      registerFallbackValue(ResourcePermission.viewer);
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

      mockCacheHelper = FakeJsonCacheHelper();
      mockServiceAdapter = MockRecipeServiceAdapter();
      mockSharedRecipeRepo = _MockSharedRecipeRepo();

      currentUserId = 'test-user-123';
      currentUserDisplayName = 'Test User';
      notifyListenersCalled = 0;
      recipeDatabase = {};

      // Build test recipes
      final testRecipe = RecipeFactory.build(
        id: 'test-recipe-1',
        title: 'Köttbullar',
        createdBy: 'test-user-123',
      );

      final collaborativeRecipe = Recipe.collaborative(
        title: 'Familjerecept',
        description: 'Shared family recipe',
        ingredients: ['ingredient 1'],
        instructions: ['step 1'],
        mealType: 'Dinner',
        ownerId: 'test-user-123',
        ownerDisplayName: 'Test User',
        memberPermissions: {
          'friend-1': ResourcePermission.editor,
          'friend-2': ResourcePermission.viewer,
        },
      );

      recipeDatabase['test-recipe-1'] = testRecipe;
      recipeDatabase[collaborativeRecipe.id] = collaborativeRecipe;

      module = SocialRecipeModule(
        filterShareRecipients: (ids) async => ids,
        getCacheHelper: () => mockCacheHelper,
        getCurrentUserId: () => currentUserId,
        getCurrentUserDisplayName: () => currentUserDisplayName,
        setError: (error) {},
        notifyListeners: () => notifyListenersCalled++,
        getRecipe: (id) async => recipeDatabase[id],
        saveRecipe: (recipe) async {
          recipeDatabase[recipe.id] = recipe;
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

    tearDownAll(() async {
      await BaseUnitTest.teardownUnit();
    });

    group('Initialization', () {
      test('should initialize with correct service name', () {
        expect(module.serviceName, equals('SocialRecipeModule'));
      });
    });

    group('Validation', () {
      test('should validate valid collaborative recipe data', () {
        final valid = module.validateCollaborativeRecipeData(
          title: 'Familjerätt',
          ingredients: ['potatis', 'lök'],
          instructions: ['Skala', 'Koka'],
        );
        expect(valid, isTrue);
      });

      test('should reject empty title', () {
        final valid = module.validateCollaborativeRecipeData(
          title: '',
          ingredients: ['potatis'],
          instructions: ['Koka'],
        );
        expect(valid, isFalse);
      });

      test('should reject empty ingredients', () {
        final valid = module.validateCollaborativeRecipeData(
          title: 'Test',
          ingredients: [],
          instructions: ['Koka'],
        );
        expect(valid, isFalse);
      });

      test('should reject empty instructions', () {
        final valid = module.validateCollaborativeRecipeData(
          title: 'Test',
          ingredients: ['potatis'],
          instructions: [],
        );
        expect(valid, isFalse);
      });
    });

    group('Result Helpers', () {
      test('should create success result', () {
        final result = module.createSuccessResult('OK');
        expect(result.isSuccess, isTrue);
      });

      test('should create failure result', () {
        final result = module.createFailureResult('Error');
        expect(result.isSuccess, isFalse);
      });
    });

    group('Permission Checks', () {
      test('a viewer may view the recipe but not edit it', () async {
        final id = recipeDatabase.values
            .firstWhere((r) => r.title == 'Familjerecept')
            .id;

        expect(await module.canViewRecipe(id, 'friend-2'), isTrue);
        expect(await module.canEditRecipe(id, 'friend-2'), isFalse);
      });

      test('an editor may edit the recipe but not manage members', () async {
        final id = recipeDatabase.values
            .firstWhere((r) => r.title == 'Familjerecept')
            .id;

        expect(await module.canEditRecipe(id, 'friend-1'), isTrue);
        expect(await module.canManageRecipeMembers(id, 'friend-1'), isFalse);
      });

      test('a stranger may not view the recipe', () async {
        final id = recipeDatabase.values
            .firstWhere((r) => r.title == 'Familjerecept')
            .id;

        expect(await module.canViewRecipe(id, 'stranger'), isFalse);
      });

      test('should get user permission for recipe', () async {
        final permission = await module.getUserPermissionForRecipe(
          'test-recipe-1',
          'test-user-123',
        );
        // May be null for personal recipes that don't have member permissions
        expect(permission, isA<ResourcePermission?>());
      });
    });

    group('Sharing', () {
      /// BUT-1508: the module forwards its group lookup to the coordinator,
      /// so a group share reaches that group's members.
      test('a group share reaches the members of the injected group', () async {
        when(
          () => mockSharedRecipeRepo.createSharedRecipe(
            any(),
            recipientIds: any(named: 'recipientIds'),
            groupIds: any(named: 'groupIds'),
          ),
        ).thenAnswer((_) async => 'shared-doc');
        final withGroups = SocialRecipeModule(
          filterShareRecipients: (ids) async => ids,
          getCacheHelper: () => mockCacheHelper,
          getCurrentUserId: () => currentUserId,
          getCurrentUserDisplayName: () => currentUserDisplayName,
          setError: (error) {},
          notifyListeners: () {},
          getRecipe: (id) async => recipeDatabase[id],
          saveRecipe: (recipe) async {
            recipeDatabase[recipe.id] = recipe;
            return true;
          },
          serviceAdapter: mockServiceAdapter as RecipeServiceAdapter,
          sharedRecipeRepository: mockSharedRecipeRepo,
          findFriendGroup: (groupId) => groupId == 'grp-fam'
              ? FriendCategory(
                  id: 'grp-fam',
                  ownerId: 'test-user-123',
                  name: 'Familj',
                  friendUserIds: const ['mom-uid'],
                )
              : null,
        );

        final ok = await withGroups.shareRecipeWithGroups('test-recipe-1', [
          'grp-fam',
        ], ResourcePermission.viewer);

        expect(ok, isTrue);
        verify(
          () => mockSharedRecipeRepo.createSharedRecipe(
            any(),
            recipientIds: ['mom-uid'],
            groupIds: ['grp-fam'],
          ),
        ).called(1);
      });
    });

    group('Notification Helpers', () {
      test('should send collaboration invitations without error', () async {
        await module.sendCollaborationInvitations('test-recipe-1', ['user-2']);
      });

      test('should send member addition notification without error', () async {
        await module.sendMemberAdditionNotification('test-recipe-1', 'user-2');
      });

      test('should send sharing notifications without error', () async {
        await module.sendRecipeSharingNotifications('test-recipe-1', [
          'user-2',
          'user-3',
        ]);
      });
    });
  });
}
