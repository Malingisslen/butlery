/// What the overflow tray and the selection bar do on the week calendar,
/// moved out of `calendar_weekly_menu_widget.dart` to keep it under the file
/// limit.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/move_target_sheet.dart';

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

/// P5-U23: "Lägg i vecka N" in the tray. The receipt names the week; a
/// refusal is already on screen as the calendar's error state.
Future<void> placeOverflowInNextWeekWithReceipt(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
) async {
  final week = vm.overflowReason?.nextWeekStart;
  final moved = await vm.placeOverflowInNextWeek();
  // Nothing fitted there either: no receipt ("0 rätter" is never a
  // success); the tray now says that week had no free places and offers
  // no further week.
  if (!context.mounted || moved == null || moved == 0 || week == null) {
    return;
  }
  SnackBarUtils.showSuccess(
    context,
    context.l10n.weeklyMenuOverflowMovedToNextWeek(
      moved,
      IsoWeekUtils.isoWeekNumber(week),
    ),
  );
}

/// BUT-1043: pick a (day, slot) target, then bulk-move every selected entry
/// there in a single persisted write. No-op-safe: an empty pick or empty
/// selection just returns.
Future<void> moveSelectionWithResult(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
) async {
  if (vm.selectedCount == 0) return;
  final target = await showMoveTargetSheet(context, plan: vm.plan);
  if (target == null || !context.mounted) return;
  final moved = await vm.bulkMoveSelected(toDay: target.$1, toSlot: target.$2);
  if (!context.mounted) return;
  if (moved == null) {
    SnackBarUtils.showFailure(context, what: context.l10n.weeklyMenuMoveFailed);
    return;
  }
  SnackBarUtils.showSuccess(context, context.l10n.weeklyMenuMovedResult(moved));
}
