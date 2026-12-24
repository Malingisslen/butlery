import 'dart:async' show unawaited;
import 'package:butlery/repositories/firebase/queued_write.dart';
import 'package:butlery/repositories/interfaces/category_preferences_repository.dart';
import 'package:butlery/models/category_preferences.dart';
import 'package:butlery/models/list_category_order.dart';
import 'package:butlery/models/shopping_store.dart';
import 'package:clock/clock.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/logger.dart';

/// Manages per-user category preferences: item→category overrides and category ordering.
class ShoppingCategoryPreferencesModule {
  final CategoryPreferencesRepository _repository;

  CategoryPreferences? _preferences;
  final Map<String, ListCategoryOrder> _listOrders = {};

  ShoppingCategoryPreferencesModule({
    required CategoryPreferencesRepository repository,
  }) : _repository = repository;

  bool get isLoaded => _preferences != null;

  // Bumped by [reset]; a load that finishes after a sign-out must not put the
  // previous account's preferences back.
  int _generation = 0;

  Future<void>? _loading;

  /// Never throws: after a failed read [isLoaded] is false.
  Future<void> load() => _loading ??= _load(_generation);

  Future<void> _load(int generation) async {
    try {
      final loaded = await _repository.getPreferences();
      if (generation != _generation) return;
      _preferences = loaded ?? CategoryPreferences();
    } catch (e, st) {
      AppLogger.error('Category preferences not loaded: $e', st);
    } finally {
      if (generation == _generation) _loading = null;
    }
  }

  /// Every save below writes the whole document, so none may start from
  /// preferences that were never read. False when this read fails too.
  Future<bool> _loadAgain() async {
    final generation = _generation;
    await load();
    return generation == _generation && isLoaded;
  }

  /// Get the user's category override for an item, or null if none exists
  String? getUserCategoryOverride(String itemName) {
    if (_preferences == null) return null;
    final normalized = CategoryPreferences.normalizeItemName(itemName);
    return _preferences!.itemCategoryOverrides[normalized];
  }

  /// [item] in the category the user once moved this name to, so a row a
  /// recipe or the menu adds lands where the user's own rows already do.
  UnifiedShoppingItem withUserCategory(UnifiedShoppingItem item) {
    final override = getUserCategoryOverride(item.name);
    return override == null || override == item.category
        ? item
        : item.copyWith(category: override);
  }

  /// Set item→category override for the user and record globally
  Future<void> setItemCategory(String itemName, String category) async {
    if (!isLoaded && !await _loadAgain()) return;
    final normalized = CategoryPreferences.normalizeItemName(itemName);
    final updatedOverrides = Map<String, String>.from(
      _preferences?.itemCategoryOverrides ?? {},
    );
    updatedOverrides[normalized] = category;

    _preferences = (_preferences ?? CategoryPreferences()).copyWith(
      itemCategoryOverrides: updatedOverrides,
    );

    try {
      await _repository.savePreferences(_preferences!);
      unawaited(_repository.recordGlobalOverride(itemName, category));
    } catch (e, st) {
      AppLogger.error('Failed to save item category override: $e', st);
    }
  }

  /// Get effective category order for a list (store → list → user default → hardcoded)
  List<String> getEffectiveCategoryOrder(String? listId) {
    final store = activeStoreFor(listId);
    if (store != null && store.categoryOrder.isNotEmpty) {
      return store.categoryOrder;
    }
    if (listId != null && _listOrders.containsKey(listId)) {
      return _listOrders[listId]!.categoryOrder;
    }
    if (_preferences != null && _preferences!.defaultCategoryOrder.isNotEmpty) {
      return _preferences!.defaultCategoryOrder;
    }
    return ShoppingCategory.defaultStoreOrder;
  }

  List<ShoppingStore> get stores => _preferences?.stores ?? const [];

  /// The store the user picked for [listId], or null (personal, per list).
  ShoppingStore? activeStoreFor(String? listId) {
    if (listId == null) return null;
    final id = _preferences?.activeStoreByList[listId];
    if (id == null || id.isEmpty) return null;
    return stores.where((s) => s.id == id).firstOrNull;
  }

  /// Adds a store named [name] and picks it for [listId], if given; null when
  /// the name is blank, the user is at [ShoppingStore.maxStores], or the
  /// stores could not be read or saved.
  Future<ShoppingStore?> addStore(String name, {String? listId}) async {
    if (!isLoaded && !await _loadAgain()) return null;
    final trimmed = name.trim();
    if (trimmed.isEmpty || stores.length >= ShoppingStore.maxStores) {
      return null;
    }
    final store = ShoppingStore(
      id: 'store_${clock.now().microsecondsSinceEpoch}',
      name: trimmed.length > ShoppingStore.maxNameLength
          ? trimmed.substring(0, ShoppingStore.maxNameLength)
          : trimmed,
    );
    final saved = await _saveStores(
      [...stores, store],
      activeStoreByList: listId == null
          ? null
          : {..._preferences!.activeStoreByList, listId: store.id},
    );
    return saved ? store : null;
  }

  /// False when it could not be saved; the store is then still there.
  Future<bool> deleteStore(String storeId) async {
    if (!isLoaded && !await _loadAgain()) return false;
    final active = Map<String, String>.from(
      _preferences?.activeStoreByList ?? {},
    )..updateAll((_, id) => id == storeId ? '' : id);
    return _saveStores(
      stores.where((s) => s.id != storeId).toList(),
      activeStoreByList: active,
    );
  }

  /// Picks [storeId] for [listId]; null means no store (an empty string is
  /// stored because a merge write cannot remove a map key). False when it could
  /// not be saved.
  Future<bool> setActiveStore(String listId, String? storeId) async {
    if (!isLoaded && !await _loadAgain()) return false;
    final active = Map<String, String>.from(
      _preferences?.activeStoreByList ?? {},
    )..[listId] = storeId.orEmpty();
    return _saveStores(stores, activeStoreByList: active);
  }

  /// False when it could not be saved.
  Future<bool> saveStoreCategoryOrder(
    String storeId,
    List<String> order,
  ) async {
    if (!isLoaded && !await _loadAgain()) return false;
    return _saveStores([
      for (final s in stores)
        s.id == storeId ? s.copyWith(categoryOrder: order) : s,
    ]);
  }

  Future<bool> _saveStores(
    List<ShoppingStore> updated, {
    Map<String, String>? activeStoreByList,
  }) async {
    final before = _preferences;
    final after = (before ?? CategoryPreferences()).copyWith(
      stores: updated,
      activeStoreByList: activeStoreByList,
    );
    _preferences = after;
    try {
      await awaitOrLeaveQueued(
        _repository.savePreferences(after),
        what: 'shopping stores',
      );
      return true;
    } catch (e, st) {
      AppLogger.error('Failed to save shopping stores: $e', st);
      // A later change, or a sign-out, already replaced this one.
      if (identical(_preferences, after)) _preferences = before;
      return false;
    }
  }

  /// Save category order for a specific list; false when it could not be saved
  Future<bool> saveListCategoryOrder(
    String listId,
    List<String> order,
  ) async {
    final listOrder = ListCategoryOrder(
      listId: listId,
      categoryOrder: order,
    );
    final before = _listOrders[listId];
    _listOrders[listId] = listOrder;
    try {
      await awaitOrLeaveQueued(
        _repository.saveListCategoryOrder(listOrder),
        what: 'list category order',
      );
      return true;
    } catch (e, st) {
      AppLogger.error('Failed to save list category order: $e', st);
      if (identical(_listOrders[listId], listOrder)) {
        if (before == null) {
          _listOrders.remove(listId);
        } else {
          _listOrders[listId] = before;
        }
      }
      return false;
    }
  }

  /// Save user's default category order
  Future<void> saveDefaultCategoryOrder(List<String> order) async {
    if (!isLoaded && !await _loadAgain()) return;
    _preferences = (_preferences ?? CategoryPreferences()).copyWith(
      defaultCategoryOrder: order,
    );
    try {
      await _repository.savePreferences(_preferences!);
    } catch (e, st) {
      AppLogger.error('Failed to save default category order: $e', st);
    }
  }

  /// Reset a list's category order to the user default; false when it could
  /// not be saved
  Future<bool> resetListCategoryOrder(String listId) async {
    final generation = _generation;
    final before = _listOrders.remove(listId);
    try {
      await awaitOrLeaveQueued(
        _repository.deleteListCategoryOrder(listId),
        what: 'list category order reset',
      );
      return true;
    } catch (e, st) {
      AppLogger.error('Failed to reset list category order: $e', st);
      if (before != null && generation == _generation) {
        _listOrders.putIfAbsent(listId, () => before);
      }
      return false;
    }
  }

  /// Load list-specific category order (lazy, on demand)
  Future<List<String>> loadListCategoryOrder(String listId) async {
    if (_listOrders.containsKey(listId)) {
      return _listOrders[listId]!.categoryOrder;
    }
    final generation = _generation;
    final order = await _repository.getListCategoryOrder(listId);
    // A read that finishes after a sign-out must not put the previous
    // account's order back.
    if (generation != _generation) return getEffectiveCategoryOrder(listId);
    // An order the user saved while this read was in flight is newer.
    if (_listOrders.containsKey(listId)) {
      return _listOrders[listId]!.categoryOrder;
    }
    if (order != null) {
      _listOrders[listId] = order;
      return order.categoryOrder;
    }
    return getEffectiveCategoryOrder(listId);
  }

  void reset() {
    _generation++;
    _loading = null;
    _preferences = null;
    _listOrders.clear();
  }
}
