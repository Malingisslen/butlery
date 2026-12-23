// What a share tells the activity feed about the dish's picture. Same harness
// as recipe_sharing_manager_test.dart, which is past the size limit.

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/providers/application_provider.dart'
    as app_provider;
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/social/activity_event.dart';
import 'package:butlery/services/notifications/notification_types.dart';
import 'package:butlery/services/social/activity_feed_service.dart';
import 'package:butlery/services/unified/operations/modules/recipe_sharing_manager.dart';

import '../../../../../infrastructure/di/test_service_locator.dart';
import '../../../../../infrastructure/mocks/production_mocks.dart';
import '../../../../../test_support/base_unit_test.dart';
import '../../../../../test_support/fake_field_value_platform.dart';

class _CapturingActivityFeedService extends Fake
    implements ActivityFeedService {
  final List<Map<String, dynamic>?> extraData = [];

  @override
  Future<void> emitEvent(
    ActivityEventType type,
    String recipeId,
    String recipeTitle, {
    Map<String, dynamic>? extraData,
  }) async {
    this.extraData.add(extraData);
  }
}

Recipe _personal(String id, List<String> imageUrls) => Recipe(
  core: RecipeCore(
    id: id,
    title: 'Pasta',
    description: 'd',
    ingredients: ['pasta'],
    instructions: ['koka'],
    mealType: 'Middag',
    imageUrls: imageUrls,
    createdBy: 'user_123',
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  ),
  type: RecipeType.personal,
);

Recipe _collaborative(
  String id,
  List<String> imageUrls, {
  required String createdBy,
}) => Recipe(
  core: RecipeCore(
    id: id,
    title: 'Pasta',
    description: 'd',
    ingredients: ['pasta'],
    instructions: ['koka'],
    mealType: 'Middag',
    imageUrls: imageUrls,
    createdBy: createdBy,
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  ),
  type: RecipeType.collaborative,
  socialData: RecipeSocialData(
    ownerId: 'user_123',
    ownerDisplayName: 'Recipe Owner',
    memberPermissions: {'user_789': ResourcePermission.viewer},
    allowGuestViewing: false,
    allowMemberInvites: true,
    descriptionCollaborative: 'Team recipe',
  ),
);

void main() {
  late MockUnifiedRecipeService parent;
  late MockNotificationService notifications;
  late _CapturingActivityFeedService feed;
  late RecipeSharingManager manager;

  setUp(() async {
    installFakeFieldValuePlatform();
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();
    app_provider.ServiceLocator.reset();
    app_provider.ServiceLocator.initialize(MockDIContainer());

    registerFallbackValue(NotificationStrategy.recipeShared);
    registerFallbackValue(<NotificationAction>[]);
    parent = MockUnifiedRecipeService();
    notifications = MockNotificationService();
    feed = _CapturingActivityFeedService();
    parent.setCollaborativeState(shouldSucceed: true);
    when(
      () => notifications.sendImmediateNotification(
        variablesByLocale: any(named: 'variablesByLocale'),
        targetUserIds: any(named: 'targetUserIds'),
        strategy: any(named: 'strategy'),
        variables: any(named: 'variables'),
        additionalData: any(named: 'additionalData'),
        imageUrl: any(named: 'imageUrl'),
        actions: any(named: 'actions'),
      ),
    ).thenAnswer((_) async {});

    manager = RecipeSharingManager(
      blockedUserFilter: null,
      getCurrentUserId: () => parent.currentUserId,
      getCurrentUserDisplayName: () => parent.currentUserDisplayName,
      getRecipes: () => parent.recipes,
      shareRecipe:
          ({
            required recipeId,
            required friendIds,
            required groupIds,
          }) async => true,
      createPersonalRecipe: parent.createRecipeFrom,
      notificationService: notifications,
      activityFeedService: feed,
    );
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    BaseUnitTest.resetMocks();
  });

  Future<void> share(
    Recipe recipe, {
    List<String>? groupIds = const ['group-1'],
  }) async {
    parent.setRecipeState(
      currentUserId: 'user_123',
      currentUserDisplayName: 'Current User',
      recipes: [recipe],
      isInitialized: true,
    );
    final id = await manager.shareRecipe(
      recipeId: recipe.id,
      memberIds: ['user_456'],
      memberDisplayNames: {'user_456': 'Member One'},
      categoryIds: groupIds,
    );
    expect(id, isNotNull);
  }

  test(
    'a share announces the first non-blank recipe image to the feed',
    () async {
      await share(_personal('r1', ['  ', '', 'https://example.invalid/b.jpg']));

      expect(feed.extraData, hasLength(1));
      expect(
        feed.extraData.single!['recipeImageUrl'],
        'https://example.invalid/b.jpg',
      );
    },
  );

  test(
    'a share of a recipe without images carries no recipeImageUrl',
    () async {
      await share(_personal('r2', const []));

      expect(feed.extraData, hasLength(1));
      expect(feed.extraData.single!.containsKey('recipeImageUrl'), isFalse);
    },
  );

  test('a shared recipe by someone else does not send its image to the '
      'feed', () async {
    await share(
      _collaborative('c1', [
        'https://example.invalid/someone-elses.jpg',
      ], createdBy: 'user_789'),
    );

    expect(feed.extraData, hasLength(1));
    expect(feed.extraData.single!.containsKey('recipeImageUrl'), isFalse);
  });

  test(
    "sharing one's own recipe a second time still shows its image",
    () async {
      await share(
        _collaborative('c1', [
          'https://example.invalid/mine.jpg',
        ], createdBy: 'user_123'),
      );

      expect(
        feed.extraData.single!['recipeImageUrl'],
        'https://example.invalid/mine.jpg',
      );
    },
  );

  test('a share with one chosen friend never reaches the feed, which every '
      'friend reads (BUT-2647)', () async {
    await share(_personal('r3', const []), groupIds: null);
    await share(_personal('r4', const []), groupIds: const []);

    expect(feed.extraData, isEmpty);
  });

  test("a photo copied from another user is not sent as the sharer's own "
      '(BUT-2618)', () async {
    const own =
        'https://firebasestorage.googleapis.com/v0/b/'
        'butlery-prod.firebasestorage.app/o/users%2Fuser_123%2Frecipes%2F';
    await share(
      _personal('r5', ['${own}shared_a.jpg?alt=media', '${own}b.jpg']),
    );

    expect(feed.extraData.single!['recipeImageUrl'], '${own}b.jpg');
  });
}
