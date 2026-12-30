// Meny till lista B (Malin 2026-12-07): the merge sheet's "Lägg till i" row
// and the sheet that picks the list.
part of 'shopping_merge_sheet.dart';

/// "Lägg till i" with the chosen list's name and a chevron. [targetId] null
/// is the week's list, or the one the merge creates.
class _TargetRow extends StatelessWidget with ButleryFullBleedRow {
  const _TargetRow({
    required this.targets,
    required this.targetId,
    required this.onPicked,
  });

  final MenuShoppingListTargets targets;
  final String? targetId;
  final ValueChanged<String?> onPicked;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ButleryListRow(
      key: ShoppingMergeSheet.targetKey,
      label: l.shoppingMergeTargetLabel,
      value: _targetName(context, targets, targetId),
      onTap: () => unawaited(_pick(context)),
    );
  }

  Future<void> _pick(BuildContext context) async {
    final picked = await showButlerySheet<({String? listId})>(
      context: context,
      builder: (_) => _TargetPicker(targets: targets, targetId: targetId),
    );
    if (picked != null) onPicked(picked.listId);
  }
}

String _targetName(
  BuildContext context,
  MenuShoppingListTargets targets,
  String? targetId,
) {
  if (targetId != null) {
    final other = targets.others.where((l) => l.id == targetId).firstOrNull;
    if (other != null) return other.name;
  }
  final week = targets.weekList;
  return week?.name ??
      context.l10n.shoppingMergeTargetNewList(targets.newWeekListName);
}

/// The week's list first, then the user's other personal lists, a tick on
/// the chosen one. Pops `(listId: …)`, null for the week's list.
class _TargetPicker extends StatelessWidget {
  const _TargetPicker({required this.targets, required this.targetId});

  final MenuShoppingListTargets targets;
  final String? targetId;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final week = targets.weekList;
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppDimensions.space8),
            child: ButlerySheetHeader(title: l.shoppingMergeTargetPickerTitle),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                ButlerySheetCard(
                  rows: [
                    ButleryItemRow(
                      key: ShoppingMergeSheet.targetOptionKey(null),
                      title: week?.name ?? targets.newWeekListName,
                      subtitle: week == null
                          ? l.shoppingNewList
                          : l.shoppingItemCount(week.items.length),
                      selected: targetId == null,
                      showCheck: true,
                      onTap: () => Navigator.of(context).pop((listId: null)),
                    ),
                    for (final list in targets.others)
                      ButleryItemRow(
                        key: ShoppingMergeSheet.targetOptionKey(list.id),
                        title: list.name,
                        subtitle: list.rowsLoaded
                            ? l.shoppingItemCount(list.items.length)
                            : null,
                        selected: list.id == targetId,
                        showCheck: true,
                        onTap: () =>
                            Navigator.of(context).pop((listId: list.id)),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
