// test/unit/services/unified/operations/realtime_recipe/collaboration_management_module_test.dart
//
// Intent-Test Sprint Batch 14 — CollaborationManagementModule
//
// The "Samarbete" toggle: who may use it, who gets access, and that a refused
// or failed change is reported. That nothing is lost is proven where the
// change is written: firebase_recipe_repository_sharing_test.dart.

import 'package:butlery/core/providers/application_provider.dart'
    as app_provider;
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/operations/realtime_recipe/collaboration_management_module.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../../../infrastructure/builders/recipe_builder.dart';
import '../../../../../infrastructure/di/test_service_locator.dart';
import '../../../../../infrastructure/mocks/production_mocks.dart';
import '../../../../../test_support/base_unit_test.dart';

void main() {
  group('CollaborationManagementModule', () {
    late MockUnifiedRecipeService mockParentService;
    late FakePermissionService fakePermissionService;
    late CollaborationManagementModule module;
    late List<(String, RecipeSocialData)> started;
    late List<String> stopped;
    late bool succeeds;

    late Recipe personalRecipe;
    late Recipe collaborativeRecipe;

    /// A collaborative recipe fixture whose `categoryIds` is DERIVED from the
    /// group tokens in [grants], so the helper cannot stage a pair production
    /// never writes.
    ///
    /// Every production writer sets both fields in one expression. A fixture
    /// carrying `group:x` with no `categoryIds` looks harmless here — the token
    /// is only an untouched control — but `RecipeMemberManager.removeGroup`
    /// returns false BEFORE doing anything when `categoryIds` lacks the group,
    /// so a revoke test built on that shape would pass while exercising nothing.
    /// That trap has been sprung in this repo before.
    Recipe collabWith({
      String id = 'collab_1',
      required String ownerId,
      Map<String, ResourcePermission>? members,
      Map<String, List<String>>? grants,
    }) {
      final derivedCategoryIds = <String>{
        for (final tokens in grants?.values ?? const <List<String>>[])
          for (final token in tokens)
            if (token.startsWith('group:') && token.length > 'group:'.length)
              token.substring('group:'.length),
      };
      return RecipeBuilder()
          .withId(id)
          .withTitle('Shared Soup')
          .withCreatedBy(ownerId)
          .asCollaborative()
          .withSocialData(
            RecipeSocialData(
              ownerId: ownerId,
              ownerDisplayName: 'Owner',
              memberPermissions:
                  members ??
                  {
                    ownerId: ResourcePermission.owner,
                    'editor_user': ResourcePermission.editor,
                  },
              grants: grants,
              categoryIds: derivedCategoryIds.isEmpty
                  ? null
                  : derivedCategoryIds.toList(),
            ),
          )
          .build();
    }

    setUpAll(() {
      registerFallbackValue(<String>[]);
      registerFallbackValue(
        UserProfile(
          uid: 'test',
          email: 't@example.com',
          displayName: 'T',
          joinedAt: DateTime.now(),
          lastActiveAt: DateTime.now(),
        ),
      );
      // Fallback for Recipe arg passed to repo.update
      registerFallbackValue(RecipeBuilder().withId('_fallback').build());
    });

    setUp(() async {
      await BaseUnitTest.setupUnit();
      await TestServiceLocator.initialize();

      mockParentService = MockUnifiedRecipeService();
      started = [];
      stopped = [];
      succeeds = true;

      personalRecipe = RecipeBuilder()
          .withId('recipe_personal')
          .withTitle('My Personal Recipe')
          .withCreatedBy('user_owner')
          .build();

      collaborativeRecipe = collabWith(
        id: 'recipe_collab',
        ownerId: 'user_owner',
        members: {
          'user_owner': ResourcePermission.owner,
          'editor_user': ResourcePermission.editor,
        },
      );

      fakePermissionService =
          TestServiceLocator.get<PermissionService>() as FakePermissionService;
      fakePermissionService.setPermissionState(
        defaultHasPermission: true,
        currentUserId: 'user_owner',
      );

      // Production ServiceLocator bridge (per knowledge file pattern)
      app_provider.ServiceLocator.reset();
      app_provider.ServiceLocator.initialize(MockDIContainer());

      mockParentService.setRecipeState(
        currentUserId: 'user_owner',
        recipes: [personalRecipe, collaborativeRecipe],
      );

      module = CollaborationManagementModule(
        getRecipes: () => mockParentService.recipes,
        startSharing: (id, social) async {
          started.add((id, social));
          return succeeds;
        },
        stopSharing: (id) async {
          stopped.add(id);
          return succeeds;
        },
        getOwnerDisplayName: () => 'Ägaren',
        permissionService: fakePermissionService,
      );
    });

    tearDown(() async {
      BaseUnitTest.resetMocks();
      await TestServiceLocator.reset();
    });

    group('enableCollaborativeEditing', () {
      test('shares the same recipe: the owner as admin, the chosen people as '
          'editors with a direct grant', () async {
        expect(
          await module.enableCollaborativeEditing('recipe_personal', [
            'friend_a',
            'friend_b',
            'user_owner',
          ]),
          isTrue,
        );

        final (id, social) = started.single;
        expect(id, 'recipe_personal');
        expect(social.ownerId, 'user_owner');
        expect(social.ownerDisplayName, 'Ägaren');
        expect(social.memberPermissions, {
          'friend_a': ResourcePermission.editor,
          'friend_b': ResourcePermission.editor,
          'user_owner': ResourcePermission.admin,
        });
        expect(social.grants, {
          'friend_a': ['direct'],
          'friend_b': ['direct'],
        });
      });

      test('an already shared recipe is left alone', () async {
        expect(
          await module.enableCollaborativeEditing('recipe_collab', [
            'friend_a',
          ]),
          isTrue,
        );
        expect(started, isEmpty);
      });

      /// SECURITY: otherwise anyone with read access could share someone
      /// else's recipe and seat themselves.
      test('rejects non-owner attempts (owner-gate)', () async {
        fakePermissionService.setPermissionState(
          defaultHasPermission: false,
          currentUserId: 'user_attacker',
        );
        expect(
          await module.enableCollaborativeEditing('recipe_personal', [
            'user_attacker',
          ]),
          isFalse,
        );
        expect(started, isEmpty);
      });

      test('rejects an empty member list and an unknown recipe', () async {
        expect(
          await module.enableCollaborativeEditing('recipe_personal', []),
          isFalse,
        );
        expect(
          await module.enableCollaborativeEditing('missing', ['friend_a']),
          isFalse,
        );
        expect(started, isEmpty);
      });

      test('reports a failed change', () async {
        succeeds = false;
        expect(
          await module.enableCollaborativeEditing('recipe_personal', [
            'friend_a',
          ]),
          isFalse,
        );
      });
    });

    group('disableCollaborativeEditing', () {
      test('rejects non-owner attempts', () async {
        fakePermissionService.setPermissionState(
          defaultHasPermission: false,
          currentUserId: 'editor_user',
        );
        expect(
          await module.disableCollaborativeEditing('recipe_collab'),
          isFalse,
        );
        expect(stopped, isEmpty);
      });

      test('stops sharing the same recipe', () async {
        expect(
          await module.disableCollaborativeEditing('recipe_collab'),
          isTrue,
        );
        expect(stopped, ['recipe_collab']);
      });

      test('reports a failed change', () async {
        succeeds = false;
        expect(
          await module.disableCollaborativeEditing('recipe_collab'),
          isFalse,
        );
      });

      test('is a no-op for a personal recipe', () async {
        expect(
          await module.disableCollaborativeEditing('recipe_personal'),
          isTrue,
        );
        expect(stopped, isEmpty);
      });
    });
  });
}
