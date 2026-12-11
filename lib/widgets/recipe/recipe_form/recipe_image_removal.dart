import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';

/// Removes the picture at [index] and offers Ångra. The Storage file is only
/// deleted when the recipe is saved, so Ångra needs no new upload and puts the
/// picture back where it was.
Future<void> removeRecipeImageWithUndo(
  BuildContext context,
  RecipeFormViewModel viewModel,
  int index,
) async {
  await viewModel.removeImageAt(index);
  if (!context.mounted || !viewModel.hasPendingImageDeletion) return;
  SnackBarUtils.showUndo(
    context,
    context.l10n.imageRemovedUndoMessage,
    onUndo: viewModel.restoreLastImageDeletion,
  );
}
