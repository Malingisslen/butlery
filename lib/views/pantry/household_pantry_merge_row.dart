/// The quiet row at the top of the pantry that offers to merge a person's own
/// pantry, and fridge and freezer boxes, into their household's (BUT-2561
/// del 4). One tap moves both. The merge cannot be undone, so it asks first;
/// the row is there only while the view model counts something of their own
/// waiting.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/pantry/pantry_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/dialogs/base_dialog.dart';

class HouseholdPantryMergeRow extends StatefulWidget {
  const HouseholdPantryMergeRow({super.key});

  @override
  State<HouseholdPantryMergeRow> createState() =>
      _HouseholdPantryMergeRowState();
}

class _HouseholdPantryMergeRowState extends State<HouseholdPantryMergeRow> {
  bool _busy = false;

  Future<void> _merge() async {
    final l10n = context.l10n;
    final viewModel = context.read<PantryViewModel>();
    final withBoxes = viewModel.ownBoxesToMerge > 0;
    final confirmed = await ConfirmationDialog.show(
      context,
      title: withBoxes
          ? l10n.pantryMergeConfirmTitleWithBoxes
          : l10n.pantryMergeConfirmTitle,
      message: withBoxes
          ? l10n.pantryMergeConfirmBodyWithBoxes
          : l10n.pantryMergeConfirmBody,
      primaryActionText: l10n.pantryMergeAction,
      secondaryActionText: l10n.commonCancel,
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    final outcome = await viewModel.mergeOwnPantry();
    // The row disappears on success, so this may already be unmounted.
    if (!mounted) return;
    setState(() => _busy = false);
    switch (outcome) {
      case PantryMergeOutcome.merged:
        SnackBarUtils.showSuccess(
          context,
          withBoxes ? l10n.pantryMergeDoneWithBoxes : l10n.pantryMergeDone,
        );
      case PantryMergeOutcome.tooLarge:
        SnackBarUtils.showFailure(context, what: l10n.pantryMergeTooLarge);
      case PantryMergeOutcome.boxesTooLarge:
        SnackBarUtils.showFailure(context, what: l10n.mealBoxMergeTooLarge);
      case PantryMergeOutcome.disabled:
        SnackBarUtils.showFailure(context, what: l10n.pantryMergeDisabled);
      case PantryMergeOutcome.failed:
        SnackBarUtils.showFailure(
          context,
          what: l10n.pantryMergeFailed,
          action: FailureAction.retry(_merge),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final (items, boxes) = context.select<PantryViewModel, (int, int)>(
      (vm) => (vm.ownItemsToMerge, vm.ownBoxesToMerge),
    );
    if (items <= 0 && boxes <= 0) return const SizedBox.shrink();
    final l10n = context.l10n;
    final text = boxes <= 0
        ? l10n.pantryMergeRowText(items)
        : items <= 0
        ? l10n.mealBoxMergeRowText(boxes)
        : l10n.pantryMergeRowBothText(items, boxes);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppDimensions.layoutMarginOf(context),
        0,
        AppDimensions.layoutMarginOf(context),
        AppDimensions.space8,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: AppTextStyles.bodyMedium.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: AppDimensions.space8),
          ButleryTextButton(
            label: l10n.pantryMergeAction,
            busy: _busy,
            onPressed: _busy ? null : _merge,
          ),
        ],
      ),
    );
  }
}
