// lib/services/unified/modules/shopping_initialization_module.dart

import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/shopping_repository.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/core/cache/json_cache_helper.dart';
import 'package:butlery/core/utils/logger.dart';

/// Shopping service initialization module for loading lists and restoring active list.
class ShoppingInitializationModule {
  final AuthRepository authRepository;
  final ShoppingRepository shoppingRepository;
  final JsonCacheHelper Function() getCacheHelper;
  final List<UnifiedShoppingList> lists;
  final String? Function() getActiveListId;
  final void Function(String?) setActiveListId;
  final void Function() notifyListeners;
  final Future<void> Function() saveActiveListId;
  final Future<void> Function() connectShared;

  bool _isInitialized = false;

  // Bumped by [reset]. A load started under an older value belongs to an
  // account that has since signed out, so what it brings back is dropped.
  int _generation = 0;

  ShoppingInitializationModule({
    required this.authRepository,
    required this.shoppingRepository,
    required this.getCacheHelper,
    required this.lists,
    required this.getActiveListId,
    required this.setActiveListId,
    required this.notifyListeners,
    required this.saveActiveListId,
    required this.connectShared,
  });

  bool get isInitialized => _isInitialized;

  /// Called when the account signs out: lets the next account load afresh and
  /// makes any load still waiting on Firestore discard its answer.
  void reset() {
    _generation++;
    _pending.clear();
    _isInitialized = false;
  }

  /// True while the load that captured [generation] still belongs to the
  /// signed-in account.
  bool isCurrent(int generation) => generation == _generation;

  int get generation => _generation;

  final _pending = <String, Future<bool>>{};

  /// An outstanding read never crosses logout or a refresh of the header.
  Future<bool> ensureRows(String id) {
    final list = lists.where((l) => l.id == id).firstOrNull;
    if (list == null || list.rowsLoaded) return Future.value(list != null);
    final reading = _pending[id];
    if (reading != null) return reading;
    final generation = _generation;
    late final Future<bool> result;
    result = _readRows(list, generation).whenComplete(() {
      if (identical(_pending[id], result)) _pending.remove(id);
    });
    return _pending[id] = result;
  }

  Future<bool> _readRows(UnifiedShoppingList header, int generation) async {
    try {
      final rows = await (shoppingRepository as ShoppingListOpening)
          .readPersonalItems(header.id);
      if (!isCurrent(generation)) return false;
      final index = lists.indexWhere((l) => identical(l, header));
      if (index < 0) return false;
      lists[index] = header.copyWith(
        items: rows,
        rowsLoaded: true,
        updatedAt: header.updatedAt,
      );
      return true;
    } catch (e) {
      AppLogger.error('Could not load shopping rows', e);
      return false;
    }
  }

  Future<void> _open(List<UnifiedShoppingList> headers, int generation) async {
    // Every linked week participates in reconciliation, even when closed.
    // Wait for the first membership snapshot before restoring the saved id.
    await connectShared();
    if (!isCurrent(generation)) return;
    lists.removeWhere((l) => !l.isCollaborative);
    lists.addAll(headers);
    lists.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    String? saved;
    if (getActiveListId() == null) {
      try {
        saved = await getCacheHelper().loadActiveId('active_list_id');
      } catch (e) {
        AppLogger.warning('Cannot read the last shopping selection: $e');
      }
    }
    if (!isCurrent(generation)) return;
    final id = getActiveListId() ?? saved;
    final selected =
        lists.where((l) => l.id == id).firstOrNull ?? lists.firstOrNull;
    final requiredRows = <String>{
      for (final list in headers)
        if (list.generatedForWeek != null) list.id,
      if (selected != null) selected.id,
    };
    final loaded = await Future.wait(requiredRows.map(ensureRows));
    if (!isCurrent(generation)) return;
    if (loaded.contains(false)) {
      lists.removeWhere((list) => !list.rowsLoaded);
      throw StateError('Shopping rows unavailable');
    }
    if (getActiveListId() == null &&
        selected != null &&
        lists.any((l) => l.id == selected.id)) {
      setActiveListId(selected.id);
      if (selected.id != saved) await saveActiveListId();
    }
  }

  Future<void> initialize() async {
    // Early return if already initialized to prevent clearing local state
    // This fixes race condition when navigating after adding items
    if (_isInitialized) {
      AppLogger.info(
        'Shopping service already initialized, skipping reload',
        'ShoppingService',
      );
      return;
    }

    try {
      AppLogger.info('Initializing shopping service...', 'ShoppingService');
      AppLogger.info(
        'Authentication status: ${authRepository.currentUser != null ? "✅ Authenticated" : "❌ Not authenticated"}',
        'ShoppingService',
      );

      // Set user for cache helper
      final currentUser = authRepository.currentUser;
      if (currentUser != null) {
        getCacheHelper().setCurrentUser(currentUser.uid);
      }

      final generation = _generation;
      final source = shoppingRepository;
      final headers = source is ShoppingListOpening
          ? (source as ShoppingListOpening).readPersonalHeaders()
          : null;
      if (headers == null) {
        await loadLists();
        if (!isCurrent(generation)) return;
        await _restoreActiveList();
      } else {
        final personal = await headers;
        if (!isCurrent(generation)) return;
        await _open(personal, generation);
      }
      if (!isCurrent(generation)) return;
      _isInitialized = true;
    } catch (e) {
      _isInitialized = false;
      rethrow;
    }
  }

  Future<void> loadLists() async {
    try {
      // Use shoppingRepository which includes both personal AND collaborative lists
      final generation = _generation;
      final loadedLists = await shoppingRepository.readAll();
      if (!isCurrent(generation)) return;
      lists.clear();
      lists.addAll(loadedLists);

      lists.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
      AppLogger.info(
        'Sorted ${loadedLists.length} shopping lists alphabetically',
      );

      notifyListeners();
      AppLogger.success(
        '✅ Loaded ${loadedLists.length} shopping lists (personal + collaborative)',
      );
    } catch (e) {
      AppLogger.error('Failed to load shopping lists: $e');
      // Log error but don't rethrow to allow app to continue with empty lists
    }
  }

  /// Restore the last active list ID from cache, with smart fallback to first available list
  /// Respects already-set active list to prevent overwriting during navigation
  Future<void> _restoreActiveList() async {
    try {
      // Check if active list is already set (e.g., from setActiveList during navigation)
      if (getActiveListId() != null) {
        AppLogger.info(
          'Active list already set to ${getActiveListId()}, skipping restoration to preserve navigation choice',
          'ShoppingService',
        );
        return;
      }

      // Try to load saved active list ID only if no active list is currently set
      const activeListKey = 'active_list_id';
      final generation = _generation;
      final savedActiveListId = await getCacheHelper().loadActiveId(
        activeListKey,
      );
      if (!isCurrent(generation)) return;

      if (savedActiveListId != null &&
          lists.any((list) => list.id == savedActiveListId)) {
        // Saved list still exists, restore it
        setActiveListId(savedActiveListId);
        AppLogger.info(
          '✅ Restored active list from cache: $savedActiveListId',
          'ShoppingService',
        );
      } else if (lists.isNotEmpty) {
        // No saved list or it no longer exists, auto-select first list as fallback
        final firstList = lists.first;
        setActiveListId(firstList.id);

        // Save the fallback selection for next time
        await saveActiveListId();
        AppLogger.info(
          '✅ Auto-selected first list as active fallback: ${firstList.id} (${firstList.name})',
          'ShoppingService',
        );
      } else {
        // No lists available
        setActiveListId(null);
        AppLogger.info(
          'ℹ️  No lists available - activeListId set to null',
          'ShoppingService',
        );
      }

      notifyListeners();
    } catch (e) {
      AppLogger.error('Failed to restore active list: $e', 'ShoppingService');
      // Don't rethrow - continue with null active list
    }
  }
}
