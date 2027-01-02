/// What a tap on a planned lunchbox offers (meny-inkop step 5d-2): change the
/// box, or move it to another day or meal, with Ångra after a move.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/menu/calendar/move_picker.dart';
import 'package:butlery/widgets/menu/manual_add_confirm.dart';
import 'package:butlery/widgets/menu/week_list/week_meal_row_meta.dart';

enum _BoxAction { edit, move }

/// The rows for the box at [day] / [slot]. [openEditor] is the existing
/// lunchbox sheet. Does nothing when the meal holds no box any more.
Future<void> showBoxActions(
  BuildContext context, {
  required WeeklyMenuPlanViewModel vm,
  required DayOfWeek day,
  required MealSlot slot,
  required Future<void> Function() openEditor,
}) async {
  final box = vm.boxAt(day, slot);
  if (box == null) return;
  final title = vm.boxTitle(day, slot).orEmpty();
  final l10n = context.l10n;
  final action = await showButlerySheet<_BoxAction>(
    context: context,
    builder: (sheet) => ChoiceSheet<_BoxAction>(
      title: title,
      notice: weekBoxLine(sheet, vm, (day: day, slot: slot)),
      choices: [
        SheetChoice(
          _BoxAction.edit,
          l10n.boxActionsEdit,
          ButleryIcons.utensils,
        ),
        SheetChoice(
          _BoxAction.move,
          l10n.boxActionsMove,
          ButleryIcons.arrowRight,
        ),
      ],
    ),
  );
  if (!context.mounted || action == null) return;
  switch (action) {
    case _BoxAction.edit:
      await openEditor();
    case _BoxAction.move:
      await _moveBox(context, vm, (day: day, slot: slot), box, title);
  }
}

Future<void> _moveBox(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  BoxSlot from,
  Lunchbox box,
  String title,
) async {
  final blockedBy = box.fromDay;
  final target = await showButlerySheet<BoxSlot>(
    context: context,
    builder: (sheet) => MovePickerSheet(
      title: title,
      from: from,
      dayEnabled: (to) => vm.canMoveBoxTo(from, to),
      allowed: (to) => vm.canMoveBoxTo(from, to),
      blockedHint: blockedBy == null
          ? null
          : sheet.l10n.boxMoveBlocked(blockedBy.displayLabel),
    ),
  );
  if (target == null || !context.mounted) return;
  if (!await confirmDishesForGuests(
    context,
    vm.guestDishesOfBoxMove(from, target),
  )) {
    return;
  }
  final moved = await vm.moveBox(from: from, to: target);
  if (!moved || !context.mounted) return;
  SnackBarUtils.showUndo(
    context,
    context.l10n.boxMovedUndo(
      title,
      target.day.displayLabel,
      mealName(context, target.slot),
    ),
    onUndo: () => unawaited(
      vm.moveBox(from: target, to: from, takingBack: true),
    ),
  );
}
