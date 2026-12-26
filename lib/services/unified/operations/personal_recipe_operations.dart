import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/firebase_error_messages.dart';
import 'package:butlery/services/unified/types/recipe_types.dart';
import 'package:butlery/core/l10n/app_locale.dart';

/// Delegate interface for personal recipe CRUD operations
abstract class PersonalRecipeDelegate {
  Future<String?> createRecipe({
    required String title,
    required String description,
    required List<String> ingredients,
    required List<String> instructions,
    required List<String> imageUrls,
    required String mealType,
    int? portions,
    int? timeMinutes,
    double? rating,
    List<String>? personalTagIds,
    String? sourceUrl,
  });
  Future<String?> createRecipeFrom(Recipe draft);
  Future<List<Recipe>> fetchAllUserRecipes(String userId);
  Future<void> saveRecipeRaw(Recipe recipe);
  Future<void> saveRetagged(Recipe recipe);
  Future<bool> updateRecipe(Recipe recipe);
  Future<bool> deleteRecipe(String id);
  Future<bool> updateRecipeContent({
    required String recipeId,
    String? title,
    String? description,
    String? mealType,
    int? portions,
    int? timeMinutes,
    double? rating,
    List<String>? ingredients,
    List<String>? instructions,
    List<String>? personalTagIds,
    String? sourceUrl,
  });
  Future<RecipeUpdateOutcome> updateRecipeContentOutcome({
    required String recipeId,
    String? title,
    String? description,
    String? mealType,
    int? portions,
    int? timeMinutes,
    double? rating,
    List<String>? ingredients,
    List<String>? instructions,
    List<String>? personalTagIds,
    String? sourceUrl,
  });
  Future<bool> addIngredient(String recipeId, String ingredient);
  Future<bool> updateIngredient(String recipeId, int index, String ingredient);
  Future<bool> removeIngredient(String recipeId, int index);
  Future<bool> addInstruction(String recipeId, String instruction);
  Future<bool> updateInstruction(
    String recipeId,
    int index,
    String instruction,
  );
  Future<bool> removeInstruction(String recipeId, int index);
}

class PersonalRecipeOperations {
  final PersonalRecipeDelegate _delegate;

  PersonalRecipeOperations(this._delegate);

  /// BUT-2280: stores [unifiedRecipe] as a new personal recipe.
  Future<RecipeOperationResult> addUnifiedRecipe(Recipe unifiedRecipe) async {
    try {
      final recipeId = await _delegate.createRecipeFrom(unifiedRecipe);

      return recipeId != null
          ? RecipeOperationResult.success('Recipe added successfully')
          : RecipeOperationResult.failure(
              AppLocale.current.errorCouldNotAddRecipe,
            );
    } catch (e) {
      // BUT-968: don't leak the raw FirebaseException to the UI — translate
      // known codes (permission-denied, network-request-failed, ...) into
      // localized copy. Logging keeps the raw cause for triage.
      AppLogger.error('Failed to add unified recipe', e);
      return RecipeOperationResult.failure(
        mapFirebaseErrorMessage(
          e,
          fallback: AppLocale.current.errorCouldNotAddRecipe,
        ),
      );
    }
  }

  /// Update unified recipe
  Future<RecipeOperationResult> updateUnifiedRecipe(
    Recipe unifiedRecipe,
  ) async {
    try {
      final success = await updateRecipe(unifiedRecipe);

      return success
          ? RecipeOperationResult.success('Recipe updated successfully')
          : RecipeOperationResult.failure(
              AppLocale.current.errorCouldNotUpdateRecipe,
            );
    } catch (e) {
      // BUT-968: same translation as addUnifiedRecipe.
      AppLogger.error('Failed to update unified recipe', e);
      return RecipeOperationResult.failure(
        mapFirebaseErrorMessage(
          e,
          fallback: AppLocale.current.errorCouldNotUpdateRecipe,
        ),
      );
    }
  }

  /// Add multiple unified recipes
  Future<RecipeOperationResult> addMultipleUnifiedRecipes(
    List<Recipe> recipes,
  ) async {
    try {
      int successCount = 0;
      final failures = <String>[];

      for (final recipe in recipes) {
        final result = await addUnifiedRecipe(recipe);
        if (result.isSuccess) {
          successCount++;
        } else {
          failures.add('${recipe.title}: ${result.message}');
        }
      }

      if (successCount == recipes.length) {
        return RecipeOperationResult.success(
          '${recipes.length} recipes imported',
        );
      } else if (successCount > 0) {
        return RecipeOperationResult.success(
          '$successCount/${recipes.length} recipes imported. Errors: ${failures.join(', ')}',
        );
      } else {
        return RecipeOperationResult.failure(
          AppLocale.current.errorCouldNotImportRecipes,
        );
      }
    } catch (e) {
      AppLogger.error('Failed to add multiple unified recipes', e);
      return RecipeOperationResult.failure(
        AppLocale.current.errorCouldNotImportRecipes,
      );
    }
  }

  // Delegate methods
  Future<String?> createRecipe({
    required String title,
    required String description,
    required List<String> ingredients,
    required List<String> instructions,
    required List<String> imageUrls,
    required String mealType,
    int? portions,
    int? timeMinutes,
    double? rating,
    List<String>? personalTagIds,
    String? sourceUrl,
  }) async {
    return await _delegate.createRecipe(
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
    );
  }

  Future<List<Recipe>> fetchAllUserRecipes(String userId) async {
    return await _delegate.fetchAllUserRecipes(userId);
  }

  Future<void> saveRecipeRaw(Recipe recipe) async {
    return await _delegate.saveRecipeRaw(recipe);
  }

  Future<void> saveRetagged(Recipe recipe) => _delegate.saveRetagged(recipe);

  Future<bool> updateRecipe(Recipe recipe) async {
    return await _delegate.updateRecipe(recipe);
  }

  // Additional methods needed by ViewModels
  Future<bool> deleteRecipe(String id) async {
    return await _delegate.deleteRecipe(id);
  }

  Future<bool> updateRecipeContent({
    required String recipeId,
    String? title,
    String? description,
    String? mealType,
    int? portions,
    int? timeMinutes,
    double? rating,
    List<String>? ingredients,
    List<String>? instructions,
    List<String>? personalTagIds,
    String? sourceUrl,
  }) async {
    return await _delegate.updateRecipeContent(
      recipeId: recipeId,
      title: title,
      description: description,
      mealType: mealType,
      portions: portions,
      timeMinutes: timeMinutes,
      rating: rating,
      ingredients: ingredients,
      instructions: instructions,
      personalTagIds: personalTagIds,
      sourceUrl: sourceUrl,
    );
  }

  Future<RecipeUpdateOutcome> updateRecipeContentOutcome({
    required String recipeId,
    String? title,
    String? description,
    String? mealType,
    int? portions,
    int? timeMinutes,
    double? rating,
    List<String>? ingredients,
    List<String>? instructions,
    List<String>? personalTagIds,
    String? sourceUrl,
  }) => _delegate.updateRecipeContentOutcome(
    recipeId: recipeId,
    title: title,
    description: description,
    mealType: mealType,
    portions: portions,
    timeMinutes: timeMinutes,
    rating: rating,
    ingredients: ingredients,
    instructions: instructions,
    personalTagIds: personalTagIds,
    sourceUrl: sourceUrl,
  );

  Future<bool> addIngredient(String recipeId, String ingredient) async {
    return await _delegate.addIngredient(recipeId, ingredient);
  }

  Future<bool> updateIngredient(
    String recipeId,
    int index,
    String ingredient,
  ) async {
    return await _delegate.updateIngredient(recipeId, index, ingredient);
  }

  Future<bool> removeIngredient(String recipeId, int index) async {
    return await _delegate.removeIngredient(recipeId, index);
  }

  Future<bool> addInstruction(String recipeId, String instruction) async {
    return await _delegate.addInstruction(recipeId, instruction);
  }

  Future<bool> updateInstruction(
    String recipeId,
    int index,
    String instruction,
  ) async {
    return await _delegate.updateInstruction(recipeId, index, instruction);
  }

  Future<bool> removeInstruction(String recipeId, int index) async {
    return await _delegate.removeInstruction(recipeId, index);
  }

  // Legacy compatibility methods for ViewModel
  Future<RecipeOperationResult> addLegacyRecipe(Recipe recipe) async {
    return await addUnifiedRecipe(recipe);
  }

  Future<RecipeOperationResult> updateLegacyRecipe(Recipe recipe) async {
    return await updateUnifiedRecipe(recipe);
  }
}
