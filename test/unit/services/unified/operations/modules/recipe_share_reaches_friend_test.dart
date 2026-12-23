/// A recipe shared from a friend's profile or a group's page, through the real
/// manager, coordinator and share repository, read as the recipient (BUT-2649).
library;

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/firebase/firebase_shared_recipe_repository.dart';
import 'package:butlery/services/unified/modules/social_recipe/social_recipe_coordinator.dart';
import 'package:butlery/services/unified/operations/modules/recipe_sharing_manager.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../../infrastructure/di/test_service_locator.dart';
import '../../../../../infrastructure/mocks/production_mocks.dart';
import '../../../../../test_support/base_unit_test.dart';

const _me = 'me';
const _friend = 'friend';

void main() {
  late FakeFirebaseFirestore firestore;
  late Map<String, Recipe> myRecipes;
  late RecipeSharingManager manager;

  FirebaseSharedRecipeRepository repositoryFor(String uid) =>
      FirebaseSharedRecipeRepository(
        firestore: firestore,
        authRepository: FakeAuthRepository()
          ..setAuthState(
            user: FakeUser(uid: uid, displayName: uid),
            userId: uid,
            isAuthenticated: true,
          ),
      );

  setUpAll(BaseUnitTest.setupUnitWithProductionLocator);

  setUp(() async {
    await TestServiceLocator.initialize();
    firestore = FakeFirebaseFirestore();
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
      notificationService: null,
      activityFeedService: FakeActivityFeedService(),
      blockedUserFilter: null,
    );
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    BaseUnitTest.resetMocks();
  });

  Future<void> share({String? groupId}) async => expect(
    await manager.shareRecipe(
      recipeId: 'r1',
      memberIds: groupId == null ? [_friend] : [_me, _friend],
      memberDisplayNames: const {},
      categoryIds: groupId == null ? null : [groupId],
    ),
    'r1',
  );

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
  }
}
