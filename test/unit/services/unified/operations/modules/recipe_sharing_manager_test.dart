// test/unit/services/unified/operations/modules/recipe_sharing_manager_test.dart

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:butlery/services/unified/operations/modules/recipe_sharing_manager.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/services/social/blocking/blocked_user_filter.dart';
import 'package:butlery/services/notifications/notification_types.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/recipe_personal_tag.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/services/social/activity_feed_service.dart';
import 'package:butlery/models/social/activity_event.dart';
import 'package:butlery/core/providers/application_provider.dart'
    as app_provider;
import '../../../../../test_support/base_unit_test.dart';
import '../../../../../infrastructure/di/test_service_locator.dart';
import '../../../../../infrastructure/mocks/production_mocks.dart';

Recipe _credited(Recipe recipe) => recipe.copyWith(
  sourceUrl: 'https://example.com/original',
  sourceAuthor: 'Anna Källström',
  personalTagIds: ['tag-1'],
  personalTags: [
    RecipePersonalTag.manual(tagId: 'tag-1', name: 'Fredagsmys'),
  ],
  embeddedParts: const [
    EmbeddedPart(
      heading: 'Sås',
      sourceTitle: 'Sås',
      status: EmbeddedPartStatus.missing,
      sourceRecipeId: 'owners-own-recipe',
    ),
  ],
);

void main() {
  group('RecipeSharingManager', () {
    late MockUnifiedRecipeService mockParentService;
    late MockNotificationService mockNotificationService;
    late RecipeSharingManager sharingManager;
    late _CapturingActivityFeedService activityFeed;
    late List<({String id, List<String> friends, List<String> groups})> shares;
    late bool shareSucceeds;
    String? surfacedError;
    late Recipe testPersonalRecipe;
    late Recipe testCollaborativeRecipe;

    RecipeSharingManager buildManager({
      BlockedUserFilter? blocked,
      bool Function()? serverTellsRecipients,
    }) => RecipeSharingManager(
      serverTellsRecipients: serverTellsRecipients,
      blockedUserFilter: blocked,
      getCurrentUserId: () => mockParentService.currentUserId,
      getCurrentUserDisplayName: () => mockParentService.currentUserDisplayName,
      getRecipes: () => mockParentService.recipes,
      shareRecipe:
          ({
            required recipeId,
            required friendIds,
            required groupIds,
          }) async {
            shares.add((
              id: recipeId,
              friends: friendIds,
              groups: groupIds,
            ));
            return shareSucceeds;
          },
      createPersonalRecipe: mockParentService.createRecipeFrom,
      notificationService: mockNotificationService,
      activityFeedService: activityFeed,
      onShareError: (msg) => surfacedError = msg,
    );

    setUpAll(() async {
      // Register fallback values for mocktail
      registerFallbackValue(NotificationStrategy.recipeShared);
      registerFallbackValue(NotificationAction.viewRecipe);
      registerFallbackValue(<NotificationAction>[]);
      registerFallbackValue(
        Recipe(
          core: RecipeCore(
            id: 'test',
            title: 'Test',
            description: 'Test',
            ingredients: [],
            instructions: [],
            mealType: 'Test',
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
          type: RecipeType.personal,
        ),
      );
    });

    setUp(() async {
      await BaseUnitTest.setupUnit();
      await TestServiceLocator.initialize();

      // Bridge production ServiceLocator to TestServiceLocator
      app_provider.ServiceLocator.reset();
      app_provider.ServiceLocator.initialize(MockDIContainer());

      shares = [];
      shareSucceeds = true;
      surfacedError = null;

      // Create mocks
      mockParentService = MockUnifiedRecipeService();
      mockNotificationService = MockNotificationService();
      activityFeed = _CapturingActivityFeedService();

      sharingManager = buildManager();

      // Create test data
      testPersonalRecipe = Recipe(
        core: RecipeCore(
          id: 'personal_1',
          title: 'My Great Recipe',
          description: 'A wonderful personal recipe',
          ingredients: ['ingredient 1', 'ingredient 2'],
          instructions: ['step 1', 'step 2'],
          mealType: 'Middag',
          portions: 4,
          timeMinutes: 30,
          rating: 4.5,
          personalTagIds: ['swedish', 'traditional'],
          sourceUrl: 'https://example.com',
          imageUrls: ['image1.jpg', 'image2.jpg'],
          createdBy: 'user_123',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
        type: RecipeType.personal,
      );

      testCollaborativeRecipe = Recipe(
        core: RecipeCore(
          id: 'collab_1',
          title: 'Shared Team Recipe',
          description: 'A collaborative recipe',
          ingredients: ['shared ingredient'],
          instructions: ['shared step'],
          mealType: 'Lunch',
          createdBy: 'user_123',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
        type: RecipeType.collaborative,
        socialData: RecipeSocialData(
          ownerId: 'user_123',
          ownerDisplayName: 'Recipe Owner',
          memberPermissions: {
            'user_456': ResourcePermission.editor,
            'user_789': ResourcePermission.viewer,
          },
          allowGuestViewing: false,
          allowMemberInvites: true,
          descriptionCollaborative: 'Team collaboration recipe',
        ),
      );

      // Configure mocks using setRecipeState method
      mockParentService.setRecipeState(
        currentUserId: 'user_123',
        currentUserDisplayName: 'Current User',
        recipes: [
          testPersonalRecipe,
          testCollaborativeRecipe,
        ],
        isInitialized: true,
      );
      // No need to stub recipes - it's a concrete getter that returns the configured value
    });

    tearDown(() async {
      await TestServiceLocator.reset();
      BaseUnitTest.resetMocks();
    });

    tearDownAll(() async {
      // Cleanup if needed
    });

    group('shareRecipe', () {
      setUp(() {
        when(
          () => mockNotificationService.sendImmediateNotification(
            variablesByLocale: any(named: 'variablesByLocale'),
            targetUserIds: any(named: 'targetUserIds'),
            strategy: any(named: 'strategy'),
            variables: any(named: 'variables'),
            additionalData: any(named: 'additionalData'),
            imageUrl: any(named: 'imageUrl'),
            actions: any(named: 'actions'),
          ),
        ).thenAnswer((_) async {});
      });

      List<List<String>> notified() => verify(
        () => mockNotificationService.sendImmediateNotification(
          variablesByLocale: any(named: 'variablesByLocale'),
          targetUserIds: captureAny(named: 'targetUserIds'),
          strategy: NotificationStrategy.recipeShared,
          variables: any(named: 'variables'),
          additionalData: any(named: 'additionalData'),
          imageUrl: any(named: 'imageUrl'),
          actions: any(named: 'actions'),
        ),
      ).captured.cast<List<String>>();

      void expectNothingSent() {
        verifyNever(
          () => mockNotificationService.sendImmediateNotification(
            variablesByLocale: any(named: 'variablesByLocale'),
            targetUserIds: any(named: 'targetUserIds'),
            strategy: any(named: 'strategy'),
            variables: any(named: 'variables'),
            additionalData: any(named: 'additionalData'),
            imageUrl: any(named: 'imageUrl'),
            actions: any(named: 'actions'),
          ),
        );
        expect(activityFeed.events, isEmpty);
      }

      test('a share with chosen friends shares the recipe itself and tells '
          'them, never the feed (BUT-2647)', () async {
        final id = await sharingManager.shareRecipe(
          recipeId: 'personal_1',
          memberIds: ['user_456', 'user_789'],
          memberDisplayNames: const {},
        );

        expect(id, 'personal_1');
        expect(shares.single.id, 'personal_1');
        expect(shares.single.friends, ['user_456', 'user_789']);
        expect(shares.single.groups, isEmpty);
        expect(notified(), [
          ['user_456', 'user_789'],
        ]);
        expect(activityFeed.events, isEmpty);
      });

      test('a share from a group goes to the group and the feed, and the push '
          'not to the sharer', () async {
        await sharingManager.shareRecipe(
          recipeId: 'collab_1',
          memberIds: ['user_123', 'user_999'],
          memberDisplayNames: const {},
          categoryIds: ['group_a'],
        );

        expect(shares.single.groups, ['group_a']);
        expect(shares.single.friends, isEmpty);
        expect(notified(), [
          ['user_999'],
        ]);
        expect(activityFeed.events, [
          (type: ActivityEventType.shared, recipeId: 'collab_1'),
        ]);
      });

      test('a share the server tells about sends no notice from here, but '
          'the group still gets its feed event (BUT-2660)', () async {
        mockParentService.setRecipeState(recipes: [testPersonalRecipe]);
        final manager = buildManager(serverTellsRecipients: () => true);

        final result = await manager.shareRecipe(
          recipeId: 'personal_1',
          memberIds: ['friend-1'],
          memberDisplayNames: {'friend-1': 'Friend'},
          categoryIds: ['g1'],
        );

        expect(result, 'personal_1');
        expect(shares.single.groups, ['g1']);
        verifyNever(
          () => mockNotificationService.sendImmediateNotification(
            targetUserIds: any(named: 'targetUserIds'),
            strategy: any(named: 'strategy'),
            variables: any(named: 'variables'),
            variablesByLocale: any(named: 'variablesByLocale'),
            additionalData: any(named: 'additionalData'),
            actions: any(named: 'actions'),
          ),
        );
        expect(activityFeed.events, hasLength(1));
      });

      test('a share that did not go through tells nobody', () async {
        shareSucceeds = false;

        final id = await sharingManager.shareRecipe(
          recipeId: 'personal_1',
          memberIds: ['user_456'],
          memberDisplayNames: const {},
          categoryIds: ['group_a'],
        );

        expect(id, isNull);
        expect(shares, hasLength(1));
        expectNothingSent();
      });

      test('a blocked friend is neither shared with nor told', () async {
        await buildManager(
          blocked: _StubBlockedUserFilter(const {'blocked_friend'}),
        ).shareRecipe(
          recipeId: 'personal_1',
          memberIds: ['user_456', 'blocked_friend'],
          memberDisplayNames: const {},
        );

        expect(shares.single.friends, ['user_456']);
        expect(notified(), [
          ['user_456'],
        ]);
      });

      test('a group with only the sharer in it is refused with the group '
          'message', () async {
        final id = await sharingManager.shareRecipe(
          recipeId: 'collab_1',
          memberIds: ['user_123'],
          memberDisplayNames: const {},
          categoryIds: ['solo_group'],
        );

        expect(id, isNull);
        expect(shares, isEmpty);
        expect(surfacedError, AppLocale.current.groupNoMembersToShare);
      });

      test('a roster left with only the sharer once blocked friends are '
          'dropped shares nothing and shows no group message', () async {
        final id =
            await buildManager(
              blocked: _StubBlockedUserFilter(const {'blocked_friend'}),
            ).shareRecipe(
              recipeId: 'personal_1',
              memberIds: ['user_123', 'blocked_friend'],
              memberDisplayNames: const {},
              categoryIds: ['some_group'],
            );

        expect(id, isNull);
        expect(shares, isEmpty);
        expect(surfacedError, isNull);
      });

      test('above the cap the share is refused with its own message '
          '(BUT-955, BUT-1056)', () async {
        mockParentService.setRecipeState(
          currentUserId: 'user_123',
          recipes: [
            Recipe(
              core: testCollaborativeRecipe.core,
              type: RecipeType.collaborative,
              socialData: RecipeSocialData(
                ownerId: 'user_123',
                ownerDisplayName: 'Recipe Owner',
                memberPermissions: {
                  for (var i = 0; i < Recipe.maxSharesPerRecipe; i++)
                    'member_$i': ResourcePermission.viewer,
                },
              ),
            ),
          ],
        );

        final id = await sharingManager.shareRecipe(
          recipeId: 'collab_1',
          memberIds: ['new-member'],
          memberDisplayNames: const {},
        );

        expect(id, isNull);
        expect(shares, isEmpty);
        expect(
          surfacedError,
          AppLocale.current.errorShareCapReached(Recipe.maxSharesPerRecipe),
        );
      });

      test('an unknown recipe shares nothing', () async {
        final id = await sharingManager.shareRecipe(
          recipeId: 'nonexistent',
          memberIds: ['user_456'],
          memberDisplayNames: const {},
        );

        expect(id, isNull);
        expect(shares, isEmpty);
      });
    });

    group('Recipe Personal Copy (Collaborative to Personal)', () {
      Recipe personalDraft() =>
          verify(
                () => mockParentService.createRecipeFrom(captureAny()),
              ).captured.single
              as Recipe;

      test('the original link, author and a missing part follow the copy '
          '(BUT-2599)', () async {
        when(
          () => mockParentService.createRecipeFrom(any()),
        ).thenAnswer((_) async => 'new_personal_id');
        mockParentService.setRecipeState(
          currentUserId: 'user_456',
          recipes: [_credited(testCollaborativeRecipe)],
        );

        await sharingManager.makeRecipePersonal(
          collaborativeRecipeId: 'collab_1',
        );

        final draft = personalDraft();
        expect(draft.sourceUrl, 'https://example.com/original');
        expect(draft.sourceAuthor, 'Anna Källström');
        expect(draft.hasMissingParts, isTrue);
        expect(draft.core.embeddedParts!.single.sourceRecipeId, isNull);
        expect(draft.core.personalTags, anyOf(isNull, isEmpty));
      });

      test("the creator's own copy keeps their tag names", () async {
        when(
          () => mockParentService.createRecipeFrom(any()),
        ).thenAnswer((_) async => 'new_personal_id');
        final source = _credited(testCollaborativeRecipe);
        mockParentService.setRecipeState(
          currentUserId: source.createdBy,
          recipes: [source],
        );

        await sharingManager.makeRecipePersonal(
          collaborativeRecipeId: 'collab_1',
        );

        expect(personalDraft().core.personalTags!.single.name, 'Fredagsmys');
      });

      test('should make personal copy of collaborative recipe', () async {
        // Arrange
        when(
          () => mockParentService.createRecipeFrom(any()),
        ).thenAnswer((_) async => 'new_personal_id');

        // Act
        final newId = await sharingManager.makeRecipePersonal(
          collaborativeRecipeId: 'collab_1',
          newTitle: 'My Copy',
        );

        // Assert
        expect(newId, equals('new_personal_id'));

        final draft = personalDraft();
        expect(draft.title, 'My Copy');
        expect(draft.description, 'A collaborative recipe');
        expect(draft.ingredients, ['shared ingredient']);
        expect(draft.instructions, ['shared step']);
        expect(draft.mealType, 'Lunch');
        expect(draft.isOwnerCopy, isFalse);
        expect(draft.id, isNot('collab_1'));
      });

      test('should use default title when not specified', () async {
        // Arrange
        when(
          () => mockParentService.createRecipeFrom(any()),
        ).thenAnswer((_) async => 'new_personal_id');

        // Act
        final newId = await sharingManager.makeRecipePersonal(
          collaborativeRecipeId: 'collab_1',
        );

        // Assert
        expect(newId, equals('new_personal_id'));
        final draft = personalDraft();
        expect(draft.title, 'Shared Team Recipe');
        expect(draft.isOwnerCopy, isTrue);
      });

      test('should fail when recipe not collaborative', () async {
        // Act
        final newId = await sharingManager.makeRecipePersonal(
          collaborativeRecipeId: 'personal_1',
        );

        // Assert
        expect(newId, isNull);
      });
    });

    // Share state management and bulk operations are not implemented in the actual RecipeSharingManager class
  });
}

class _CapturingActivityFeedService extends Fake
    implements ActivityFeedService {
  final List<({ActivityEventType type, String recipeId})> events = [];

  @override
  Future<void> emitEvent(
    ActivityEventType type,
    String recipeId,
    String recipeTitle, {
    Map<String, dynamic>? extraData,
  }) async {
    events.add((type: type, recipeId: recipeId));
  }
}

class _StubBlockedUserFilter implements BlockedUserFilter {
  _StubBlockedUserFilter(this._blocked);

  final Set<String> _blocked;

  @override
  Future<Set<String>> currentBlockedIds() async => _blocked;

  @override
  Future<Set<String>> currentBlockedByIds() async => const <String>{};

  @override
  Future<List<String>> withoutBlocksEitherWay(
    List<String> recipientIds,
  ) async => recipientIds.where((id) => !_blocked.contains(id)).toList();

  @override
  Future<void> dispose() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
