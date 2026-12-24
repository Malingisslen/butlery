import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/shared_recipe.dart';
import 'package:butlery/services/unified/modules/social_recipe/social_recipe_coordinator.dart';

/// What opening a copy somebody sent shows (BUT-2660): the user's own recipe
/// when they have saved it, otherwise the copy itself with [received] set.
class OpenedCopy {
  const OpenedCopy(this.recipe, {this.received});

  final Recipe recipe;
  final SharedRecipe? received;

  /// The arguments of `Routes.recipeDetail`.
  Map<String, dynamic> get routeArguments => {
    'recipe': recipe,
    'receivedCopy': ?received,
  };

  /// Null when [shared] holds no copy that can be read.
  static Future<OpenedCopy?> of(
    SharedRecipe shared, {
    required SocialRecipeCoordinator coordinator,
    required Future<Recipe?> Function(String id) ownRecipe,
  }) async {
    final copy = shared.sentCopy;
    if (copy == null) return null;
    final savedId = await coordinator.savedCopyId(shared.id);
    if (savedId != null) {
      try {
        if (await ownRecipe(savedId) case final own?) return OpenedCopy(own);
      } catch (e) {
        AppLogger.warning('Saved copy not read: ${e.runtimeType}');
      }
    }
    return OpenedCopy(copy, received: shared);
  }

  /// The copy a notice names by the id of its row, or null when the id is not
  /// one: a notice about an older share names the recipe.
  static Future<OpenedCopy?> byShareId(
    String shareId, {
    required SocialRecipeCoordinator coordinator,
    required Future<Recipe?> Function(String id) ownRecipe,
  }) async {
    final shared = await coordinator.getSharedRecipeById(shareId);
    return shared == null
        ? null
        : of(shared, coordinator: coordinator, ownRecipe: ownRecipe);
  }
}
