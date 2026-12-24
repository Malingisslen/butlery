/// One day and meal of the slot picker's week.
part of 'slot_picker_dialog.dart';

class _SlotPickerCell extends StatelessWidget {
  const _SlotPickerCell({
    required this.plan,
    required this.day,
    required this.slot,
    required this.multiSelect,
    required this.isSelected,
    required this.order,
    required this.recipeCount,
    required this.recipeById,
    required this.onTap,
  });

  static const double _cellMinHeight =
      AppDimensions.minTouchTarget + AppDimensions.space16;

  final WeeklyMenuPlan plan;
  final DayOfWeek day;
  final MealSlot slot;
  final bool multiSelect;
  final bool isSelected;

  /// The place this cell takes in a run being asked about, or -1.
  final int order;
  final int recipeCount;
  final Recipe? Function(String recipeId) recipeById;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final entries = plan.entriesAt(day, slot);
    final isOccupied = entries.isNotEmpty;
    final corners = BorderRadius.circular(AppDimensions.radiusControl);
    final plate = Material(
      color: isSelected
          ? cs.surfaceContainerHighest
          : context.modeColors.surfaceCard.withValues(
              alpha: isOccupied ? 1 : AppOpacity.onInk60,
            ),
      borderRadius: corners,
      child: PressFill(
        surface: isSelected ? PressSurface.raised : PressSurface.base,
        child: InkWell(
          onTap: onTap,
          borderRadius: corners,
          // A floor, not a height: the cell grows with large text.
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _cellMinHeight),
            child: CalendarCellFrame(
              selected: isSelected,
              fillWhenSelected: false,
              empty: !isOccupied,
              platedByPress: true,
              padding: const EdgeInsets.all(AppDimensions.space4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // One word, scaled down to the narrow cell rather than
                  // broken in two.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      day.displayLabel,
                      style: AppTextStyles.labelSmall.copyWith(
                        color: cs.onSurfaceVariant,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppDimensions.space4),
                  // A free place shows the ring in its body instead.
                  if (multiSelect && isOccupied)
                    ButleryCheckboxMark(checked: isSelected),
                  Expanded(
                    child: isOccupied
                        ? Text(
                            entries.first.titleFor(
                              recipeById(entries.first.recipeId),
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.labelSmall,
                          )
                        : order >= 0 && order < recipeCount
                        ? Text(
                            '${order + 1}',
                            style: AppTextStyles.titleMedium,
                          )
                        : multiSelect
                        ? Align(
                            alignment: AlignmentDirectional.topStart,
                            child: ButleryCheckboxMark(checked: isSelected),
                          )
                        : ButleryIcon(
                            ButleryIcons.plus,
                            size: AppDimensions.iconSize18,
                            color: cs.onSurfaceVariant,
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return Semantics(
      label: context.l10n.a11ySlotPickerCell(slot.displayLabel),
      button: true,
      selected: multiSelect ? isSelected : null,
      // The week calendar's plates (V-160): a filled place is white with a
      // soft shadow, an empty one a faint plate without.
      child: isOccupied
          ? CalendarCellShadow(selected: isSelected, child: plate)
          : plate,
    );
  }
}
