/// What a tap on an evening of leftovers offers (BUT-2540): why it is there,
/// cooking something else, and opening the recipe.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/leftover_evening_view.dart';
import 'package:butlery/viewmodels/menu/weekly_allergen_marks.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/dialogs/recipe_selection_dialogs.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_frame.dart';
import 'package:butlery/widgets/menu/calendar/leftover_evening_labels.dart';
import 'package:butlery/widgets/menu/calendar/meal_actions.dart';
import 'package:butlery/widgets/menu/manual_add_confirm.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/menu/calendar/move_picker.dart';

enum _LeftoverAction { other, recipe }

/// The rows for [day]'s evening of leftovers. Does nothing when [day] has none
/// any more.
Future<void> showLeftoverEveningActions(
  BuildContext context, {
  required WeeklyMenuPlanViewModel vm,
  required DayOfWeek day,
  required ValueChanged<Recipe> openRecipe,
  HouseholdWeekViewModel? household,
  @visibleForTesting Future<Recipe?> Function()? suggest,
}) async {
  final evening = vm.leftoverEvening(day);
  if (evening == null) return;
  final action = await showButlerySheet<_LeftoverAction>(
    context: context,
    builder: (_) => _LeftoverSheet(evening: evening),
  );
  if (!context.mounted) return;
  switch (action) {
    case _LeftoverAction.recipe:
      openRecipe(evening.recipe!);
    case _LeftoverAction.other:
      await _cookSomethingElse(context, vm, day, household, suggest);
    case null:
      break;
  }
}

Future<void> _cookSomethingElse(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  DayOfWeek day,
  HouseholdWeekViewModel? household,
  Future<Recipe?> Function()? suggest,
) async {
  var recipe = suggest != null
      ? await suggest()
      : await suggestDinner(vm, day, household);
  if (!context.mounted) return;
  if (recipe == null) {
    // The pool has nothing to offer, so the person picks.
    final picked = await RecipeSelectionDialogs.showMenuRecipeSelector(
      context,
      categoryName: mealName(context, MealSlot.middag),
    );
    if (!context.mounted || picked == null || picked.isEmpty) return;
    recipe = picked.first;
  }
  if (!await confirmManualAdd(context, [recipe]) || !context.mounted) return;
  final rewind = await vm.replaceLeftoverEvening(day, recipe);
  if (rewind == null || !context.mounted) return;
  final l10n = context.l10n;
  final dayName = leftoverDayName(l10n, day);
  SnackBarUtils.showUndo(
    context,
    l10n.leftoverReplaced(
      dayName[0].toUpperCase() + dayName.substring(1),
      recipe.title,
    ),
    onUndo: () => unawaited(vm.rewindWeek(rewind)),
  );
}

class _LeftoverSheet extends StatelessWidget {
  const _LeftoverSheet({required this.evening});

  final LeftoverEveningView evening;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final from = leftoverDayName(l10n, evening.fromDay);
    final to = leftoverDayName(l10n, evening.day);
    final warning = leftoverVerdictLabel(l10n, evening.verdict);
    return ButlerySheetFrame(
      title: l10n.leftoverSheetTitle(evening.title ?? l10n.lunchboxNoDish),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            evening.reason == LeftoverDinner.asked
                ? l10n.leftoverSheetAsked(to, from)
                : l10n.leftoverSheetSuggested(to, from),
            style: AppTextStyles.bodySmall.copyWith(color: cs.onSurface),
          ),
          if (warning != null) ...[
            const SizedBox(height: AppDimensions.space8),
            Text(
              warning,
              key: const ValueKey('leftover-sheet-allergen'),
              style: AppTextStyles.labelLarge.copyWith(
                color: evening.verdict == LunchboxVerdict.unsafe
                    ? cs.error
                    : cs.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: AppDimensions.space12),
          ButlerySheetCard(
            margin: false,
            rows: [
              ButleryItemRow(
                key: const ValueKey('leftover-sheet-other'),
                leading: ButleryIcon(
                  ButleryIcons.swapHorizontal,
                  color: cs.secondary,
                ),
                title: l10n.leftoverSheetCookOther,
                onTap: () => Navigator.pop(context, _LeftoverAction.other),
              ),
              if (evening.recipe != null)
                ButleryItemRow(
                  key: const ValueKey('leftover-sheet-recipe'),
                  leading: ButleryIcon(
                    ButleryIcons.utensils,
                    color: cs.secondary,
                  ),
                  title: l10n.weeklyMealActionsOpenRecipe,
                  onTap: () => Navigator.pop(context, _LeftoverAction.recipe),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
