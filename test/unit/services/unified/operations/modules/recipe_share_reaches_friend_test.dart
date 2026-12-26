/// A recipe shared from a friend's profile or a group's page, through the real
/// manager, coordinator and share repository, read as the recipient (BUT-2649).
library;

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/shared_recipe.dart';
import 'package:butlery/repositories/firebase/firebase_shared_recipe_repository.dart';
import 'package:butlery/services/notifications/notification_types.dart';
import 'package:butlery/services/unified/modules/social_recipe/social_recipe_coordinator.dart';
import 'package:butlery/services/unified/operations/modules/recipe_sharing_manager.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../../../infrastructure/di/test_service_locator.dart';
import '../../../../../infrastructure/mocks/production_mocks.dart';
import '../../../../../test_support/base_unit_test.dart';

const _me = 'me';
const _friend = 'friend';

/// Refuses the "Delat med mig" row, the second write of a share, on demand.
class _SharedRecipes extends FirebaseSharedRecipeRepository {
  _SharedRecipes({
    required this.writes,
    required super.firestore,
    required super.authRepository,
  });

  final bool Function() writes;

  @override
  Future<String> createSharedRecipe(
    SharedRecipe sharedRecipe, {
    required List<String> recipientIds,
    List<String>? groupIds,
  }) => writes()
      ? super.createSharedRecipe(
          sharedRecipe,
          recipientIds: recipientIds,
          groupIds: groupIds,
        )
      : throw Exception('row refused');
}

void main() {
  late FakeFirebaseFirestore firestore;
  late Map<String, Recipe> myRecipes;
  late RecipeSharingManager manager;
  late MockNotificationService notifications;
  late bool rowWrites;

  FirebaseSharedRecipeRepository repositoryFor(String uid) => _SharedRecipes(
    writes: () => rowWrites,
    firestore: firestore,
    authRepository: FakeAuthRepository()
      ..setAuthState(
        user: FakeUser(uid: uid, displayName: uid),
        userId: uid,
        isAuthenticated: true,
      ),
  );

  Future<void> sendTo([List<String>? friends]) =>
      notifications.sendImmediateNotification(
        targetUserIds: any(
          named: 'targetUserIds',
          that: friends == null ? null : equals(friends),
        ),
        strategy: any(named: 'strategy'),
        variables: any(named: 'variables'),
        variablesByLocale: any(named: 'variablesByLocale'),
        additionalData: any(named: 'additionalData'),
        imageUrl: any(named: 'imageUrl'),
        actions: any(named: 'actions'),
      );

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    registerFallbackValue(NotificationStrategy.recipeShared);
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    firestore = FakeFirebaseFirestore();
    rowWrites = true;
    notifications = MockNotificationService();
    when(sendTo).thenAnswer((_) async {});
    myRecipes = {
      'r1': Recipe(
        core: RecipeCore(
          id: 'r1',
          title: 'Kycklingcurry',
          description: '',
          ingredients: const ['400 g kyckling'],
          instructions: const ['Stek'],
          mealType: 'Middag',
          createdBy: _me,
        ),
        type: RecipeType.personal,
      ),
    };
    final coordinator = SocialRecipeCoordinator(
      filterShareRecipients: (ids) async => ids,
      getCacheHelper: FakeJsonCacheHelper.new,
      getCurrentUserId: () => _me,
      getCurrentUserDisplayName: () => 'Jag',
      setError: (_) {},
      notifyListeners: () {},
      getRecipe: (id) async => myRecipes[id],
      saveRecipe: (recipe) async {
        myRecipes[recipe.id] = recipe;
        return true;
      },
      serviceAdapter: MockRecipeServiceAdapter(),
      sharedRecipeRepository: repositoryFor(_me),
      findFriendGroup: (id) => FriendCategory(
        id: id,
        ownerId: _me,
        name: 'Familjen',
        friendUserIds: const [_me, _friend],
      ),
    );
    manager = RecipeSharingManager(
      getCurrentUserId: () => _me,
      getCurrentUserDisplayName: () => 'Jag',
      getRecipes: () => myRecipes.values.toList(),
      shareRecipe: coordinator.shareRecipeForReading,
      createPersonalRecipe: (_) async => null,
      notificationService: notifications,
      activityFeedService: FakeActivityFeedService(),
      blockedUserFilter: null,
    );
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    BaseUnitTest.resetMocks();
  });

  Future<String?> tryShare({String? groupId}) => manager.shareRecipe(
    recipeId: 'r1',
    memberIds: groupId == null ? [_friend] : [_me, _friend],
    memberDisplayNames: const {},
    categoryIds: groupId == null ? null : [groupId],
  );

  Future<void> share({String? groupId}) async =>
      expect(await tryShare(groupId: groupId), 'r1');

  for (final (name, groupId) in [
    ("a friend's profile", null),
    ("a group's page", 'grp-1'),
  ]) {
    test('shared twice from $name: the friend has it once, can open it, and '
        'the sharer has no extra recipe', () async {
      await share(groupId: groupId);
      await share(groupId: groupId);

      final asFriend = repositoryFor(_friend);
      final inbox = await asFriend.getSharedRecipesForUser(_friend);
      expect(inbox.map((s) => s.originalRecipeId), ['r1']);
      final opened = await asFriend.getSharedRecipe(inbox.single.id);
      expect(opened?.recipeTitle, 'Kycklingcurry');

      final rows = await firestore
          .collection(FirestoreCollections.sharedContent)
          .get();
      expect(rows.docs, hasLength(1));
      expect(
        rows.docs.single.data()['groupIds'],
        groupId == null ? isNull : [groupId],
      );

      expect(myRecipes.keys, ['r1']);
      expect(
        myRecipes['r1']!.socialData?.memberPermissions?[_friend]?.canEdit,
        isFalse,
      );
    });

    test('shared again from $name when the row cannot be written: nobody is '
        'told, and the share says it failed (BUT-2690)', () async {
      await share(groupId: groupId);
      verify(() => sendTo([_friend])).called(1);
      rowWrites = false;

      expect(await tryShare(groupId: groupId), isNull);

      verifyNever(sendTo);
    });
  }
}
