import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_form_state.dart';

/// The owner's stored page text of the recipe being edited (källtext): read
/// once when the form opens, and deleted on request.
class StoredSourceText {
  StoredSourceText({
    required RecipeFormState state,
    required UnifiedRecipeService recipeService,
    required void Function() notify,
    required bool Function() isDisposed,
  }) : _state = state,
       _recipeService = recipeService,
       _notify = notify,
       _isDisposed = isDisposed;

  final RecipeFormState _state;
  final UnifiedRecipeService _recipeService;
  final void Function() _notify;
  final bool Function() _isDisposed;

  bool _deleting = false;

  /// Whether a stored text was read and is still there.
  bool get isPresent => _state.storedSourceText != null;

  bool get isDeleting => _deleting;

  /// Reads the stored text of [recipeId] into the form. A failed read
  /// leaves it absent, which hides the control; the text is kept.
  Future<void> load(String recipeId) async {
    try {
      final text = await _recipeService.readSourceText(recipeId);
      if (_isDisposed()) return;
      _state.attachStoredSourceText(text);
    } catch (e) {
      AppLogger.warning('Stored page text not read: ${e.runtimeType}');
    }
  }

  /// Deletes the stored text of the recipe being edited and forgets it in
  /// the form. False when the delete failed; the text then stays.
  Future<bool> delete() async {
    final recipeId = _state.originalRecipe?.id;
    if (recipeId == null || _deleting) return false;
    _deleting = true;
    _notify();
    var deleted = false;
    try {
      deleted = await _recipeService.deleteSourceText(recipeId);
    } catch (e) {
      AppLogger.warning('Stored page text not deleted: ${e.runtimeType}');
    }
    if (_isDisposed()) return deleted;
    _deleting = false;
    if (deleted) _state.forgetSourceText();
    _notify();
    return deleted;
  }
}
