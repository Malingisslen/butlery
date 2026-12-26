import 'dart:async' show unawaited;
import 'dart:math' show Random;
import 'package:butlery/repositories/firebase/queued_write.dart';
import 'package:butlery/repositories/interfaces/category_preferences_repository.dart';
import 'package:butlery/models/category_preferences.dart';
import 'package:butlery/models/category_preferences_change.dart';
import 'package:butlery/models/list_category_order.dart';
import 'package:butlery/models/shopping_store.dart';
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/logger.dart';

/// Manages per-user category preferences: item→category overrides and category ordering.
class ShoppingCategoryPreferencesModule {
  static final Random _random = Random();

  final CategoryPreferencesRepository _repository;

  /// What is shown: [_saved] with every change in [_waiting] on top.
  CategoryPreferences? _preferences;
  CategoryPreferences? _saved;

  /// Changes the server has not answered yet, oldest first.
  final List<CategoryPreferencesChange> _waiting = [];

  /// Stores of the old list that a saved change left out, or wrote with an
  /// order, because of an earlier change that was then refused.
  final Set<String> _storesToPutBack = {};

  /// What is shown, and what the server has as far as this phone knows.
  final Map<String, ListCategoryOrder> _listOrders = {};
  final Map<String, ListCategoryOrder> _savedListOrders = {};

  ShoppingCategoryPreferencesModule({
    required CategoryPreferencesRepository repository,
    void Function()? onLateRefusal,
  }) : _repository = repository,
       _onLateRefusal = onLateRefusal;

  /// A change the caller was told is queued has been taken back.
  final void Function()? _onLateRefusal;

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
      // A read made now includes the waiting changes, and one of them can still
      // be refused. It can also lack a store that is to be put back.
      if (_waiting.isNotEmpty || _storesToPutBack.isNotEmpty) return;
      _saved = loaded ?? CategoryPreferences();
      _showChanges();
    } catch (e, st) {
      AppLogger.error('Category preferences not loaded: $e', st);
    } finally {
      if (generation == _generation) _loading = null;
    }
  }

  /// False when this read fails too.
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
    try {
      await _write(
        CategoryPreferencesChange(
          itemCategoryOverrides: {normalized: category},
        ),
      );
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
      // The clock alone is not unique: two adds can fall in one tick.
      id:
          'store_${clock.now().microsecondsSinceEpoch}_'
          '${_random.nextInt(0x7fffffff)}',
      name: trimmed.length > ShoppingStore.maxNameLength
          ? trimmed.substring(0, ShoppingStore.maxNameLength)
          : trimmed,
    );
    final saved = await _saveStores(
      CategoryPreferencesChange(
        addedStore: store,
        activeStoreByList: {?listId: store.id},
      ),
    );
    return saved ? store : null;
  }

  /// False when it could not be saved; the store is then still there.
  Future<bool> deleteStore(String storeId) async {
    if (!isLoaded && !await _loadAgain()) return false;
    return _saveStores(
      CategoryPreferencesChange(
        removedStoreId: storeId,
        activeStoreByList: {
          for (final MapEntry(:key, :value)
              in _preferences!.activeStoreByList.entries)
            if (value == storeId) key: '',
        },
      ),
    );
  }

  /// Picks [storeId] for [listId]; null means no store. False when it could not
  /// be saved.
  Future<bool> setActiveStore(String listId, String? storeId) async {
    if (!isLoaded && !await _loadAgain()) return false;
    return _saveStores(
      CategoryPreferencesChange(
        activeStoreByList: {listId: storeId.orEmpty()},
      ),
    );
  }

  /// False when it could not be saved.
  Future<bool> saveStoreCategoryOrder(
    String storeId,
    List<String> order,
  ) async {
    if (!isLoaded && !await _loadAgain()) return false;
    return _saveStores(
      CategoryPreferencesChange(
        storeOrder: (storeId: storeId, order: order),
      ),
    );
  }

  Future<bool> _saveStores(CategoryPreferencesChange change) async {
    try {
      await _awaitOrQueue(
        _write(_withOldStores(change)),
        what: 'shopping stores',
      );
      return true;
    } catch (e, st) {
      AppLogger.error('Failed to save shopping stores: $e', st);
      return false;
    }
  }

  /// The stores of an old list go along until one such write is confirmed: the
  /// first can be refused. They go as shown, so that what is waiting is kept,
  /// but a store still waiting to be added is not theirs to bring. What was
  /// waiting and is refused is put right by [_putBackStores].
  CategoryPreferencesChange _withOldStores(CategoryPreferencesChange change) {
    if (!_saved!.storesInOldList) return change;
    final old = {for (final store in _saved!.stores) store.id};
    return change.carryingOldStores([
      for (final store in stores)
        if (old.contains(store.id)) store,
    ]);
  }

  Future<void> _awaitOrQueue(Future<void> write, {required String what}) {
    final generation = _generation;
    return awaitOrLeaveQueued(
      write,
      what: what,
      onLateRefusal: (e, st) {
        AppLogger.error('Queued write refused when sent: $what: $e', st);
        if (generation == _generation) _onLateRefusal?.call();
      },
    );
  }

  /// Shows [change] at once and takes it back when it is refused, however late
  /// the answer comes. Settles with the server's answer.
  Future<void> _write(CategoryPreferencesChange change) async {
    final generation = _generation;
    _waiting.add(change);
    _showChanges();
    var saved = false;
    try {
      await _repository.savePreferences(change);
      saved = true;
    } finally {
      // After a sign-out these are the next account's.
      if (generation == _generation) {
        _waiting.remove(change);
        if (saved) {
          _noteStoresToPutBack(change, _saved!);
          _saved = change.applyTo(_saved!);
        }
        _showChanges();
        if (_waiting.isEmpty) unawaited(_putBackStores());
      }
    }
  }

  void _noteStoresToPutBack(
    CategoryPreferencesChange change,
    CategoryPreferences before,
  ) {
    final carried = change.carriedStores;
    if (carried == null) return;
    for (final store in before.stores) {
      if (store.id == change.removedStoreId) continue;
      final sent = carried.where((s) => s.id == store.id).firstOrNull;
      final wrong = sent == null
          ? before.storesInOldList
          : store.id != change.storeOrder?.storeId &&
                !listEquals(sent.categoryOrder, store.categoryOrder);
      if (wrong) _storesToPutBack.add(store.id);
    }
  }

  /// Only once nothing waits: a waiting change can still remove the store.
  Future<void> _putBackStores() async {
    final generation = _generation;
    final missing = [
      for (final store in stores)
        if (_storesToPutBack.contains(store.id)) store,
    ];
    try {
      if (missing.isNotEmpty) {
        await _repository.savePreferences(
          CategoryPreferencesChange(carriedStores: missing),
        );
      }
      if (generation == _generation) _storesToPutBack.clear();
    } catch (e, st) {
      // Tried again after the next change.
      AppLogger.error('Failed to put shopping stores back: $e', st);
    }
  }

  void _showChanges() {
    _preferences = _waiting.fold<CategoryPreferences>(
      _saved!,
      (shown, change) => change.applyTo(shown),
    );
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
    try {
      await _awaitOrQueue(
        _writeListOrder(
          listId,
          listOrder,
          () => _repository.saveListCategoryOrder(listOrder),
        ),
        what: 'list category order',
      );
      return true;
    } catch (e, st) {
      AppLogger.error('Failed to save list category order: $e', st);
      return false;
    }
  }

  /// As [_write], for the order [listId] has of its own; null is none.
  Future<void> _writeListOrder(
    String listId,
    ListCategoryOrder? order,
    Future<void> Function() write,
  ) async {
    final generation = _generation;
    _put(_listOrders, listId, order);
    try {
      await write();
      if (generation == _generation) _put(_savedListOrders, listId, order);
    } catch (_) {
      // A later change, or a sign-out, already replaced this one.
      if (generation == _generation && identical(_listOrders[listId], order)) {
        _put(_listOrders, listId, _savedListOrders[listId]);
      }
      rethrow;
    }
  }

  static void _put(
    Map<String, ListCategoryOrder> orders,
    String listId,
    ListCategoryOrder? order,
  ) {
    if (order == null) {
      orders.remove(listId);
    } else {
      orders[listId] = order;
    }
  }

  /// Save user's default category order
  Future<void> saveDefaultCategoryOrder(List<String> order) async {
    if (!isLoaded && !await _loadAgain()) return;
    try {
      await _write(CategoryPreferencesChange(defaultCategoryOrder: order));
    } catch (e, st) {
      AppLogger.error('Failed to save default category order: $e', st);
    }
  }

  /// Reset a list's category order to the user default; false when it could
  /// not be saved
  Future<bool> resetListCategoryOrder(String listId) async {
    try {
      await _awaitOrQueue(
        _writeListOrder(
          listId,
          null,
          () => _repository.deleteListCategoryOrder(listId),
        ),
        what: 'list category order reset',
      );
      return true;
    } catch (e, st) {
      AppLogger.error('Failed to reset list category order: $e', st);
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
      if (order != null) _savedListOrders.putIfAbsent(listId, () => order);
      return _listOrders[listId]!.categoryOrder;
    }
    if (order != null) {
      _listOrders[listId] = order;
      _savedListOrders[listId] = order;
      return order.categoryOrder;
    }
    return getEffectiveCategoryOrder(listId);
  }

  void reset() {
    _generation++;
    _loading = null;
    _preferences = null;
    _saved = null;
    _waiting.clear();
    _storesToPutBack.clear();
    _listOrders.clear();
    _savedListOrders.clear();
  }
}
