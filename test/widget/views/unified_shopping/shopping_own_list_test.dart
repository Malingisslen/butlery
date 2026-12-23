// Another list can open between a tap in the shopping tab and what follows it:
// a sheet or a question that is answered, or Ångra. What the user did belongs
// to the list that was on screen, never to the one that is open by then.
//
// The real view runs over the real service and an in-memory repository, so the
// tests see which list each row ends up in.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/pantry/pantry_checkoff_receipt.dart';
import 'package:butlery/models/unified/shopping_row_snapshot.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/modules/social_recipe/social_recipe_coordinator.dart';
import 'package:butlery/services/shopping/shopping_checkoff_pantry_service.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/viewmodels/universal_share_dialog_viewmodel.dart';
import 'package:butlery/views/unified_shopping_view.dart';
import 'package:butlery/widgets/common/universal_share_dialog.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/user_profile_factory.dart';
import '../../../infrastructure/helpers/field_finder.dart';
import '../../../infrastructure/helpers/shopping_memory_service.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../views/design_states/state_harness.dart';

class _MockCheckoffPantry extends Mock
    implements ShoppingCheckoffPantryService {}

class _MockFriends extends Mock implements UnifiedFriendsService {}

class _MockSocialRecipes extends Mock implements SocialRecipeCoordinator {}

final _sv = AppLocalizationsSv();

const _me = 'test-user-123';
const _shown = 'shown-list';
const _other = 'other-list';

void main() {
  late StateEnvironment environment;
  late MemoryShoppingRepository repository;
  late UnifiedShoppingService service;
  late _MockCheckoffPantry pantry;

  final claimedAt = DateTime.utc(2026, 12, 20, 10);

  final claimedAndBought = UnifiedShoppingItem(
    id: 'cheese',
    name: 'Ost',
    amount: 2,
    unit: 'st',
    category: ShoppingCategory.dairy,
    note: 'lagrad',
    bought: true,
    addedByUserId: 'anna',
    addedByDisplayName: 'Anna',
    purchasedByUserId: 'erik',
    purchasedByDisplayName: 'Erik',
    purchasedAt: claimedAt,
    assignedToUserId: 'erik',
    assignedToDisplayName: 'Erik',
    assignedAt: claimedAt,
  );

  UnifiedShoppingItem row(String id, String name, {bool bought = false}) =>
      UnifiedShoppingItem(
        id: id,
        name: name,
        amount: 1,
        category: ShoppingCategory.dairy,
        bought: bought,
      );

  UnifiedShoppingList list(
    String id,
    List<UnifiedShoppingItem> items, {
    ListType type = ListType.personal,
    List<ShoppingRowSnapshot> recentlyRemoved = const [],
  }) => UnifiedShoppingList(
    id: id,
    name: id,
    ownerId: _me,
    ownerDisplayName: 'Jag',
    type: type,
    items: items,
    memberPermissions: type == ListType.collaborative
        ? const {
            _me: SharedListPermission.admin,
            'erik': SharedListPermission.edit,
          }
        : const {},
    recentlyRemoved: recentlyRemoved,
  );

  setUpAll(() {
    registerFallbackValue(row('x', 'x'));
    registerFallbackValue(
      const PantryCheckoffReceipt(
        itemId: 'x',
        kind: PantryCheckoffKind.created,
        amount: 1,
      ),
    );
  });

  setUp(() async {
    environment = await StateEnvironment.setUp(online: true);
    final permissions = FakePermissionService()
      ..setPermissionState(currentUserId: _me, defaultHasPermission: true);
    TestServiceLocator.registerMock<PermissionService>(permissions);
    pantry = _MockCheckoffPantry();
    when(
      () => pantry.onItemCheckedOff(
        any(),
        any(),
        wasBought: any(named: 'wasBought'),
      ),
    ).thenAnswer((_) async => null);
    TestServiceLocator.registerMock<ShoppingCheckoffPantryService>(pantry);

    repository = MemoryShoppingRepository();
    service = memoryShoppingService(
      repository: repository,
      permissions: permissions,
    );
    TestServiceLocator.registerMock<UnifiedShoppingService>(service);
  });

  tearDown(() async {
    service.dispose();
    await environment.tearDown();
  });

  Future<void> open(
    WidgetTester tester, {
    ListType type = ListType.personal,
    List<UnifiedShoppingItem>? items,
    List<ShoppingRowSnapshot> recentlyRemoved = const [],
  }) async {
    repository.stored[_shown] = list(
      _shown,
      items ?? [row('milk', 'Mjölk'), claimedAndBought],
      type: type,
      recentlyRemoved: recentlyRemoved,
    );
    repository.stored[_other] = list(_other, [
      row('nails', 'Spik'),
      row('paint', 'Färg', bought: true),
    ]);
    await service.loadLists();
    await service.setActiveList(_shown);
    final viewModel = UnifiedShoppingViewModel();
    addTearDown(viewModel.dispose);
    TestServiceLocator.registerMock<UnifiedShoppingViewModel>(viewModel);
    setStateSurface(tester);
    await tester.pumpWidget(
      stateApp(mode: Brightness.light, home: const UnifiedShoppingView()),
    );
    await tester.pumpAndSettle();
  }

  Future<void> anotherListOpens(WidgetTester tester) async {
    expect(await service.setActiveList(_other), isTrue);
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder.last);
    await tester.pumpAndSettle();
  }

  Future<void> rowMenu(WidgetTester tester, String name, String action) async {
    await tester.longPress(find.textContaining(name).first);
    await tester.pumpAndSettle();
    await tap(tester, find.text(action));
  }

  Future<void> moreMenu(WidgetTester tester, String action) async {
    await tap(tester, find.byKey(const ValueKey('shopping-root-more')));
    await tap(tester, find.text(action));
  }

  Iterable<String> ids(String listId) =>
      repository.rows(listId).map((r) => r.id);

  void expectOtherListUntouched() {
    expect(ids(_other), ['nails', 'paint']);
    expect(repository.rows(_other).map((r) => r.bought), [false, true]);
    expect(service.activeListId, _other);
  }

  for (final type in [ListType.personal, ListType.collaborative]) {
    group('on a ${type.name} list', () {
      testWidgets('Ångra after a delete puts the row back where it was, claim '
          'and tick included', (tester) async {
        await open(tester, type: type, items: [claimedAndBought]);
        await tap(tester, find.byKey(const ValueKey('shopping-bought-header')));
        await rowMenu(tester, 'Ost', _sv.commonDelete);
        expect(ids(_shown), isEmpty);
        await anotherListOpens(tester);

        await tap(tester, find.text(_sv.commonUndo));

        expect(
          repository.rows(_shown).single.toFirestore(),
          claimedAndBought.toFirestore(),
        );
        expectOtherListUntouched();
      });

      testWidgets('Ångra after a bulk delete puts every row back', (
        tester,
      ) async {
        final claimed = UnifiedShoppingItem.fromFirestore({
          ...claimedAndBought.toFirestore(),
          'bought': false,
        });
        await open(
          tester,
          type: type,
          items: [row('milk', 'Mjölk'), claimed],
        );
        await tap(tester, find.byKey(const ValueKey('shopping-select-enter')));
        await tap(tester, find.textContaining('Mjölk'));
        await tap(tester, find.textContaining('Ost'));
        await tap(
          tester,
          find.byKey(const ValueKey('shopping-selection-delete')),
        );
        expect(ids(_shown), isEmpty);
        await anotherListOpens(tester);

        await tap(tester, find.text(_sv.commonUndo));

        expect(ids(_shown), ['milk', 'cheese']);
        expect(
          repository.rows(_shown).last.toFirestore(),
          claimed.toFirestore(),
        );
        expectOtherListUntouched();
      });

      testWidgets('Ångra after an add takes that row away', (tester) async {
        await open(tester, type: type);
        await tap(tester, find.byKey(const ValueKey('test-shopping-list-add')));
        await tester.enterText(fieldLabelled('Varunamn'), 'Jäst');
        await tap(tester, find.text('Lägg till'));
        expect(repository.rows(_shown).last.name, 'Jäst');
        await anotherListOpens(tester);

        await tap(tester, find.text(_sv.commonUndo));

        expect(ids(_shown), ['milk', 'cheese']);
        expectOtherListUntouched();
      });
    });
  }

  testWidgets('a bulk delete finishes on its own list when another opens while '
      'it runs', (tester) async {
    await open(tester, items: [row('milk', 'Mjölk'), row('jam', 'Sylt')]);
    await tap(tester, find.byKey(const ValueKey('shopping-select-enter')));
    await tap(tester, find.textContaining('Mjölk'));
    await tap(tester, find.textContaining('Sylt'));
    repository.duringNextWrite = () => unawaited(service.setActiveList(_other));

    await tap(tester, find.byKey(const ValueKey('shopping-selection-delete')));

    expect(ids(_shown), isEmpty);
    expectOtherListUntouched();
  });

  testWidgets('an Ångra that cannot put the row back says so', (tester) async {
    await open(tester);
    await rowMenu(tester, 'Mjölk', _sv.commonDelete);
    repository.refuseWrites = true;

    await tap(tester, find.text(_sv.commonUndo));

    expect(find.textContaining(_sv.pantryRestoreItemsFailed), findsOneWidget);
  });

  testWidgets('the add sheet adds to the list it was opened over', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, find.byKey(const ValueKey('test-shopping-list-add')));
    await anotherListOpens(tester);
    await tester.enterText(fieldLabelled('Varunamn'), 'Jäst');
    await tap(tester, find.text('Lägg till'));

    expect(repository.rows(_shown).last.name, 'Jäst');
    expectOtherListUntouched();
  });

  testWidgets('"Ta bort köpta varor" clears the list the question was about', (
    tester,
  ) async {
    await open(tester);
    await moreMenu(tester, _sv.shoppingClearBought);
    await anotherListOpens(tester);
    await tap(tester, find.text(_sv.shoppingClear));

    expect(ids(_shown), ['milk']);
    expectOtherListUntouched();
  });

  testWidgets('a choice in the menu is for the list the menu was opened over', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, find.byKey(const ValueKey('shopping-root-more')));
    await anotherListOpens(tester);
    await tap(tester, find.text(_sv.shoppingUncheckAll));

    expect(repository.rows(_shown).map((r) => r.bought), [false, false]);
    expectOtherListUntouched();
  });

  testWidgets('an edit is saved on the list it was opened from', (
    tester,
  ) async {
    await open(tester);
    await rowMenu(tester, 'Mjölk', _sv.commonEdit);
    await anotherListOpens(tester);
    await tester.enterText(fieldLabelled('Varunamn'), 'Havremjölk');
    await tap(tester, find.text(_sv.commonSave));

    expect(repository.rows(_shown).first.name, 'Havremjölk');
    expectOtherListUntouched();
  });

  testWidgets('a category move is saved on the list it was opened from', (
    tester,
  ) async {
    await open(tester);
    await rowMenu(tester, 'Mjölk', _sv.shoppingMoveToCategory);
    await anotherListOpens(tester);
    await tap(
      tester,
      find.text(ShoppingCategory.displayName(ShoppingCategory.all.first)),
    );

    expect(
      repository.rows(_shown).first.category,
      ShoppingCategory.all.first,
    );
    expectOtherListUntouched();
  });

  testWidgets('"Återställ varor" restores to the list it shows, and so does '
      'its Ångra', (tester) async {
    await open(
      tester,
      recentlyRemoved: [
        ShoppingRowSnapshot.fromItem(
          row('jam', 'Sylt'),
          DateTime.now().subtract(const Duration(days: 1)),
        ),
      ],
    );
    await moreMenu(tester, _sv.shoppingRestoreItems);
    await anotherListOpens(tester);
    await tap(tester, find.text(_sv.shoppingRestoreButton));
    expect(ids(_shown), ['milk', 'cheese', 'jam']);

    await tap(tester, find.text(_sv.commonUndo));

    expect(ids(_shown), ['milk', 'cheese']);
    expectOtherListUntouched();
  });

  testWidgets('"Från en tidigare lista" fills the list it was opened from', (
    tester,
  ) async {
    await open(tester, items: const []);
    await tap(
      tester,
      find.byKey(const ValueKey('shopping-empty-from-previous-list')),
    );
    await anotherListOpens(tester);
    await tap(tester, find.byKey(const ValueKey('previous-list-$_other')));

    expect(repository.rows(_shown).map((r) => r.name), ['Spik', 'Färg']);
    expectOtherListUntouched();
  });

  testWidgets('a new store is picked for the list it was added from', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, find.byKey(const ValueKey('shopping-store-link')));
    await tap(tester, find.text(_sv.shoppingStoreAdd));
    await anotherListOpens(tester);
    await tester.enterText(find.byType(EditableText).last, 'Ica');
    await tester.pump();
    await tap(tester, find.text(_sv.commonCreate));

    final preferences = service.categoryPreferences;
    expect(preferences.activeStoreFor(_shown)?.name, 'Ica');
    expect(preferences.activeStoreFor(_other), isNull);
  });

  testWidgets('the list that was open is the one shared, when another opens '
      'while the friends load', (tester) async {
    final loaded = Completer<void>();
    final friends = _MockFriends();
    when(friends.initialize).thenAnswer((_) => loaded.future);
    when(
      () => friends.friends,
    ).thenReturn([UserProfileFactory.build(uid: 'erik')]);
    TestServiceLocator.registerMock<UnifiedFriendsService>(friends);
    TestServiceLocator.registerMock<UniversalShareDialogViewModel>(
      UniversalShareDialogViewModel(
        socialRecipeCoordinator: _MockSocialRecipes(),
        shoppingService: service,
      ),
    );
    await open(tester);
    await moreMenu(tester, _sv.shoppingShareWithFriends);
    await anotherListOpens(tester);

    loaded.complete();
    await tester.pumpAndSettle();

    // props-only: which list the dialog was handed is the behaviour under test
    final dialog = tester.widget<UniversalShareDialog>(
      find.byType(UniversalShareDialog),
    );
    expect((dialog.content as UnifiedShoppingList).id, _shown);
  });

  group('the pantry', () {
    const receipt = PantryCheckoffReceipt(
      itemId: 'p1',
      kind: PantryCheckoffKind.created,
      amount: 1,
    );

    testWidgets('is filled for a tick even when another list opens while the '
        'tick is saved', (tester) async {
      await open(tester);
      repository.duringNextWrite = () =>
          unawaited(service.setActiveList(_other));

      await tap(tester, find.textContaining('Mjölk'));

      expect(repository.rows(_shown).first.bought, isTrue);
      verify(
        () => pantry.onItemCheckedOff(
          _me,
          any(
            that: isA<UnifiedShoppingItem>().having((i) => i.id, 'id', 'milk'),
          ),
          wasBought: false,
        ),
      ).called(1);
      expectOtherListUntouched();
    });

    testWidgets('Ångra un-ticks the row on the list it was ticked on', (
      tester,
    ) async {
      when(
        () => pantry.onItemCheckedOff(any(), any(), wasBought: false),
      ).thenAnswer((_) async => receipt);
      when(() => pantry.takeBack(any(), any())).thenAnswer((_) async {});
      await open(tester);
      await tap(tester, find.textContaining('Mjölk'));
      expect(find.text(_sv.shoppingAddedToPantry), findsOneWidget);
      await anotherListOpens(tester);

      await tap(tester, find.text(_sv.commonUndo));

      verify(() => pantry.takeBack(_me, receipt)).called(1);
      expect(repository.rows(_shown).first.bought, isFalse);
      expectOtherListUntouched();
    });
  });
}
