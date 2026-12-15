import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/move_picker.dart';
import 'package:butlery/widgets/menu/calendar/undo_or_offer.dart';

/// Moves a dish to another place and says what happened, with Ångra. A move
/// onto an occupied place swaps the two dishes, so the notice names both
/// instead of pretending the dish only moved. The same call serves the move
/// sheet and a finished drag, so a drag can be taken back too.
Future<void> moveDishWithUndo(
  BuildContext context,
  WeeklyMenuPlanViewModel vm, {
  required WeeklyMenuPlanEntry entry,
  required String title,
  required DayOfWeek toDay,
  required MealSlot toSlot,
}) async {
  // Only a single-dish place swaps; "övrigt" takes the dish beside the others.
  final occupant = toSlot.isMulti ? null : vm.plan?.entryAt(toDay, toSlot);
  final other = occupant == null || occupant.id == entry.id
      ? null
      : vm.entryTitle(occupant);
  final moved = await vm.moveEntry(
    entryId: entry.id,
    toDay: toDay,
    toSlot: toSlot,
  );
  if (!moved || !context.mounted) return;
  final l10n = context.l10n;
  SnackBarUtils.showUndo(
    context,
    other == null
        ? l10n.weeklyMealMovedUndo(
            title,
            toDay.displayLabel,
            mealName(context, toSlot),
          )
        : l10n.weeklyMealSwappedUndo(title, other),
    onUndo: () => unawaited(
      undoOrOffer(
        context,
        vm,
        old: entry,
        asLeft: (plan) => plan.entries.any(
          (e) => e.id == entry.id && e.day == toDay && e.slot == toSlot,
        ),
        apply: () => vm.moveEntry(
          entryId: entry.id,
          toDay: entry.day,
          toSlot: entry.slot,
        ),
      ),
    ),
  );
}
