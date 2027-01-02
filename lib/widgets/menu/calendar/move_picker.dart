/// The two sheets a dish and a lunchbox share: a titled list of choices, and
/// the day-and-meal picker behind "Flytta".
library;

import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/chips/butlery_action_chip.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_header.dart';

String mealName(BuildContext context, MealSlot slot) => switch (slot) {
  MealSlot.lunch => context.l10n.weeklyMenuListMealLunch,
  MealSlot.middag => context.l10n.weeklyMenuListMealMiddag,
  MealSlot.ovrigt => context.l10n.weeklyMenuListMealOvrigt,
};

class SheetChoice<T> {
  const SheetChoice(this.value, this.label, this.icon);

  final T value;
  final String label;
  final IconData icon;
}

/// [title] over one tappable row per choice; a tap closes the sheet with the
/// choice's value.
class ChoiceSheet<T> extends StatelessWidget {
  const ChoiceSheet({
    super.key,
    required this.title,
    required this.choices,
    this.notice,
  });

  final String title;

  /// A line about the thing itself, between the title and the choices.
  final Widget? notice;
  final List<SheetChoice<T>> choices;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ButlerySheetHeader(title: title),
          if (notice case final notice?)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppDimensions.space16,
                AppDimensions.space4,
                AppDimensions.space16,
                0,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: notice,
              ),
            ),
          const SizedBox(height: AppDimensions.space8),
          ButlerySheetCard(
            rows: [
              for (final choice in choices)
                ButleryItemRow(
                  leadingIcon: choice.icon,
                  title: choice.label,
                  onTap: () => Navigator.of(context).pop(choice.value),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Day chips, meal chips and a "Flytta" button, starting on [from]. The
/// button stays off until the target differs from [from] and [allowed]
/// accepts it; [dayEnabled] greys a day chip for the meal now chosen.
/// [blockedHint] is shown under the chips while a changed target is refused.
class MovePickerSheet extends StatefulWidget {
  const MovePickerSheet({
    super.key,
    required this.title,
    required this.from,
    this.dayEnabled,
    this.allowed,
    this.blockedHint,
  });

  final String title;
  final BoxSlot from;
  final bool Function(BoxSlot target)? dayEnabled;
  final bool Function(BoxSlot target)? allowed;
  final String? blockedHint;

  @override
  State<MovePickerSheet> createState() => _MovePickerSheetState();
}

class _MovePickerSheetState extends State<MovePickerSheet> {
  late DayOfWeek _day = widget.from.day;
  late MealSlot _slot = widget.from.slot;

  BoxSlot get _target => (day: _day, slot: _slot);
  bool get _changed => _day != widget.from.day || _slot != widget.from.slot;
  bool get _allowed => widget.allowed?.call(_target) ?? true;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final hint = widget.blockedHint;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(AppDimensions.space16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.weeklyMealMoveTitle(widget.title),
              style: AppTextStyles.titleLarge.copyWith(color: cs.onSurface),
            ),
            const SizedBox(height: AppDimensions.space16),
            Text(l10n.weeklyMealMoveDayLabel, style: AppTextStyles.labelLarge),
            const SizedBox(height: AppDimensions.space8),
            Wrap(
              spacing: AppDimensions.space8,
              runSpacing: AppDimensions.space8,
              children: [
                for (final day in DayOfWeek.values)
                  ButleryChoiceChip(
                    label: day.displayLabel,
                    selected: day == _day,
                    onSelected:
                        day == widget.from.day ||
                            (widget.dayEnabled?.call((day: day, slot: _slot)) ??
                                true)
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
              runSpacing: AppDimensions.space8,
              children: [
                for (final slot in MealSlot.values)
                  ButleryChoiceChip(
                    label: mealName(context, slot),
                    selected: slot == _slot,
                    onSelected: (_) => setState(() => _slot = slot),
                  ),
              ],
            ),
            if (hint != null && _changed && !_allowed) ...[
              const SizedBox(height: AppDimensions.space8),
              Text(
                hint,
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
