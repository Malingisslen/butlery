/// Opening a lunchbox sheet and acting on its answer
/// (BUT-2486). Lives beside the calendar orchestrator so the orchestrator
/// only wires it.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/box_swaps.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/menu/manual_add_check.dart';
import 'package:butlery/viewmodels/menu/weekly_lunchboxes.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/dialogs/recipe_selection_dialogs.dart';
import 'package:butlery/widgets/menu/calendar/lunchbox_sheet.dart';
import 'package:butlery/widgets/menu/calendar/lunchbox_stock_section.dart';
import 'package:butlery/widgets/menu/manual_add_confirm.dart';
import 'package:butlery/widgets/menu/party/party_entry.dart';

/// Shows the sheet of the box at [day]'s [slot] and saves or removes the
/// box it answers with. A dish picked by hand gets the same allergy and
/// dislike question as a dish placed by hand; leftovers from the week's own middag already had
/// it when the middag was placed, except for guests of another day's party.
Future<void> openLunchboxFlow(
  BuildContext context, {
  required WeeklyMenuPlanViewModel vm,
  required DayOfWeek day,
  required MealSlot slot,
  required List<HouseholdRosterMember> roster,
}) async {
  final at = (day: day, slot: slot);
  final plan = vm.plan;
  if (plan == null) return;
  final locale = Localizations.localeOf(context).toString();
  final date = plan.weekStartDate.add(Duration(days: day.index));
  final leftoversDay = WeeklyLunchboxes.leftoversDayFor(day);
  final middag = leftoversDay == null
      ? null
      : plan.entryAt(leftoversDay, MealSlot.middag);
  final previous = vm.boxAt(day, slot);
  final dayName = DateFormat.EEEE(locale).format(date);
  final l10n = context.l10n;
  final result = await showLunchboxSheet(
    context,
    day: day,
    title: slot == MealSlot.lunch
        ? l10n.lunchboxSheetTitle(dayName)
        : l10n.boxSheetTitle(slot.displayLabel, dayName),
    current: previous,
    currentTitle: vm.boxTitle(day, slot),
    leftoversTitle: middag == null ? null : vm.entryTitle(middag),
    suggestions: vm.lunchboxSuggestions,
    roster: roster,
    pickRecipe: (context) => _pickRecipe(context, slot),
    stockBoxes: startLunchboxStockLoad(),
  );
  if (!context.mounted) return;
  switch (result) {
    case LunchboxSheetSave(box: final chosen):
      var box = chosen;
      if (!box.followsMiddag) {
        final recipe = vm.resolveForNavigation(box.recipeId.orEmpty());
        if (recipe != null) {
          if (_isNewPreviousWeekDish(box, previous)) {
            box = box.withSwaps(await vm.swapsOfPreviousWeek(recipe));
            if (!context.mounted) return;
          }
        } else if (_isNewPreviousWeekDish(box, previous)) {
          // How it was cooked cannot be read without its recipe.
          box = box.withSwaps(const [BoxSwaps.unreadable]);
        }
      }
      final needs = guestNeedsAt(vm, day, slot);
      if ((!box.followsMiddag || needs.isNotEmpty) &&
          !await confirmPlacedDishes(context, [
            PlacedDish.ofBox(box, vm.plan ?? plan, vm.resolveForNavigation),
          ], guestNeeds: needs)) {
        return;
      }
      await vm.setBox(at, box);
    case LunchboxSheetRemove():
      if (previous == null || !await vm.clearBox(at)) return;
      if (!context.mounted) return;
      SnackBarUtils.showUndo(
        context,
        context.l10n.lunchboxRemovedUndo,
        onUndo: () => vm.setBox(at, previous),
      );
    case null:
      break;
  }
}

/// Leftovers of last week's dish that [previous] did not already hold.
bool _isNewPreviousWeekDish(Lunchbox box, Lunchbox? previous) =>
    box.fromPreviousWeek &&
    !box.isFromStock &&
    !(previous != null &&
        previous.fromPreviousWeek &&
        !previous.isFromStock &&
        previous.recipeId == box.recipeId);

Future<Recipe?> _pickRecipe(BuildContext context, MealSlot slot) async {
  final picked = await RecipeSelectionDialogs.showMenuRecipeSelector(
    context,
    categoryName: slot.displayLabel,
  );
  return picked == null || picked.isEmpty ? null : picked.first;
}
