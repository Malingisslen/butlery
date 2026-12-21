import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/os_permission_helper.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/services/import/voice_transcript_assembler.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/widgets/voice/voice_prompt_button.dart';

/// Which part of the recipe the microphone fills.
enum RecipeDictationPart { ingredients, steps }

/// "Tala in" beside an ingredient or step heading: what is said goes after
/// what is already written, with Ångra in the snackbar.
class RecipeDictationButton extends StatelessWidget {
  final RecipeFormViewModel viewModel;
  final RecipeDictationPart part;
  final PermissionGateway permissionGateway;

  const RecipeDictationButton({
    super.key,
    required this.viewModel,
    required this.part,
    this.permissionGateway = const DefaultPermissionGateway(),
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ingredients = part == RecipeDictationPart.ingredients;
    return VoicePromptButton(
      permissionGateway: permissionGateway,
      startTooltip: ingredients
          ? l10n.recipeDictateIngredients
          : l10n.recipeDictateSteps,
      rationaleTitle: l10n.recipeDictateMicRationaleTitle,
      rationaleBody: l10n.voiceMicRationaleBody,
      onTranscript: (text) {
        final written = ingredients
            ? viewModel.appendSpokenIngredients(text)
            : viewModel.appendSpokenInstructions(text);
        if (!context.mounted) return;
        if (written.lines.isEmpty) {
          SnackBarUtils.showInfo(
            context,
            written.skipped > 0
                ? l10n.recipeDictationFull
                : l10n.recipeDictationNothing,
          );
          return;
        }
        SnackBarUtils.showUndo(
          context,
          written.skipped > 0
              ? l10n.recipeDictationFull
              : l10n.recipeDictationAdded,
          onUndo: () => ingredients
              ? viewModel.removeSpokenIngredients(written)
              : viewModel.removeSpokenInstructions(written),
        );
      },
    );
  }
}

/// "Tala in" in the title field of the Tala in entry: what is said replaces
/// the title, with Ångra putting the earlier one back.
class RecipeTitleDictationButton extends StatelessWidget {
  final RecipeFormViewModel viewModel;
  final TextEditingController? controller;
  final PermissionGateway permissionGateway;

  const RecipeTitleDictationButton({
    super.key,
    required this.viewModel,
    required this.controller,
    this.permissionGateway = const DefaultPermissionGateway(),
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return VoicePromptButton(
      permissionGateway: permissionGateway,
      startTooltip: l10n.recipeDictateTitle,
      rationaleTitle: l10n.recipeDictateMicRationaleTitle,
      rationaleBody: l10n.voiceMicRationaleBody,
      onTranscript: (text) {
        final spoken = cleanSpokenTitle(text);
        if (!context.mounted) return;
        if (spoken.isEmpty) {
          SnackBarUtils.showInfo(context, l10n.recipeDictationNothing);
          return;
        }
        final previous = viewModel.title;
        controller?.text = spoken;
        viewModel.setTitle(spoken);
        SnackBarUtils.showUndo(
          context,
          l10n.recipeDictationTitleSet,
          onUndo: () {
            controller?.text = previous;
            viewModel.setTitle(previous);
          },
        );
      },
    );
  }
}
