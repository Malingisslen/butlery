// lib/views/skriv_sjalv_recept_view.dart

import 'package:flutter/material.dart';
import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/views/recipe_form/recipe_form_mode.dart';
import 'package:butlery/views/recipe_form_view.dart';

/// New recipe, template copy or import review; the form itself lives in
/// [RecipeFormView].
class SkrivSjalvReceptView extends StatelessWidget {
  final Recipe? initialRecipe;
  final bool isTemplate;

  /// The import found no ingredient lines; the form explains the empty list.
  final bool importedWithoutIngredients;

  /// Sides and variants the import named; offered as links to own recipes.
  final List<String> relatedRecipeNames;

  /// After a successful save, navigate to the new recipe's detail page (default)
  /// so the user sees what they created. Onboarding passes false to keep its own
  /// flow — see `RecipeSaveNavigation`.
  final bool navigateToDetailOnSave;

  const SkrivSjalvReceptView({
    super.key,
    this.initialRecipe,
    this.isTemplate = false,
    this.importedWithoutIngredients = false,
    this.relatedRecipeNames = const [],
    this.navigateToDetailOnSave = true,
    this.adjustSteps = false,
    this.stepSwaps = const [],
  });

  final bool adjustSteps;
  final List<ShownSwap> stepSwaps;

  @override
  Widget build(BuildContext context) {
    return RecipeFormView(
      entry: isTemplate ? RecipeFormEntry.template : RecipeFormEntry.newRecipe,
      recipe: initialRecipe,
      importedWithoutIngredients: importedWithoutIngredients,
      relatedRecipeNames: relatedRecipeNames,
      navigateToDetailOnSave: navigateToDetailOnSave,
      adjustSteps: adjustSteps,
      stepSwaps: stepSwaps,
    );
  }
}
