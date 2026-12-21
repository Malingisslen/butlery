// lib/views/edit_recipe_view.dart

import 'package:flutter/material.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/views/recipe_form/recipe_form_mode.dart';
import 'package:butlery/views/recipe_form_view.dart';

/// Edits a stored recipe; the form itself lives in [RecipeFormView].
class EditRecipeView extends StatelessWidget {
  final Recipe recipe;

  const EditRecipeView({super.key, required this.recipe});

  @override
  Widget build(BuildContext context) {
    return RecipeFormView(entry: RecipeFormEntry.edit, recipe: recipe);
  }
}
