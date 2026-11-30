/// What a tap on a planned dish offers (meny-inkop step 5d): show the recipe,
/// say who eats, or move it to another day or meal, with Ångra after a move.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/chips/butlery_action_chip.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/menu/calendar/calendar_slot_cells.dart';

enum _MealAction { recipe, whoEats, move }

String mealName(BuildContext context, MealSlot slot) => switch (slot) {
  MealSlot.lunch => context.l10n.weeklyMenuListMealLunch,
  MealSlot.middag => context.l10n.weeklyMenuListMealMiddag,
  MealSlot.ovrigt => context.l10n.weeklyMenuListMealOvrigt,
};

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
  final action = await showButlerySheet<_MealAction>(
    context: context,
    builder: (sheet) {
      final cs = Theme.of(sheet).colorScheme;
      final l10n = sheet.l10n;
      Widget row(_MealAction a, String label, IconData icon) => ButleryItemRow(
        leading: ButleryIcon(icon, color: cs.secondary),
        title: label,
        onTap: () => Navigator.of(sheet).pop(a),
      );
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(AppDimensions.space16),
              child: Text(
                title,
                style: AppTextStyles.titleSmall.copyWith(color: cs.onSurface),
              ),
            ),
            row(
              _MealAction.recipe,
              l10n.weeklyMealActionsOpenRecipe,
              ButleryIcons.utensils,
            ),
            if (openPresence != null)
              row(
                _MealAction.whoEats,
                l10n.weeklyMealActionsWhoEats,
                ButleryIcons.users,
              ),
            row(
              _MealAction.move,
              l10n.weeklyMealActionsMove,
              ButleryIcons.arrowRight,
            ),
          ],
        ),
      );
    },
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
  final target = await showButlerySheet<(DayOfWeek, MealSlot)>(
    context: context,
    builder: (sheet) => _MoveDishSheet(entry: entry, title: title),
  );
  if (!context.mounted || target == null) return;
  final (toDay, toSlot) = target;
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

class _MoveDishSheet extends StatefulWidget {
  const _MoveDishSheet({required this.entry, required this.title});

  final WeeklyMenuPlanEntry entry;
  final String title;

  @override
  State<_MoveDishSheet> createState() => _MoveDishSheetState();
}

class _MoveDishSheetState extends State<_MoveDishSheet> {
  late DayOfWeek _day = widget.entry.day;
  late MealSlot _slot = widget.entry.slot;

  bool get _changed => _day != widget.entry.day || _slot != widget.entry.slot;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(AppDimensions.space16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.weeklyMealMoveTitle(widget.title),
              style: AppTextStyles.titleSmall.copyWith(color: cs.onSurface),
            ),
            const SizedBox(height: AppDimensions.space16),
            Text(l10n.weeklyMealMoveDayLabel, style: AppTextStyles.labelLarge),
            const SizedBox(height: AppDimensions.space8),
            Wrap(
              spacing: AppDimensions.space8,
              children: [
                for (final day in DayOfWeek.values)
                  ButleryChoiceChip(
                    label: day.displayLabel,
                    selected: day == _day,
                    onSelected: (_) => setState(() => _day = day),
                  ),
              ],
            ),
            const SizedBox(height: AppDimensions.space16),
            Text(l10n.weeklyMealMoveMealLabel, style: AppTextStyles.labelLarge),
            const SizedBox(height: AppDimensions.space8),
            Wrap(
              spacing: AppDimensions.space8,
              children: [
                for (final slot in MealSlot.values)
                  ButleryChoiceChip(
                    label: mealName(context, slot),
                    selected: slot == _slot,
                    onSelected: (_) => setState(() => _slot = slot),
                  ),
              ],
            ),
            const SizedBox(height: AppDimensions.space16),
            ActionButtons.primaryButton(
              context,
              label: l10n.weeklyMealMoveConfirm,
              onPressed: _changed
                  ? () => Navigator.of(context).pop((_day, _slot))
                  : null,
              isExpanded: true,
            ),
          ],
        ),
      ),
    );
  }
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
