/// What the overflow tray and the selection bar do on the week calendar,
/// moved out of `calendar_weekly_menu_widget.dart` to keep it under the file
/// limit.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/move_target_sheet.dart';
import 'package:butlery/widgets/menu/party/party_week_actions.dart';

/// Q5-01: "Släng resten" empties the tray at once, with the 7 s Ångra of
/// a class-1 delete.
void discardOverflowWithUndo(BuildContext context, WeeklyMenuPlanViewModel vm) {
  final discarded = vm.discardOverflow();
  if (discarded == null) return;
  SnackBarUtils.showUndo(
    context,
    context.l10n.weeklyMenuOverflowDiscarded(discarded.count),
    onUndo: () => vm.undoDiscardOverflow(discarded),
  );
}

/// BUT-1043: pick a (day, slot) target, then bulk-move every selected entry
/// there in a single persisted write. No-op-safe: an empty pick or empty
/// selection just returns. Asks first about a dish a party's guests may not
/// eat; Avbryt keeps the selection, and so does a move refused because it would
/// take a party to a day that is over.
Future<void> moveSelectionWithResult(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
) async {
  if (vm.selectedCount == 0) return;
  final target = await showMoveTargetSheet(context, plan: vm.plan);
  if (target == null || !context.mounted) return;
  final plan = vm.plan;
  if (plan != null &&
      plan.entries.any(
        (e) =>
            vm.isSelected(e.id) && plan.moveEndsNeeds(e, target.$1, target.$2),
      )) {
    SnackBarUtils.showInfo(context, context.l10n.partyMovePassedDay);
    return;
  }
  if (!await confirmDishesForGuests(
    context,
    vm,
    vm.guestDishesOfBulkMove(toDay: target.$1, toSlot: target.$2),
  )) {
    return;
  }
  final moved = await vm.bulkMoveSelected(toDay: target.$1, toSlot: target.$2);
  if (!context.mounted) return;
  if (moved == null) {
    SnackBarUtils.showFailure(context, what: context.l10n.weeklyMenuMoveFailed);
    return;
  }
  SnackBarUtils.showSuccess(context, context.l10n.weeklyMenuMovedResult(moved));
}
