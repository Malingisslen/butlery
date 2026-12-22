/// What a tap on an empty lunch or dinner place does: the sheet with a wish
/// field and three suggestions, then the full recipe search when asked for.
/// Övrigt and a week not yet loaded keep the plain recipe search.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/day_suggestion_picker.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/dialogs/recipe_selection_dialogs.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/menu/calendar/free_place_sheet.dart';
import 'package:butlery/widgets/menu/calendar/move_picker.dart';
import 'package:butlery/widgets/menu/calendar/week_wish_of.dart';
import 'package:butlery/widgets/menu/day_suggestion_sheet.dart';

/// [place] puts the picked dishes on the place after the usual allergen
/// confirmation; [openLunchbox] opens the lunchbox editor.
Future<void> showEmptyCellFlow(
  BuildContext context, {
  required WeeklyMenuPlanViewModel vm,
  required DayOfWeek day,
  required MealSlot slot,
  required Future<void> Function(List<Recipe> picked) place,
  required Future<void> Function() openLunchbox,
  @visibleForTesting Future<List<Recipe>> Function()? readPool,
}) async {
  final plan = vm.plan;
  final meal = mealName(context, slot);
  Future<void> search() async {
    final picked = await RecipeSelectionDialogs.showMenuRecipeSelector(
      context,
      categoryName: meal,
      onLunchbox: slot == MealSlot.lunch ? openLunchbox : null,
    );
    if (picked == null || picked.isEmpty || !context.mounted) return;
    await place(picked);
  }

  if (slot.isMulti || plan == null) return search();

  // What the person types here wins over the week's diet and time, never over
  // what the week was to be without.
  var wish = WeekWish.none;
  Future<List<Recipe>> loadPool() async {
    wish = await weekWishOf(plan);
    final pool = await (readPool ?? DaySuggestionSheet.readPool)();
    return [
      for (final r in pool)
        if (wish.keepsOut(r)) r,
    ];
  }

  final result = await showButlerySheet<EmptyCellResult>(
    context: context,
    builder: (_) => FreePlaceSheet(
      title: context.l10n.weeklyMealEmptyTitle(meal),
      subtitle: context.l10n.weeklyMealSheetSubtitle(day.displayLabel, meal),
      showLunchbox: slot == MealSlot.lunch,
      loadPool: loadPool,
      defaultPicks: (pool) => DaySuggestionPicker.pick(
        pool: [
          for (final r in pool)
            if (wish.fits(r, slot)) r,
        ],
        plan: plan,
        day: day,
        slot: slot,
        now: clock.now(),
        count: 3,
      ),
    ),
  );
  if (!context.mounted || result == null) return;
  final pick = result.pick;
  if (pick != null) {
    await place([pick]);
    if (!context.mounted) return;
    _offerUndo(context, vm, day, slot, pick);
    return;
  }
  switch (result.action!) {
    case EmptyCellAction.lunchbox:
      await openLunchbox();
    case EmptyCellAction.search:
      await search();
  }
}

/// Only offered when the dish really landed, since a declined allergen
/// confirmation or a refused write leaves the place empty.
void _offerUndo(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  DayOfWeek day,
  MealSlot slot,
  Recipe recipe,
) {
  final placed = vm
      .entriesAt(day, slot)
      .where((e) => e.recipeId == recipe.id)
      .firstOrNull;
  if (placed == null) return;
  SnackBarUtils.showUndo(
    context,
    context.l10n.weeklyMealEmptyPlacedUndo(
      recipe.title,
      day.displayLabel,
      mealName(context, slot),
    ),
    onUndo: () => unawaited(vm.removeEntry(placed.id)),
  );
}
