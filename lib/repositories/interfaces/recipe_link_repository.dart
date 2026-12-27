import 'package:butlery/models/recipe/linked_recipe.dart';

/// The open recipe links (BUT-681). The server writes them.
abstract interface class RecipeLinkRepository {
  /// The id of the signed-in user's own recipe behind [code], or null when the
  /// link is not theirs.
  Future<String?> ownRecipeIdFor(String code);

  /// The recipe behind [code] as a stranger may see it.
  ///
  /// Throws a [LinkedRecipeException].
  Future<LinkedRecipe> readLinkedRecipe(String code);
}
