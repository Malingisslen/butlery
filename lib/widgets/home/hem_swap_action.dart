import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';

/// Swaps tonight's planned dish for another the whole household can eat;
/// Ångra puts the earlier dish back.
Future<void> swapPlannedHemDish(
  BuildContext context,
  HemViewModel viewModel,
) async {
  final l10n = context.l10n;
  final result = await viewModel.swapPlannedDish();
  final swap = result.swap;
  if (!context.mounted) return;
  switch (result.status) {
    case HemSwapStatus.swapped when swap != null:
      SnackBarUtils.showUndo(
        context,
        l10n.weeklyMealReplacedUndo(swap.from.title, swap.to.title),
        onUndo: () => viewModel.undoDishSwap(swap),
      );
    case HemSwapStatus.readFailed:
      SnackBarUtils.showFailure(context, what: l10n.weeklyPlanReadFailed);
    case HemSwapStatus.saveFailed:
      SnackBarUtils.showFailure(context, what: l10n.weeklyMenuSaveFailed);
    case HemSwapStatus.swapped:
    case HemSwapStatus.unchanged:
      break;
  }
}
