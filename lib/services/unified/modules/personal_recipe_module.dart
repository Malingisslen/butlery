// lib/services/unified/modules/personal_recipe_module.dart

import 'package:clock/clock.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:butlery/core/storage/drift/tables/sync_queue.dart';
import 'package:butlery/models/recipe/recipe_ownership.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/recipe_repository.dart';
import 'package:butlery/core/exceptions/repository_exception.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/permission_helper.dart';
import 'package:butlery/core/utils/validation_utils.dart';
import 'package:butlery/core/cache/json_cache_helper.dart';
import 'package:butlery/services/ingredients/ingredient_id_resolver.dart';
import 'package:butlery/services/unified/types/recipe_types.dart';
import 'package:butlery/services/unified/modules/service_adapters/recipe_service_adapter.dart';
import 'package:butlery/core/rate_limiting/rate_limiter.dart';
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:butlery/services/tagging/personal_tag_service.dart';
import 'package:butlery/services/rating/canonical_pool_key.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/realtime_sync_service.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tag_result_choice.dart';
import 'package:butlery/models/tagging/recipe_personal_tag.dart';
import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/utils/text/structured_ingredient_deriver.dart';
import 'package:butlery/models/recipe/recipe_factory.dart';
import 'package:butlery/models/recipe/recipe_serialization.dart';
import 'package:butlery/services/feature_flags/recipe_invitations_gate.dart';
import 'package:butlery/services/recipe/recipe_photo_copier.dart';
import 'package:butlery/models/recipe/recipe_owner_fields.dart';

/// HIGH-10: Recipe sync status of a write this module sent to Firebase
/// itself. A write that went through the offline queue is not tracked here;
/// the queue counts it.
enum RecipeSyncStatus {
  /// Recipe successfully synced to Firebase.
  synced,

  /// The write failed.
  failed,

  /// Recipe is being actively synced.
  syncing,
}

/// Personal recipe CRUD operations module handling recipe creation, updates, import/export, and local storage.
class PersonalRecipeModule {
  final RecipeRepository _recipeRepository;
  final JsonCacheHelper Function() _getCacheHelper;
  final String? Function() _getCurrentUserId;
  final String? Function() _getCurrentUserDisplayName;
  final void Function(String) _setError;
  final void Function() _notifyListeners;
  final RecipeServiceAdapter Function() _getServiceAdapter;
  final TaggingService? _taggingService;
  final IngredientIdResolver? _ingredientIdResolver;
  final PersonalTagService? _personalTagService;
  final FeatureFlagService? Function() _getFeatureFlags;
  final RealtimeSyncService? Function() _getRealtimeSync;
  final FirebaseAuditRepository? Function() _getAuditRepository;

  /// BUT-2162: the offline queue every create, update and delete goes
  /// through when the device has one. Without it (the web, or a device
  /// database that did not open) the write goes to Firebase and is awaited.
  final OfflineService? Function() _getOfflineQueue;
  final RateLimiter _rateLimiter = RateLimiter();

  /// CRIT-7: Callback for notifying UI when tagging fails.
  /// Passes the recipe title so the UI can display a user-friendly message.
  final void Function(String recipeTitle)? _onTaggingFailed;

  /// HIGH-10: Tracks sync status for each recipe by ID.
  final Map<String, RecipeSyncStatus> _syncStatus = {};

  /// HIGH-11: Tracks when each recipe was last successfully synced to Firebase.
  /// Used to verify cache and Firebase are in sync.
  final Map<String, DateTime> _lastSyncedAt = {};

  /// What the server held when a web save lost a revision race (BUT-2401),
  /// until [takeConflictWinner] hands it to the list.
  final Map<String, Recipe> _conflictWinners = {};

  final Future<void> Function(Recipe local, Recipe remote)? _onRevisionConflict;

  final RecipePhotoCopier? Function() _getPhotoCopier;
  final Iterable<Recipe> Function() _getRecipes;
  final RecipeInvitationsGate _invitationsGate;

  /// BUG-003: Stores the last created recipe for direct retrieval.
  /// On web, cache is stubbed so we need direct access to the created recipe.
  Recipe? _lastCreatedRecipe;

  JsonCacheHelper get _cacheHelper => _getCacheHelper();

  /// BUG-003: Gets and clears the last created recipe.
  /// Used by PersonalRecipeCrud to add the recipe to the local list on web
  /// where cache is stubbed and cannot be used.
  Recipe? popLastCreatedRecipe() {
    final recipe = _lastCreatedRecipe;
    _lastCreatedRecipe = null;
    return recipe;
  }

  /// The server's recipe a save that lost a revision race left in place, once.
  Recipe? takeConflictWinner(String recipeId) =>
      _conflictWinners.remove(recipeId);

  /// HIGH-10: Gets the current sync status for a recipe.
  /// Returns [RecipeSyncStatus.synced] if no status is tracked (assumed synced from Firebase).
  RecipeSyncStatus getSyncStatus(String recipeId) =>
      _syncStatus[recipeId] ?? RecipeSyncStatus.synced;

  /// HIGH-11: Gets the timestamp of the last successful sync for a recipe.
  /// Returns null if the recipe has never been synced in this session.
  DateTime? getLastSyncedAt(String recipeId) => _lastSyncedAt[recipeId];

  /// HIGH-11: Checks if a recipe's sync is considered fresh (within threshold).
  /// Useful for detecting stale cache vs Firebase discrepancies.
  bool isSyncFresh(
    String recipeId, {
    Duration threshold = const Duration(minutes: 5),
  }) {
    final lastSync = _lastSyncedAt[recipeId];
    if (lastSync == null) return false;
    return clock.now().difference(lastSync) <= threshold;
  }

  PersonalRecipeModule({
    required RecipeRepository recipeRepository,
    required JsonCacheHelper Function() getCacheHelper,
    required String? Function() getCurrentUserId,
    required String? Function() getCurrentUserDisplayName,
    required void Function(String) setError,
    required void Function() notifyListeners,
    required RecipeServiceAdapter Function() getServiceAdapter,
    required FeatureFlagService? Function() getFeatureFlags,
    required RealtimeSyncService? Function() getRealtimeSync,
    required FirebaseAuditRepository? Function() getAuditRepository,
    TaggingService? taggingService,
    IngredientIdResolver? ingredientIdResolver,
    PersonalTagService? personalTagService,
    void Function(String recipeTitle)? onTaggingFailed,
    OfflineService? Function()? getOfflineQueue,
    Future<void> Function(Recipe local, Recipe remote)? onRevisionConflict,
    RecipePhotoCopier? Function()? getPhotoCopier,
    Iterable<Recipe> Function()? getRecipes,
    RecipeInvitationsGate? invitationsGate,
  }) : _invitationsGate =
           invitationsGate ??
           RecipeInvitationsGate(featureFlags: getFeatureFlags),
       _onRevisionConflict = onRevisionConflict,
       _getPhotoCopier = getPhotoCopier ?? _noPhotoCopier,
       _getRecipes = getRecipes ?? _noRecipes,
       _getOfflineQueue = getOfflineQueue ?? _noOfflineQueue,
       _getFeatureFlags = getFeatureFlags,
       _getRealtimeSync = getRealtimeSync,
       _getAuditRepository = getAuditRepository,
       _recipeRepository = recipeRepository,
       _getCacheHelper = getCacheHelper,
       _getCurrentUserId = getCurrentUserId,
       _getCurrentUserDisplayName = getCurrentUserDisplayName,
       _setError = setError,
       _notifyListeners = notifyListeners,
       _getServiceAdapter = getServiceAdapter,
       _taggingService = taggingService,
       _ingredientIdResolver = ingredientIdResolver,
       _personalTagService = personalTagService,
       _onTaggingFailed = onTaggingFailed;

  Future<String?> createPersonalRecipe({
    required String title,
    String description = '',
    List<String> ingredients = const [],
    List<String> instructions = const [],
    List<String> imageUrls = const [],
    String mealType = 'Middag',
    int? portions,
    int? timeMinutes,
    double? rating,
    List<String>? personalTagIds,
    String? sourceUrl,
    bool isOwnerCopy = false,
  }) => createPersonalRecipeFrom(
    Recipe.personal(
      title: title,
      description: description,
      ingredients: ingredients,
      instructions: instructions,
      mealType: mealType,
      portions: portions,
      timeMinutes: timeMinutes,
      rating: rating,
      personalTagIds: personalTagIds,
      sourceUrl: sourceUrl,
      imageUrls: imageUrls,
    ).copyWith(isOwnerCopy: isOwnerCopy),
  );

  /// BUT-2280: stores [draft] as a new recipe owned by the signed-in
  /// user (see [RecipeFactory.newPersonalFrom]), keeping its id. BUT-2618:
  /// photos taken from another recipe are copied first, so they do not go when
  /// that recipe is deleted.
  Future<String?> createPersonalRecipeFrom(Recipe draft) async {
    final currentUserId = PermissionHelper.requireAuthWithError(
      getCurrentUserId: _getCurrentUserId,
      setError: _setError,
      operationName: 'Create personal recipe',
    );
    if (currentUserId == null) return null;

    if (ValidationUtils.isNullOrWhitespace(draft.title)) {
      _setError(AppLocale.current.errorRecipeNameEmpty);
      return null;
    }
    final title = draft.title.trim();

    try {
      // Rate limit check for recipe creation (DoS prevention)
      return await _rateLimiter.executeWithLimit(
        RateLimitOperation.createRecipe,
        () async {
          var newRecipe = RecipeFactory.newPersonalFrom(
            draft,
            ownerId: currentUserId,
          );
          // The one place a copy's "Från" (BUT-2660) is let through or not.
          if (!_invitationsGate.isOn) {
            newRecipe.core.origin = newRecipe.core.origin?.withoutPerson;
          }
          // Readers that sum or scale amounts (the menu's shopping list,
          // portions) treat a recipe without these as unparsed lines.
          newRecipe.core.structuredIngredients ??=
              StructuredIngredientDeriver.deriveAll(newRecipe.ingredients);

          newRecipe = await _withIngredientIds(newRecipe);

          // Generate tags if tagging service is available
          newRecipe = await _applyTagging(newRecipe);

          // Apply personal tag rules (auto-apply based on user-defined rules)
          newRecipe = await _applyPersonalTagRules(newRecipe);

          final photoCopier = _getPhotoCopier();
          final photos = await photoCopier?.copyFor(
            newRecipe,
            userId: currentUserId,
            others: _getRecipes().where((r) => r.id != newRecipe.id),
          );
          // The copy can take long enough for another account to sign in. The
          // copied files stay: only their owner may delete them.
          if (_getCurrentUserId() != currentUserId) {
            throw StateError('The signed-in user changed during the save');
          }
          newRecipe = photos?.applyTo(newRecipe) ?? newRecipe;

          var saved = false;
          try {
            // Optimistic update - save to cache immediately, sync to Firebase in background
            await _saveToCache(newRecipe);

            final queue = _readyOfflineQueue();
            if (queue != null) {
              await queue.queueRecipeWrite(
                newRecipe,
                currentUserId,
                operation: SyncOperation.create,
                queueTagging: _taggingFailed(newRecipe),
              );
              AppLogger.success('✅ Personal recipe "$title" created (queued)');
            } else {
              // BUG-003 FIX: On web, cache is a no-op (Drift stubbed), so we
              // MUST await Firebase sync to ensure recipes persist.
              final syncSuccess = await _syncRecipeToFirebaseAwaited(
                newRecipe,
                'create',
              );
              if (!syncSuccess) {
                _setError(
                  AppLocale.current.errorCouldNotSaveRecipeCheckConnection,
                );
                return null;
              }
              AppLogger.success(
                '✅ Personal recipe "$title" created and synced',
              );
            }
            saved = true;
          } finally {
            if (!saved &&
                photos != null &&
                !photos.isEmpty &&
                !await _mayBeStored(newRecipe.id, currentUserId)) {
              await photoCopier!.discard(photos);
            }
          }
          // BUG-003: Store the created recipe for direct retrieval on web
          _lastCreatedRecipe = newRecipe;
          return newRecipe.id;
        },
      );
    } on RateLimitException catch (e) {
      AppLogger.warning('⚠️ Rate limit exceeded for recipe creation: $e');
      _setError(
        AppLocale.current.errorRateLimitExceeded(e.retryAfter?.inSeconds ?? 60),
      );
      return null;
    } catch (e) {
      AppLogger.error('❌ Could not create personal recipe: $e');
      _setError(
        AppLocale.current.errorCouldNotCreate(
          AppLocale.current.resourceTypeRecipe,
        ),
      );
      return null;
    }
  }

  Future<bool> updatePersonalRecipe(Recipe updatedRecipe) async =>
      await updatePersonalRecipeOutcome(updatedRecipe) ==
      RecipeUpdateOutcome.saved;

  /// [onSaved] gets the recipe as it was saved. Its allergen answers are new,
  /// while the ones on [updatedRecipe] were worked out from the old
  /// ingredients, so a caller that shows the recipe must not keep the latter.
  Future<RecipeUpdateOutcome> updatePersonalRecipeOutcome(
    Recipe updatedRecipe, {
    void Function(Recipe saved)? onSaved,
  }) async {
    final currentUserId = PermissionHelper.requireAuthWithError(
      getCurrentUserId: _getCurrentUserId,
      setError: _setError,
      operationName: 'Update personal recipe',
    );
    if (currentUserId == null) return RecipeUpdateOutcome.refusedBeforeWrite;

    // The user's own recipe, shared or not (BUT-2654), but never a menu's dish
    // of it, nor one they are only invited to.
    final mine =
        updatedRecipe.isPersonal || updatedRecipe.ownerUid == currentUserId;
    if (!mine || updatedRecipe.isReadOnlyCopy) {
      _setError(AppLocale.current.errorCanOnlyUpdatePersonalRecipes);
      return RecipeUpdateOutcome.refusedBeforeWrite;
    }

    // Set just before the cache write: from there on the recipe may be in the
    // cache, the queue or Firebase.
    var writeStarted = false;
    RecipeUpdateOutcome refused() => writeStarted
        ? RecipeUpdateOutcome.mayHaveWritten
        : RecipeUpdateOutcome.refusedBeforeWrite;

    try {
      // Rate limit check for recipe updates (DoS prevention)
      return await _rateLimiter.executeWithLimit(
        RateLimitOperation.updateRecipe,
        () async {
          var editedRecipe = updatedRecipe.copyWith(
            lastEditedByUserId: currentUserId,
            lastEditedByDisplayName: _getCurrentUserDisplayName(),
          );

          editedRecipe = await _withIngredientIds(editedRecipe);

          editedRecipe = await _applyTagging(editedRecipe);

          // Apply personal tag rules (auto-apply based on user-defined rules)
          editedRecipe = await _applyPersonalTagRules(editedRecipe);

          // Optimistic update - save to cache immediately, sync to Firebase in background
          writeStarted = true;
          await _saveToCache(editedRecipe);

          final queue = _readyOfflineQueue();
          if (queue != null) {
            await queue.queueRecipeWrite(
              editedRecipe,
              currentUserId,
              operation: SyncOperation.update,
              queueTagging: _taggingFailed(editedRecipe),
            );
            AppLogger.success(
              '✅ Personal recipe "${editedRecipe.title}" updated (queued)',
            );
          } else {
            // BUG-003 FIX: On web, await Firebase sync directly
            final syncSuccess = await _syncRecipeToFirebaseAwaited(
              editedRecipe,
              'update',
            );
            if (!syncSuccess) {
              _setError(
                AppLocale.current.errorCouldNotUpdateRecipeCheckConnection,
              );
              // A timed-out write is not cancelled and may still land.
              return RecipeUpdateOutcome.mayHaveWritten;
            }
            AppLogger.success(
              '✅ Personal recipe "${editedRecipe.title}" updated and synced',
            );
          }
          onSaved?.call(editedRecipe);
          return RecipeUpdateOutcome.saved;
        },
      );
    } on RateLimitException catch (e) {
      AppLogger.warning('⚠️ Rate limit exceeded for recipe update: $e');
      _setError(
        AppLocale.current.errorRateLimitExceeded(e.retryAfter?.inSeconds ?? 60),
      );
      return refused();
    } catch (e) {
      AppLogger.error('❌ Could not update personal recipe: $e');
      _setError(
        AppLocale.current.errorCouldNotUpdate(
          AppLocale.current.resourceTypeRecipe,
        ),
      );
      return refused();
    }
  }

  /// Save a recipe directly without re-tagging or personal tag rules.
  /// Used by batch retag to avoid double-tagging and rate limiter throttling.
  Future<void> saveRecipeRaw(Recipe recipe) async {
    if (recipe.isReadOnlyCopy) {
      throw StateError('A reading copy is not saved as ${recipe.id}');
    }
    await _saveToCache(recipe);

    final userId = _getCurrentUserId();
    final queue = _readyOfflineQueue();
    if (queue != null && userId != null) {
      await queue.queueRecipeWrite(
        recipe,
        userId,
        operation: SyncOperation.update,
      );
      return;
    }
    final syncSuccess = await _syncRecipeToFirebaseAwaited(recipe, 'update');
    if (!syncSuccess) {
      throw Exception('Failed to sync retagged recipe to Firebase');
    }
  }

  /// Saves a recipe its caller has just tagged, and returns it as saved: with
  /// ingredient ids linked and the personal tag rules run, as
  /// [updatePersonalRecipe] does, but not tagged again, not marked as edited
  /// and outside the write limit for edits. Throws when it was not saved.
  Future<Recipe> saveRetagged(Recipe recipe) async {
    final ready = await _applyPersonalTagRules(
      await _withIngredientIds(recipe),
    );
    await saveRecipeRaw(ready);
    return ready;
  }

  Future<bool> deletePersonalRecipe(String recipeId) async {
    final currentUserId = PermissionHelper.requireAuthWithError(
      getCurrentUserId: _getCurrentUserId,
      setError: _setError,
      operationName: 'Delete personal recipe',
    );
    if (currentUserId == null) return false;

    try {
      // Rate limit check for recipe deletion (DoS prevention)
      return await _rateLimiter.executeWithLimit(
        RateLimitOperation.deleteRecipe,
        () async {
          // Remove from cache
          await _removeFromCache(recipeId);

          final queue = _readyOfflineQueue();
          final bool deleteSuccess;
          if (queue != null) {
            // Its deletion is already queued.
            if (!await queue.queueRecipeDelete(recipeId, currentUserId)) {
              return true;
            }
            deleteSuccess = true;
          } else {
            // Delete from Firebase using repository pattern
            deleteSuccess = await _getServiceAdapter().deleteRecipe(recipeId);
          }
          if (deleteSuccess) {
            AppLogger.success('✅ Personal recipe deleted');
          } else {
            _setError(AppLocale.current.errorCouldNotDeleteFromServer);
            return false;
          }
          return true;
        },
      );
    } on RateLimitException catch (e) {
      AppLogger.warning('⚠️ Rate limit exceeded for recipe deletion: $e');
      _setError(
        AppLocale.current.errorRateLimitExceeded(e.retryAfter?.inSeconds ?? 60),
      );
      return false;
    } catch (e) {
      AppLogger.error('❌ Could not delete personal recipe: $e');
      _setError(AppLocale.current.errorCouldNotDeleteRecipe);
      return false;
    }
  }

  bool validateRecipeData({
    required String title,
    required List<String> ingredients,
    required List<String> instructions,
  }) {
    if (ValidationUtils.isNullOrWhitespace(title)) {
      _setError(AppLocale.current.errorRecipeNameEmpty);
      return false;
    }

    if (ingredients.isEmpty) {
      _setError(AppLocale.current.errorRecipeNeedsIngredient);
      return false;
    }

    if (instructions.isEmpty) {
      _setError(AppLocale.current.errorRecipeNeedsInstruction);
      return false;
    }

    return true;
  }

  bool isOwnRecipe(Recipe recipe) {
    final currentUserId = _getCurrentUserId();
    return currentUserId != null && recipe.core.createdBy == currentUserId;
  }

  Future<void> _saveToCache(Recipe recipe) async {
    // Pooled-ratings hint (Increment 6): stamp the content-derived poolKey onto
    // the recipe just before it's persisted (cache + the Firebase sync that
    // follows share this same object) so the card/detail can read
    // canonical_recipe_stats/{poolKey} without recomputing. Gated on the
    // `enable_pooled_ratings` KILL SWITCH: with the feature off (e.g. a legal /
    // backfill hold) NO pooling metadata is written client-side. When the flag
    // flips on, new saves stamp the hint; recipes saved earlier have a null hint
    // and the display computes the key on-the-fly. Cheap + deterministic; the
    // server stays authoritative for actual pool routing. Null poolKey =
    // fail-closed (generic/no-anchor dish) — display falls back to the per-copy.
    final pooledOn =
        _getFeatureFlags()?.isEnabled(
          FeatureFlags.enablePooledRatings,
        ) ??
        false;
    if (pooledOn) {
      // A display hint must NEVER be able to abort a recipe save. compute() is
      // deterministic string processing over arbitrary user text — treat "it
      // can't throw" as an assumption, not a guarantee: on any failure leave the
      // hint null (fail-closed) and let the save proceed.
      try {
        recipe.core.ratingPoolKey = CanonicalPoolKey.compute(
          title: recipe.core.title,
          ingredients: recipe.core.ingredients,
        );
      } catch (e) {
        recipe.core.ratingPoolKey = null;
        AppLogger.error('poolKey hint compute failed (non-fatal): $e');
      }
    }
    try {
      final recipeData = RecipeSerialization.toCacheJson(recipe);
      await _cacheHelper.saveJson(recipe.id, recipeData);
      AppLogger.debug('Recipe cached: ${recipe.title}');
    } catch (e) {
      AppLogger.error('Cache save error: $e');
    }
  }

  Future<void> _removeFromCache(String recipeId) async {
    try {
      await _cacheHelper.delete(recipeId);
      AppLogger.debug('Recipe removed from cache: $recipeId');
    } catch (e) {
      AppLogger.error('Cache removal error: $e');
    }
  }

  Future<List<Recipe>> loadCachedPersonalRecipes() async {
    try {
      final cachedRecipeIds = await _cacheHelper.getAllKeys();
      final recipes = <Recipe>[];

      for (final recipeId in cachedRecipeIds) {
        final recipeData = await _cacheHelper.loadJson(recipeId);
        if (recipeData != null) {
          try {
            final recipe = Recipe.fromJson(recipeData);
            if (recipe.isPersonal && isOwnRecipe(recipe)) {
              recipes.add(recipe);
            }
          } catch (e) {
            // Left as it is: the device may be marked as having every
            // recipe, and then a removed one would not be read again.
            AppLogger.error('Error parsing cached recipe $recipeId: $e');
          }
        }
      }

      AppLogger.debug('✅ ${recipes.length} cached personal recipes loaded');
      return recipes;
    } catch (e) {
      AppLogger.error('Error loading cached recipes: $e');
      return [];
    }
  }

  Stream<List<Recipe>>? getPersonalRecipesStream() {
    final currentUserId = _getCurrentUserId();
    if (currentUserId == null) return null;

    return _recipeRepository.watchRecipes(currentUserId);
  }

  /// Fetch all user recipes using cursor-based pagination (no cap).
  Future<List<Recipe>> fetchAllUserRecipes(String userId) async {
    return await _recipeRepository.fetchAllUserRecipes(userId);
  }

  Future<List<Recipe>?> getPersonalRecipesList() async {
    final currentUserId = _getCurrentUserId();
    if (currentUserId == null) return null;

    try {
      return await _recipeRepository.fetchUserRecipes(currentUserId);
    } catch (e) {
      AppLogger.error('Failed to fetch personal recipes: $e');
      return null;
    }
  }

  Future<List<String>> importRecipesFromData(
    List<Map<String, dynamic>> recipesData,
  ) async {
    final currentUserId = _getCurrentUserId();
    if (currentUserId == null) {
      _setError(AppLocale.current.errorMustBeLoggedInToImport);
      return [];
    }

    final importedIds = <String>[];

    try {
      for (final recipeData in recipesData) {
        try {
          final recipe = Recipe.fromJson(recipeData);

          // Convert to personal recipe
          var personalRecipe = recipe.copyWith(
            createdBy: currentUserId,
            // Another person's "free from" in the data stays theirs (BUT-2607).
            tagOverrides: RecipeOwnerFields.correctionsFor(
              recipe.core,
              currentUserId,
            ),
            lastEditedByUserId: currentUserId,
            lastEditedByDisplayName: _getCurrentUserDisplayName(),
          )..core.origin = null;

          personalRecipe = await _withIngredientIds(personalRecipe);

          // Apply tagging to imported recipes
          personalRecipe = await _applyTagging(
            personalRecipe,
            source: 'import',
          );

          await _saveToCache(personalRecipe);
          await _getServiceAdapter().createRecipe(personalRecipe);

          importedIds.add(personalRecipe.id);
          AppLogger.info('Imported recipe: ${personalRecipe.title}');
        } catch (e) {
          AppLogger.error('Error importing individual recipe: $e');
        }
      }

      if (importedIds.isNotEmpty) {
        _notifyListeners();
        AppLogger.success(
          '✅ ${importedIds.length} recipes imported successfully',
        );
      }

      return importedIds;
    } catch (e) {
      AppLogger.error('❌ Import error: $e');
      _setError(AppLocale.current.errorCouldNotImportRecipes);
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> exportPersonalRecipes() async {
    try {
      final cachedRecipes = await loadCachedPersonalRecipes();
      final exportData = cachedRecipes
          .map((recipe) => recipe.toJson())
          .toList();

      AppLogger.success('✅ ${exportData.length} recipes exported');
      return exportData;
    } catch (e) {
      AppLogger.error('❌ Export error: $e');
      _setError(AppLocale.current.errorCouldNotExportRecipes);
      return [];
    }
  }

  RecipeOperationResult createSuccessResult([String? message]) {
    return RecipeOperationResult.success(message);
  }

  RecipeOperationResult createFailureResult(String error) {
    return RecipeOperationResult.failure(error);
  }

  void clearError() {
    // This would be handled by the parent service
  }

  /// CRIT-4: Timeout for individual Firebase sync operations.
  /// Prevents indefinite hangs on slow/unavailable Firebase.
  static const _syncTimeout = Duration(seconds: 30);

  /// BUG-003 FIX: Synchronous Firebase sync for web platform.
  /// On web, the local cache (Drift) is stubbed, so we MUST await Firebase
  /// to ensure recipes actually persist. Returns true if sync succeeded.
  Future<bool> _syncRecipeToFirebaseAwaited(
    Recipe recipe,
    String operation,
  ) async {
    try {
      AppLogger.info(
        '🔄 [Web] Awaiting $operation for recipe: ${recipe.title}',
      );
      _syncStatus[recipe.id] = RecipeSyncStatus.syncing;

      bool success = false;
      if (operation == 'create') {
        final createdId = await _getServiceAdapter()
            .createRecipe(recipe)
            .timeout(
              _syncTimeout,
              onTimeout: () {
                AppLogger.warning(
                  '⚠️ CRIT-4: Sync timeout for create: ${recipe.title}',
                );
                return null;
              },
            );
        success = createdId != null;
      } else if (operation == 'update') {
        success = await _getServiceAdapter()
            .updateRecipeOnRevision(recipe)
            .timeout(
              _syncTimeout,
              onTimeout: () {
                AppLogger.warning(
                  '⚠️ CRIT-4: Sync timeout for update: ${recipe.title}',
                );
                return false;
              },
            );
      }

      if (success) {
        AppLogger.success('✅ [Web] $operation completed for: ${recipe.id}');
        _syncStatus[recipe.id] = RecipeSyncStatus.synced;
        // HIGH-11: Record sync timestamp for verification
        _lastSyncedAt[recipe.id] = clock.now();
        return true;
      } else {
        AppLogger.error('❌ [Web] $operation failed for: ${recipe.id}');
        _syncStatus[recipe.id] = RecipeSyncStatus.failed;
        return false;
      }
    } on RecipeRevisionConflictException catch (conflict) {
      // Saved as two versions, not failed: the banner offers both, as on the
      // phone.
      final remote = conflict.remote;
      _conflictWinners[recipe.id] = remote;
      await _saveToCache(remote);
      try {
        final announce =
            _onRevisionConflict ??
            _getRealtimeSync()?.announceQueuedRecipeConflict;
        await announce?.call(recipe, remote);
      } catch (e) {
        AppLogger.error('❌ [Web] conflict notice failed for ${recipe.id}: $e');
      }
      _syncStatus[recipe.id] = RecipeSyncStatus.synced;
      _lastSyncedAt[recipe.id] = clock.now();
      return true;
    } catch (e) {
      AppLogger.error('❌ [Web] $operation error for ${recipe.id}: $e');
      _syncStatus[recipe.id] = RecipeSyncStatus.failed;
      return false;
    }
  }

  /// The offline queue, when the device has one that is open.
  OfflineService? _readyOfflineQueue() {
    final queue = _getOfflineQueue();
    return queue != null && queue.isQueueReady ? queue : null;
  }

  static OfflineService? _noOfflineQueue() => null;
  static RecipePhotoCopier? _noPhotoCopier() => null;
  static Iterable<Recipe> _noRecipes() => const [];

  /// Whether a create that reported failure may still have gone through: a
  /// timed-out write can land later. Unknown counts as yes, so a stored recipe
  /// does not lose its photos.
  Future<bool> _mayBeStored(String recipeId, String userId) async {
    try {
      final queue = _readyOfflineQueue();
      if (queue != null && await queue.hasUnsentRecipeWrite(recipeId, userId)) {
        return true;
      }
      final stored = await _recipeRepository
          .read(recipeId)
          .timeout(const Duration(seconds: 5));
      return stored != null;
    } catch (e) {
      AppLogger.warning('Create outcome unknown: ${e.runtimeType}');
      return true;
    }
  }

  /// Whether [_applyTagging] left the recipe marked for retagging, so the
  /// queue tags it once the write has reached the server.
  static bool _taggingFailed(Recipe recipe) =>
      recipe.core.tagResult?.generatorVersion == 'failed';

  /// [recipe] with its stored ingredient lines linked to the ingredient
  /// registry, so the shopping list and the pantry can match them by id.
  Future<Recipe> _withIngredientIds(Recipe recipe) async {
    final rows = recipe.core.structuredIngredients;
    final resolver = _ingredientIdResolver;
    if (rows == null || resolver == null) return recipe;
    final linked = await resolver.resolve(rows);
    if (listEquals(linked, rows)) return recipe;
    return recipe.copyWith(structuredIngredients: linked);
  }

  /// [fresh], unless the recipe as this phone has it is tagged better and holds
  /// the same food ([keptTagResult]).
  TagResult _keptOver(Recipe recipe, TagResult fresh) {
    final before = _getRecipes().where((r) => r.id == recipe.id).firstOrNull;
    return keptTagResult(
      stored: before?.core.tagResult,
      fresh: fresh,
      sameRows:
          before != null &&
          isSameFood(recipe.core.toJson(), before.core.toJson()),
    );
  }

  /// Applies automatic tagging to a recipe if tagging service is available.
  ///
  /// Returns the recipe with tagResult populated. If tagging fails, returns
  /// the recipe with a "failed" tagResult (coverage: 0, version: 'failed')
  /// to indicate retagging is needed.
  ///
  /// Logs tag modifications for allergen/dietary audit trail.
  Future<Recipe> _applyTagging(
    Recipe recipe, {
    String source = 'auto_tagging',
  }) async {
    if (_taggingService == null) {
      return recipe;
    }

    final previousTagResult = recipe.core.tagResult;

    try {
      final fresh = await _taggingService.generateTags(recipe);
      final tagResult = fresh == null ? null : _keptOver(recipe, fresh);

      if (tagResult != null) {
        AppLogger.debug(
          '🏷️ Generated ${tagResult.tags.length} tags for "${recipe.title}" '
          '(coverage: ${(tagResult.coverage * 100).toStringAsFixed(0)}%)',
        );

        // Audit trail for allergen/dietary changes. Not awaited: offline the
        // write does not complete until the device reconnects.
        unawaited(
          _logTagModification(
            recipe: recipe,
            previousTags: previousTagResult,
            newTags: tagResult,
            source: source,
          ),
        );

        return Recipe(
          core: recipe.core.copyWith(tagResult: tagResult),
          type: recipe.type,
          socialData: recipe.socialData,
          realtimeData: recipe.realtimeData,
          offlineData: recipe.offlineData,
          rev: recipe.rev,
        );
      }

      // Tagging returned null - log warning and notify UI
      AppLogger.warning(
        '⚠️ Tagging returned null for "${recipe.title}" - marking as needs retagging',
      );
      // CRIT-7: Notify UI that tagging failed
      _onTaggingFailed?.call(recipe.title);
    } catch (e) {
      AppLogger.warning('⚠️ Tagging failed for "${recipe.id}": $e');
      // CRIT-7: Notify UI that tagging failed
      _onTaggingFailed?.call(recipe.title);
    }

    // Return recipe with explicit "needs retagging" marker
    return Recipe(
      core: recipe.core.copyWith(
        tagResult: _keptOver(recipe, TagResult.failed()),
      ),
      type: recipe.type,
      socialData: recipe.socialData,
      realtimeData: recipe.realtimeData,
      offlineData: recipe.offlineData,
      rev: recipe.rev,
    );
  }

  /// Logs tag modification.
  /// Fire-and-forget - audit logging failures don't affect tagging operations.
  Future<void> _logTagModification({
    required Recipe recipe,
    required TagResult? previousTags,
    required TagResult newTags,
    required String source,
  }) async {
    final userId = _getCurrentUserId();
    if (userId == null) return;

    try {
      await _getAuditRepository()?.logTagModification(
        userId: userId,
        recipeId: recipe.id,
        previousTags: previousTags?.toFirestore(),
        newTags: newTags.toFirestore(),
        source: source,
      );
    } catch (e) {
      // Audit logging is non-blocking - don't fail the tagging operation
      AppLogger.debug('Audit logging skipped (non-blocking): $e');
    }
  }

  /// Applies personal tag automation rules to a recipe.
  ///
  /// Evaluates user-defined rules against the recipe and adds matching
  /// tags. Writes both personalTagIds (UUIDs for queries) and personalTags
  /// (rich objects for display/source tracking).
  /// Non-blocking: failures return the original recipe unchanged.
  Future<Recipe> _applyPersonalTagRules(Recipe recipe) async {
    if (_personalTagService == null) return recipe;

    try {
      // Evaluate all enabled rules against this recipe
      final matchingTagIds = await _personalTagService.evaluateRulesForRecipe(
        recipe,
      );

      if (matchingTagIds.isEmpty) return recipe;

      // Get the actual tag objects for ID and name
      final allTags = await _personalTagService.getAllTags();
      final matchingTags = allTags
          .where((t) => matchingTagIds.contains(t.id))
          .toList();

      if (matchingTags.isEmpty) return recipe;

      // Merge IDs into personalTagIds (UUIDs for Firestore queries)
      final existingIds = recipe.personalTagIds?.toSet() ?? <String>{};
      final newIds = matchingTags.map((t) => t.id).toSet();
      final mergedIds = existingIds.union(newIds).toList();

      // Merge into personalTags (rich objects with source tracking)
      var mergedPersonalTags = recipe.core.personalTags != null
          ? List<RecipePersonalTag>.from(recipe.core.personalTags!)
          : <RecipePersonalTag>[];
      for (final tag in matchingTags) {
        final ruleTag = RecipePersonalTag.fromRule(
          tagId: tag.id,
          name: tag.name,
          ruleId: 'auto', // Generic source for rule-applied tags
        );
        mergedPersonalTags = mergedPersonalTags.addOrUpdate(ruleTag);
      }

      AppLogger.info(
        '🏷️ Personal tag rules: added ${matchingTags.length} tags to "${recipe.title}"',
      );

      return recipe.copyWith(
        personalTagIds: mergedIds,
        personalTags: mergedPersonalTags,
      );
    } catch (e, stackTrace) {
      // HIGH-8: Log as error and notify UI about personal tag failure
      AppLogger.error(
        '❌ Personal tag rule evaluation failed for "${recipe.title}": $e',
        e,
        'PersonalRecipeModule',
        stackTrace,
      );

      // HIGH-8: Notify UI via the same stream used for tagging failures
      // This allows users to know their personal tags may be incomplete
      _onTaggingFailed?.call(recipe.title);

      return recipe; // Return unchanged on error but user is notified
    }
  }
}
