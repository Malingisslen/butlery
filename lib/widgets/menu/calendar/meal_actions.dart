/// What a tap on a planned dish offers (meny-inkop step 5d): show the recipe,
/// say who eats, or move it to another day or meal, with Ångra after a move.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/day_suggestion_picker.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/dialogs/recipe_selection_dialogs.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/menu/calendar/calendar_slot_cells.dart';
import 'package:butlery/widgets/menu/calendar/dish_sheet.dart';
import 'package:butlery/widgets/menu/calendar/move_picker.dart';
import 'package:butlery/widgets/menu/calendar/move_with_undo.dart';
import 'package:butlery/widgets/menu/day_suggestion_sheet.dart';
import 'package:butlery/widgets/menu/manual_add_confirm.dart';

/// The rows for the dish at [day] / [slot]. Does nothing when the meal holds
/// no dish any more.
Future<void> showMealActions(
  BuildContext context, {
  required WeeklyMenuPlanViewModel vm,
  required DayOfWeek day,
  required MealSlot slot,
  required RecipeNavCallback openRecipe,
  PresenceTapCallback? openPresence,
  @visibleForTesting Future<List<Recipe>> Function()? swapSuggestions,
}) async {
  final at = vm.entriesAt(day, slot);
  if (at.isEmpty) return;
  return showEntryActions(
    context,
    vm: vm,
    entry: at.first,
    openRecipe: openRecipe,
    openPresence: openPresence,
    swapSuggestions: swapSuggestions,
  );
}

/// The same rows for one named dish, which an Övrigt place needs because it
/// holds several.
Future<void> showEntryActions(
  BuildContext context, {
  required WeeklyMenuPlanViewModel vm,
  required WeeklyMenuPlanEntry entry,
  required RecipeNavCallback openRecipe,
  PresenceTapCallback? openPresence,
  @visibleForTesting Future<List<Recipe>> Function()? swapSuggestions,
}) async {
  final (day, slot) = (entry.day, entry.slot);
  final title = vm.entryTitle(entry);
  final l10n = context.l10n;
  final eaters = vm.eaterCountFor(day, slot);
  final dayLabel = day.displayLabel;
  final meal = mealName(context, slot);
  final result = await showButlerySheet<DishSheetResult>(
    context: context,
    builder: (_) => DishSheet(
      title: title,
      subtitle: eaters == null
          ? l10n.weeklyMealSheetSubtitle(dayLabel, meal)
          : l10n.weeklyMealSheetSubtitleEaters(dayLabel, meal, eaters),
      showWhoEats: openPresence != null,
      loadSuggestions: swapSuggestions ?? () => _swapSuggestions(vm, day, slot),
    ),
  );
  if (!context.mounted || result == null) return;
  final swapTo = result.swapTo;
  if (swapTo != null) {
    await _swapDish(context, vm, entry, title, swapTo);
    return;
  }
  switch (result.action!) {
    case DishAction.recipe:
      openRecipe(entry.recipeId);
    case DishAction.whoEats:
      openPresence?.call(day, slot);
    case DishAction.search:
      await _replaceDish(context, vm, entry, title);
    case DishAction.move:
      await _moveDish(context, vm, entry, title);
    case DishAction.remove:
      await _removeDish(context, vm, entry, title);
  }
}

/// Three dishes from the allergen-safe pool, picked by the same rules as the
/// empty-cell suggestions.
Future<List<Recipe>> _swapSuggestions(
  WeeklyMenuPlanViewModel vm,
  DayOfWeek day,
  MealSlot slot,
) async {
  final pool = await DaySuggestionSheet.readPool();
  return DaySuggestionPicker.pick(
    pool: pool,
    plan: vm.plan,
    day: day,
    slot: slot,
    now: clock.now(),
    count: 3,
  );
}

Future<void> _swapDish(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlanEntry entry,
  String title,
  Recipe recipe,
) async {
  if (!await confirmManualAdd(context, [recipe]) || !context.mounted) return;
  await _applyReplacement(context, vm, entry, title, recipe);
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
  await _applyReplacement(context, vm, entry, title, recipe);
}

/// "Byt tillbaka" from the week list: [entry] gets back the recipe it held
/// before its last swap, through the same allergen confirmation and Ångra as
/// any hand swap. Does nothing when that recipe is not loaded.
Future<void> swapBackWithUndo(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlanEntry entry,
) async {
  final id = entry.previousRecipeId;
  final recipe = id == null ? null : vm.resolveForNavigation(id);
  if (recipe == null) return;
  final title = vm.entryTitle(entry);
  if (!await confirmManualAdd(context, [recipe]) || !context.mounted) return;
  await _applyReplacement(context, vm, entry, title, recipe);
}

Future<void> _applyReplacement(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlanEntry entry,
  String title,
  Recipe recipe,
) async {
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
      vm.replaceEntryRecipe(
        entryId: entry.id,
        recipeId: entry.recipeId,
        recipeTitle: entry.recipeTitle,
        recipeImageUrl: entry.recipeImageUrl,
      ),
    ),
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
    onUndo: () => unawaited(vm.restoreEntry(entry, lunchboxes: boxes)),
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
  await moveDishWithUndo(
    context,
    vm,
    entry: entry,
    title: title,
    toDay: target.day,
    toSlot: target.slot,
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
