import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/unified/helpers/recipe_content_operations.dart';
import 'package:butlery/services/unified/types/service_states.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';

/// One recipe held in memory and edited by the real
/// [RecipeContentOperations], so a swap and its undo run production's edits.
class InMemorySwapRecipeService extends Fake
    with ChangeNotifier
    implements UnifiedRecipeService {
  InMemorySwapRecipeService(this.stored);

  Recipe stored;

  /// What the next saves answer. A refused save keeps [stored] as it was.
  bool saves = true;

  int saveCalls = 0;

  final _states = StreamController<RecipeServiceState>.broadcast();

  @override
  Stream<RecipeServiceState> get stateStream => _states.stream;

  late final RecipeContentOperations _ops = RecipeContentOperations(
    lookupRecipe: getRecipeById,
    saveRecipe: updateRecipe,
  );

  @override
  Future<bool> updateRecipe(Recipe recipe) async {
    saveCalls++;
    if (!saves) return false;
    stored = recipe;
    notifyListeners();
    _states.add(RecipeStateData(recipes: [recipe]));
    return true;
  }

  @override
  Recipe? getRecipeById(String id) => id == stored.id ? stored : null;

  @override
  Future<bool> updateIngredient(
    String recipeId,
    int index,
    String newIngredient,
  ) => _ops.updateIngredient(recipeId, index, newIngredient);

  @override
  Future<bool> restoreIngredient(
    String recipeId,
    int index,
    String line,
    RecipeIngredient? entry,
  ) => _ops.restoreIngredient(recipeId, index, line, entry);
}
