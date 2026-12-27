// Every shared-shell list and question dialog opens on a small phone, at normal
// and at large text, without a layout error.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/shared_menu.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/import/models/rate_limit_models.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/services/unified/unified_menu_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/widgets/common/dialogs/group_shopping_list_selection_dialog.dart';
import 'package:butlery/widgets/common/dialogs/menu_selection_dialog.dart';
import 'package:butlery/widgets/common/dialogs/rate_limit_dialog.dart';
import 'package:butlery/widgets/common/dialogs/recipe_add_to_list_dialog.dart';
import 'package:butlery/widgets/common/dialogs/recipe_selection/friend_recipe_sharing_dialog.dart';
import 'package:butlery/widgets/common/dialogs/recipe_selection/group_recipe_sharing_dialog.dart';
import 'package:butlery/widgets/common/dialogs/recipe_selection/menu_recipe_selection_dialog.dart';
import 'package:butlery/widgets/common/dialogs/recipe_selection/recipe_share_list_item.dart';
import 'package:butlery/widgets/common/dialogs/share_selection/menu_week_selection_dialog.dart';
import 'package:butlery/widgets/common/dialogs/share_selection/shopping_list_selection_dialog.dart';
import 'package:butlery/widgets/common/settings/blocked_users_section.dart';
import 'package:butlery/widgets/recipe/related_recipes_picker_dialog.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../views/design_states/state_harness.dart' show loadButlerySans;

class _Shopping extends Mock implements UnifiedShoppingService {}

class _Permission extends Mock implements PermissionService {}

class _Recipes extends Fake with ChangeNotifier implements RecipeListViewModel {
  _Recipes(this.all);
  final List<Recipe> all;
  @override
  bool get isLoading => false;
  @override
  bool get hasError => false;
  @override
  List<Recipe> get recipes => all;
  @override
  List<Recipe> get allMatching => all;
}

UserProfile _user(String id, String name) => UserProfile(
  uid: id,
  displayName: name,
  email: '$id@example.com',
  joinedAt: DateTime(2026),
  lastActiveAt: DateTime(2026),
);

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BaseUnitTest.setupUnit();
    await loadButlerySans();
  });

  final recipes = [
    for (final t in ['Köttbullar med potatismos', 'Linssoppa', 'Ugnspannkaka'])
      RecipeFactory.build(id: t, title: t, imageUrls: []),
  ];
  final lists = [
    UnifiedShoppingList(
      id: 'a',
      name: 'Veckohandling',
      ownerId: 'u1',
      ownerDisplayName: 'Malin',
    ),
    UnifiedShoppingList(
      id: 'b',
      name: 'Fredagsmys',
      ownerId: 'u1',
      ownerDisplayName: 'Malin',
    ),
  ];

  setUp(() async {
    await TestServiceLocator.initialize();
    final shopping = _Shopping();
    when(() => shopping.isInitialized).thenReturn(true);
    when(() => shopping.hasLists).thenReturn(true);
    when(() => shopping.loadLists()).thenAnswer((_) async {});
    when(() => shopping.lists).thenReturn(lists);
    when(() => shopping.personalLists).thenReturn(lists);
    when(() => shopping.activeListId).thenReturn('a');
    TestServiceLocator.registerMock<UnifiedShoppingService>(shopping);
    final permission = _Permission();
    when(() => permission.currentUserId).thenReturn('u1');
    when(() => permission.isAuthenticated).thenReturn(true);
    when(() => permission.canEditShoppingList(any())).thenReturn(true);
    TestServiceLocator.registerMock<PermissionService>(permission);
    final menus = MockUnifiedMenuService();
    when(() => menus.isInitialized).thenReturn(true);
    when(() => menus.refresh()).thenAnswer((_) async {});
    when(() => menus.menus).thenReturn([
      for (final t in ['Vardagsvecka', 'Helgmeny'])
        SharedMenu(
          id: t,
          sharedByUserId: 'u1',
          sharedByDisplayName: 'Malin',
          menuTitle: t,
          menuSnapshot: {'Middag': recipes},
        ),
    ]);
    TestServiceLocator.registerMock<UnifiedMenuService>(menus);
    TestServiceLocator.registerMock<UnifiedRecipeService>(
      MockUnifiedRecipeService()..setRecipeState(recipes: recipes),
    );
    TestServiceLocator.registerMock<RecipeListViewModel>(_Recipes(recipes));
    production.ServiceLocator.initialize(DIContainer());
    final friends =
        production.ServiceLocator.get<UnifiedFriendsService>()
            as MockUnifiedFriendsService;
    friends.setFriendsState(
      management: MockFriendsManagementOperations()
        ..setManagementState(blockedUsers: {'u2', 'u3'}),
    );
    (production.ServiceLocator.get<ProfileDirectory>() as MockUserService)
        .setUserState(
          users: {
            'u2': _user('u2', 'Anna Andersson'),
            'u3': _user('u3', 'Bo Berg'),
          },
        );
  });

  tearDown(() async => TestServiceLocator.reset());

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  Widget show(Widget dialog) => Builder(
    builder: (context) => TextButton(
      onPressed: () =>
          showDialog<void>(context: context, builder: (_) => dialog),
      child: const Text('open'),
    ),
  );

  final searching = <String, Widget Function()>{
    'link recipes': () => show(
      const RelatedRecipesPickerDialog(
        currentRecipeId: 'other',
        alreadyLinkedIds: {},
      ),
    ),
    'pick recipes': () => show(
      const MenuRecipeSelectionDialog(categoryName: 'Middag'),
    ),
    'share with a friend': () =>
        show(FriendRecipeSharingDialog(friend: _user('f', 'Anna'))),
    'share with a group': () => show(
      GroupRecipeSharingDialog(
        group: FriendCategory.create(ownerId: 'me', name: 'Matlaget'),
        members: [_user('f', 'Anna')],
      ),
    ),
  };

  final dialogs = <String, Widget Function()>{
    ...searching,
    'share a list with a group': () => show(
      const GroupShoppingListSelectionDialog(groupName: 'Familjen'),
    ),
    'share a menu': () =>
        show(const MenuSelectionDialog(groupName: 'Familjen')),
    'rate limit': () => Builder(
      builder: (context) => TextButton(
        onPressed: () => RateLimitDialog.show(
          context,
          rateLimitResult: const RateLimitDenied(
            message: 'limit',
            retryAfter: Duration(hours: 3),
            limitType: LimitType.llmDaily,
            suggestedAction: FallbackAction.retryLater,
          ),
          onTryWithoutAi: () {},
          onManualImport: () {},
        ),
        child: const Text('open'),
      ),
    ),
    'add to a list': () => show(
      RecipeAddToListDialog(
        recipeTitle: 'Köttbullar',
        items: [UnifiedShoppingItem(name: 'Mjölk', amount: 1, unit: 'l')],
        shoppingService: production.ServiceLocator.get(),
      ),
    ),
    'pick a week': () => show(const MenuWeekSelectionDialog()),
    'pick a list': () => show(const ShoppingListSelectionDialog()),
    'unblock': () => const SingleChildScrollView(child: BlockedUsersSection()),
  };

  Future<void> open(
    WidgetTester tester,
    Widget host,
    Size size,
    double scale, {
    double keyboard = 0,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(createLocalizedTestApp(child: host));
    await tester.pumpAndSettle();
    final opener = find.text('open').evaluate().isEmpty
        ? find.text('Avblockera').first
        : find.text('open');
    await tester.ensureVisible(opener);
    await tester.tap(opener);
    await tester.pumpAndSettle();
  }

  for (final MapEntry(key: name, value: host) in dialogs.entries) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('$name fits 320 dp at $scale x text', (tester) async {
        await open(tester, host(), const Size(320, 640), scale);
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  // Landscape gets a lower keyboard: 300 dp of 360 leaves a dialog no room.
  final keyboards = {const Size(360, 640): 300.0, const Size(640, 360): 180.0};

  for (final MapEntry(key: name, value: host) in searching.entries) {
    for (final MapEntry(key: size, value: keyboard) in keyboards.entries) {
      testWidgets('$name keeps the search field through the keyboard at '
          '${size.width.toInt()}x${size.height.toInt()}', (tester) async {
        await open(tester, host(), size, 1);
        final field = find.byType(EditableText);
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();
        await tester.tap(field);
        await tester.pumpAndSettle();
        final before = tester.state<EditableTextState>(field);

        tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(tester.state<EditableTextState>(field), same(before));
        expect(before.widget.focusNode.hasFocus, isTrue);
        // A body squeezed to nothing raises no error, so look for the field.
        expect(field.hitTestable(), findsOneWidget);
        expect(
          tester.getRect(field).center.dy,
          lessThan(tester.getRect(find.text('Avbryt')).top),
        );
      });
    }
  }

  testWidgets('a shared recipe keeps its name at full size at 320 dp', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 64),
          child: RecipeShareListItem(
            recipe: RecipeFactory.build(title: 'Carbonara'),
            isSelected: false,
            isAlreadyShared: true,
            onSelectionChanged: (_) {},
          ),
        ),
      ),
    );

    final title = find.text('Carbonara');
    expect(tester.widget<Text>(title).textScaler, isNull);
    expect(
      tester.getTopLeft(find.text('Delad')).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(title).dy),
    );
  });
}
