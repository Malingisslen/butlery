// lib/views/recipe_form/recipe_form_mode.dart

/// Which entry the shared recipe form was opened from. The layout differs per
/// entry; the wrappers `SkrivSjalvReceptView` and `EditRecipeView` pick one.
enum RecipeFormEntry {
  newRecipe,
  template,
  edit;

  bool get isEdit => this == RecipeFormEntry.edit;
  bool get isTemplate => this == RecipeFormEntry.template;
}
