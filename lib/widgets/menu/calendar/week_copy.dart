import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:flutter/widgets.dart';

/// BUT-1043: confirm, then copy the visible week's entries into next week
/// via the additive `copyWeek` primitive. The result snackbar distinguishes
/// "N copied", "nothing to copy" (count 0), and failure (null).
Future<void> copyWeekToNextWithResult(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
) async {
  final confirmed = await showButleryDialog<bool>(
    context: context,
    builder: (dialogContext) => ButleryDialog.confirm(
      title: dialogContext.l10n.weeklyMenuCopyToNextConfirmTitle,
      message: dialogContext.l10n.weeklyMenuCopyToNextConfirmBody,
      primaryLabel: dialogContext.l10n.commonContinue,
    ),
  );
  if (confirmed != true || !context.mounted) return;
  final copied = await vm.copyWeekToNext();
  if (!context.mounted) return;
  if (copied == null) {
    SnackBarUtils.showFailure(
      context,
      what: context.l10n.weeklyMenuCopyToNextFailed,
    );
    return;
  }
  SnackBarUtils.showSuccess(
    context,
    context.l10n.weeklyMenuCopyToNextResult(copied),
  );
}
