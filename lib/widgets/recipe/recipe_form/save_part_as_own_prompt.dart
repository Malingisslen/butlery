import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/recipe_form/missing_part_resolution.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/widgets/common/dialogs/confirmation_dialogs.dart';

/// After a dish with typed-in parts is saved: one question per part, "Spara X
/// som eget recept?" (BUT-2518/2519 del 5c). Declining keeps the part only in
/// the dish, and a failed save says so and never undoes the dish.
class SavePartAsOwnPrompt {
  const SavePartAsOwnPrompt._();

  static Future<void> ask(
    BuildContext context,
    RecipeFormViewModel viewModel,
    Recipe dish,
    List<TypedPartDraft> drafts,
  ) async {
    for (final draft in drafts) {
      if (!context.mounted) return;
      final l10n = context.l10n;
      final save = await ConfirmationDialogs.showConfirmationDialog(
        context,
        title: l10n.savePartAsOwnTitle(draft.heading),
        message: l10n.savePartAsOwnBody(dish.title),
        confirmText: l10n.savePartAsOwnSave,
        cancelText: l10n.savePartAsOwnOnlyHere(dish.title),
      );
      if (!save || !context.mounted) continue;
      final ok = await viewModel.savePartAsOwn(draft, dish);
      if (!ok && context.mounted) {
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.errorCouldNotAddRecipe,
        );
      }
    }
  }
}
