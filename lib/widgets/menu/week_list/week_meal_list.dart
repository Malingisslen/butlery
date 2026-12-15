import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/chips/butlery_action_chip.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/menu/calendar/calendar_slot_cells.dart';
import 'package:butlery/widgets/menu/calendar/move_picker.dart';

/// "En måltid i taget": one meal type at a time, always seven day rows. A row
/// is moved by its handle only, so scrolling the list never starts a move.
class WeekMealList extends StatefulWidget {
  const WeekMealList({
    super.key,
    required this.vm,
    required this.plan,
    required this.onTapEmptySlot,
    required this.onTapMeal,
    required this.onTapOvrigt,
    this.onTapBox,
    this.readOnly = false,
    this.onTapRecipe,
  });

  final WeeklyMenuPlanViewModel vm;
  final WeeklyMenuPlan plan;
  final SlotTapCallback onTapEmptySlot;
  final SlotTapCallback onTapMeal;
  final void Function(DayOfWeek day) onTapOvrigt;
  final SlotTapCallback? onTapBox;

  /// A teen's household week: no move, no add, no actions; a dish opens its
  /// recipe through [onTapRecipe] when this device can read it.
  final bool readOnly;
  final ValueChanged<String>? onTapRecipe;

  @override
  State<WeekMealList> createState() => _WeekMealListState();
}

class _WeekMealListState extends State<WeekMealList> {
  MealSlot _slot = MealSlot.middag;

  static const _order = [MealSlot.middag, MealSlot.lunch, MealSlot.ovrigt];

  String _addLabel(BuildContext context, MealSlot slot) => switch (slot) {
    MealSlot.lunch => context.l10n.weeklyMenuListAddLunch,
    MealSlot.middag => context.l10n.weeklyMenuListAddMiddag,
    MealSlot.ovrigt => context.l10n.weeklyMenuListAddOvrigt,
  };

  int _count(MealSlot slot) =>
      widget.plan.entries.where((e) => e.slot == slot).length;

  WeeklyMenuPlanEntry? _entryAt(DayOfWeek day) {
    final at = widget.vm.entriesAt(day, _slot);
    return at.isEmpty ? null : at.first;
  }

  void _onReorder(int from, int to) {
    final entry = _entryAt(DayOfWeek.values[from]);
    if (widget.readOnly || entry == null || to == from) return;
    widget.vm.moveEntry(
      entryId: entry.id,
      toDay: DayOfWeek.values[to],
      toSlot: _slot,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppDimensions.space8,
          children: [
            for (final slot in _order)
              ButleryChoiceChip(
                label: context.l10n.weeklyMenuListMealCount(
                  mealName(context, slot),
                  _count(slot),
                ),
                selected: slot == _slot,
                onSelected: (_) => setState(() => _slot = slot),
              ),
          ],
        ),
        const SizedBox(height: AppDimensions.space8),
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: DayOfWeek.values.length,
          onReorderItem: _onReorder,
          itemBuilder: (context, i) {
            final day = DayOfWeek.values[i];
            final entry = _entryAt(day);
            final box = entry == null && _slot != MealSlot.ovrigt
                ? widget.vm.boxAt(day, _slot)
                : null;
            final title = entry != null
                ? widget.vm.entryTitle(entry)
                : box != null
                ? widget.vm.boxTitle(day, _slot)
                : null;
            return KeyedSubtree(
              key: ValueKey('week-list-${day.name}'),
              child: ButleryItemRow(
                leading: ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 40),
                  child: Text(
                    day.displayLabel,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
                title:
                    title ??
                    (widget.readOnly
                        ? context.l10n.weeklyMenuTeenEmptySlot
                        : _addLabel(context, _slot)),
                emphasised: entry != null,
                trailing: entry == null || widget.readOnly
                    ? null
                    : ReorderableDragStartListener(
                        index: i,
                        child: Semantics(
                          label: context.l10n.weeklyMenuListDragHandle(title!),
                          child: SizedBox(
                            width: AppDimensions.minTouchTarget,
                            height: AppDimensions.minTouchTarget,
                            child: Center(
                              child: ButleryIcon(
                                ButleryIcons.drag,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      ),
                // A read-only empty meal is no button.
                onTap: widget.readOnly && entry == null
                    ? null
                    : () {
                        if (widget.readOnly) {
                          // As the read-only calendar: a recipe this device
                          // can read, or one whose owner shared it, and
                          // nothing else.
                          if (widget.vm.resolveForNavigation(entry!.recipeId) !=
                                  null ||
                              (entry.recipeOwnerId?.isNotEmpty ?? false)) {
                            widget.onTapRecipe?.call(entry.recipeId);
                          }
                        } else if (_slot == MealSlot.ovrigt) {
                          widget.onTapOvrigt(day);
                        } else if (entry != null) {
                          widget.onTapMeal(day, _slot);
                        } else if (box != null) {
                          widget.onTapBox?.call(day, _slot);
                        } else {
                          widget.onTapEmptySlot(day, _slot);
                        }
                      },
              ),
            );
          },
        ),
      ],
    );
  }
}
