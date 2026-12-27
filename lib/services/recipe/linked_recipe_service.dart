import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe/linked_recipe.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/recipe_link_repository.dart';

/// Opens the recipe behind an open link (BUT-681).
class LinkedRecipeService extends BaseService {
  LinkedRecipeService({
    required RecipeLinkRepository repository,
    required Future<Recipe?> Function(String recipeId) readOwnRecipe,
    required bool Function() isOnline,
    this.ownLookupBudget = const Duration(seconds: 5),
  }) : _repository = repository,
       _readOwnRecipe = readOwnRecipe,
       _isOnline = isOnline;

  final RecipeLinkRepository _repository;
  final Future<Recipe?> Function(String recipeId) _readOwnRecipe;
  final bool Function() _isOnline;

  /// How long the page may wait to learn whether the link is the user's own.
  final Duration ownLookupBudget;

  @override
  String get serviceName => 'LinkedRecipeService';

  /// The recipe behind [code]. The user's own rows are asked first, so a link
  /// of theirs opens their recipe and not a copy to save.
  ///
  /// Throws a [LinkedRecipeException] and nothing else.
  Future<LinkedRecipe> open(String code) async {
    if (!isRecipeLinkCode(code)) {
      throw const LinkedRecipeException(LinkedRecipeFailure.gone);
    }
    try {
      final own = await _ownRecipe(code);
      if (own != null) return LinkedRecipe.own(own);
      return await _repository.readLinkedRecipe(code);
    } on LinkedRecipeException catch (e) {
      // Android reports a call that never left the phone as `internal`.
      if (e.failure == LinkedRecipeFailure.other && !_isOnline()) {
        throw const LinkedRecipeException(LinkedRecipeFailure.offline);
      }
      rethrow;
    } catch (e) {
      AppLogger.warning('$serviceName: link not opened: ${e.runtimeType}');
      throw LinkedRecipeException(
        _isOnline() ? LinkedRecipeFailure.other : LinkedRecipeFailure.offline,
      );
    }
  }

  /// Null also when the lookup failed: the server then shows the user their
  /// recipe as anyone sees it, which is better than nothing.
  Future<Recipe?> _ownRecipe(String code) async {
    final String? id;
    try {
      id = await _repository.ownRecipeIdFor(code).timeout(ownLookupBudget);
    } on LinkedRecipeException {
      rethrow;
    } catch (e) {
      AppLogger.warning('$serviceName: own links not read: ${e.runtimeType}');
      return null;
    }
    return id == null ? null : _readOwnRecipe(id);
  }
}
