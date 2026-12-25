// lib/views/recipe_form/recipe_form_mode.dart

/// Which entry the shared recipe form was opened from. The layout differs per
/// entry; the wrappers `SkrivSjalvReceptView` and `EditRecipeView` pick one,
/// and `Routes.voiceImport` opens [voice].
enum RecipeFormEntry {
  newRecipe,
  voice,
  template,
  edit;

  bool get isEdit => this == RecipeFormEntry.edit;
  bool get isVoice => this == RecipeFormEntry.voice;
  bool get isTemplate => this == RecipeFormEntry.template;
}

/// What the form hands its opener when it is left for good without a recipe.
/// A saved recipe is handed over itself; going back hands over nothing.
enum RecipeFormExit { discarded }
