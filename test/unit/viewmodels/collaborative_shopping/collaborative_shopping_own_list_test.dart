/// The shared list view opens from a link or a notification without becoming
/// the active list. Everything done there must land in the list on screen, and
/// the list the user has open in the shopping tab must stay as it was.
///
/// The real [UnifiedShoppingService] runs over an in-memory repository, so the
/// tests see which list a row ends up in, not which method was called.
library;

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/unified/shopping_row_snapshot.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/viewmodels/collaborative_shopping_viewmodel.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/shopping_memory_service.dart';
import '../../../infrastructure/mocks/production_mocks.dart'
    show FakePermissionService;
import '../../../test_support/base_unit_test.dart';

const _me = 'test-user-123';
const _shown = 'shown-list';
const _active = 'active-list';

void main() {
  late MemoryShoppingRepository repository;
  late UnifiedShoppingService service;
  late CollaborativeShoppingViewModel viewModel;

  final claimedAt = DateTime.utc(2026, 12, 20, 10);

  UnifiedShoppingItem row(String id, String name, {bool bought = false}) =>
      UnifiedShoppingItem(id: id, name: name, amount: 1, bought: bought);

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

  UnifiedShoppingList shared(
    String id,
    List<UnifiedShoppingItem> items, {
    List<ShoppingRowSnapshot> recentlyRemoved = const [],
  }) => UnifiedShoppingList(
    id: id,
    name: id,
    ownerId: _me,
    ownerDisplayName: 'Jag',
    type: ListType.collaborative,
    items: items,
    memberPermissions: const {
      _me: SharedListPermission.admin,
      'erik': SharedListPermission.edit,
    },
    recentlyRemoved: recentlyRemoved,
  );

  setUpAll(() async => BaseUnitTest.setupUnit());

  setUp(() async {
    await TestServiceLocator.reset();
    await TestServiceLocator.initialize();
    production.ServiceLocator.initialize(DIContainer());

    final permissions = FakePermissionService()
      ..setPermissionState(currentUserId: _me, defaultHasPermission: true);
    TestServiceLocator.registerMock<PermissionService>(permissions);

    repository = MemoryShoppingRepository();
    repository.stored[_shown] = shared(_shown, [
      row('milk', 'Mjölk'),
      row('butter', 'Smör', bought: true),
      claimedAndBought,
    ]);
    repository.stored[_active] = shared(_active, [
      row('nails', 'Spik'),
      row('paint', 'Färg', bought: true),
    ]);

    service = memoryShoppingService(
      repository: repository,
      permissions: permissions,
    );
    await service.loadLists();
    expect(await service.setActiveList(_active), isTrue);

    viewModel = CollaborativeShoppingViewModel(
      listId: _shown,
      shoppingService: service,
    );
    await Future<void>.delayed(Duration.zero);
    expect(viewModel.currentList?.id, _shown);
  });

  tearDown(() async {
    viewModel.dispose();
    service.dispose();
    await TestServiceLocator.reset();
    BaseUnitTest.resetMocks();
  });

  Iterable<String> ids(String listId) =>
      repository.rows(listId).map((r) => r.id);

  void expectActiveListUntouched() {
    expect(ids(_active), ['nails', 'paint']);
    expect(repository.rows(_active).map((r) => r.bought), [false, true]);
    expect(service.activeListId, _active);
  }

  test('an added item lands in the list on screen', () async {
    final id = await viewModel.addItem('Jäst');

    expect(id, isNotNull);
    expect(ids(_shown), contains(id));
    expect(viewModel.activeItems.map((i) => i.name), contains('Jäst'));
    expectActiveListUntouched();
  });

  test('Ångra after an add removes that row from the list on screen', () async {
    final id = await viewModel.addItem('Jäst');

    expect(await viewModel.undoAdd(id!), isTrue);

    expect(ids(_shown), ['milk', 'butter', 'cheese']);
    expectActiveListUntouched();
  });

  test('Ångra after a corrected name gives the row what was typed', () async {
    final id = await viewModel.addItem(
      'Jäst',
      category: ShoppingCategory.dairy,
    );

    expect(
      await viewModel.undoAdd(
        id!,
        typed: UnifiedShoppingItem.basic(
          name: 'jäts',
          amount: 1,
          category: 'other',
        ),
      ),
      isTrue,
    );

    final row = repository.rows(_shown).singleWhere((r) => r.id == id);
    expect((row.name, row.category), ('jäts', 'other'));
    expectActiveListUntouched();
  });

  test('a tick changes the row in the list on screen', () async {
    expect(await viewModel.toggleItemCompletion('milk'), isTrue);

    expect(repository.rows(_shown).first.bought, isTrue);
    expectActiveListUntouched();
  });

  test('clearing bought items clears the list on screen only', () async {
    expect(await viewModel.clearCompletedItems(), isTrue);

    expect(ids(_shown), ['milk']);
    expectActiveListUntouched();
  });

  test('a bulk delete leaves the active list as the user had it', () async {
    expect(await viewModel.removeItems(['milk', 'cheese']), isTrue);

    expect(ids(_shown), ['butter']);
    expectActiveListUntouched();
  });

  test('a refused bulk delete reports it and keeps every row', () async {
    repository.refuseWrites = true;

    expect(await viewModel.removeItems(['milk', 'cheese']), isFalse);

    expect(viewModel.totalItems, 3);
  });

  group('Ångra after a bulk delete', () {
    test('restores the rows as they were, claim and tick included', () async {
      await viewModel.removeItems(['milk', 'cheese']);

      expect(await viewModel.restoreItems([claimedAndBought]), isTrue);

      final restored = repository
          .rows(_shown)
          .singleWhere((r) => r.name == 'Ost');
      expect(restored.toFirestore(), claimedAndBought.toFirestore());
      expect(viewModel.completedItemsList.map((i) => i.id), contains('cheese'));
      expectActiveListUntouched();
    });

    test('adds no second copy of a row another member already restored, and '
        'takes the row out of the removed history', () async {
      final milk = row('milk', 'Mjölk');
      repository.stored[_shown] = shared(
        _shown,
        [milk],
        recentlyRemoved: [
          ShoppingRowSnapshot.fromItem(claimedAndBought, claimedAt),
          ShoppingRowSnapshot.fromItem(row('jam', 'Sylt'), claimedAt),
        ],
      );

      expect(
        await viewModel.restoreItems([milk, claimedAndBought]),
        isTrue,
      );

      expect(ids(_shown), ['milk', 'cheese']);
      expect(
        repository.stored[_shown]!.recentlyRemoved.map((s) => s.id),
        ['jam'],
      );
    });

    test('restores the rows on a personal list opened the same way', () async {
      repository.stored['own'] = UnifiedShoppingList(
        id: 'own',
        name: 'own',
        ownerId: _me,
        ownerDisplayName: 'Jag',
        type: ListType.personal,
        items: [row('salt', 'Salt'), claimedAndBought],
      );
      await service.loadLists();
      await service.setActiveList(_active);
      final own = CollaborativeShoppingViewModel(
        listId: 'own',
        shoppingService: service,
      );
      addTearDown(own.dispose);
      await Future<void>.delayed(Duration.zero);

      expect(await own.removeItems(['cheese']), isTrue);
      expect(ids('own'), ['salt']);
      expect(await own.restoreItems([claimedAndBought]), isTrue);

      expect(
        repository.rows('own').last.toFirestore(),
        claimedAndBought.toFirestore(),
      );
      expect(own.completedItemsList.map((i) => i.id), ['cheese']);
      expectActiveListUntouched();
    });

    test('says so when the rows could not be put back', () async {
      repository.refuseWrites = true;

      expect(await viewModel.restoreItems([claimedAndBought]), isFalse);
    });
  });
}
