// BUT-2201: "Sortera kategorier" and "Bocka ur alla" moved from buttons
// under the list selector into the root bar's overflow menu, and the list's
// own rename, convert, delete and clear-bought actions followed. The app bar
// hides each entry when its callback is null, so these tests mount the real
// UnifiedShoppingView over the real view model and a mocked service — the
// screen that passes those callbacks — rather than the app bar alone.

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/category_preferences.dart';
import 'package:butlery/models/category_preferences_change.dart';
import 'package:butlery/models/shopping_store.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/repositories/interfaces/category_preferences_repository.dart';
import 'package:butlery/services/unified/modules/shopping_category_preferences_module.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/views/unified_shopping/widgets/category_order_sheet.dart';
import 'package:butlery/views/unified_shopping_view.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/shopping_list_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../views/design_states/state_harness.dart';

class _MockFriendsService extends Mock implements UnifiedFriendsService {}

class _MockCategoryPreferences extends Mock
    implements CategoryPreferencesRepository {}

final _sv = AppLocalizationsSv();

UnifiedShoppingItem _item(String id, String name, {bool bought = false}) =>
    ShoppingListFactory.buildItem(
      id: id,
      name: name,
      category: 'Frukt & grönt',
      bought: bought,
    );

/// The real shopping tab over a service whose active list has one bought
/// item, so both moved menu entries are eligible to show.
Future<MockUnifiedShoppingService> _mountService({
  ShoppingStore? store,
  bool savingFails = false,
}) async {
  final list = ShoppingListFactory.build(
    id: 'list-vecka',
    name: 'Veckans inköp',
    ownerId: 'test-user-123',
    items: [
      _item('i1', 'Gul lök'),
      _item('i2', 'Koriander', bought: true),
    ],
  );
  final service = MockUnifiedShoppingService()
    ..setShoppingState(lists: [list], activeListId: list.id);
  when(service.loadLists).thenAnswer((_) async {});
  when(service.initialize).thenAnswer((_) async {});
  when(() => service.uncheckAllItemsIn(any())).thenAnswer((_) async => true);
  final repository = _MockCategoryPreferences();
  when(repository.getPreferences).thenAnswer(
    (_) async => store == null
        ? null
        : CategoryPreferences(
            stores: [store],
            activeStoreByList: {list.id: store.id},
          ),
  );
  when(() => repository.savePreferences(any())).thenAnswer((_) async {
    if (savingFails) throw Exception('denied');
  });
  final preferences = ShoppingCategoryPreferencesModule(repository: repository);
  await preferences.load();
  when(() => service.categoryPreferences).thenReturn(preferences);
  TestServiceLocator.registerMock<UnifiedShoppingService>(service);
  TestServiceLocator.registerMock<UnifiedShoppingViewModel>(
    UnifiedShoppingViewModel(),
  );
  return service;
}

Future<void> _openMoreMenu(WidgetTester tester) async {
  setStateSurface(tester);
  await tester.pumpWidget(
    stateApp(mode: Brightness.light, home: const UnifiedShoppingView()),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(find.byKey(const ValueKey('shopping-root-more')));
  await tester.pumpAndSettle();
}

void main() {
  late StateEnvironment environment;
  late MockUnifiedShoppingService service;

  setUpAll(() => registerFallbackValue(const CategoryPreferencesChange()));

  setUp(() async {
    environment = await StateEnvironment.setUp(online: true);
    service = await _mountService();
  });

  tearDown(() async {
    await environment.tearDown();
  });

  testWidgets(
    'the more menu offers Sortera kategorier and Bocka ur alla, and '
    'Bocka ur alla unchecks the list through the service',
    (tester) async {
      await _openMoreMenu(tester);

      expect(find.text(_sv.shoppingSortCategories), findsOneWidget);
      expect(find.text(_sv.shoppingUncheckAll), findsOneWidget);
      verifyNever(() => service.uncheckAllItemsIn(any()));

      await tester.tap(find.text(_sv.shoppingUncheckAll));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      verify(() => service.uncheckAllItemsIn(any())).called(1);
      expect(find.text(_sv.shoppingAllUnchecked), findsOneWidget);
    },
  );

  testWidgets('Sortera kategorier opens the category order sheet', (
    tester,
  ) async {
    await _openMoreMenu(tester);
    expect(find.byType(CategoryOrderSheet), findsNothing);

    await tester.tap(find.text(_sv.shoppingSortCategories));
    await tester.pumpAndSettle();

    expect(find.byType(CategoryOrderSheet), findsOneWidget);
  });

  testWidgets('with a store on the list, the sheet names it in the title and '
      'the explanation', (tester) async {
    await _mountService(
      store: const ShoppingStore(id: 's1', name: 'Coop Forum'),
    );
    await _openMoreMenu(tester);

    await tester.tap(find.text(_sv.shoppingSortCategories));
    await tester.pumpAndSettle();

    expect(
      find.text(_sv.shoppingStoreOrderTitle('Coop Forum')),
      findsOneWidget,
    );
    expect(
      find.text(_sv.shoppingCategoryOrderHintStore('Coop Forum')),
      findsOneWidget,
    );
  });

  for (final button in [_sv.shoppingSaveOrder, _sv.shoppingResetOrder]) {
    testWidgets('$button that could not be saved says so', (tester) async {
      await _mountService(
        store: const ShoppingStore(id: 's1', name: 'Coop Forum'),
        savingFails: true,
      );
      await _openMoreMenu(tester);
      await tester.tap(find.text(_sv.shoppingSortCategories));
      await tester.pumpAndSettle();

      await tester.tap(find.text(button));
      await tester.pumpAndSettle();

      expect(find.text(_sv.settingsSaveFailed), findsOneWidget);
    });
  }

  testWidgets('the list header has no rename, convert or delete icons', (
    tester,
  ) async {
    setStateSurface(tester);
    await tester.pumpWidget(
      stateApp(mode: Brightness.light, home: const UnifiedShoppingView()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byIcon(ButleryIcons.pencil), findsNothing);
    expect(find.byIcon(ButleryIcons.swapHorizontal), findsNothing);
    expect(find.text(_sv.shoppingClearBought), findsNothing);
    expect(find.byKey(const ValueKey('shopping-clear-bought')), findsNothing);
  });

  testWidgets('Byt namn på lista opens the rename dialog and renames through '
      'the service', (tester) async {
    when(
      () => service.renameList(any(), any()),
    ).thenAnswer((_) async => true);
    await _openMoreMenu(tester);

    await tester.tap(find.text(_sv.shoppingRenameList));
    await tester.pumpAndSettle();
    expect(find.text(_sv.shoppingCurrentName('Veckans inköp')), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), 'Fredagsmys');
    await tester.tap(find.text(_sv.commonSave));
    await tester.pumpAndSettle();

    verify(() => service.renameList('list-vecka', 'Fredagsmys')).called(1);
  });

  testWidgets('Radera listan asks first and deletes only after confirming', (
    tester,
  ) async {
    when(() => service.deleteList(any())).thenAnswer((_) async => true);
    await _openMoreMenu(tester);

    await tester.tap(find.text(_sv.shoppingDeleteList));
    await tester.pumpAndSettle();
    expect(find.text(_sv.shoppingDeleteListTitle), findsOneWidget);
    verifyNever(() => service.deleteList(any()));

    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text(_sv.shoppingDeleteList),
      ),
    );
    await tester.pumpAndSettle();

    verify(() => service.deleteList('list-vecka')).called(1);
  });

  testWidgets('Ta bort köpta varor asks first and clears only after '
      'confirming', (tester) async {
    when(() => service.clearBoughtItemsIn(any())).thenAnswer((_) async => true);
    await _openMoreMenu(tester);

    await tester.tap(find.text(_sv.shoppingClearBought));
    await tester.pumpAndSettle();
    expect(find.text(_sv.shoppingClearPurchasedTitle), findsOneWidget);
    verifyNever(() => service.clearBoughtItemsIn(any()));

    await tester.tap(find.text(_sv.shoppingClear));
    await tester.pumpAndSettle();

    verify(() => service.clearBoughtItemsIn(any())).called(1);
    expect(find.text(_sv.shoppingPurchasedCleared), findsOneWidget);
  });

  testWidgets('Gör om till delad lista is reached through the menu', (
    tester,
  ) async {
    final friends = _MockFriendsService();
    when(friends.initialize).thenAnswer((_) async {});
    when(() => friends.friends).thenReturn([]);
    if (GetIt.instance.isRegistered<UnifiedFriendsService>()) {
      GetIt.instance.unregister<UnifiedFriendsService>();
    }
    GetIt.instance.registerSingleton<UnifiedFriendsService>(friends);
    addTearDown(() {
      if (GetIt.instance.isRegistered<UnifiedFriendsService>()) {
        GetIt.instance.unregister<UnifiedFriendsService>();
      }
    });
    await _openMoreMenu(tester);

    await tester.tap(find.text(_sv.shoppingConvertToCollaborative));
    await tester.pumpAndSettle();

    expect(find.text(_sv.shoppingNoFriends), findsOneWidget);
  });
}
