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
    return Semantics(
      label: context.l10n.a11ySlotPickerCell(slot.displayLabel),
      button: true,
      selected: multiSelect ? isSelected : null,
      child: Material(
        type: MaterialType.transparency,
        child: PressFill(
          surface: (isSelected || isOccupied)
              ? PressSurface.raised
              : PressSurface.base,
          child: InkWell(
            onTap: onTap,
            child: Ink(
              decoration: BoxDecoration(
                // Square per design language.
                borderRadius: BorderRadius.zero,
                color: (isSelected || isOccupied)
                    ? cs.primaryContainer
                    : cs.surface,
              ),
              // A floor, not a height: the cell grows with large text.
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: _cellMinHeight),
                child: Container(
                  padding: const EdgeInsets.all(AppDimensions.space4),
                  decoration: BoxDecoration(
                    // A chosen slot is surface.selected with a 1.5 px text.primary
                    // border; an occupied one surface.raised with border.control.
                    // Never a tint.
                    // primaryContainer / onSurface / outline carry the tokens in
                    // both schemes.
                    border: Border.all(
                      color: isSelected
                          ? cs.onSurface
                          : isOccupied
                          ? cs.outline
                          : cs.outlineVariant,
                      width: isSelected
                          ? AppDimensions.borderWidthOutlinedEdge
                          : AppDimensions.borderWidthStandard,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            // One word, scaled down to the narrow cell rather
                            // than broken in two.
                            child: FittedBox(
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
                          ),
                          if (multiSelect)
                            ButleryCheckboxMark(checked: isSelected),
                        ],
                      ),
                      const SizedBox(height: AppDimensions.space4),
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
                            ? const SizedBox.shrink()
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
        ),
      ),
    );
  }
}
