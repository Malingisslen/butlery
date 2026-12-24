/// The search box on "Delat med mig" calls the coordinator, but the page draws
/// its rows from the three type view models' filteredContent (BUT-2679). These
/// use real type view models so that what is asserted is what the page reads.
library;

import 'package:butlery/models/shared_menu.dart';
import 'package:butlery/models/shared_recipe.dart';
import 'package:butlery/models/shared_shopping_list.dart';
import 'package:butlery/services/unified/modules/social_menu/social_menu_coordinator.dart';
import 'package:butlery/services/unified/modules/social_recipe/social_recipe_coordinator.dart';
import 'package:butlery/services/unified/modules/social_shopping/social_shopping_coordinator.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/viewmodels/shared_content/shared_content_coordinator_viewmodel.dart';
import 'package:butlery/viewmodels/shared_content/shared_content_search_viewmodel.dart';
import 'package:butlery/viewmodels/shared_content/shared_menu_viewmodel.dart';
import 'package:butlery/viewmodels/shared_content/shared_recipe_viewmodel.dart';
import 'package:butlery/viewmodels/shared_content/shared_shopping_viewmodel.dart';
import 'package:butlery/viewmodels/shared_content/social_sharing_viewmodel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

class _MockRecipeCoordinator extends Mock implements SocialRecipeCoordinator {}

class _MockMenuCoordinator extends Mock implements SocialMenuCoordinator {}

class _MockShoppingCoordinator extends Mock
    implements SocialShoppingCoordinator {}

class _MockShoppingService extends Mock implements UnifiedShoppingService {}

class _MockSearchViewModel extends Mock
    implements SharedContentSearchViewModel {}

class _MockSharingViewModel extends Mock implements SocialSharingViewModel {}

SharedRecipe _recipe(String id, String title) => SharedRecipe(
  id: id,
  sharedByUserId: 'uid-other',
  sharedByDisplayName: 'Kim',
  originalRecipeId: 'orig-$id',
  recipeTitle: title,
);

SharedMenu _menu(String id, String title) => SharedMenu(
  id: id,
  sharedByUserId: 'uid-other',
  sharedByDisplayName: 'Kim',
  menuTitle: title,
  menuSnapshot: const {},
);

SharedShoppingList _list(String id, String name) => SharedShoppingList(
  id: id,
  sharedByUserId: 'uid-other',
  sharedByDisplayName: 'Kim',
  listName: name,
  itemCount: 0,
  originalOwnerId: 'uid-other',
  originalOwnerDisplayName: 'Kim',
);

void main() {
  late SharedContentCoordinatorViewModel coordinator;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  setUp(() {
    final permission = FakePermissionService();
    final friends = MockUnifiedFriendsService()
      ..setFriendsState(blockedUsers: <String>{});

    coordinator = SharedContentCoordinatorViewModel(
      recipeViewModel: SharedRecipeViewModel(
        socialRecipeCoordinator: _MockRecipeCoordinator(),
        permissionService: permission,
        friendsService: friends,
      ),
      menuViewModel: SharedMenuViewModel(
        socialMenuCoordinator: _MockMenuCoordinator(),
        permissionService: permission,
        friendsService: friends,
      ),
      shoppingViewModel: SharedShoppingViewModel(
        socialShoppingCoordinator: _MockShoppingCoordinator(),
        shoppingService: _MockShoppingService(),
        permissionService: permission,
        friendsService: friends,
      ),
      searchViewModel: _MockSearchViewModel(),
      socialSharingViewModel: _MockSharingViewModel(),
    );

    coordinator.recipeViewModel
      ..addContent(_recipe('r1', 'Lasagne'))
      ..addContent(_recipe('r2', 'Fisksoppa'));
    coordinator.menuViewModel
      ..addContent(_menu('m1', 'Lasagneveckan'))
      ..addContent(_menu('m2', 'Julbord'));
    coordinator.shoppingViewModel
      ..addContent(_list('s1', 'Till lasagnen'))
      ..addContent(_list('s2', 'Frukost'));
  });

  tearDown(() {
    coordinator.dispose();
    BaseUnitTest.resetMocks();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  List<String> shownIds() => [
    ...coordinator.recipeViewModel.filteredContent.map((c) => c.id),
    ...coordinator.menuViewModel.filteredContent.map((c) => c.id),
    ...coordinator.shoppingViewModel.filteredContent.map((c) => c.id),
  ];

  const everything = ['r1', 'r2', 'm1', 'm2', 's1', 's2'];

  test('a search narrows what each of the three tabs shows', () async {
    expect(shownIds(), everything);

    await coordinator.performUnifiedSearch('lasagne');

    expect(shownIds(), ['r1', 'm1', 's1']);
  });

  test('a misspelled search still finds the near names', () async {
    await coordinator.performUnifiedSearch('lasange');

    expect(shownIds(), ['r1', 'm1', 's1']);
  });

  test('clearing the search brings every row back', () async {
    await coordinator.performUnifiedSearch('lasagne');

    coordinator.clearAllSearch();

    expect(shownIds(), everything);
  });
}
