import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/dialogs/destructive_confirmation_dialog.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';

/// The owner's control over the page text kept from a link import
/// (källtext): shown in the recipe editor while a stored text exists, with
/// "Ta bort". The text cannot be brought back in the app, so the delete is
/// confirmed first (BUT-954 class 2).
class StoredSourceTextRow extends StatelessWidget {
  const StoredSourceTextRow({required this.viewModel, super.key});

  final RecipeFormViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) {
        if (!viewModel.hasStoredSourceText) return const SizedBox.shrink();
        final l10n = context.l10n;
        final busy = viewModel.isDeletingStoredSourceText;
        return Padding(
          padding: const EdgeInsets.only(bottom: AppDimensions.formBlockGap),
          child: ButleryItemRow(
            key: const ValueKey('stored-source-text-row'),
            title: l10n.sourceTextSavedLabel,
            leadingIcon: ButleryIcons.file,
            padded: false,
            trailing: ButleryTextButton(
              key: const ValueKey('stored-source-text-delete'),
              label: l10n.commonRemove,
              semanticLabel: l10n.sourceTextDeleteSemantic,
              tone: ButleryTextButtonTone.danger,
              busy: busy,
              onPressed: busy ? null : () => _confirmAndDelete(context),
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmAndDelete(BuildContext context) async {
    final l10n = context.l10n;
    final confirmed = await DestructiveConfirmationDialog.show(
      context,
      title: l10n.sourceTextDeleteConfirmTitle,
      message: l10n.sourceTextDeleteConfirmBody,
      irreversible: true,
      primaryActionText: l10n.sourceTextDeleteConfirmAction,
    );
    if (confirmed != true || !context.mounted) return;
    await _delete(context);
  }

  Future<void> _delete(BuildContext context) async {
    final l10n = context.l10n;
    final deleted = await viewModel.deleteStoredSourceText();
    if (!context.mounted) return;
    if (deleted) {
      SnackBarUtils.showSuccess(context, l10n.sourceTextDeleted);
      return;
    }
    SnackBarUtils.showFailure(
      context,
      what: l10n.sourceTextDeleteFailed,
      preserved: l10n.sourceTextDeleteFailedPreserved,
      action: FailureAction.retry(() => _delete(context)),
    );
  }
}
