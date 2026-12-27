import 'package:butlery/models/recipe/linked_recipe.dart';
import 'package:butlery/models/recipe/own_recipe_link.dart';

/// The open recipe links (BUT-681). The server writes them.
abstract interface class RecipeLinkRepository {
  /// The id of the signed-in user's own recipe behind [code], or null when the
  /// link is not theirs.
  Future<String?> ownRecipeIdFor(String code);

  /// The recipe behind [code] as a stranger may see it.
  ///
  /// Throws a [LinkedRecipeException].
  Future<LinkedRecipe> readLinkedRecipe(String code);

  /// The user's own link to [recipeId], or null when it has none. Asks the
  /// server, never the device's copy: "no link" must not be an old answer.
  ///
  /// Throws an [OwnRecipeLinkException].
  Future<OwnRecipeLink?> readOwnLink(String recipeId);

  /// Opens the link to [recipeId], or hands out the one that is open. A closed
  /// link gets a new code, unless [reopenCode] is the code it had.
  ///
  /// Throws an [OwnRecipeLinkException].
  Future<OpenedRecipeLink> createRecipeLink(
    String recipeId, {
    String? reopenCode,
  });

  /// Closes the link to [recipeId]. False when none was open.
  ///
  /// Throws an [OwnRecipeLinkException].
  Future<bool> closeRecipeLink(String recipeId);
}
