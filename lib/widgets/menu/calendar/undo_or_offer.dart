import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/utils/undo_window.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

/// Ångra on a household week runs only while the dish is as my action left it
/// (BUT-2561): someone else may have changed it since, and the old dish would
/// then silently replace their change. Otherwise, and when the Ångra itself
/// is refused, [offerPutBack] lays the old dish [old] on as a new change that
/// never writes over anyone's. A personal week runs [apply] as before.
Future<void> undoOrOffer(
  BuildContext context,
  WeeklyMenuPlanViewModel vm, {
  required WeeklyMenuPlanEntry old,
  required bool Function(WeeklyMenuPlan plan) asLeft,
  required Future<bool> Function() apply,

  /// The other dishes and the party [old]'s change took away (BUT-2546), laid
  /// back with it.
  List<WeeklyMenuPlanEntry> extras = const [],
  WeekParties? parties,
}) async {
  final plan = vm.plan;
  if (plan == null || plan.householdId == null) {
    await apply();
    return;
  }
  if (asLeft(plan)) {
    if (await apply() || vm.error != null) return;
  }
  if (context.mounted) {
    offerPutBack(context, vm, [old, ...extras], parties: parties);
  }
}

/// "Veckan hade ändrats, så Ångra gick inte." with "Lägg tillbaka", which
/// lays [entries] and [parties] on the week as it is now
/// ([WeeklyMenuPlanViewModel.putBack]).
void offerPutBack(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  List<WeeklyMenuPlanEntry> entries, {
  WeekParties? parties,
}) {
  final plan = vm.plan;
  if (plan == null) return;
  final l10n = context.l10n;
  // With nothing left to put back the notice stands alone, not as a dead
  // button.
  final changes = vm.canPutBack(entries, parties: parties);
  SnackBarUtils.showInfo(
    context,
    l10n.menuUndoWeekChanged,
    duration: kUndoWindow,
    actionLabel: changes ? l10n.menuUndoPutBack : null,
    onAction: changes
        ? () =>
              unawaited(vm.putBack(entries, weekId: plan.id, parties: parties))
        : null,
  );
}
