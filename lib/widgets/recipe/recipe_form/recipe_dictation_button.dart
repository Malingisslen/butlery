import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/widgets/voice/voice_prompt_button.dart';

/// Which part of the recipe the microphone fills.
enum RecipeDictationPart { ingredients, steps }

/// "Tala in" beside an ingredient or step heading: what is said goes after
/// what is already written, with Ångra in the snackbar.
class RecipeDictationButton extends StatelessWidget {
  final RecipeFormViewModel viewModel;
  final RecipeDictationPart part;

  const RecipeDictationButton({
    super.key,
    required this.viewModel,
    required this.part,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ingredients = part == RecipeDictationPart.ingredients;
    return VoicePromptButton(
      compact: true,
      startTooltip: ingredients
          ? l10n.recipeDictateIngredients
          : l10n.recipeDictateSteps,
      rationaleTitle: l10n.recipeDictateMicRationaleTitle,
      rationaleBody: l10n.voiceMicRationaleBody,
      onTranscript: (text) {
        final written = ingredients
            ? viewModel.appendSpokenIngredients(text)
            : viewModel.appendSpokenInstructions(text);
        if (written.lines.isEmpty || !context.mounted) return;
        SnackBarUtils.showUndo(
          context,
          l10n.recipeDictationAdded,
          onUndo: () => ingredients
              ? viewModel.removeSpokenIngredients(written)
              : viewModel.removeSpokenInstructions(written),
        );
      },
    );
  }
}
