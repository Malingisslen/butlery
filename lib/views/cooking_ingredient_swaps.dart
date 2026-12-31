part of 'cooking_mode_view.dart';

/// Saves the swap and offers Ångra; a swap writes to the recipe for good, so
/// the way back is on the confirmation itself.
///
/// P5-U09: the failure is the three-part failure snackbar
/// (content-style-guide.md:87-97): the swap was not saved, the recipe is
/// unchanged, and Försök igen saves the same swap again. The service reports
/// most failures by returning false rather than throwing
/// (personal_recipe_module.dart), so false is a failure too.
@visibleForTesting
Future<void> persistCookingSubstitution(
  BuildContext context,
  UnifiedRecipeService recipeService, {
  required Recipe recipe,
  required int index,
  required IngredientSubstitution swap,
  ValueChanged<Recipe>? onRecipeChanged,
}) async {
  IngredientSwapUndo? undo;
  var stale = false;
  try {
    undo = await applyIngredientSwap(
      recipeService,
      recipe: recipe,
      index: index,
      swap: swap,
    );
  } on IngredientLineChanged {
    stale = true;
  } catch (e) {
    AppLogger.error('Cooking-mode ingredient substitution failed', e);
  }
  if (!context.mounted) return;
  // A failure stays until tapped; the new outcome replaces it rather than
  // queueing behind it, so a later success is not hidden by a stale error.
  ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
  void publish() {
    final saved = recipeService.getRecipeById(recipe.id);
    if (saved != null) onRecipeChanged?.call(saved);
  }

  final restore = undo;
  if (restore != null) {
    publish();
    SnackBarUtils.showUndo(
      context,
      context.l10n.cookingModeSubstitutionApplied,
      onUndo: () => _undoCookingSubstitution(context, restore, publish),
    );
    return;
  }
  // The line changed elsewhere: show what the recipe holds now, no retry.
  if (stale) publish();
  SnackBarUtils.showFailure(
    context,
    what: context.l10n.cookingModeSubstitutionFailed,
    preserved: context.l10n.cookingModeRecipeUnchanged,
    action: stale
        ? null
        : FailureAction.retry(
            () => persistCookingSubstitution(
              context,
              recipeService,
              recipe: recipe,
              index: index,
              swap: swap,
              onRecipeChanged: onRecipeChanged,
            ),
          ),
  );
}

Future<void> _undoCookingSubstitution(
  BuildContext context,
  IngredientSwapUndo restore,
  VoidCallback publish,
) async {
  var restored = false;
  try {
    restored = await restore();
  } catch (e) {
    AppLogger.error('Undoing the ingredient substitution failed', e);
  }
  if (!context.mounted) return;
  if (restored) {
    publish();
    return;
  }
  SnackBarUtils.showFailure(
    context,
    what: context.l10n.ingredientSwapUndoFailed,
  );
}
