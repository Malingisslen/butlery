/// What a tap on a planned dish offers (meny-inkop step 5d): show the recipe,
/// say who eats, or move it to another day or meal, with Ångra after a move.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/utils/undo_window.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/dialogs/confirmation_dialogs.dart';
import 'package:butlery/widgets/common/dialogs/recipe_selection_dialogs.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/menu/calendar/calendar_slot_cells.dart';
import 'package:butlery/widgets/menu/calendar/move_picker.dart';
import 'package:butlery/widgets/menu/manual_add_confirm.dart';

enum _MealAction { recipe, whoEats, replace, move, remove }

/// The rows for the dish at [day] / [slot]. Does nothing when the meal holds
/// no dish any more.
Future<void> showMealActions(
  BuildContext context, {
  required WeeklyMenuPlanViewModel vm,
  required DayOfWeek day,
  required MealSlot slot,
  required ValueChanged<WeeklyMenuPlanEntry> openRecipe,
  PresenceTapCallback? openPresence,
  HouseholdWeekViewModel? household,
}) async {
  final at = vm.entriesAt(day, slot);
  if (at.isEmpty) return;
  final entry = at.first;
  final title = vm.entryTitle(entry);
  final l10n = context.l10n;
  household?.markEntrySeen(entry);
  // A dish whose recipe this device cannot read has nothing to open, unless
  // it names its owner: then the household may have been given the recipe.
  final canOpen =
      household?.active != true ||
      vm.resolveForNavigation(entry.recipeId) != null ||
      (entry.recipeOwnerId?.isNotEmpty ?? false);
  final action = await showButlerySheet<_MealAction>(
    context: context,
    builder: (_) => ChoiceSheet<_MealAction>(
      title: title,
      choices: [
        if (canOpen)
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
          _MealAction.replace,
          l10n.weeklyMealActionsReplace,
          ButleryIcons.refreshCw,
        ),
        SheetChoice(
          _MealAction.move,
          l10n.weeklyMealActionsMove,
          ButleryIcons.arrowRight,
        ),
        SheetChoice(
          _MealAction.remove,
          l10n.weeklyMealActionsRemove,
          ButleryIcons.trash2,
        ),
      ],
    ),
  );
  if (!context.mounted || action == null) return;
  switch (action) {
    case _MealAction.recipe:
      openRecipe(entry);
    case _MealAction.whoEats:
      openPresence?.call(day, slot);
    case _MealAction.replace:
      await _replaceDish(context, vm, entry, title);
    case _MealAction.move:
      await _moveDish(context, vm, entry, title);
    case _MealAction.remove:
      await _removeDish(context, vm, entry, title);
  }
}

Future<void> _replaceDish(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlanEntry entry,
  String title,
) async {
  final picked = await RecipeSelectionDialogs.showMenuRecipeSelector(
    context,
    categoryName: mealName(context, entry.slot),
  );
  if (!context.mounted || picked == null || picked.isEmpty) return;
  final recipe = picked.first;
  if (recipe.id == entry.recipeId) return;
  if (!await confirmManualAdd(context, [recipe]) || !context.mounted) return;
  final replaced = await vm.replaceEntryRecipe(
    entryId: entry.id,
    recipeId: recipe.id,
    recipeTitle: recipe.title,
  );
  if (!replaced || !context.mounted) return;
  SnackBarUtils.showUndo(
    context,
    context.l10n.weeklyMealReplacedUndo(title, recipe.title),
    onUndo: () => unawaited(
      _undoOrOffer(
        context,
        vm,
        old: entry,
        asLeft: (plan) => plan.entries.any(
          (e) => e.id == entry.id && e.recipeId == recipe.id,
        ),
        apply: () => vm.replaceEntryRecipe(
          entryId: entry.id,
          recipeId: entry.recipeId,
          recipeTitle: entry.recipeTitle,
          recipeImageUrl: entry.recipeImageUrl,
        ),
      ),
    ),
  );
}

/// Ångra on a household week runs only while the dish is as my action left it
/// (BUT-2561): someone else may have changed it since, and the old dish would
/// then silently replace their change. Otherwise, and when the Ångra itself
/// is refused, [offerPutBack] lays the old dish [old] on as a new change that
/// never writes over anyone's. A personal week runs [apply] as before.
Future<void> _undoOrOffer(
  BuildContext context,
  WeeklyMenuPlanViewModel vm, {
  required WeeklyMenuPlanEntry old,
  required bool Function(WeeklyMenuPlan plan) asLeft,
  required Future<bool> Function() apply,
}) async {
  final plan = vm.plan;
  if (plan == null || plan.householdId == null) {
    await apply();
    return;
  }
  if (asLeft(plan)) {
    if (await apply() || vm.error != null) return;
  }
  if (context.mounted) offerPutBack(context, vm, [old]);
}

/// "Veckan hade ändrats, så Ångra gick inte." with "Lägg tillbaka", which
/// lays [entries] on the week as it is now ([WeeklyMenuPlanViewModel.putBack]).
void offerPutBack(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  List<WeeklyMenuPlanEntry> entries,
) {
  final plan = vm.plan;
  if (plan == null) return;
  final l10n = context.l10n;
  // With nothing left to put back the notice stands alone, not as a dead
  // button.
  final changes = vm.canPutBack(entries);
  SnackBarUtils.showInfo(
    context,
    l10n.menuUndoWeekChanged,
    duration: kUndoWindow,
    actionLabel: changes ? l10n.menuUndoPutBack : null,
    onAction: changes
        ? () => unawaited(vm.putBack(entries, weekId: plan.id))
        : null,
  );
}

Future<void> _removeDish(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlanEntry entry,
  String title,
) async {
  // Read before the removal, which takes the boxes out or re-sources them.
  final boxes = vm.boxesMadeFrom(entry);
  if (!await vm.removeEntry(entry.id) || !context.mounted) return;
  SnackBarUtils.showUndo(
    context,
    context.l10n.weeklyMealRemovedUndo(title),
    onUndo: () => unawaited(
      _undoOrOffer(
        context,
        vm,
        old: entry,
        asLeft: (plan) => plan.entries.every((e) => e.id != entry.id),
        apply: () => vm.restoreEntry(entry, lunchboxes: boxes),
      ),
    ),
  );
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
      _undoOrOffer(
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

Future<void> clearWeekWithUndo(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
) async {
  // Everyone in the household loses the week at once, so it is asked first.
  if (vm.plan?.householdId != null) {
    final l10n = context.l10n;
    final ok = await ConfirmationDialogs.showDestructiveConfirmationDialog(
      context,
      title: l10n.menuClear,
      message: l10n.householdClearWeekConfirm,
      confirmText: l10n.commonClear,
      cancelText: l10n.commonCancel,
    );
    if (!ok || !context.mounted) return;
  }
  final cleared = await vm.clearWeek();
  if (!context.mounted || !cleared) return;
  SnackBarUtils.showUndo(
    context,
    context.l10n.weeklyMenuClearedUndo,
    onUndo: () => unawaited(_undoClear(context, vm)),
  );
}

Future<void> _undoClear(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
) async {
  final restored = await vm.undoClearWeek();
  // A refused Ångra is a notice, not `vm.error`: that would replace the whole
  // calendar with an error state over a week that is fine.
  if (restored || vm.error != null || !context.mounted) return;
  if (vm.plan?.householdId == null) return;
  offerPutBack(context, vm, vm.takeRefusedUndo());
}
