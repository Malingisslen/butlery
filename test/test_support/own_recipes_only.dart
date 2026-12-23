import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';

/// A user nobody has invited to a recipe (BUT-2660): the library is their own
/// recipes, as in [UnifiedRecipeService] with the gate off. A double with this
/// is answered by its stubs of `recipes` and `getRecipeById`.
mixin OwnRecipesOnly on Mock implements UnifiedRecipeService {
  @override
  List<Recipe> get libraryRecipes => recipes;

  @override
  Recipe? libraryRecipeById(String id) => getRecipeById(id);

  @override
  Future<bool> savePersonalTags(Recipe updated) => updateRecipe(updated);
}
