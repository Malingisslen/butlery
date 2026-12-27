/// "Jag placerar själv" (Malin 2026-12-07): a tap on a lit place opens this
/// sheet, which lists the tray dishes of that meal; the one picked goes there.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_header.dart';
import 'package:butlery/widgets/menu/calendar/move_picker.dart';
import 'package:butlery/widgets/menu/party/party_week_actions.dart';

class TrayPlaceSheet extends StatelessWidget {
  const TrayPlaceSheet({
    super.key,
    required this.day,
    required this.slot,
    required this.dishes,
  });

  final DayOfWeek day;
  final MealSlot slot;
  final List<Recipe> dishes;

  /// Key of the row that places the dish [recipeId].
  static Key dishKey(String recipeId) => ValueKey('tray-place-$recipeId');

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ButlerySheetHeader(
              title: l10n.menuPlacementTitle,
              subtitle: l10n.weeklyMealSheetSubtitle(
                toBeginningOfSentenceCase(day.displayLabel),
                mealName(context, slot),
              ),
            ),
            ButlerySheetCard(
              rows: [
                for (final recipe in dishes)
                  ButleryItemRow(
                    key: dishKey(recipe.id),
                    title: recipe.title,
                    onTap: () => Navigator.of(context).pop(recipe),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the sheet for [day]/[slot] and places the dish picked. It goes in
/// through [WeeklyMenuPlanViewModel.assignFromOverflow], the same write and
/// the same checks as dragging that chip into the place: the dish passed the
/// household's allergen-safe pool on its way into the tray.
Future<void> showPlaceFromTray(
  BuildContext context, {
  required WeeklyMenuPlanViewModel vm,
  required DayOfWeek day,
  required MealSlot slot,
}) async {
  final dishes = vm.trayDishesFor(slot);
  if (dishes.isEmpty) return;
  final picked = await showButlerySheet<Recipe>(
    context: context,
    builder: (_) => TrayPlaceSheet(day: day, slot: slot, dishes: dishes),
  );
  if (picked == null || !context.mounted) return;
  // The tray or the week may have changed while the sheet was open.
  if (!vm.isPlaceSelfTarget(day, slot) ||
      !vm.trayDishesFor(slot).any((r) => r.id == picked.id)) {
    return;
  }
  if (!await confirmForGuests(
    context,
    vm,
    day: day,
    slot: slot,
    recipe: picked,
  )) {
    return;
  }
  await vm.assignFromOverflow(recipe: picked, day: day, slot: slot);
}
