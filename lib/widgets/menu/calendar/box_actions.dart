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
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/chips/butlery_action_chip.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/menu/calendar/meal_actions.dart';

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
  final action = await showButlerySheet<_BoxAction>(
    context: context,
    builder: (sheet) {
      final cs = Theme.of(sheet).colorScheme;
      final l10n = sheet.l10n;
      Widget row(_BoxAction a, String label, IconData icon) => ButleryItemRow(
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
            row(_BoxAction.edit, l10n.boxActionsEdit, ButleryIcons.utensils),
            row(_BoxAction.move, l10n.boxActionsMove, ButleryIcons.arrowRight),
          ],
        ),
      );
    },
  );
  if (!context.mounted || action == null) return;
  switch (action) {
    case _BoxAction.edit:
      await openEditor();
    case _BoxAction.move:
      await _moveBox(context, vm, day, slot, box, title);
  }
}

Future<void> _moveBox(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  DayOfWeek day,
  MealSlot slot,
  Lunchbox box,
  String title,
) async {
  final from = (day: day, slot: slot);
  final target = await showButlerySheet<BoxSlot>(
    context: context,
    builder: (sheet) =>
        _MoveBoxSheet(vm: vm, from: from, box: box, title: title),
  );
  if (target == null || !context.mounted) return;
  final moved = await vm.moveBox(from: from, to: target);
  if (!moved || !context.mounted) return;
  SnackBarUtils.showUndo(
    context,
    context.l10n.boxMovedUndo(
      title,
      target.day.displayLabel,
      mealName(context, target.slot),
    ),
    onUndo: () => unawaited(vm.moveBox(from: target, to: from)),
  );
}

class _MoveBoxSheet extends StatefulWidget {
  const _MoveBoxSheet({
    required this.vm,
    required this.from,
    required this.box,
    required this.title,
  });

  final WeeklyMenuPlanViewModel vm;
  final BoxSlot from;
  final Lunchbox box;
  final String title;

  @override
  State<_MoveBoxSheet> createState() => _MoveBoxSheetState();
}

class _MoveBoxSheetState extends State<_MoveBoxSheet> {
  late DayOfWeek _day = widget.from.day;
  late MealSlot _slot = widget.from.slot;

  BoxSlot get _target => (day: _day, slot: _slot);
  bool get _changed => _day != widget.from.day || _slot != widget.from.slot;
  bool get _allowed => widget.vm.canMoveBoxTo(widget.from, _target);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final blockedBy = widget.box.fromDay;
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
                    onSelected:
                        day == widget.from.day ||
                            widget.vm.canMoveBoxTo(
                              widget.from,
                              (day: day, slot: _slot),
                            )
                        ? (_) => setState(() => _day = day)
                        : null,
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
            if (blockedBy != null && _changed && !_allowed) ...[
              const SizedBox(height: AppDimensions.space8),
              Text(
                l10n.boxMoveBlocked(blockedBy.displayLabel),
                style: AppTextStyles.bodySmall.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: AppDimensions.space16),
            ActionButtons.primaryButton(
              context,
              label: l10n.weeklyMealMoveConfirm,
              onPressed: _changed && _allowed
                  ? () => Navigator.of(context).pop(_target)
                  : null,
              isExpanded: true,
            ),
          ],
        ),
      ),
    );
  }
}
