/// Unit tests for [SocialRecipeService]: who a recipe or a shopping list is
/// shared with.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/social_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/repositories/firebase/firebase_shared_recipe_repository.dart';
import 'package:butlery/repositories/firebase/shared_content/shared_recipe_owner_lookup.dart';
import 'package:butlery/models/profile_lookup.dart';
import 'package:butlery/models/user_profile.dart';

// -------------------- Fakes (no FakeAuthRepository antipattern, BUT-1074) --

class _FakePermissionService extends Fake implements PermissionService {
  String? _uid;
  void setUserId(String? uid) => _uid = uid;

  @override
  String? get currentUserId => _uid;

  @override
  bool get isAuthenticated => _uid != null;
}

class _FakeUserService extends Fake implements UserService {
  @override
  Future<ProfileBatchLookup> getUserProfiles(List<String> userIds) async =>
      ProfileBatchLookup(
        profiles: [
          for (final id in userIds)
            UserProfile(
              uid: id,
              displayName: id,
              email: '',
              joinedAt: DateTime(2026),
              lastActiveAt: DateTime(2026),
            ),
        ],
        missingIds: const {},
        unavailableIds: const {},
      );
}

class _FakeOwnerLookup extends Fake implements SharedRecipeOwnerLookup {
  final Map<String, OwnRecipeShare> byRecipeId = {};
  Object? throwOnFind;
  int finds = 0;

  @override
  Future<OwnRecipeShare?> find(String recipeId) async {
    finds++;
    if (throwOnFind != null) throw throwOnFind!;
    return byRecipeId[recipeId];
  }
}

class _FakeSharedRecipeRepository extends Fake
    implements FirebaseSharedRecipeRepository {
  @override
  final _FakeOwnerLookup ownShares = _FakeOwnerLookup();
}

// -------------------- Tests ----------------------------------------------

void main() {
  late _FakePermissionService permission;
  late _FakeSharedRecipeRepository recipeRepo;
  late _FakeUserService userService;
  late SocialRecipeService service;

  setUp(() {
    permission = _FakePermissionService()..setUserId('me-uid');
    recipeRepo = _FakeSharedRecipeRepository();
    userService = _FakeUserService();

    service = SocialRecipeService(
      userService: userService,
      permissionService: permission,
      sharedRecipeRepository: recipeRepo,
    );
  });

  group('ownership checks', () {
    test(
      'getOwnRecipeParticipants: I shared it → owner and recipients',
      () async {
        recipeRepo.ownShares.byRecipeId['recipe-1'] = (
          id: 'auto-id-9',
          ownerId: 'me-uid',
          sharedToUserIds: ['me-uid', 'friend'],
        );

        final people = await service.getOwnRecipeParticipants(
          'recipe-1',
          'me-uid',
        );

        expect(people?.map((p) => p.uid), ['me-uid', 'friend']);
      },
    );

    test(
      'getOwnRecipeParticipants: one lookup answers both questions',
      () async {
        recipeRepo.ownShares.byRecipeId['recipe-1'] = (
          id: 'auto-id-9',
          ownerId: 'me-uid',
          sharedToUserIds: ['me-uid'],
        );

        await service.getOwnRecipeParticipants('recipe-1', 'me-uid');

        expect(recipeRepo.ownShares.finds, 1);
      },
    );

    test('getOwnRecipeParticipants: asks by recipe id, not share id', () async {
      recipeRepo.ownShares.byRecipeId['recipe-1'] = (
        id: 'auto-id-9',
        ownerId: 'me-uid',
        sharedToUserIds: ['me-uid'],
      );

      expect(
        await service.getOwnRecipeParticipants('auto-id-9', 'me-uid'),
        isNull,
      );
    });

    test(
      'getOwnRecipeParticipants: another user id is never answered',
      () async {
        recipeRepo.ownShares.byRecipeId['recipe-1'] = (
          id: 'auto-id-9',
          ownerId: 'me-uid',
          sharedToUserIds: ['me-uid'],
        );

        expect(
          await service.getOwnRecipeParticipants('recipe-1', 'other'),
          isNull,
        );
      },
    );

    test('getOwnRecipeParticipants: never shared → null (no throw)', () async {
      expect(await service.getOwnRecipeParticipants('nope', 'me-uid'), isNull);
    });

    test(
      'getOwnRecipeParticipants: a failing read → null (no throw)',
      () async {
        recipeRepo.ownShares.throwOnFind = StateError('offline');

        expect(
          await service.getOwnRecipeParticipants('recipe-1', 'me-uid'),
          isNull,
        );
      },
    );

    test(
      'getRecipeParticipants: owner gets themselves and the recipients',
      () async {
        recipeRepo.ownShares.byRecipeId['recipe-1'] = (
          id: 'auto-id-9',
          ownerId: 'me-uid',
          sharedToUserIds: ['me-uid', 'friend-1', 'friend-2'],
        );

        final participants = await service.getRecipeParticipants('recipe-1');

        expect(participants.map((p) => p.uid), [
          'me-uid',
          'friend-1',
          'friend-2',
        ]);
      },
    );

    test('getRecipeParticipants: not shared by the user → empty', () async {
      expect(await service.getRecipeParticipants('recipe-1'), isEmpty);
    });

    test('getRecipeParticipants: a failing read → empty (no throw)', () async {
      recipeRepo.ownShares.throwOnFind = StateError('offline');

      expect(await service.getRecipeParticipants('recipe-1'), isEmpty);
    });

    test('isShoppingListSharedByUser asks the injected resolver, not the '
        'service locator', () async {
      var asked = 0;
      final injected = SocialRecipeService(
        userService: userService,
        permissionService: permission,
        sharedRecipeRepository: recipeRepo,
        getShoppingService: () {
          asked++;
          return null;
        },
      );

      expect(await injected.isShoppingListSharedByUser('l', 'me-uid'), isFalse);
      expect(asked, 1);
    });

    /// Proves the shopping-service-absent branch is safe (returns false,
    /// no exception).
    test(
      'isShoppingListSharedByUser: shopping service unregistered → false',
      () async {
        expect(
          await service.isShoppingListSharedByUser('list-1', 'me-uid'),
          isFalse,
        );
      },
    );
  });
}
