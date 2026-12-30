// lib/services/unified/modules/shopping_item_management_module.dart

import 'package:butlery/services/ingredients/ingredient_identity.dart';
import 'package:butlery/services/pantry/pantry_unit_factor.dart';
import 'package:butlery/services/shopping/shopping_line_cleaner.dart';
import 'package:butlery/utils/text/unit_definitions.dart';
import 'package:clock/clock.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/repositories/interfaces/shopping_repository.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/core/utils/shopping_category_mapper.dart';
import 'package:butlery/utils/text/quantity_parser.dart';
import 'package:butlery/services/unified/modules/shopping_category_preferences_module.dart';
import 'package:butlery/services/unified/modules/shopping_bulk_item_module.dart';
import 'package:butlery/services/unified/shopping_failure_message.dart';
import 'package:butlery/services/shopping/restorable_rows.dart';

/// Shopping item management module for all item operations.
class ShoppingItemManagementModule {
  final ShoppingRepository repository;
  final List<UnifiedShoppingList> lists;
  final String? Function() getActiveListId;
  final void Function() notifyListeners;
  final ShoppingCategoryPreferencesModule Function() getCategoryPreferences;
  final IngredientLookupService Function() getLookupService;

  /// BUT-1696: records a user-facing reason when an optimistic change is
  /// rolled back. Optional so the module stays constructible in tests that
  /// only care about the Firestore calls.
  final void Function(String message)? reportFailure;

  ShoppingItemManagementModule({
    required this.repository,
    required this.lists,
    required this.getActiveListId,
    required this.notifyListeners,
    required this.getCategoryPreferences,
    required this.getLookupService,
    this.reportFailure,
  });

  /// Lazy so it can close over this module's own reporting seams.
  late final ShoppingBulkItemModule _bulk = ShoppingBulkItemModule(
    repository: repository,
    lists: lists,
    getActiveListId: getActiveListId,
    notifyListeners: notifyListeners,
    report: _report,
    failListMissing: _failListMissing,
  );

  /// Records the Swedish sentence the shopping view shows for [error].
  /// The mapping itself lives in [shoppingFailureMessage] so this seam and
  /// `UnifiedShoppingService` cannot drift apart.
  void _report(Object error, String listId) {
    reportFailure?.call(
      shoppingFailureMessage(
        error,
        shared: lists.any((l) => l.id == listId && l.isCollaborative),
      ),
    );
  }

  /// The list the user is acting on is not there — no list is active, or it
  /// disappeared from local state (another device deleted it, or the snapshot
  /// stream dropped it). NOT for a missing row on a list that is present.
  ///
  /// BUT-1696: these early returns used to hand the caller a bare `false` with
  /// no reason, and every caller's fallback asserts a cause the user can act on
  /// ("check your connection"). Being told your connection is broken while
  /// standing in a shop with four bars is worse than being told nothing.
  bool _failListMissing() {
    reportFailure?.call(AppLocale.current.shoppingListNotFound);
    return false;
  }

  UnifiedShoppingList? get activeList {
    final activeListId = getActiveListId();
    if (activeListId == null) return null;
    try {
      return lists.firstWhere((list) => list.id == activeListId);
    } catch (e) {
      return null;
    }
  }

  Future<bool> addItemToActiveList({
    required String name,
    double? amount,
    String? unit,
    String? category,
    String? note,
    double? estimatedPrice,
    int? priority,
    String? recipeId,
    String? recipeName,
  }) async {
    final id = await addItemToActiveListWithId(
      name: name,
      amount: amount,
      unit: unit,
      category: category,
      note: note,
      estimatedPrice: estimatedPrice,
      priority: priority,
      recipeId: recipeId,
      recipeName: recipeName,
    );
    return id != null;
  }

  /// Adds an item to the active list and returns the new row's id, or null
  /// when nothing was added.
  ///
  /// The id is what makes "Ångra" after an add possible: add is class 1 with
  /// a 7 s undo, and the undo removes exactly this
  /// row, on a personal list and a shared one alike. Identity is the id,
  /// never the name or the position (a list can hold two "mjölk").
  Future<String?> addItemToActiveListWithId({
    required String name,
    double? amount,
    String? unit,
    String? category,
    String? note,
    double? estimatedPrice,
    int? priority,
    String? recipeId,
    String? recipeName,
  }) async {
    final activeListId = getActiveListId();
    if (activeListId == null) {
      return null;
    }
    return addItemToList(
      activeListId,
      name: name,
      amount: amount,
      unit: unit,
      category: category,
      note: note,
      estimatedPrice: estimatedPrice,
      priority: priority,
    );
  }

  /// [addItemToActiveListWithId] on [listId], whichever list is active.
  Future<String?> addItemToList(
    String listId, {
    required String name,
    double? amount,
    String? unit,
    String? category,
    String? note,
    double? estimatedPrice,
    int? priority,
  }) async {
    try {
      // Verify the list exists
      lists.firstWhere(
        (list) => list.id == listId,
        orElse: () => throw StateError('List not found'),
      );

      // Auto-categorize when category is empty or default
      var resolvedCategory = category ?? ShoppingCategory.other;
      if (resolvedCategory.isEmpty ||
          resolvedCategory == ShoppingCategory.other) {
        resolvedCategory = await _autoCategorize(name);
      }

      final item = UnifiedShoppingItem(
        name: name,
        amount: amount ?? 1.0,
        unit: unit.orEmpty(),
        category: resolvedCategory,
        note: note,
        estimatedPrice: estimatedPrice,
        priority: priority ?? 3,
      );

      // Shown before the write, as toggleItemBought does: offline, a personal
      // list's write only settles once the network is back, so an add that
      // waited for it left the row invisible for as long as the shop had no
      // reception.
      _replaceItems(listId, (items) => [...items, item]);

      try {
        await repository.addItem(listId, item);
      } catch (e) {
        _replaceItems(
          listId,
          (items) => items.where((i) => i.id != item.id).toList(),
        );
        rethrow;
      }

      return item.id;
    } catch (e) {
      AppLogger.error('Failed to add item to list: $e');
      return null;
    }
  }

  // Looked up by id on every call: a snapshot can rebuild `lists` while the
  // write is in flight, so an index taken before it may point elsewhere.
  void _replaceItems(
    String listId,
    List<UnifiedShoppingItem> Function(List<UnifiedShoppingItem>) change,
  ) {
    final index = lists.indexWhere((list) => list.id == listId);
    if (index < 0) return;
    lists[index] = lists[index].copyWith(items: change(lists[index].items));
    notifyListeners();
  }

  /// What makes two rows one: the name and unit as the week's list reads
  /// them, so "citron, finrivet skal" is citron and "3 ägg" counts as "3 st"
  /// (BUT-2639).
  static ({String name, String unit}) _mergeKey(UnifiedShoppingItem item) {
    final (:name, :unit) = ShoppingLineCleaner.clean(
      item.name,
      unit: UnitDefinitions.canonical(item.unit),
      hasAmount: item.amount > 0,
    );
    return (
      name: IngredientIdentity.nameKey(name),
      unit: PantryUnitFactor.isCount(unit) ? '' : unit,
    );
  }

  /// Add multiple items to active list using batch operations for better performance
  Future<bool> addItemsBatchToActiveList(
    List<UnifiedShoppingItem> items,
  ) async {
    final activeListId = getActiveListId();
    if (activeListId == null) return false;
    return addItemsBatchTo(activeListId, items);
  }

  /// [addItemsBatchToActiveList] on [listId], whichever list is active.
  Future<bool> addItemsBatchTo(
    String listId,
    List<UnifiedShoppingItem> items,
  ) async {
    if (items.isEmpty) {
      return true;
    }

    try {
      final listIndex = lists.indexWhere((list) => list.id == listId);
      if (listIndex == -1) return false;

      final existingItems = lists[listIndex].items;
      final weekRowIds = {...?lists[listIndex].menuItemIds};
      final itemsToAdd = <UnifiedShoppingItem>[];
      // By row id: two new items can join the same row, and the second adds
      // to what the first left.
      final mergedById = <String, UnifiedShoppingItem>{};

      // Dedup: merge quantities for matching items
      for (final newItem in items) {
        final key = _mergeKey(newItem);
        final matchIndex = existingItems.indexWhere((existing) {
          // A row the week wrote follows the week; summing a recipe's amount
          // into it would read as the user's edit and freeze it (BUT-2531).
          if (existing.generatedFrom != null ||
              weekRowIds.contains(existing.id)) {
            return false;
          }
          return _mergeKey(existing) == key;
        });

        if (matchIndex >= 0) {
          // Merge: sum amounts into existing item
          final onList = existingItems[matchIndex];
          final existing = mergedById[onList.id] ?? onList;
          // BUT-2067: a sum, so the same guard as in
          // `shopping_list_generator`. This one is reached repeatedly — the
          // merge runs every time the same item is added again — so an amount
          // that has already gone non-finite elsewhere would stay non-finite
          // here forever.
          final merged = existing.copyWith(
            amount: QuantityParser.finiteQuantityOr1(
              existing.amount + newItem.amount,
              'shopping_item_management duplicate merge',
            ),
            origins: ShoppingItemOrigins.join(
              existing.origins,
              newItem.origins,
            ),
            pantryMark: existing.pantryMark ?? newItem.pantryMark,
          );
          mergedById[existing.id] = merged;
        } else {
          itemsToAdd.add(getCategoryPreferences().withUserCategory(newItem));
        }
      }

      final itemsToUpdate = mergedById.values.toList();

      // Snapshot pre-update item values so committed merges can be rolled
      // back if a later updateItem/addItemsBatch throws. Without this, a
      // mid-loop failure leaves Firebase holding partial summed merges that
      // don't match local state — re-running the batch would double-sum.
      final preUpdateById = <String, UnifiedShoppingItem>{
        for (final existing in existingItems)
          if (itemsToUpdate.any((u) => u.id == existing.id))
            existing.id: existing,
      };

      // Apply updates for merged items, tracking which committed so we can
      // restore only those on a partial failure.
      final committedUpdates = <UnifiedShoppingItem>[];
      try {
        for (final updated in itemsToUpdate) {
          await repository.updateItem(
            listId,
            updated,
            before: preUpdateById[updated.id],
          );
          committedUpdates.add(updated);
        }

        // Add genuinely new items
        if (itemsToAdd.isNotEmpty) {
          await repository.addItemsBatch(listId, itemsToAdd);
        }
      } catch (e) {
        // Roll back the merges that already committed to Firebase, restoring
        // their original amounts. New items added via addItemsBatch are a
        // single atomic batch op (all-or-nothing), so only updates can leak.
        for (final committed in committedUpdates) {
          final original = preUpdateById[committed.id];
          if (original == null) continue;
          try {
            await repository.updateItem(
              listId,
              original,
              before: committed,
            );
          } catch (_) {
            // Best-effort rollback; original value is logged below.
          }
        }
        AppLogger.error(
          'Failed to add batch to list (rolled back '
          '${committedUpdates.length} committed merges): $e',
        );
        return false;
      }

      // Update local state through a FRESH index: the collaborative snapshot
      // handler rebuilds the same `lists` instance during the awaits above, so
      // the index captured before them can point at a different list — which
      // would append these rows to the wrong list and, for a personal target,
      // feed that corrupted array into the next merge that IS persisted.
      final targetIndex = lists.indexWhere((list) => list.id == listId);
      if (targetIndex >= 0) {
        final currentItems = List<UnifiedShoppingItem>.from(
          lists[targetIndex].items,
        );
        for (final updated in itemsToUpdate) {
          final idx = currentItems.indexWhere((i) => i.id == updated.id);
          if (idx >= 0) {
            currentItems[idx] = RestorableRows.withPrevious(
              currentItems[idx],
              updated,
              clock.now(),
            );
          }
        }
        currentItems.addAll(itemsToAdd);
        lists[targetIndex] = lists[targetIndex].copyWith(items: currentItems);
      }
      notifyListeners();

      return true;
    } catch (e) {
      return false;
    }
  }

  /// Update item in active shopping list with real Firebase integration
  Future<bool> updateItemInActiveList({
    required String itemId,
    String? name,
    double? quantity,
    String? unit,
    String? category,
    String? notes,
    double? estimatedPrice,
    int? priority,
  }) async {
    final activeListId = getActiveListId();
    if (activeListId == null) return false;
    return updateItemIn(
      activeListId,
      itemId: itemId,
      name: name,
      quantity: quantity,
      unit: unit,
      category: category,
      notes: notes,
      estimatedPrice: estimatedPrice,
      priority: priority,
    );
  }

  /// [updateItemInActiveList] on [listId], whichever list is active.
  Future<bool> updateItemIn(
    String listId, {
    required String itemId,
    String? name,
    double? quantity,
    String? unit,
    String? category,
    String? notes,
    double? estimatedPrice,
    int? priority,
  }) async {
    try {
      // Find the item in local state to get current values
      final listIndex = lists.indexWhere((list) => list.id == listId);
      if (listIndex == -1) {
        return false;
      }

      final itemIndex = lists[listIndex].items.indexWhere(
        (item) => item.id == itemId,
      );
      if (itemIndex == -1) {
        return false;
      }

      final currentItem = lists[listIndex].items[itemIndex];

      // Create updated item with provided values or keep existing ones
      final updatedItem = currentItem.copyWith(
        name: name ?? currentItem.name,
        amount: quantity ?? currentItem.amount,
        unit: unit ?? currentItem.unit,
        category: category ?? currentItem.category,
        // BUT-1892: an empty `notes` is the CLEAR signal, and it stops here
        // rather than being stored. `note: null` already means "leave it", so
        // the erase needs `clearNote` — otherwise the row keeps an empty string
        // and "cleared" becomes indistinguishable from "never had one".
        note: notes,
        clearNote: notes != null && notes.isEmpty,
        estimatedPrice: estimatedPrice ?? currentItem.estimatedPrice,
        priority: priority ?? currentItem.priority,
      );

      // Atomic update in Firebase
      await repository.updateItem(
        listId,
        updatedItem,
        before: currentItem,
      );

      // Update local state by ID, not by the indices captured before the await:
      // both the list index and the row index can have drifted, and a positional
      // write would then replace an unrelated row of an unrelated list.
      final targetIndex = lists.indexWhere((list) => list.id == listId);
      if (targetIndex >= 0) {
        final updatedItems = List<UnifiedShoppingItem>.from(
          lists[targetIndex].items,
        );
        final rowIndex = updatedItems.indexWhere((i) => i.id == itemId);
        if (rowIndex >= 0) {
          updatedItems[rowIndex] = RestorableRows.withPrevious(
            currentItem,
            updatedItem,
            clock.now(),
          );
          lists[targetIndex] = lists[targetIndex].copyWith(items: updatedItems);
        }
      }
      notifyListeners();

      return true;
    } catch (e) {
      return false;
    }
  }

  /// Remove item from active shopping list with real Firebase integration
  Future<bool> removeItemFromActiveList(String itemId) async {
    final activeListId = getActiveListId();
    if (activeListId == null) {
      return false;
    }

    try {
      // Verify the active list exists
      final removed = lists
          .firstWhere(
            (list) => list.id == activeListId,
            orElse: () => throw StateError('Active list not found'),
          )
          .items
          .where((item) => item.id == itemId)
          .firstOrNull;

      // Remove from Firebase first
      await repository.removeItem(activeListId, itemId, removed: removed);

      // Update local state
      final listIndex = lists.indexWhere((list) => list.id == activeListId);
      if (listIndex >= 0) {
        final updatedItems = lists[listIndex].items
            .where((item) => item.id != itemId)
            .toList();

        lists[listIndex] = RestorableRows.withRemoved(
          lists[listIndex].copyWith(items: updatedItems),
          [?removed],
          clock.now(),
        );

        notifyListeners();
      }

      return true;
    } catch (e) {
      AppLogger.error('Failed to remove item from active list: $e');
      return false;
    }
  }

  /// Toggle item bought status in active shopping list with optimistic updates
  ///
  /// Applies the state change immediately for instant UI feedback,
  /// then syncs to Firebase in background. Rolls back on failure.
  Future<bool> toggleItemBought(String itemId) async {
    final activeListId = getActiveListId();
    if (activeListId == null) {
      return _failListMissing();
    }
    return toggleItemBoughtIn(activeListId, itemId);
  }

  /// [toggleItemBought] on [listId], whichever list is active.
  Future<bool> toggleItemBoughtIn(String listId, String itemId) async {
    // Find the item in local state
    final listIndex = lists.indexWhere((list) => list.id == listId);
    if (listIndex == -1) {
      return _failListMissing();
    }

    final itemIndex = lists[listIndex].items.indexWhere(
      (item) => item.id == itemId,
    );
    if (itemIndex == -1) {
      // Deliberately NO reason: the list is right there on screen, so
      // "Lista hittades inte" would be a fresh lie. Only the row is stale —
      // another member removed it between build and tap — and the view's
      // cause-neutral fallback is the honest thing to show.
      return false;
    }

    final list = lists[listIndex];
    final currentItem = list.items[itemIndex];
    final updatedItem = currentItem.copyWith(bought: !currentItem.bought);

    // OPTIMISTIC UPDATE: Apply state change immediately for instant UI feedback
    final updatedItems = List<UnifiedShoppingItem>.from(lists[listIndex].items);
    updatedItems[itemIndex] = updatedItem;
    lists[listIndex] = lists[listIndex].copyWith(items: updatedItems);
    notifyListeners();

    // BACKGROUND SYNC: Atomic update to Firebase
    try {
      await repository.updateItem(listId, updatedItem, knownList: list);
      return true;
    } catch (e) {
      // ROLLBACK: Revert to original state on failure. BUT-1696: say why —
      // an un-ticking checkbox with no message is the shared-list bug report
      // this ticket exists for.
      _report(e, listId);
      // Re-find the list rather than reusing the index captured before the
      // await: the collaborative snapshot handler rebuilds `lists` while the
      // write is in flight, so that index can point at a different list by now
      // — or past the end of a shorter one.
      final listIdx = lists.indexWhere((list) => list.id == listId);
      if (listIdx >= 0) {
        final rollbackItems = List<UnifiedShoppingItem>.from(
          lists[listIdx].items,
        );
        final rollbackIndex = rollbackItems.indexWhere(
          (item) => item.id == itemId,
        );
        if (rollbackIndex != -1) {
          rollbackItems[rollbackIndex] = currentItem;
          lists[listIdx] = lists[listIdx].copyWith(items: rollbackItems);
        }
      }
      notifyListeners();
      return false;
    }
  }

  /// Attempt to auto-categorize: user override → ingredient lookup → default
  Future<String> _autoCategorize(String name) async {
    // Check user's per-item category override first
    final prefs = getCategoryPreferences();
    final userOverride = prefs.getUserCategoryOverride(name);
    if (userOverride != null) return userOverride;

    try {
      final lookupService = getLookupService();
      final result = await lookupService.lookupFromRaw([name]);
      if (result.matched.isNotEmpty) {
        return ShoppingCategoryMapper.categoryFromIngredientGroup(
          result.matched.first.group,
        );
      }
    } catch (_) {
      // Silently fall back to default
    }
    return ShoppingCategory.other;
  }

  /// Bulk actions live in [ShoppingBulkItemModule]; the methods below hand
  /// over to it.
  Future<bool> clearCompletedItems() => _bulk.clearCompletedItems();

  Future<bool> clearCompletedItemsIn(String listId) =>
      _bulk.clearCompletedItemsIn(listId);

  Future<bool> removeItemsFrom(String listId, List<String> itemIds) =>
      _bulk.removeItemsFrom(listId, itemIds);

  Future<bool> restoreItemsTo(
    String listId,
    List<UnifiedShoppingItem> items,
  ) => _bulk.restoreItemsTo(listId, items);

  Future<bool> uncheckAllItems() => _bulk.uncheckAllItems();

  Future<bool> uncheckAllItemsIn(String listId) =>
      _bulk.uncheckAllItemsIn(listId);

  Future<bool> addItemsFromRecipe({
    required String recipeId,
    required String recipeName,
    required List<dynamic> items,
  }) async {
    if (items.isEmpty) return true;

    final shoppingItems = items.map((item) {
      if (item is UnifiedShoppingItem) return item;
      return UnifiedShoppingItem(
        name: item.toString(),
        amount: 1,
      );
    }).toList();

    return addItemsBatchToActiveList(shoppingItems);
  }
}
