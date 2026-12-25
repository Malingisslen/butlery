import 'package:butlery/models/recipe_unified.dart';

/// Single reads around the copies people show on their profiles. A profile's
/// list of them is `RecipeRepository.fetchPublicUserRecipes`.
abstract class PublicRecipeRepository {
  /// The copy of [recipeId] on [ownerId]'s profile, one read. Null when it is
  /// no longer there or not for this reader: a guest, someone the owner
  /// blocked, or an owner a moderator has hidden. Throws when it could not be
  /// read at all, as without a connection.
  Future<Recipe?> fetchPublicRecipe({
    required String ownerId,
    required String recipeId,
  });

  /// How many people have saved each recipe [ownerId] shows, by recipe id, one
  /// read. [ownerId] must be the signed-in user. A recipe nobody has saved is
  /// not in the map.
  Future<Map<String, int>> fetchSaveCounts(String ownerId);
}
