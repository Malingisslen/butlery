/// Saving a shared recipe, closing the app, and saving it again, through the
/// real view model, coordinator and share repository (BUT-2642).
library;

import 'package:butlery/services/unified/modules/social_recipe/opened_copy.dart';
import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/shared_recipe.dart';
import 'package:butlery/repositories/firebase/firebase_shared_recipe_repository.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/modules/social_recipe/social_recipe_coordinator.dart';
import 'package:butlery/services/unified/types/recipe_types.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/shared_content/shared_recipe_viewmodel.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../test_support/sent_recipe_copy.dart';
import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

class _MockRecipeService extends Mock implements UnifiedRecipeService {}

const _me = 'me';
const _sharer = 'sharer';

void main() {
  late FakeFirebaseFirestore firestore;
  late FakeAuthRepository auth;
  late List<Recipe> myRecipes;

  final original = Recipe(
    core: RecipeCore(
      id: 'orig',
      title: 'Kycklingcurry',
      description: '',
      ingredients: const ['400 g kyckling'],
      instructions: const ['Stek'],
      mealType: 'Middag',
      createdBy: _sharer,
    ),
    type: RecipeType.personal,
  );
  final share = SharedRecipe(
    id: 'share-1',
    originalRecipeId: 'orig',
    recipeTitle: 'Kycklingcurry',
    sharedByUserId: _sharer,
    sharedByDisplayName: 'Vän',
    recipeSnapshot: original,
  );

  setUpAll(BaseUnitTest.setupUnitWithProductionLocator);

  setUp(() async {
    await TestServiceLocator.initialize();
    firestore = FakeFirebaseFirestore();
    auth = FakeAuthRepository()
      ..setAuthState(
        user: FakeUser(uid: _me, displayName: 'Jag'),
        userId: _me,
        isAuthenticated: true,
      );
    myRecipes = [];
    TestServiceLocator.registerMock<PermissionService>(
      FakePermissionService()
        ..setPermissionState(currentUserId: _me, isAuthenticated: true),
    );
    TestServiceLocator.registerMock<UnifiedFriendsService>(
      MockUnifiedFriendsService()..setFriendsState(blockedUsers: <String>{}),
    );

    // The copy is old enough to have fallen out of memory.
    final recipes = _MockRecipeService();
    when(() => recipes.getRecipeById(any())).thenReturn(null);
    when(
      () => recipes.fetchFriendRecipe(
        ownerId: _me,
        recipeId: any(named: 'recipeId'),
      ),
    ).thenAnswer(
      (i) async => myRecipes
          .where((r) => r.id == i.namedArguments[#recipeId])
          .firstOrNull,
    );
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);

    final shareDoc = firestore
        .collection(FirestoreCollections.sharedContent)
        .doc(share.id);
    await shareDoc.set({...share.toFirestore(), 'contentType': 'recipe'});
    await shareDoc.collection(FirestoreCollections.members).doc(_me).set({
      'userId': _me,
      'addedBy': _sharer,
      'role': 'member',
    });
    await firestore
        .collection(FirestoreCollections.users)
        .doc(_sharer)
        .collection(FirestoreCollections.recipes)
        .doc(original.id)
        .set(original.toFirestore());
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    BaseUnitTest.resetMocks();
  });

  SocialRecipeCoordinator coordinator() => SocialRecipeCoordinator(
    filterShareRecipients: (ids) async => ids,
    getCacheHelper: FakeJsonCacheHelper.new,
    getCurrentUserId: () => _me,
    getCurrentUserDisplayName: () => 'Jag',
    setError: (_) {},
    notifyListeners: () {},
    getRecipe: (_) async => null,
    saveRecipe: (_) async => true,
    serviceAdapter: MockRecipeServiceAdapter(),
    sharedRecipeRepository: FirebaseSharedRecipeRepository(
      firestore: firestore,
      authRepository: auth,
    ),
    findFriendGroup: (_) => null,
  );

  /// Every call builds the objects anew, as an app start does.
  Future<void> startAppAndSave() async {
    final vm = SharedRecipeViewModel(
      socialRecipeCoordinator: coordinator(),
      addPersonalRecipe: (recipe) async {
        myRecipes.add(recipe);
        return RecipeOperationResult.success('ok');
      },
    );
    expect(await vm.importSharedRecipe(share), share.id);
    vm.dispose();
  }

  test('a sent copy is saved as it was sent, not as the recipe is now, and '
      'opens as the own recipe afterwards (BUT-2660)', () async {
    final row = firestore
        .collection(FirestoreCollections.sharedContent)
        .doc('rc_1');
    await row.set(sentCopyRow(sender: _sharer, recipient: _me));
    await row.collection(FirestoreCollections.members).doc(_me).set({
      'userId': _me,
      'addedBy': _sharer,
      'role': 'viewer',
    });
    // The sender's recipe has changed since, and could even be read.
    await firestore
        .collection(FirestoreCollections.users)
        .doc(_sharer)
        .collection(FirestoreCollections.recipes)
        .doc('r1')
        .set(original.copyWith(title: 'Senare ändring').toFirestore());
    final social = coordinator();
    final vm = SharedRecipeViewModel(
      socialRecipeCoordinator: social,
      addPersonalRecipe: (recipe) async {
        myRecipes.add(recipe);
        return RecipeOperationResult.success('ok');
      },
    );
    final shared = (await social.getSharedRecipeById('rc_1'))!;
    Future<OpenedCopy?> open() => OpenedCopy.byShareId(
      'rc_1',
      coordinator: social,
      ownRecipe: (id) async => myRecipes.where((r) => r.id == id).firstOrNull,
    );

    expect((await open())!.received, isNotNull);

    final first = await vm.saveSentCopy(shared);
    final again = await vm.saveSentCopy(shared);

    final mine = myRecipes.single;
    expect(first, (saved: true, recipe: mine));
    expect(again, (saved: true, recipe: mine));
    expect(mine.title, 'Svamppasta');
    expect(mine.ingredients, ['400 g svamp', '2 dl grädde']);
    expect(mine.createdBy, _me);
    expect(mine.core.origin?.copiedFromUserId, _sharer);
    final opened = (await open())!;
    expect(opened.recipe, same(mine));
    expect(opened.received, isNull);
    vm.dispose();
  });

  test('saving the same share again after a restart gives no second '
      'recipe', () async {
    await startAppAndSave();
    expect(myRecipes, hasLength(1), reason: 'premise: the first save works');

    await startAppAndSave();

    expect(myRecipes, hasLength(1));
  });

  // Whether it is stored is the gate's to say (PersonalRecipeModule).
  test('the copy says whose recipe it is, by id', () async {
    await startAppAndSave();

    expect(myRecipes.single.core.origin?.toMap(), {
      'copiedFromUserId': _sharer,
    });
  });

  test('a copy deleted since then is saved again', () async {
    await startAppAndSave();
    final first = myRecipes.single.id;
    myRecipes.clear();

    await startAppAndSave();

    expect(myRecipes.single.id, isNot(first));
  });
}
