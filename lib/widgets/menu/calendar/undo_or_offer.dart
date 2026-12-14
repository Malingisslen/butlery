import 'package:flutter/widgets.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/utils/undo_window.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

/// Ångra on a household week runs only while the dish is as my action left it
/// (BUT-2561): someone else may have changed it since, and the old dish would
/// then silently replace their change. Otherwise a neutral notice offers
/// "Lägg tillbaka", which lays the old dish on as a new change. A personal
/// week runs [apply] as before.
void undoOrOffer(
  BuildContext context,
  WeeklyMenuPlanViewModel vm, {
  required bool Function(WeeklyMenuPlan plan) asLeft,
  required VoidCallback apply,
}) {
  final plan = vm.plan;
  if (plan == null || plan.householdId == null || asLeft(plan)) {
    apply();
    return;
  }
  if (!context.mounted) return;
  final l10n = context.l10n;
  SnackBarUtils.showInfo(
    context,
    l10n.menuUndoWeekChanged,
    duration: kUndoWindow,
    actionLabel: l10n.menuUndoPutBack,
    onAction: apply,
  );
}
