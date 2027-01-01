// lib/repositories/household_aware_shopping_repository.dart

import 'package:butlery/models/unified/shopping_row_snapshot.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/repositories/firebase/household_shopping_repository.dart';
import 'package:butlery/repositories/firebase/modules/household_list_merge.dart';
import 'package:butlery/repositories/interfaces/shopping_repository.dart';

/// The shopping service's one repository: rows of the household's list
/// (del 4) go to the household's repository, everything else to the
/// person's own, unchanged. The household list is no list document, so the
/// list-level calls never reach it.
class HouseholdAwareShoppingRepository
    implements ShoppingRepository, ShoppingListOpening {
  HouseholdAwareShoppingRepository({
    required ShoppingRepository own,
    required FirebaseHouseholdShoppingRepository? Function(String listId)
    household,
  }) : _own = own,
       _household = household;

  final ShoppingRepository _own;
  final FirebaseHouseholdShoppingRepository? Function(String listId) _household;

  /// The household's repository for [listId], null for any other list.
  /// Throws when [listId] is the household list but it is not shown.
  FirebaseHouseholdShoppingRepository? _for(String listId) {
    if (listId != UnifiedShoppingList.householdListId) return null;
    final repository = _household(listId);
    if (repository == null) {
      throw StateError('The household list is not available');
    }
    return repository;
  }

  @override
  Future<UnifiedShoppingList> create(UnifiedShoppingList entity) =>
      _own.create(entity);

  @override
  Future<UnifiedShoppingList?> read(String id) => _own.read(id);

  @override
  Future<List<UnifiedShoppingList>>? readPersonalHeaders() {
    final source = _own;
    return source is ShoppingListOpening
        ? (source as ShoppingListOpening).readPersonalHeaders()
        : null;
  }

  @override
  Future<List<UnifiedShoppingItem>> readPersonalItems(String id) {
    _refuseHousehold(id);
    return (_own as ShoppingListOpening).readPersonalItems(id);
  }

  @override
  Future<List<UnifiedShoppingList>> readAll() => _own.readAll();

  @override
  Future<void> update(UnifiedShoppingList entity) {
    _refuseHousehold(entity.id);
    return _own.update(entity);
  }

  @override
  Future<void> delete(String id) {
    _refuseHousehold(id);
    return _own.delete(id);
  }

  void _refuseHousehold(String listId) {
    if (listId == UnifiedShoppingList.householdListId) {
      throw UnsupportedError('The household list has no list document');
    }
  }

  @override
  Stream<List<UnifiedShoppingList>> collaborativeListsStream() =>
      _own.collaborativeListsStream();

  @override
  Future<void> addItem(String listId, UnifiedShoppingItem item) =>
      _for(listId)?.add(item) ?? _own.addItem(listId, item);

  @override
  Future<void> addItemsBatch(String listId, List<UnifiedShoppingItem> items) =>
      _for(listId)?.addBatch(items) ?? _own.addItemsBatch(listId, items);

  @override
  Future<void> removeItem(
    String listId,
    String itemId, {
    UnifiedShoppingItem? removed,
  }) =>
      _for(listId)?.remove(itemId) ??
      _own.removeItem(listId, itemId, removed: removed);

  @override
  Future<void> updateItem(
    String listId,
    UnifiedShoppingItem item, {
    UnifiedShoppingItem? before,
    UnifiedShoppingList? knownList,
  }) =>
      _for(listId)?.update(item, before: before) ??
      _own.updateItem(listId, item, before: before, knownList: knownList);

  @override
  Future<void> updateItemsBatch(
    String listId,
    List<UnifiedShoppingItem> items,
  ) => _for(listId)?.updateBatch(items) ?? _own.updateItemsBatch(listId, items);

  @override
  Future<void> removeItemsBatch(
    String listId,
    List<String> itemIds, {
    List<UnifiedShoppingItem> removed = const [],
  }) =>
      _for(listId)?.removeBatch(itemIds) ??
      _own.removeItemsBatch(listId, itemIds, removed: removed);

  /// The household list keeps no removed rows: its head holds no
  /// `recentlyRemoved`.
  @override
  Future<UnifiedShoppingItem?> restoreRemovedRow(
    String listId,
    ShoppingRowSnapshot entry,
  ) async {
    if (listId == UnifiedShoppingList.householdListId) return null;
    return _own.restoreRemovedRow(listId, entry);
  }

  @override
  Future<UnifiedShoppingItem?> restoreChangedRow(
    String listId,
    String itemId,
  ) async {
    if (listId == UnifiedShoppingList.householdListId) return null;
    return _own.restoreChangedRow(listId, itemId);
  }

  @override
  Future<UnifiedShoppingList> mutateCollaborativeList(
    String listId,
    UnifiedShoppingList Function(UnifiedShoppingList live) mutate,
  ) {
    _refuseHousehold(listId);
    return _own.mutateCollaborativeList(listId, mutate);
  }

  @override
  Future<UnifiedShoppingList> updateCollaborativeListMembership(
    UnifiedShoppingList updated,
    UnifiedShoppingList base, {
    required MembershipWriteIntent intent,
  }) {
    _refuseHousehold(base.id);
    return _own.updateCollaborativeListMembership(
      updated,
      base,
      intent: intent,
    );
  }

  @override
  Future<PersonalMergeResult> applyPersonalMerge(
    UnifiedShoppingList base,
    PersonalMergeRequest request,
  ) {
    final household = _for(base.id);
    if (household == null) return _own.applyPersonalMerge(base, request);
    return HouseholdListMerge.apply(household, base, request);
  }

  @override
  Future<UnifiedShoppingList> undoPersonalMerge(
    UnifiedShoppingList base, {
    required List<String> addedIds,
    required List<UnifiedShoppingItem> restore,
  }) {
    final household = _for(base.id);
    if (household == null) {
      return _own.undoPersonalMerge(
        base,
        addedIds: addedIds,
        restore: restore,
      );
    }
    return HouseholdListMerge.undo(
      household,
      base,
      addedIds: addedIds,
      restore: restore,
    );
  }

  @override
  Future<int?> confirmPersistedItemCount(String listId) async {
    if (listId == UnifiedShoppingList.householdListId) return null;
    return _own.confirmPersistedItemCount(listId);
  }
}
