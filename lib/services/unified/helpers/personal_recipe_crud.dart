// lib/services/unified/helpers/personal_recipe_crud.dart

import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/unified/modules/personal_recipe_module.dart';
import 'package:butlery/services/unified/modules/recipe_cache_module.dart';
import 'package:butlery/services/unified/types/recipe_types.dart';
import 'package:butlery/utils/retry_policy.dart';

/// Helper class for personal recipe CRUD operations.
/// Delegates to PersonalRecipeModule and manages local recipe list updates.
class PersonalRecipeCrud {
  final PersonalRecipeModule personalModule;
  final RecipeCacheModule cacheModule;
  final List<Recipe> recipes;
  final void Function() notifyListeners;

  PersonalRecipeCrud({
    required this.personalModule,
    required this.cacheModule,
    required this.recipes,
    required this.notifyListeners,
    Future<void> Function(String recipeId)? removeFromWeeklyMenus,
  }) : _removeFromWeeklyMenus = removeFromWeeklyMenus;

  final Future<void> Function(String recipeId)? _removeFromWeeklyMenus;

  /// Create a personal recipe and add to local list.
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
  }) async {
    final recipeId = await personalModule.createPersonalRecipe(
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
      isOwnerCopy: isOwnerCopy,
    );
    return _addCreated(recipeId);
  }

  /// BUT-2280: see
  /// `PersonalRecipeModule.createPersonalRecipeFrom`.
  Future<String?> createPersonalRecipeFrom(Recipe draft) async =>
      _addCreated(await personalModule.createPersonalRecipeFrom(draft));

  Future<String?> _addCreated(String? recipeId) async {
    if (recipeId != null) {
      // BUG-003 FIX: On web, cache is stubbed so we use direct recipe access
      // instead of loading from cache (which would return null).
      Recipe? recipe;
      if (kIsWeb) {
        // Get the recipe directly from the module (stored during create)
        recipe = personalModule.popLastCreatedRecipe();
      } else {
        // On mobile, load from cache as before
        recipe = await cacheModule.loadRecipeFromCache(recipeId);
      }

      if (recipe != null) {
        // Dedup: Firebase sync listener may have already added this recipe
        // to the list (race between optimistic add and listener callback).
        final newId = recipe.id;
        if (!recipes.any((r) => r.id == newId)) {
          recipes.add(recipe);
        }
        notifyListeners();
      }
    }

    return recipeId;
  }

  /// Save recipe directly without re-tagging (for batch retag operations).
  ///
  /// Idempotent: writes to a known recipe-ID document, so retrying transient
  /// network failures is safe (would just rewrite the same data).
  Future<void> saveRecipeRaw(Recipe recipe) async {
    await withRetry(
      () => personalModule.saveRecipeRaw(recipe),
      maxAttempts: 3,
    );
    _showSaved(recipe);
  }

  /// See [PersonalRecipeModule.saveRetagged].
  Future<void> saveRetagged(Recipe recipe) async => _showSaved(
    await withRetry(
      () => personalModule.saveRetagged(recipe),
      maxAttempts: 3,
    ),
  );

  void _showSaved(Recipe recipe) {
    final index = recipes.indexWhere((r) => r.id == recipe.id);
    if (index != -1) {
      recipes[index] = personalModule.takeConflictWinner(recipe.id) ?? recipe;
      notifyListeners();
    }
  }

  Future<bool> updateRecipe(Recipe updatedRecipe) async =>
      await updateRecipeOutcome(updatedRecipe) == RecipeUpdateOutcome.saved;

  /// Update a recipe and update local list.
  ///
  /// Idempotent: targets an existing recipe by ID, retrying is safe.
  Future<RecipeUpdateOutcome> updateRecipeOutcome(Recipe updatedRecipe) async {
    // withRetry repeats only an attempt that threw, and a thrown attempt
    // tells nothing about what it wrote, so a later refusal cannot clear it.
    var anAttemptThrew = false;
    Recipe? saved;
    var outcome = await withRetry(() async {
      try {
        return await personalModule.updatePersonalRecipeOutcome(
          updatedRecipe,
          onSaved: (recipe) => saved = recipe,
        );
      } catch (_) {
        anAttemptThrew = true;
        rethrow;
      }
    }, maxAttempts: 3);
    if (anAttemptThrew && outcome == RecipeUpdateOutcome.refusedBeforeWrite) {
      outcome = RecipeUpdateOutcome.mayHaveWritten;
    }

    if (outcome == RecipeUpdateOutcome.saved) {
      // Update local list
      final index = recipes.indexWhere((r) => r.id == updatedRecipe.id);
      if (index != -1) {
        recipes[index] =
            personalModule.takeConflictWinner(updatedRecipe.id) ??
            saved ??
            updatedRecipe;
        notifyListeners();
      }
    }

    return outcome;
  }

  /// Delete a recipe and remove from local list.
  Future<bool> deleteRecipe(String recipeId) async {
    final success = await personalModule.deletePersonalRecipe(recipeId);

    if (success) {
      // Remove from local list
      recipes.removeWhere((r) => r.id == recipeId);
      notifyListeners();

      // BUT-893: scrub the recipe from any weekly menu plan that referenced
      // it so users don't see blank slots / 404 taps. Fire-and-forget — a
      // menu-cleanup failure is logged but must not surface as a failed
      // delete to the user (the recipe IS gone from Firestore at this point).
      unawaited(_cascadeRemoveFromWeeklyMenus(recipeId));
    }

    return success;
  }

  Future<void> _cascadeRemoveFromWeeklyMenus(String recipeId) async {
    try {
      await _removeFromWeeklyMenus?.call(recipeId);
    } catch (e, st) {
      AppLogger.warning(
        'BUT-893 cascade failed for recipe $recipeId: $e\n$st',
      );
    }
  }
}
