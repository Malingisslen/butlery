// lib/services/unified/helpers/recipe_utility_operations.dart

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/unified/modules/recipe_cache_module.dart';
import 'package:butlery/services/unified/modules/service_adapters/recipe_service_adapter.dart';
import 'package:butlery/services/unified/types/recipe_types.dart';
import 'package:butlery/repositories/firebase/firebase_auth_repository.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/l10n/app_locale.dart';

/// Helper class for recipe utility operations (refresh, save from social, etc.).
class RecipeUtilityOperations {
  final RecipeCacheModule cacheModule;
  final FirebaseAuthRepository authRepository;
  final List<Recipe> recipes;
  final RecipeServiceAdapter Function() getServiceAdapter;
  final Recipe? Function(String) getRecipeById;
  final void Function(String) setError;
  final void Function(bool) setLoading;
  final void Function() notifyListeners;

  /// Whether the device holds a write of the recipe the server has not got.
  final Future<bool> Function(String recipeId) hasUnsentWrite;

  RecipeUtilityOperations({
    required this.cacheModule,
    required this.authRepository,
    required this.recipes,
    required this.getServiceAdapter,
    required this.getRecipeById,
    required this.setError,
    required this.setLoading,
    required this.notifyListeners,
    required this.hasUnsentWrite,
  });

  /// BUT-2607: shares the user's own recipe with the people in [socialData],
  /// under the same id. False, with the recipe as it was, when it failed.
  Future<bool> startSharing(
    String recipeId,
    RecipeSocialData socialData,
  ) async {
    // The change is made to the server's copy, which would lack the edit.
    if (await hasUnsentWrite(recipeId)) {
      AppLogger.warning('Recipe not shared: it has an unsent edit');
      return false;
    }
    return _adopt(await getServiceAdapter().startSharing(recipeId, socialData));
  }

  /// Takes [changed], as the server now holds it, into the list and the
  /// device copy. The copy is left alone while it holds an unsent edit.
  Future<bool> _adopt(Recipe? changed) async {
    if (changed == null) return false;
    final index = recipes.indexWhere((r) => r.id == changed.id);
    if (index != -1) {
      recipes[index] = changed;
    } else {
      recipes.add(changed);
    }
    notifyListeners();
    await _cacheUnlessUnsent(changed);
    return true;
  }

  Future<void> _cacheUnlessUnsent(Recipe recipe) async {
    try {
      if (!await hasUnsentWrite(recipe.id)) {
        await cacheModule.saveRecipeToCache(recipe);
      }
    } catch (e) {
      // The server has the change, and the next sync brings it to the device.
      AppLogger.warning('Shared state not cached: ${e.runtimeType}');
    }
  }

  /// Takes who [changed] is shared with into the list and the device copy. The
  /// rest stays as it is here, where an edit may be unsent.
  Future<bool> _adoptSharing(Recipe? changed) async {
    if (changed == null) return false;
    final index = recipes.indexWhere((r) => r.id == changed.id);
    if (index == -1) return true;
    final here = recipes[index];
    final adopted = Recipe(
      core: here.core,
      type: changed.type,
      socialData: changed.socialData,
      realtimeData: here.realtimeData,
      offlineData: here.offlineData,
      rev: here.rev,
    );
    recipes[index] = adopted;
    notifyListeners();
    await _cacheUnlessUnsent(adopted);
    return true;
  }

  /// Save a recipe from the social module: creates it, or changes who it is
  /// shared with. The content of a recipe already here is not written; an edit
  /// goes through [updateRecipeContentOutcome].
  Future<bool> saveRecipeForSocialModule(Recipe recipe) async {
    if (recipe.invitation != null) return false;
    try {
      final serviceAdapter = getServiceAdapter();

      // Check if this recipe already exists
      final existingRecipe = getRecipeById(recipe.id);

      if (existingRecipe != null &&
          existingRecipe.isCollaborative &&
          recipe.isPersonal) {
        // BUT-2607: puts back what was kept from the members.
        return _adopt(await serviceAdapter.stopSharing(recipe.id));
      }

      if (existingRecipe != null) {
        final to = recipe.socialData;
        if (to == null) return false;
        return _adoptSharing(
          await serviceAdapter.changeMembers(
            recipe.id,
            from: existingRecipe.isCollaborative
                ? existingRecipe.socialData ?? const RecipeSocialData()
                : null,
            to: to,
          ),
        );
      } else {
        // Create new recipe
        final createdId = await serviceAdapter.createRecipe(recipe);
        if (createdId != null) {
          // Add to local cache
          recipes.add(recipe);
          notifyListeners();
          return true;
        }
        return false;
      }
    } catch (e) {
      AppLogger.error('❌ Failed to save recipe from social module: $e');
      return false;
    }
  }

  /// Refresh all recipes from cache and restart Firebase sync.
  Future<void> refresh() async {
    try {
      setLoading(true);
      notifyListeners();

      // Load first, swap after.
      final cachedRecipes = await cacheModule.initializeCache();
      recipes
        ..clear()
        ..addAll(cachedRecipes);

      // Restart Firebase sync (force: bypasses BUT-382 dedup guard)
      await cacheModule.stopFirebaseSync();
      if (authRepository.currentUser != null) {
        await cacheModule.startFirebaseSync(force: true);
      }

      setLoading(false);
      notifyListeners();
    } catch (e) {
      setError(AppLocale.current.errorCouldNotUpdateRecipes);
      setLoading(false);
      notifyListeners();
    }
  }

  /// Update recipe content with partial updates.
  Future<RecipeUpdateOutcome> updateRecipeContentOutcome({
    required String recipeId,
    required String? currentUserId,
    required String? currentUserDisplayName,
    required Future<RecipeUpdateOutcome> Function(Recipe) updateRecipe,
    String? title,
    String? description,
    List<String>? ingredients,
    List<String>? instructions,
    List<String>? imageUrls,
    String? mealType,
    int? portions,
    int? timeMinutes,
    double? rating,
    List<String>? personalTagIds,
    String? sourceUrl,
  }) async {
    final recipe = getRecipeById(recipeId);
    if (recipe == null) {
      setError(AppLocale.current.errorRecipeNotFound);
      return RecipeUpdateOutcome.refusedBeforeWrite;
    }

    final updatedRecipe = recipe.copyWith(
      title: title,
      description: description,
      ingredients: ingredients,
      instructions: instructions,
      imageUrls: imageUrls,
      mealType: mealType,
      portions: portions,
      timeMinutes: timeMinutes,
      rating: rating,
      personalTagIds: personalTagIds,
      sourceUrl: sourceUrl,
      lastEditedByUserId: currentUserId,
      lastEditedByDisplayName: currentUserDisplayName,
    );

    return await updateRecipe(updatedRecipe);
  }
}
