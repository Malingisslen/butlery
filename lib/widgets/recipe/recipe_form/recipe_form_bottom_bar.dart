// lib/widgets/recipe/recipe_form/recipe_form_bottom_bar.dart
//
// The recipe form's footer: one primary "Spara recept" ("Skicka förslaget"
// while suggesting a change), or the permission row with "Spara min kopia"
// next to it on a recipe shared for editing.
library;

import 'package:flutter/material.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/permissions/edit_mode.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_save_blocker.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/widgets/common/layout/layout_containers.dart';
import 'package:butlery/widgets/common/utility_components.dart';
import 'package:butlery/widgets/recipe/recipe_form/save_blocked_hint.dart';

class RecipeFormBottomBar extends StatelessWidget {
  const RecipeFormBottomBar({
    super.key,
    required this.viewModel,
    required this.isEdit,
    required this.busy,
    required this.triedIncompleteSave,
    required this.onSave,
    required this.onFork,
    required this.onDiscardImport,
  });

  final RecipeFormViewModel viewModel;
  final bool isEdit;
  final bool busy;
  final bool triedIncompleteSave;
  final VoidCallback onSave;
  final VoidCallback onFork;
  final VoidCallback onDiscardImport;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final mode = viewModel.editModeEnum;
    // Shared modes keep the permission row, which pairs save with fork.
    final shared =
        isEdit &&
        viewModel.editMode != null &&
        mode != EditMode.owner &&
        mode != EditMode.edit;
    if (shared) {
      return BottomActionContainer(
        child: UtilityComponents.permissionsActionButtons(
          context: context,
          editMode: mode ?? EditMode.noAccess,
          saveLabel: l10n.recipeSave,
          onSave: viewModel.isSaving || !viewModel.isValid ? null : onSave,
          onFork: viewModel.isForking || !viewModel.isValid ? null : onFork,
          isSaving: viewModel.isSaving,
          isForking: viewModel.isForking,
          isExpanded: true,
        ),
      );
    }

    final blockers = viewModel.isValid
        ? const <RecipeSaveBlocker>[]
        : viewModel.saveBlockers;
    return BottomActionContainer(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (triedIncompleteSave && blockers.isNotEmpty)
            SaveBlockedHint(blockers: blockers),
          // BUT-403: `btn-save-recipe` identifier for browser a11y tree.
          Semantics(
            identifier: 'btn-save-recipe',
            child: SizedBox(
              width: double.infinity,
              // Busy keeps the name and draws the plate line.
              child: FormButton(
                key: const ValueKey('recipe-form-save'),
                label: isEdit && viewModel.suggestsChange
                    ? l10n.recipeSuggestionSend
                    : l10n.recipeSave,
                busy: busy,
                onPressed: onSave,
              ),
            ),
          ),
          if (viewModel.isImportReview)
            Padding(
              padding: const EdgeInsets.only(top: AppDimensions.space8),
              child: ButleryTextButton(
                key: const ValueKey('importReviewDiscard'),
                label: l10n.importReviewDiscard,
                tone: ButleryTextButtonTone.link,
                expanded: true,
                onPressed: busy ? null : onDiscardImport,
              ),
            ),
        ],
      ),
    );
  }
}
