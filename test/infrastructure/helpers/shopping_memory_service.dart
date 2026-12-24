/// The real [UnifiedShoppingService] over an in-memory repository, for tests
/// that must see which list a row ends up in, not which method was called.
library;

import 'dart:async';

import 'package:butlery/core/cache/cache_dao_interface.dart';
import 'package:butlery/core/storage/drift/app_database.dart';
import 'package:butlery/models/category_preferences.dart';
import 'package:butlery/models/category_preferences_change.dart';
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
import 'package:mocktail/mocktail.dart';

import '../mocks/production_mocks.dart' show FakeFirestoreRepository;

/// Keeps the rows per list, as the server would.
class MemoryShoppingRepository extends Fake implements ShoppingRepository {
  final Map<String, UnifiedShoppingList> stored = {};
  bool refuseWrites = false;

  /// Runs once, while the next write is on its way: the moment another list
  /// can open.
  void Function()? duringNextWrite;

  List<UnifiedShoppingItem> rows(String listId) => stored[listId]!.items;

  void _change(
    String listId,
    List<UnifiedShoppingItem> Function(List<UnifiedShoppingItem>) change,
  ) {
    final during = duringNextWrite;
    duringNextWrite = null;
    during?.call();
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
  Future<void> updateItemsBatch(
    String listId,
    List<UnifiedShoppingItem> items,
  ) async {
    final next = {for (final item in items) item.id: item};
    _change(listId, (rows) => [for (final r in rows) next[r.id] ?? r]);
  }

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

  /// The row as the snapshot has it, on [listId].
  @override
  Future<UnifiedShoppingItem?> restoreRemovedRow(
    String listId,
    ShoppingRowSnapshot entry,
  ) async {
    final row = entry.toItem();
    _change(listId, (rows) => [...rows, row]);
    return row;
  }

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
  Future<void> savePreferences(CategoryPreferencesChange change) async {}

  @override
  Future<ListCategoryOrder?> getListCategoryOrder(String listId) async => null;
}

class _MockLookup extends Mock implements IngredientLookupService {}

class _MockAuth extends Mock implements AuthRepository {}

class _MockUserService extends Mock implements UserService {}

class _MockOffline extends Mock implements OfflineService {}

class _MockDatabase extends Mock implements AppDatabase {}

class _MockCacheDao extends Mock implements CacheDao {}

UnifiedShoppingService memoryShoppingService({
  required MemoryShoppingRepository repository,
  required PermissionService permissions,
}) {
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

  return UnifiedShoppingService(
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
}
