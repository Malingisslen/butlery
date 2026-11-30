/// What a tap on a planned dish offers (meny-inkop step 5d): show the recipe,
/// say who eats, or move it to another day or meal, with Ångra after a move.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/menu/calendar/calendar_slot_cells.dart';
import 'package:butlery/widgets/menu/calendar/move_picker.dart';

enum _MealAction { recipe, whoEats, move }

/// The rows for the dish at [day] / [slot]. Does nothing when the meal holds
/// no dish any more.
Future<void> showMealActions(
  BuildContext context, {
  required WeeklyMenuPlanViewModel vm,
  required DayOfWeek day,
  required MealSlot slot,
  required RecipeNavCallback openRecipe,
  PresenceTapCallback? openPresence,
}) async {
  final at = vm.entriesAt(day, slot);
  if (at.isEmpty) return;
  final entry = at.first;
  final title = vm.entryTitle(entry);
  final l10n = context.l10n;
  final action = await showButlerySheet<_MealAction>(
    context: context,
    builder: (_) => ChoiceSheet<_MealAction>(
      title: title,
      choices: [
        SheetChoice(
          _MealAction.recipe,
          l10n.weeklyMealActionsOpenRecipe,
          ButleryIcons.utensils,
        ),
        if (openPresence != null)
          SheetChoice(
            _MealAction.whoEats,
            l10n.weeklyMealActionsWhoEats,
            ButleryIcons.users,
          ),
        SheetChoice(
          _MealAction.move,
          l10n.weeklyMealActionsMove,
          ButleryIcons.arrowRight,
        ),
      ],
    ),
  );
  if (!context.mounted || action == null) return;
  switch (action) {
    case _MealAction.recipe:
      openRecipe(entry.recipeId);
    case _MealAction.whoEats:
      openPresence?.call(day, slot);
    case _MealAction.move:
      await _moveDish(context, vm, entry, title);
  }
}

Future<void> _moveDish(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlanEntry entry,
  String title,
) async {
  final target = await showButlerySheet<BoxSlot>(
    context: context,
    builder: (_) =>
        MovePickerSheet(title: title, from: (day: entry.day, slot: entry.slot)),
  );
  if (!context.mounted || target == null) return;
  final (toDay, toSlot) = (target.day, target.slot);
  final moved = await vm.moveEntry(
    entryId: entry.id,
    toDay: toDay,
    toSlot: toSlot,
  );
  if (!moved || !context.mounted) return;
  SnackBarUtils.showUndo(
    context,
    context.l10n.weeklyMealMovedUndo(
      title,
      toDay.displayLabel,
      mealName(context, toSlot),
    ),
    onUndo: () => unawaited(
      vm.moveEntry(entryId: entry.id, toDay: entry.day, toSlot: entry.slot),
    ),
  );
}

Future<void> clearWeekWithUndo(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
) async {
  final cleared = await vm.clearWeek();
  if (!context.mounted || !cleared) return;
  SnackBarUtils.showUndo(
    context,
    context.l10n.weeklyMenuClearedUndo,
    onUndo: () => vm.undoClearWeek(),
  );
}
