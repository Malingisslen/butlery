// lib/services/unified/modules/recipe_cache_module.dart

import 'dart:async';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/cache/json_cache_helper.dart';

// Focused modules
import 'package:butlery/services/unified/modules/cache_operations.dart';
import 'package:butlery/services/unified/modules/firebase_sync_manager.dart';
import 'package:butlery/services/unified/modules/debounced_sync_operations.dart';
import 'package:butlery/services/unified/modules/cache_optimization.dart';
import 'package:butlery/services/unified/modules/recipe_library_completion.dart';
import 'package:butlery/core/l10n/app_locale.dart';

/// Comprehensive recipe cache management module providing unified caching functionality with real-time synchronization.
/// This module implements sophisticated recipe caching using facade pattern with focused specialized modules
/// for local storage operations, Firebase synchronization, debounced writes, and cache optimization. It provides
/// comprehensive caching capabilities ensuring optimal performance and data consistency across all recipe
/// operations while maintaining clean separation between different caching concerns.
/// **Facade Pattern Architecture:**
/// This module orchestrates recipe caching through focused specialized modules:
/// - **[CacheOperations]**: Local cache save/load/remove operations with validation and integrity checks
/// - **[FirebaseSyncManager]**: Real-time Firebase synchronization with automatic conflict resolution
/// - **[DebouncedSyncOperations]**: Intelligent debounced Firebase writes with batch processing optimization
/// - **[CacheOptimization]**: Cache cleanup, optimization, and performance monitoring
/// **Single Responsibility Orchestration:**
/// This module exclusively coordinates recipe caching concerns while delegating specific functionality
/// to focused modules, ensuring clean separation of responsibilities and maintainable architecture
/// for complex caching scenarios and real-time synchronization requirements.
/// **Recipe Caching Features:**
/// - **Local Storage**: High-performance local caching with JSON serialization and integrity validation
/// - **Real-time Sync**: Automatic Firebase synchronization with conflict resolution and offline support
/// - **Debounced Writes**: Intelligent write batching to minimize Firebase operations and improve performance
/// - **Cache Optimization**: Automatic cleanup, memory management, and performance optimization
/// - **Multi-user Support**: User-specific cache isolation with secure data separation
/// **Usage Examples:**
/// ```dart
/// final cacheModule = RecipeCacheModule(
///   cacheHelper: cacheHelper,
///   getCurrentUserId: () => authService.currentUserId,
///   setError: errorHandler,
///   notifyListeners: stateNotifier,
/// );
/// // Initialize and load cached recipes
/// final cachedRecipes = await cacheModule.initializeCache();
/// // Real-time Firebase synchronization
/// await cacheModule.startFirebaseSync();
/// // Cache recipe with debounced sync
/// await cacheModule.saveRecipeToCache(recipe);
/// cacheModule.scheduleSyncForRecipe(recipe.id);
/// // Cache statistics and monitoring
/// final stats = await cacheModule.getCacheStatistics();
/// ```
class RecipeCacheModule {
  final JsonCacheHelper _cacheHelper;
  final String? Function() _getCurrentUserId;
  final void Function(String) _setError;
  final void Function() _notifyListeners;

  /// BUG-003: Callback for direct recipe updates
  final void Function(Recipe recipe)? _onRecipeUpdated;

  /// Many recipes at once, so the list on screen is rebuilt once for them all.
  final void Function(List<Recipe> recipes)? _onRecipesLoaded;

  /// BUG-003: Callback for direct recipe removals
  final void Function(String recipeId)? _onRecipeRemoved;

  /// Whether the offline queue holds a write of the recipe the server has
  /// not confirmed (BUT-2162).
  final Future<bool> Function(String recipeId)? _hasUnsentWrite;
  final Future<Recipe?> Function(String recipeId)? _readRecipe;

  /// Firestore sync metadata — whether local writes are pending server confirmation
  bool _hasPendingWrites = false;

  /// Firestore sync metadata — whether data came from local cache (offline)
  bool _isFromCache = false;

  /// Sync subscriptions (delegated to FirebaseSyncManager)
  final Map<String, StreamSubscription> _syncSubscriptions = {};
  RecipeLibraryCompletion? _completion;

  /// BUT-382: Track which user has active sync to prevent redundant restarts
  String? _activeSyncUserId;

  /// Pending sync items (delegated to DebouncedSyncOperations)
  final Set<String> _pendingSyncIds = {};

  /// Sync debounce timer
  Timer? _syncDebounceTimer;
  static const Duration _syncDebounce = Duration(seconds: 2);

  /// Cache cleanup timer (delegated to CacheOptimization)
  Timer? _cacheCleanupTimer;
  static const Duration _cacheCleanupInterval = Duration(hours: 24);

  RecipeCacheModule({
    required JsonCacheHelper cacheHelper,
    required String? Function() getCurrentUserId,
    required void Function(String) setError,
    required void Function() notifyListeners,
    void Function(Recipe recipe)? onRecipeUpdated,
    void Function(List<Recipe> recipes)? onRecipesLoaded,
    void Function(String recipeId)? onRecipeRemoved,
    Future<bool> Function(String recipeId)? hasUnsentWrite,
    Future<Recipe?> Function(String recipeId)? readRecipe,
  }) : _hasUnsentWrite = hasUnsentWrite,
       _readRecipe = readRecipe,
       _cacheHelper = cacheHelper,
       _getCurrentUserId = getCurrentUserId,
       _setError = setError,
       _notifyListeners = notifyListeners,
       _onRecipeUpdated = onRecipeUpdated,
       _onRecipesLoaded = onRecipesLoaded,
       _onRecipeRemoved = onRecipeRemoved {
    // Set current user for cache helper
    _cacheHelper.setCurrentUser(_getCurrentUserId());

    // Start periodic cache cleanup
    _startCacheCleanup();
  }

  /// Initialize cache and load cached recipes
  Future<List<Recipe>> initializeCache() async {
    return CacheOperations.initializeCache(
      cacheHelper: _cacheHelper,
      currentUserId: _getCurrentUserId(),
      setError: _setError,
    );
  }

  /// Save recipe to local cache
  Future<void> saveRecipeToCache(Recipe recipe) async {
    await CacheOperations.saveRecipeToCache(
      cacheHelper: _cacheHelper,
      recipe: recipe,
    );
  }

  /// Load recipe from cache by ID
  Future<Recipe?> loadRecipeFromCache(String recipeId) async {
    return CacheOperations.loadRecipeFromCache(
      cacheHelper: _cacheHelper,
      recipeId: recipeId,
    );
  }

  /// Remove recipe from cache
  Future<void> removeRecipeFromCache(String recipeId) async {
    return CacheOperations.removeRecipeFromCache(
      cacheHelper: _cacheHelper,
      recipeId: recipeId,
    );
  }

  /// Get cached recipe count
  Future<int> getCachedRecipeCount() async {
    return CacheOperations.getCachedRecipeCount(_cacheHelper);
  }

  /// Clear all cached recipes
  Future<void> clearCache() async {
    return CacheOperations.clearCache(_cacheHelper);
  }

  /// Start Firebase synchronization for user's recipes.
  ///
  /// BUT-382: Guards against redundant sync starts. If sync is already active
  /// for the current user, this is a no-op. Use [forceRestartFirebaseSync] when
  /// a fresh sync is explicitly needed (e.g. manual refresh).
  Future<void> startFirebaseSync({bool force = false}) async {
    final currentUserId = _getCurrentUserId();
    if (currentUserId == null) {
      AppLogger.warning('Cannot start Firebase sync: No authenticated user');
      return;
    }

    // BUT-382: Skip if sync is already running for this user
    if (!force &&
        _activeSyncUserId == currentUserId &&
        _syncSubscriptions.isNotEmpty) {
      AppLogger.debug(
        '⏭️ Firebase sync already active for user, skipping redundant start',
      );
      return;
    }

    try {
      AppLogger.info('🔄 Starting Firebase sync...');

      // Stop any existing sync
      await stopFirebaseSync();

      final completion = RecipeLibraryCompletion(
        userId: currentUserId,
        getCurrentUserId: _getCurrentUserId,
        cache: _cacheHelper,
        hasUnsentWrite: _hasUnsentWrite,
        onLoaded: (recipes) => _onRecipesLoaded == null
            ? _notifyListeners()
            : _onRecipesLoaded(recipes),
      );
      _completion?.cancel();
      _completion = completion;

      // Start sync using FirebaseSyncManager
      final subscriptions = await FirebaseSyncManager.startFirebaseSync(
        currentUserId: currentUserId,
        onRecipeUpdated: (recipe, source) {
          // Call async method without awaiting (fire-and-forget)
          completion.waitFor(_updateCachedRecipe(recipe, source));
        },
        onRecipeRemoved: (recipeId, source) {
          // Call async method without awaiting (fire-and-forget); the method
          // owns its own error handling so a failed cache delete can't escape.
          _removeCachedRecipe(recipeId, source);
        },
        onSyncError: _handleSyncError,
        onWindow: completion.onWindow,
        onSyncStatusChanged: (hasPendingWrites, isFromCache) {
          if (_hasPendingWrites != hasPendingWrites ||
              _isFromCache != isFromCache) {
            _hasPendingWrites = hasPendingWrites;
            _isFromCache = isFromCache;
            _notifyListeners();
          }
        },
      );

      _syncSubscriptions.addAll(subscriptions);
      _activeSyncUserId = currentUserId;

      AppLogger.success('✅ Firebase sync started');
    } catch (e) {
      AppLogger.error('❌ Error starting Firebase sync: $e');
      _setError(AppLocale.current.errorCouldNotStartSync);
    }
  }

  /// For a caller about to empty the cache from outside: a download still
  /// running would put recipes back and mark the emptied device as complete.
  void stopLibraryCompletion() => _completion?.cancel();

  /// Stop all Firebase synchronization
  Future<void> stopFirebaseSync() async {
    _completion?.cancel();
    _completion = null;
    await FirebaseSyncManager.stopFirebaseSync(
      subscriptions: _syncSubscriptions,
    );
    _activeSyncUserId = null;

    // Cancel sync timer
    _syncDebounceTimer?.cancel();
    _syncDebounceTimer = null;

    // Clear pending sync items
    DebouncedSyncOperations.clearPendingSync(_pendingSyncIds);
  }

  /// Update cached recipe from Firebase change. False when the device does
  /// not have the recipe as it should afterwards.
  Future<bool> _updateCachedRecipe(Recipe recipe, String source) async {
    _completion?.touch(recipe.id);
    // A delivery already past the listener when the account switches would
    // otherwise land in the next account's list and cache.
    final userId = _getCurrentUserId();
    try {
      // BUT-2162: the offline queue holds a newer write of this recipe (or
      // its deletion) than the server has, so the server's copy would undo
      // the user's change on screen until the queue sends it.
      if (await _hasUnsentWrite?.call(recipe.id) ?? false) {
        AppLogger.debug('Recipe from $source kept local (unsent write)');
        return true;
      }

      if (_getCurrentUserId() != userId) return false;

      // Save to cache using CacheOperations
      final saved = await CacheOperations.saveRecipeToCache(
        cacheHelper: _cacheHelper,
        recipe: recipe,
      );
      if (_getCurrentUserId() != userId) return false;

      // BUG-003: Call direct update callback
      _onRecipeUpdated?.call(recipe);

      // BUT-1252: When a direct callback handled the update, it already
      // mutated _recipes AND notified — notifying again here would double-fire.
      if (_onRecipeUpdated == null) {
        _notifyListeners();
      }

      AppLogger.debug('Recipe updated from $source: ${recipe.title}');
      return saved;
    } catch (e) {
      AppLogger.error('Error updating cached recipe: $e');
      return false;
    }
  }

  /// The queue has sent a write or deletion of the recipe. While it waited,
  /// the screen took none of the server's copies of it, so the server's copy
  /// is read once now. Nothing happens while another write of it waits.
  Future<void> refreshAfterQueueSend(String recipeId) async {
    final read = _readRecipe;
    if (read == null) return;
    try {
      if (await _hasUnsentWrite?.call(recipeId) ?? false) return;
      final recipe = await read(recipeId);
      if (recipe == null) {
        await _removeCachedRecipe(recipeId, 'offline queue');
      } else {
        await _updateCachedRecipe(recipe, 'offline queue');
      }
    } catch (e) {
      AppLogger.warning('Could not refresh recipe after queue send: $e');
    }
  }

  Future<void> dropDiscardedRecipe(String recipeId) =>
      _removeCachedRecipe(recipeId, 'offline queue');

  /// Remove cached recipe from Firebase change
  Future<void> _removeCachedRecipe(String recipeId, String source) async {
    _completion?.touch(recipeId);
    final userId = _getCurrentUserId();
    try {
      // Await the cache delete so a failure (CacheOperations rethrows) is
      // caught here instead of escaping as an unhandled async exception, and
      // so the callback/notify below only fire after the delete settles.
      await removeRecipeFromCache(recipeId);
      if (_getCurrentUserId() != userId) return;

      // BUG-003: Call direct removal callback
      _onRecipeRemoved?.call(recipeId);

      // BUT-1252: see _updateCachedRecipe — skip the redundant notify when the
      // direct removal callback already notified.
      if (_onRecipeRemoved == null) {
        _notifyListeners();
      }

      AppLogger.debug('Recipe removed from $source cache: $recipeId');
    } catch (e) {
      AppLogger.error('Error removing cached recipe: $e');
    }
  }

  /// BUT-1256: Test seam exposing the sync→cache update path so the
  /// direct-callback single-notify contract (BUT-1252) can be verified without
  /// a live Firestore stream. Drives the exact code FirebaseSyncManager invokes
  /// on a recipe add/modify.
  @visibleForTesting
  Future<void> debugApplyRecipeUpdate(Recipe recipe, {String source = 'test'}) {
    return _updateCachedRecipe(recipe, source);
  }

  /// BUT-1256: Test seam for the sync→cache removal path. See
  /// [debugApplyRecipeUpdate].
  @visibleForTesting
  Future<void> debugApplyRecipeRemoval(
    String recipeId, {
    String source = 'test',
  }) {
    return _removeCachedRecipe(recipeId, source);
  }

  /// Handle sync errors
  void _handleSyncError(String syncType, dynamic error) {
    AppLogger.error('$syncType sync error: $error');
    _setError(AppLocale.current.errorSyncErrorFor(syncType));
  }

  /// Schedule recipe for sync to Firebase (debounced)
  void scheduleSyncForRecipe(String recipeId) {
    DebouncedSyncOperations.scheduleSyncForRecipe(
      recipeId: recipeId,
      pendingSyncIds: _pendingSyncIds,
      getSyncTimer: () => _syncDebounceTimer,
      setSyncTimer: (timer) => _syncDebounceTimer = timer,
      syncDebounce: _syncDebounce,
      onSyncPending: _syncPendingRecipes,
    );
  }

  /// Sync all pending recipes to Firebase
  Future<void> _syncPendingRecipes() async {
    await DebouncedSyncOperations.syncPendingRecipes(
      pendingSyncIds: _pendingSyncIds,
      recipeLoader: loadRecipeFromCache,
      currentUserId: _getCurrentUserId(),
    );
  }

  /// Start periodic cache cleanup
  void _startCacheCleanup() {
    _cacheCleanupTimer = CacheOptimization.startPeriodicCleanup(
      cleanupInterval: _cacheCleanupInterval,
      cacheHelper: _cacheHelper,
      getCurrentUserId: _getCurrentUserId,
    );
  }

  /// Get cache statistics
  Future<Map<String, dynamic>> getCacheStatistics() async {
    try {
      final baseStats = await CacheOperations.validateCacheIntegrity(
        _cacheHelper,
      );
      final syncStats = DebouncedSyncOperations.getPendingSyncStatus(
        _pendingSyncIds,
      );
      final syncManagerStats = FirebaseSyncManager.getSyncStatus(
        subscriptions: _syncSubscriptions,
        currentUserId: _getCurrentUserId(),
      );

      return {
        ...baseStats,
        ...syncStats,
        'active_sync_subscriptions': syncManagerStats['subscriptionCount'],
        'is_syncing': syncManagerStats['isSyncing'],
      };
    } catch (e) {
      AppLogger.error('Error getting cache statistics: $e');
      return <String, dynamic>{};
    }
  }

  /// Handle user authentication state changes
  void onAuthStateChanged(String? userId) {
    try {
      if (userId == null) {
        // Started before the user is dropped: the clear is scoped by the id
        // the helper still holds.
        stopFirebaseSync();
        unawaited(clearCache().catchError((Object _) {}));
        _cacheHelper.setCurrentUser(null);
        AppLogger.info('User logged out - cache cleared');
      } else {
        _cacheHelper.setCurrentUser(userId);
        // User logged in - start sync
        startFirebaseSync();
        AppLogger.info('User logged in - sync started');
      }
    } catch (e) {
      AppLogger.error('Error handling auth state change: $e');
    }
  }

  /// Dispose of all resources
  Future<void> dispose() async {
    try {
      // Stop Firebase sync
      await stopFirebaseSync();

      // Cancel cache cleanup timer
      CacheOptimization.stopPeriodicCleanup(_cacheCleanupTimer);
      _cacheCleanupTimer = null;

      AppLogger.info('Recipe cache module disposed');
    } catch (e) {
      AppLogger.error('Error disposing cache module: $e');
    }
  }

  /// Get sync status for debugging
  Map<String, dynamic> getSyncStatus() {
    return FirebaseSyncManager.getSyncStatus(
      subscriptions: _syncSubscriptions,
      currentUserId: _getCurrentUserId(),
    );
  }

  /// Whether local writes are pending server confirmation.
  bool get hasPendingWrites => _hasPendingWrites;

  /// Whether data came from local cache (device is offline).
  bool get isFromCache => _isFromCache;

  /// Check if currently syncing
  bool get isSyncing => FirebaseSyncManager.isSyncing(_syncSubscriptions);

  /// Check if has pending syncs
  bool get hasPendingSync => _pendingSyncIds.isNotEmpty;

  /// Get pending sync count
  int get pendingSyncCount => _pendingSyncIds.length;
}
