import 'package:flutter/widgets.dart';

import 'package:butlery/models/recipe/recipe_line_limits.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_save_blocker.dart';

/// What is wrong with one filled ingredient line or step.
enum RecipeRowProblem { tooLong, notAllowed }

/// The one rule for a filled row: the form's field validators and
/// [recipeSaveBlockers] both ask it, so a row that stops the save is always
/// a row the hint can name. [cleanCheck] is the content filter's validator.
RecipeRowProblem? recipeRowProblem(
  String value, {
  required int maxLength,
  required FormFieldValidator<String> cleanCheck,
}) {
  if (value.length > maxLength) return RecipeRowProblem.tooLong;
  if (cleanCheck(value) != null) return RecipeRowProblem.notAllowed;
  return null;
}

/// Everything that stops a save: the title and the description, then each section that is empty or has a row the save refuses, then
/// [RecipeSaveBlocker.internal] when nothing the user typed is wrong but
/// [bookkeepingConsistent] says the form's own state disagrees with itself.
///
/// Empty rows are skipped: the save drops them. [stepsOptional] is for a
/// recipe that came without steps, as a post often does.
List<RecipeSaveBlocker> recipeSaveBlockers({
  required String title,
  required String description,
  required FormFieldValidator<String> titleCleanCheck,
  required FormFieldValidator<String> descriptionCleanCheck,
  required List<String> ingredients,
  required List<String> steps,
  required FormFieldValidator<String> ingredientCleanCheck,
  required FormFieldValidator<String> stepCleanCheck,
  required bool Function() bookkeepingConsistent,
  bool stepsOptional = false,
}) {
  final blockers = <RecipeSaveBlocker>[
    if (title.trim().isEmpty)
      RecipeSaveBlocker.title
    else if (title.trim().length < RecipeLineLimits.titleMin)
      RecipeSaveBlocker.titleTooShort
    else if (title.length > RecipeLineLimits.title)
      RecipeSaveBlocker.titleTooLong
    else if (titleCleanCheck(title) != null)
      RecipeSaveBlocker.titleNotAllowed,
    if (description.length > RecipeLineLimits.description)
      RecipeSaveBlocker.descriptionTooLong
    else if (descriptionCleanCheck(description) != null)
      RecipeSaveBlocker.descriptionNotAllowed,
    if (!ingredients.any((i) => i.trim().isNotEmpty))
      RecipeSaveBlocker.ingredients,
    for (var i = 0; i < ingredients.length; i++)
      if (ingredients[i].trim().isNotEmpty)
        ?switch (recipeRowProblem(
          ingredients[i],
          maxLength: RecipeLineLimits.ingredient,
          cleanCheck: ingredientCleanCheck,
        )) {
          RecipeRowProblem.tooLong => RecipeSaveBlocker.ingredientTooLong(i),
          RecipeRowProblem.notAllowed => RecipeSaveBlocker.ingredientNotAllowed(
            i,
          ),
          null => null,
        },
    if (!stepsOptional && !steps.any((s) => s.trim().isNotEmpty))
      RecipeSaveBlocker.instructions,
    for (var i = 0; i < steps.length; i++)
      if (steps[i].trim().isNotEmpty)
        ?switch (recipeRowProblem(
          steps[i],
          maxLength: RecipeLineLimits.step,
          cleanCheck: stepCleanCheck,
        )) {
          RecipeRowProblem.tooLong => RecipeSaveBlocker.stepTooLong(i),
          RecipeRowProblem.notAllowed => RecipeSaveBlocker.stepNotAllowed(i),
          null => null,
        },
  ];
  if (blockers.isEmpty && !bookkeepingConsistent()) {
    blockers.add(RecipeSaveBlocker.internal);
  }
  return blockers;
}
