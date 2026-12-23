/// The shared list view opens from a link or a notification without becoming
/// the active list. Everything done there must land in the list on screen, and
/// the list the user has open in the shopping tab must stay as it was.
///
/// The real [UnifiedShoppingService] runs over an in-memory repository, so the
/// tests see which list a row ends up in, not which method was called.
library;

import 'dart:async';

import 'package:butlery/core/cache/cache_dao_interface.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/core/storage/drift/app_database.dart';
import 'package:butlery/models/category_preferences.dart';
import 'package:butlery/models/list_category_order.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/models/unified/shopping_row_snapshot.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/category_preferences_repository.dart';
import 'package:butlery/repositories/interfaces/shopping_repository.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/collaborative_shopping_viewmodel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart'
    show FakeFirestoreRepository, FakePermissionService;
import '../../../test_support/base_unit_test.dart';

const _me = 'test-user-123';
const _shown = 'shown-list';
const _active = 'active-list';

/// Keeps the rows per list, as the server would.
class _MemoryRepository extends Fake implements ShoppingRepository {
  final Map<String, UnifiedShoppingList> stored = {};
  bool refuseWrites = false;

  List<UnifiedShoppingItem> rows(String listId) => stored[listId]!.items;

  void _change(
    String listId,
    List<UnifiedShoppingItem> Function(List<UnifiedShoppingItem>) change,
  ) {
    if (refuseWrites) throw StateError('refused');
    final list = stored[listId]!;
    stored[listId] = list.copyWith(items: change(list.items));
  }

  @override
  Future<List<UnifiedShoppingList>> readAll() async => stored.values.toList();

  @override
  Stream<List<UnifiedShoppingList>> collaborativeListsStream() =>
      const Stream.empty();

  @override
  Future<void> addItem(String listId, UnifiedShoppingItem item) async =>
      _change(listId, (rows) => [...rows, item]);

  @override
  Future<void> addItemsBatch(
    String listId,
    List<UnifiedShoppingItem> items,
  ) async => _change(listId, (rows) => [...rows, ...items]);

  @override
  Future<void> updateItem(
    String listId,
    UnifiedShoppingItem item, {
    UnifiedShoppingItem? before,
  }) async => _change(
    listId,
    (rows) => [for (final r in rows) r.id == item.id ? item : r],
  );

  @override
  Future<void> removeItem(
    String listId,
    String itemId, {
    UnifiedShoppingItem? removed,
  }) => removeItemsBatch(listId, [itemId]);

  @override
  Future<void> removeItemsBatch(
    String listId,
    List<String> itemIds, {
    List<UnifiedShoppingItem> removed = const [],
  }) async => _change(
    listId,
    (rows) => rows.where((r) => !itemIds.contains(r.id)).toList(),
  );

  @override
  Future<UnifiedShoppingList> mutateCollaborativeList(
    String listId,
    UnifiedShoppingList Function(UnifiedShoppingList live) mutate,
  ) async {
    if (refuseWrites) throw StateError('refused');
    return stored[listId] = mutate(stored[listId]!);
  }
}

class _NoPreferences extends Fake implements CategoryPreferencesRepository {
  @override
  Future<CategoryPreferences?> getPreferences() async => CategoryPreferences();

  @override
  Future<ListCategoryOrder?> getListCategoryOrder(String listId) async => null;
}

class _MockLookup extends Mock implements IngredientLookupService {}

class _MockAuth extends Mock implements AuthRepository {}

class _MockUserService extends Mock implements UserService {}

class _MockOffline extends Mock implements OfflineService {}

class _MockDatabase extends Mock implements AppDatabase {}

class _MockCacheDao extends Mock implements CacheDao {}

void main() {
  late _MemoryRepository repository;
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

    repository = _MemoryRepository();
    repository.stored[_shown] = shared(_shown, [
      row('milk', 'Mjölk'),
      row('butter', 'Smör', bought: true),
      claimedAndBought,
    ]);
    repository.stored[_active] = shared(_active, [
      row('nails', 'Spik'),
      row('paint', 'Färg', bought: true),
    ]);

    final auth = _MockAuth();
    when(() => auth.currentUser).thenReturn(null);
    when(() => auth.getCurrentUser()).thenReturn(null);
    final lookup = _MockLookup();
    when(() => lookup.lookupFromRaw(any())).thenAnswer(
      (_) async => IngredientLookupResult.fromLists(
        matched: const [],
        unmatched: const [],
      ),
    );
    final user = _MockUserService();
    when(() => user.profileDisplayName).thenReturn('Jag');
    final database = _MockDatabase();
    when(() => database.cacheDao).thenReturn(_MockCacheDao());
    final offline = _MockOffline();
    when(() => offline.database).thenReturn(database);

    service = UnifiedShoppingService(
      firestoreRepository: FakeFirestoreRepository(),
      authRepository: auth,
      shoppingRepository: repository,
      permissionService: permissions,
      categoryPreferencesRepository: _NoPreferences(),
      userService: user,
      getFriendsService: () => throw StateError('no invitations here'),
      getOfflineService: () => offline,
      getLookupService: () => lookup,
      generateShortUrl: (url) async => url,
      filterShareRecipients: (ids) async => ids,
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

    expect(await viewModel.removeAddedItem(id!), isTrue);

    expect(ids(_shown), ['milk', 'butter', 'cheese']);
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
