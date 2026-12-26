import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/views/recipe_form/recipe_form_mode.dart';
import 'package:butlery/views/recipe_form_view.dart';
import 'package:butlery/views/skriv_sjalv_recept_view.dart';

/// Builds the recipe form for `Routes.manualEntry` from its route arguments.
///
/// Kept out of `AppRouter.generateRoute` so the argument decode can be tested
/// without the router's auth check, and so the import callers write the same
/// key the decode reads.
abstract final class ManualEntryRoute {
  static const importedWithoutIngredientsKey = 'importedWithoutIngredients';
  static const relatedRecipeNamesKey = 'relatedRecipeNames';

  /// "Justera stegen": the form opens at its steps and says that it saves a
  /// recipe of its own.
  static const adjustStepsKey = 'adjustSteps';

  /// The week's swaps, shown beside those steps.
  static const stepSwapsKey = 'stepSwaps';

  static bool hasNoIngredients(Recipe recipe) =>
      recipe.ingredients.every((i) => i.trim().isEmpty);

  /// "Tala in recept": the same form, opened in its Tala in entry. Nothing
  /// starts recording until a microphone in a field is tapped.
  static RecipeFormView voicePage() =>
      const RecipeFormView(entry: RecipeFormEntry.voice);

  static SkrivSjalvReceptView page(Object? arguments) {
    if (arguments is! Map<String, dynamic>) {
      return const SkrivSjalvReceptView();
    }
    return SkrivSjalvReceptView(
      initialRecipe: arguments['initialRecipe'],
      isTemplate: arguments['isTemplate'] as bool? ?? false,
      importedWithoutIngredients:
          arguments[importedWithoutIngredientsKey] as bool? ?? false,
      relatedRecipeNames: [
        if (arguments[relatedRecipeNamesKey] case final List names)
          for (final n in names)
            if (n is String) n,
      ],
      // Onboarding opens the form mid-wizard and passes false so save pops
      // back into its flow instead of flinging the user to a recipe detail.
      navigateToDetailOnSave:
          arguments['navigateToDetailOnSave'] as bool? ?? true,
      adjustSteps: arguments[adjustStepsKey] as bool? ?? false,
      stepSwaps: arguments[stepSwapsKey] as List<ShownSwap>? ?? const [],
    );
  }
}
