import 'package:butlery/repositories/interfaces/invited_recipe_repository.dart';
import 'package:butlery/services/unified/modules/social_recipe/recipe_copy_sender.dart';
// test/unit/viewmodels/universal_share_dialog_viewmodel_test.dart

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:butlery/viewmodels/universal_share_dialog_viewmodel.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/services/unified/modules/social_recipe/social_recipe_coordinator.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/services/unified/operations/friends_invitations_operations.dart';
import 'package:butlery/services/unified/operations/collaborative_shopping_operations.dart';
import 'package:butlery/services/unified/operations/list_invitation_operations.dart';
import 'package:butlery/services/unified/unified_menu_service.dart';
import 'package:butlery/models/shared_shopping_list.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/repositories/firebase/firebase_shared_shopping_repository.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/core/l10n/app_locale.dart';

import '../../helpers/user_profile_factory.dart';
import '../../test_support/base_unit_test.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/di/test_service_locator.dart';

class MockSocialRecipeCoordinator extends Mock
    implements SocialRecipeCoordinator {}

class _CopySender extends Mock implements RecipeCopySender {}

class _Friends extends Mock implements UnifiedFriendsService {}

class _Menus extends Mock implements UnifiedMenuService {}

class _Invitations extends Mock implements FriendsInvitationsOperations {}

class _Collab extends Mock implements CollaborativeShoppingOperations {}

class _ListInvitations extends Mock implements ListInvitationOperations {}

class _SharedShopping extends Mock
    implements FirebaseSharedShoppingRepository {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late UnifiedShoppingList shoppingList;

  late MockSocialRecipeCoordinator mockSocialRecipeCoordinator;
  late MockUnifiedShoppingService mockShoppingService;
  late FakeShoppingShareOperations mockSharingOperations;
  late UniversalShareDialogViewModel viewModel;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(ResourcePermission.read);
    registerFallbackValue(RecipeFactory.build());
  });

  setUp(() async {
    await TestServiceLocator.initialize();

    mockSocialRecipeCoordinator = MockSocialRecipeCoordinator();
    mockShoppingService = MockUnifiedShoppingService();
    mockSharingOperations = FakeShoppingShareOperations();

    mockShoppingService.setShoppingState(
      shareOps: mockSharingOperations,
      isInitialized: true,
    );

    viewModel = UniversalShareDialogViewModel(
      socialRecipeCoordinator: mockSocialRecipeCoordinator,
      shoppingService: mockShoppingService,
    );
  });

  tearDown(() async {
    // Guard against double-dispose if setUp failed
    try {
      viewModel.dispose();
    } catch (_) {
      // Already disposed or never created
    }
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  group('UniversalShareDialogViewModel - Initialization', () {
    test('should initialize with default state', () {
      expect(viewModel.isSharing, isFalse);
      expect(viewModel.errorMessage, isNull);
      expect(viewModel.hasError, isFalse);
    });
  });

  group('a recipe shared as a copy (BUT-2660)', () {
    late _CopySender copies;
    final recipe = RecipeFactory.build(id: 'r1');

    setUp(() {
      copies = _CopySender();
      when(() => mockSocialRecipeCoordinator.copies).thenReturn(copies);
    });

    void answer((RecipeCopiesResult?, RecipeCopyFailure?) outcome) => when(
      () => copies.send(
        recipeId: any(named: 'recipeId'),
        friendIds: any(named: 'friendIds'),
        groupIds: any(named: 'groupIds'),
        message: any(named: 'message'),
      ),
    ).thenAnswer((_) async => outcome);

    test('friends and groups go in one call, and nothing is opened', () async {
      answer((const RecipeCopiesResult(people: 1, groups: {'g1': 3}), null));

      expect(
        await viewModel.shareRecipe(
          recipe: recipe,
          friendUserIds: ['anna'],
          groupIds: ['g1'],
          message: 'Prova',
        ),
        isTrue,
      );
      expect(viewModel.copiesReached, 4);
      verify(
        () => copies.send(
          recipeId: 'r1',
          friendIds: ['anna'],
          groupIds: ['g1'],
          message: 'Prova',
        ),
      ).called(1);
      verifyNever(
        () => mockSocialRecipeCoordinator.shareRecipeWithFriends(
          recipeId: any(named: 'recipeId'),
          friendIds: any(named: 'friendIds'),
          message: any(named: 'message'),
          allowCollaboration: any(named: 'allowCollaboration'),
        ),
      );
      verifyNever(
        () => mockSocialRecipeCoordinator.shareRecipeWithGroups(
          any(),
          any(),
          any(),
        ),
      );
    });

    test('a copy that reached nobody says so without a reason', () async {
      answer((null, RecipeCopyFailure.nobody));
      expect(
        await viewModel.shareRecipe(recipe: recipe, friendUserIds: ['anna']),
        isFalse,
      );
      expect(viewModel.errorMessage, AppLocale.current.recipeCopyNobody);
      expect(viewModel.copiesReached, isNull);
    });
  });

  group('UniversalShareDialogViewModel - Recipe Sharing', () {
    test('should share recipe with friends successfully', () async {
      final recipe = RecipeFactory.build(
        id: 'recipe_123',
        title: 'Test Recipe',
      );

      when(
        () => mockSocialRecipeCoordinator.shareRecipeWithFriends(
          recipeId: any(named: 'recipeId'),
          friendIds: any(named: 'friendIds'),
          message: any(named: 'message'),
          allowCollaboration: any(named: 'allowCollaboration'),
        ),
      ).thenAnswer((_) async => true);

      final success = await viewModel.shareRecipe(
        recipe: recipe,
        friendUserIds: ['friend_1', 'friend_2'],
        message: 'Try this recipe!',
        allowCollaboration: true,
      );

      expect(success, isTrue);
      expect(viewModel.isSharing, isFalse);
      expect(viewModel.hasError, isFalse);

      verify(
        () => mockSocialRecipeCoordinator.shareRecipeWithFriends(
          recipeId: 'recipe_123',
          friendIds: ['friend_1', 'friend_2'],
          message: 'Try this recipe!',
          allowCollaboration: true,
        ),
      ).called(1);
    });

    test('should share recipe with groups successfully', () async {
      final recipe = RecipeFactory.build(id: 'recipe_123');

      when(
        () => mockSocialRecipeCoordinator.shareRecipeWithGroups(
          any(),
          any(),
          any(),
        ),
      ).thenAnswer((_) async => true);

      final success = await viewModel.shareRecipe(
        recipe: recipe,
        friendUserIds: [],
        groupIds: ['group_1', 'group_2'],
      );

      expect(success, isTrue);

      verify(
        () => mockSocialRecipeCoordinator.shareRecipeWithGroups(
          'recipe_123',
          ['group_1', 'group_2'],
          ResourcePermission.read,
        ),
      ).called(1);
    });

    test('should share recipe with both friends and groups', () async {
      final recipe = RecipeFactory.build(id: 'recipe_123');

      when(
        () => mockSocialRecipeCoordinator.shareRecipeWithFriends(
          recipeId: any(named: 'recipeId'),
          friendIds: any(named: 'friendIds'),
          message: any(named: 'message'),
          allowCollaboration: any(named: 'allowCollaboration'),
        ),
      ).thenAnswer((_) async => true);
      when(
        () => mockSocialRecipeCoordinator.shareRecipeWithGroups(
          any(),
          any(),
          any(),
        ),
      ).thenAnswer((_) async => true);

      final success = await viewModel.shareRecipe(
        recipe: recipe,
        friendUserIds: ['friend_1'],
        groupIds: ['group_1'],
      );

      expect(success, isTrue);

      verify(
        () => mockSocialRecipeCoordinator.shareRecipeWithFriends(
          recipeId: 'recipe_123',
          friendIds: ['friend_1'],
          message: null,
          allowCollaboration: false,
        ),
      ).called(1);
      verify(
        () => mockSocialRecipeCoordinator.shareRecipeWithGroups(
          'recipe_123',
          ['group_1'],
          ResourcePermission.read,
        ),
      ).called(1);
    });

    test('should handle recipe sharing error', () async {
      final recipe = RecipeFactory.build(id: 'recipe_123');

      when(
        () => mockSocialRecipeCoordinator.shareRecipeWithFriends(
          recipeId: any(named: 'recipeId'),
          friendIds: any(named: 'friendIds'),
          message: any(named: 'message'),
          allowCollaboration: any(named: 'allowCollaboration'),
        ),
      ).thenThrow(Exception('Share failed'));

      final success = await viewModel.shareRecipe(
        recipe: recipe,
        friendUserIds: ['friend_1'],
      );

      expect(success, isFalse);
      expect(viewModel.hasError, isTrue);
      // VM uses errorCouldNotUpdate('recept') = 'Kunde inte uppdatera recept'
      expect(viewModel.errorMessage, contains('Kunde inte uppdatera recept'));
      expect(viewModel.isSharing, isFalse);
    });

    test('should reject recipe sharing with no recipients', () async {
      final recipe = RecipeFactory.build();

      final success = await viewModel.shareRecipe(
        recipe: recipe,
        friendUserIds: [],
        groupIds: [],
      );

      expect(success, isFalse);
      expect(viewModel.hasError, isTrue);
      expect(
        viewModel.errorMessage,
        contains('Inga vänner eller grupper valda'),
      );

      verifyNever(
        () => mockSocialRecipeCoordinator.shareRecipeWithFriends(
          recipeId: any(named: 'recipeId'),
          friendIds: any(named: 'friendIds'),
          message: any(named: 'message'),
          allowCollaboration: any(named: 'allowCollaboration'),
        ),
      );
      verifyNever(
        () => mockSocialRecipeCoordinator.shareRecipeWithGroups(
          any(),
          any(),
          any(),
        ),
      );
    });

    test('should handle recipe friend-share returning false', () async {
      final recipe = RecipeFactory.build(id: 'recipe_123');

      when(
        () => mockSocialRecipeCoordinator.shareRecipeWithFriends(
          recipeId: any(named: 'recipeId'),
          friendIds: any(named: 'friendIds'),
          message: any(named: 'message'),
          allowCollaboration: any(named: 'allowCollaboration'),
        ),
      ).thenAnswer((_) async => false);

      final success = await viewModel.shareRecipe(
        recipe: recipe,
        friendUserIds: ['friend_1'],
      );

      expect(success, isFalse);
      expect(viewModel.hasError, isTrue);
    });

    test('several recipes are shared one by one, and the ones that fail '
        'come back in order (BUT-2152)', () async {
      final recipes = [
        RecipeFactory.build(id: 'recipe_a'),
        RecipeFactory.build(id: 'recipe_b'),
        RecipeFactory.build(id: 'recipe_c'),
      ];
      when(
        () => mockSocialRecipeCoordinator.shareRecipeWithFriends(
          recipeId: any(named: 'recipeId'),
          friendIds: any(named: 'friendIds'),
          message: any(named: 'message'),
          allowCollaboration: any(named: 'allowCollaboration'),
        ),
      ).thenAnswer(
        (invocation) async =>
            invocation.namedArguments[#recipeId] != 'recipe_b',
      );

      final notShared = await viewModel.shareRecipes(
        recipes: recipes,
        friendUserIds: ['friend_1'],
      );

      expect(notShared.map((r) => r.id), ['recipe_b']);
      expect(viewModel.isSharing, isFalse);
      for (final id in ['recipe_a', 'recipe_b', 'recipe_c']) {
        verify(
          () => mockSocialRecipeCoordinator.shareRecipeWithFriends(
            recipeId: id,
            friendIds: ['friend_1'],
            message: any(named: 'message'),
            allowCollaboration: any(named: 'allowCollaboration'),
          ),
        ).called(1);
      }
    });
  });

  group('UniversalShareDialogViewModel - Menu Sharing', () {
    test('should reject menu sharing with no recipients', () async {
      final menu = {
        'Monday': [
          RecipeFactory.build(id: 'recipe_1', title: 'Monday Pasta'),
        ],
      };

      final success = await viewModel.shareMenu(
        menu: menu,
        friendUserIds: [],
        groupIds: null,
      );

      expect(success, isFalse);
      expect(
        viewModel.errorMessage,
        contains('Inga vänner eller grupper valda'),
      );
    });
  });

  group('UniversalShareDialogViewModel - Menu to a group (BUT-2271)', () {
    test('a group-only share reaches its members, not the sharer, and the '
        'row names the group', () async {
      final friends = _Friends();
      final menus = _Menus();
      when(() => friends.currentUserId).thenReturn('me');
      when(() => friends.getCategoryByIdInternal('g1')).thenReturn(
        FriendCategory(
          id: 'g1',
          name: 'Hemma',
          ownerId: 'me',
          friendUserIds: const ['me', 'anna', 'bo'],
        ),
      );
      when(
        () => menus.shareMenuWithFriends(
          menuTitle: any(named: 'menuTitle'),
          menuSnapshot: any(named: 'menuSnapshot'),
          friendIds: any(named: 'friendIds'),
          message: any(named: 'message'),
          allowCollaboration: any(named: 'allowCollaboration'),
          groupIds: any(named: 'groupIds'),
        ),
      ).thenAnswer((_) async => true);
      TestServiceLocator.registerMock<UnifiedFriendsService>(friends);
      TestServiceLocator.registerMock<UnifiedMenuService>(menus);

      final ok = await viewModel.shareMenu(
        menu: const {},
        menuName: 'Veckan',
        friendUserIds: const [],
        groupIds: const ['g1'],
      );

      expect(ok, isTrue);
      final captured = verify(
        () => menus.shareMenuWithFriends(
          menuTitle: 'Veckan',
          menuSnapshot: any(named: 'menuSnapshot'),
          friendIds: captureAny(named: 'friendIds'),
          message: any(named: 'message'),
          allowCollaboration: any(named: 'allowCollaboration'),
          groupIds: captureAny(named: 'groupIds'),
        ),
      ).captured;
      expect(captured[0], unorderedEquals(['anna', 'bo']));
      expect(captured[1], ['g1']);
    });
  });

  group('UniversalShareDialogViewModel - Shopping list to a group '
      '(BUT-2271)', () {
    late _SharedShopping repo;

    setUp(() {
      registerFallbackValue(
        SharedShoppingList.create(
          sharedByUserId: 'fallback',
          sharedByDisplayName: 'fallback',
          sharedToUserIds: const [],
          shareMessage: '',
          listName: 'fallback',
        ),
      );
      final list = UnifiedShoppingList.personal(
        name: 'Veckohandling',
        ownerId: 'me',
        ownerDisplayName: 'Malin',
      );
      shoppingList = list;
      mockShoppingService.setShoppingState(
        shareOps: mockSharingOperations,
        isInitialized: true,
        lists: [list],
        currentUserId: 'me',
      );

      final friends = _Friends();
      when(() => friends.friends).thenReturn([
        testUserProfile(uid: 'anna', displayName: 'Anna'),
      ]);
      when(() => friends.currentUserId).thenReturn('me');
      when(() => friends.getCategoryByIdInternal('g1')).thenReturn(
        FriendCategory(
          id: 'g1',
          name: 'Hemma',
          ownerId: 'me',
          friendUserIds: const ['me', 'anna', 'bo'],
        ),
      );
      TestServiceLocator.registerMock<UnifiedFriendsService>(friends);

      final users = MockUserService();
      when(
        () => users.currentUserProfile,
      ).thenReturn(testUserProfile(uid: 'me', displayName: 'Malin'));
      TestServiceLocator.registerMock<UserService>(users);

      repo = _SharedShopping();
      when(
        () => repo.createSharedShoppingList(
          any(),
          recipientIds: any(named: 'recipientIds'),
          groupIds: any(named: 'groupIds'),
        ),
      ).thenAnswer((_) async => 'shared-1');
      TestServiceLocator.registerMock<FirebaseSharedShoppingRepository>(repo);
    });

    late _Collab collab;

    setUp(() {
      collab = _Collab();
      when(() => mockShoppingService.collaborative).thenReturn(collab);
      when(
        () => collab.convertPersonalToCollaborative(
          personalListId: any(named: 'personalListId'),
          memberIds: any(named: 'memberIds'),
          description: any(named: 'description'),
        ),
      ).thenAnswer(
        (_) async => (
          newListId: 'live-1',
          originalKept: false,
          notInvited: const <String>[],
        ),
      );
    });

    // BUT-2399: a personal list becomes a live list first and the members are
    // invited by that conversion; no shared_content copy is written.
    test('a group-only share of a personal list converts it and invites the '
        'group\'s members, not the sharer, and writes no shared row', () async {
      final ok = await viewModel.shareShoppingList(
        shoppingList: shoppingList,
        friendUserIds: const [],
        groupIds: const ['g1'],
      );

      expect(ok, isTrue, reason: viewModel.errorMessage);
      final members =
          verify(
                () => collab.convertPersonalToCollaborative(
                  personalListId: shoppingList.id,
                  memberIds: captureAny(named: 'memberIds'),
                  description: any(named: 'description'),
                ),
              ).captured.single
              as List<String>;
      expect(members, unorderedEquals(['anna', 'bo']));
      verifyNever(
        () => repo.createSharedShoppingList(
          any(),
          recipientIds: any(named: 'recipientIds'),
          groupIds: any(named: 'groupIds'),
        ),
      );
    });

    test('a conversion whose original was kept says so', () async {
      when(
        () => collab.convertPersonalToCollaborative(
          personalListId: any(named: 'personalListId'),
          memberIds: any(named: 'memberIds'),
          description: any(named: 'description'),
        ),
      ).thenAnswer(
        (_) async => (
          newListId: 'live-1',
          originalKept: true,
          notInvited: const <String>[],
        ),
      );

      final ok = await viewModel.shareShoppingList(
        shoppingList: shoppingList,
        friendUserIds: const ['anna'],
      );

      expect(ok, isTrue);
      expect(
        viewModel.errorMessage,
        AppLocale.current.shoppingConvertedOriginalKept,
      );
    });

    test(
      'a friend the conversion did not invite is named in one line',
      () async {
        when(
          () => collab.convertPersonalToCollaborative(
            personalListId: any(named: 'personalListId'),
            memberIds: any(named: 'memberIds'),
            description: any(named: 'description'),
          ),
        ).thenAnswer(
          (_) async => (
            newListId: 'live-1',
            originalKept: false,
            notInvited: const <String>['anna'],
          ),
        );

        final ok = await viewModel.shareShoppingList(
          shoppingList: shoppingList,
          friendUserIds: const ['anna'],
        );

        expect(ok, isTrue);
        expect(
          viewModel.errorMessage,
          AppLocale.current.listInviteNotInvited('Anna'),
        );
      },
    );

    test('a conversion that produced no list fails the share', () async {
      when(
        () => collab.convertPersonalToCollaborative(
          personalListId: any(named: 'personalListId'),
          memberIds: any(named: 'memberIds'),
          description: any(named: 'description'),
        ),
      ).thenAnswer(
        (_) async => (
          newListId: null,
          originalKept: false,
          notInvited: const <String>[],
        ),
      );

      final ok = await viewModel.shareShoppingList(
        shoppingList: shoppingList,
        friendUserIds: const ['anna'],
      );

      expect(ok, isFalse);
      expect(viewModel.errorMessage, isNotNull);
    });
  });

  // BUT-2089: nobody is seated by someone else. A live share of a shared
  // shopping list invites the chosen friends (and a group's members) and writes
  // no shared_content row.
  group('UniversalShareDialogViewModel - Live shopping list share '
      '(BUT-2089)', () {
    late _SharedShopping repo;
    late _ListInvitations listInvitations;
    late _Friends friends;

    setUp(() {
      registerFallbackValue(
        SharedShoppingList.create(
          sharedByUserId: 'fallback',
          sharedByDisplayName: 'fallback',
          sharedToUserIds: const [],
          shareMessage: '',
          listName: 'fallback',
        ),
      );
      shoppingList = UnifiedShoppingList.collaborative(
        name: 'Veckohandling',
        ownerId: 'me',
        ownerDisplayName: 'Malin',
        memberPermissions: {'me': SharedListPermission.admin},
      );
      mockShoppingService.setShoppingState(
        shareOps: mockSharingOperations,
        isInitialized: true,
        lists: [shoppingList],
        currentUserId: 'me',
      );

      listInvitations = _ListInvitations();
      when(
        () => listInvitations.invite(
          listId: any(named: 'listId'),
          userIds: any(named: 'userIds'),
          permission: any(named: 'permission'),
        ),
      ).thenAnswer((_) async => const ListInviteSummary(invited: ['anna']));
      final invitations = _Invitations();
      when(() => invitations.listInvitations).thenReturn(listInvitations);

      friends = _Friends();
      when(() => friends.currentUserId).thenReturn('me');
      when(() => friends.invitations).thenReturn(invitations);
      when(() => friends.friends).thenReturn([
        testUserProfile(uid: 'anna', displayName: 'Anna'),
        testUserProfile(uid: 'bo', displayName: 'Bo'),
      ]);
      when(() => friends.getCategoryByIdInternal('g1')).thenReturn(
        FriendCategory(
          id: 'g1',
          name: 'Hemma',
          ownerId: 'me',
          friendUserIds: const ['me', 'bo'],
        ),
      );
      TestServiceLocator.registerMock<UnifiedFriendsService>(friends);

      final users = MockUserService();
      when(
        () => users.currentUserProfile,
      ).thenReturn(testUserProfile(uid: 'me', displayName: 'Malin'));
      TestServiceLocator.registerMock<UserService>(users);

      repo = _SharedShopping();
      when(
        () => repo.createSharedShoppingList(
          any(),
          recipientIds: any(named: 'recipientIds'),
          groupIds: any(named: 'groupIds'),
        ),
      ).thenAnswer((_) async => 'shared-1');
      TestServiceLocator.registerMock<FirebaseSharedShoppingRepository>(repo);
    });

    void verifyNoSharedRow() => verifyNever(
      () => repo.createSharedShoppingList(
        any(),
        recipientIds: any(named: 'recipientIds'),
        groupIds: any(named: 'groupIds'),
      ),
    );

    test('invites the chosen friends and a group\'s members, and writes no '
        'shared row', () async {
      final ok = await viewModel.shareShoppingList(
        shoppingList: shoppingList,
        friendUserIds: const ['anna'],
        groupIds: const ['g1'],
      );

      expect(ok, isTrue, reason: viewModel.errorMessage);
      final invited =
          verify(
                () => listInvitations.invite(
                  listId: shoppingList.id,
                  userIds: captureAny(named: 'userIds'),
                  permission: any(named: 'permission'),
                ),
              ).captured.single
              as List<String>;
      expect(invited, unorderedEquals(['anna', 'bo']));
      verifyNoSharedRow();
      expect(viewModel.errorMessage, isNull);
    });

    test('invites at the level the list allows its members', () async {
      Future<String> levelFor(bool allowGuestEditing) async {
        clearInteractions(listInvitations);
        await viewModel.shareShoppingList(
          shoppingList: shoppingList.copyWith(
            allowGuestEditing: allowGuestEditing,
          ),
          friendUserIds: const ['anna'],
        );
        return verify(
              () => listInvitations.invite(
                listId: shoppingList.id,
                userIds: any(named: 'userIds'),
                permission: captureAny(named: 'permission'),
              ),
            ).captured.single
            as String;
      }

      expect(await levelFor(true), 'edit');
      expect(await levelFor(false), 'view');
    });

    test('a friend the invitation did not reach is named in one line, and '
        'the share still counts', () async {
      when(
        () => listInvitations.invite(
          listId: any(named: 'listId'),
          userIds: any(named: 'userIds'),
          permission: any(named: 'permission'),
        ),
      ).thenAnswer((_) async => const ListInviteSummary(notInvited: ['anna']));

      final ok = await viewModel.shareShoppingList(
        shoppingList: shoppingList,
        friendUserIds: const ['anna'],
      );

      expect(ok, isTrue);
      expect(
        viewModel.errorMessage,
        AppLocale.current.listInviteNotInvited('Anna'),
      );
    });

    test(
      'a group member who is not a friend is still named in the line',
      () async {
        when(
          () => listInvitations.invite(
            listId: any(named: 'listId'),
            userIds: any(named: 'userIds'),
            permission: any(named: 'permission'),
          ),
        ).thenAnswer(
          (_) async =>
              const ListInviteSummary(notInvited: ['anna', 'stranger']),
        );

        final ok = await viewModel.shareShoppingList(
          shoppingList: shoppingList,
          friendUserIds: const ['anna'],
        );

        expect(ok, isTrue);
        expect(
          viewModel.errorMessage,
          AppLocale.current.listInviteNotInvited(
            'Anna, ${AppLocale.current.shoppingUnknownUser}',
          ),
        );
      },
    );

    test(
      'an invitation call that never went through fails the share',
      () async {
        when(
          () => listInvitations.invite(
            listId: any(named: 'listId'),
            userIds: any(named: 'userIds'),
            permission: any(named: 'permission'),
          ),
        ).thenAnswer(
          (_) async => const ListInviteSummary(
            notInvited: ['anna'],
            outcome: ListInvitationOutcome.failed,
          ),
        );

        final ok = await viewModel.shareShoppingList(
          shoppingList: shoppingList,
          friendUserIds: const ['anna'],
        );

        expect(ok, isFalse);
        expect(viewModel.errorMessage, isNotNull);
        verifyNoSharedRow();
      },
    );
  });

  group('UniversalShareDialogViewModel - Partial-share summary (bug 20)', () {
    test('partialSuccess validation carries a non-empty skipped summary', () {
      final result = ShareValidationResult.partialSuccess(
        ['new_friend_1', 'new_friend_2'], // invited
        ['existing_collab_1'], // skipped (already have access)
      );

      // The helper only surfaces a summary when collaborators were skipped...
      expect(result.hasExistingCollaborators, isTrue);
      // ...and the message must be a real summary, not empty (which would
      // render as a plain "delad" toast with no skipped-count feedback).
      expect(result.errorMessage, isNotEmpty);
      expect(result.canProceed, isTrue);
      expect(result.newFriendIds, equals(['new_friend_1', 'new_friend_2']));
      expect(result.existingCollaboratorIds, equals(['existing_collab_1']));
    });

    test('clean share carries no summary (helper stays silent)', () {
      final result = ShareValidationResult.success();

      // No skipped collaborators → _surfaceSkippedSummary is a no-op, so the
      // normal success state shows instead of a stale skipped message.
      expect(result.hasExistingCollaborators, isFalse);
      expect(result.errorMessage, isEmpty);
    });
  });

  group('UniversalShareDialogViewModel - Error Handling', () {
    test('should clear error', () async {
      // Trigger an error via no-recipients path
      await viewModel.shareRecipe(
        recipe: RecipeFactory.build(),
        friendUserIds: [],
      );

      expect(viewModel.hasError, isTrue);

      viewModel.clearError();

      expect(viewModel.hasError, isFalse);
      expect(viewModel.errorMessage, isNull);
    });

    // BUT-1628: the share flows outlive the dialog — a user can dismiss it
    // mid-share and the awaiting continuation still lands in _setError /
    // _clearError, both of which notify. Guarding only the public clearError()
    // would leave those three async paths crashing, so the guard lives on
    // notifyListeners(); this pins BOTH entry points.
    test('error mutations after dispose are no-ops instead of throwing', () {
      final disposable = UniversalShareDialogViewModel(
        socialRecipeCoordinator: mockSocialRecipeCoordinator,
        shoppingService: mockShoppingService,
      );
      var notified = 0;
      disposable.addListener(() => notified++);

      disposable.dispose();

      expect(disposable.clearError, returnsNormally);
      // The private _setError path, reached through a public stub caller.
      expect(
        () => disposable.sharePersonalTag(
          tagId: 't1',
          tagName: 'Tag',
          friendUserIds: const [],
        ),
        returnsNormally,
      );
      expect(notified, 0);
    });

    test('should clear previous error before new operation', () async {
      // Create an error
      await viewModel.shareRecipe(
        recipe: RecipeFactory.build(),
        friendUserIds: [],
      );
      expect(viewModel.hasError, isTrue);

      // Successful operation should clear error
      when(
        () => mockSocialRecipeCoordinator.shareRecipeWithFriends(
          recipeId: any(named: 'recipeId'),
          friendIds: any(named: 'friendIds'),
          message: any(named: 'message'),
          allowCollaboration: any(named: 'allowCollaboration'),
        ),
      ).thenAnswer((_) async => true);

      await viewModel.shareRecipe(
        recipe: RecipeFactory.build(),
        friendUserIds: ['friend_1'],
      );

      expect(viewModel.hasError, isFalse);
    });
  });

  group('UniversalShareDialogViewModel - State Management', () {
    test('should track sharing state during recipe share', () async {
      final recipe = RecipeFactory.build();
      bool wasSharing = false;

      when(
        () => mockSocialRecipeCoordinator.shareRecipeWithFriends(
          recipeId: any(named: 'recipeId'),
          friendIds: any(named: 'friendIds'),
          message: any(named: 'message'),
          allowCollaboration: any(named: 'allowCollaboration'),
        ),
      ).thenAnswer((_) async {
        // Capture the sharing state during the operation
        wasSharing = viewModel.isSharing;
        return true;
      });

      expect(viewModel.isSharing, isFalse);

      await viewModel.shareRecipe(
        recipe: recipe,
        friendUserIds: ['friend_1'],
      );

      // Was true during operation
      expect(wasSharing, isTrue);
      // False after completion
      expect(viewModel.isSharing, isFalse);
    });

    test('should reset sharing state on error', () async {
      final recipe = RecipeFactory.build();

      when(
        () => mockSocialRecipeCoordinator.shareRecipeWithFriends(
          recipeId: any(named: 'recipeId'),
          friendIds: any(named: 'friendIds'),
          message: any(named: 'message'),
          allowCollaboration: any(named: 'allowCollaboration'),
        ),
      ).thenThrow(Exception('Error'));

      await viewModel.shareRecipe(
        recipe: recipe,
        friendUserIds: ['friend_1'],
      );

      expect(viewModel.isSharing, isFalse);
      expect(viewModel.hasError, isTrue);
    });

    test('should notify listeners on state changes', () async {
      var notificationCount = 0;
      viewModel.addListener(() => notificationCount++);

      when(
        () => mockSocialRecipeCoordinator.shareRecipeWithFriends(
          recipeId: any(named: 'recipeId'),
          friendIds: any(named: 'friendIds'),
          message: any(named: 'message'),
          allowCollaboration: any(named: 'allowCollaboration'),
        ),
      ).thenAnswer((_) async => true);

      await viewModel.shareRecipe(
        recipe: RecipeFactory.build(),
        friendUserIds: ['friend_1'],
      );

      // Should have notified: setSharing(true), clearError, setSharing(false)
      expect(notificationCount, greaterThanOrEqualTo(2));
    });
  });
}
