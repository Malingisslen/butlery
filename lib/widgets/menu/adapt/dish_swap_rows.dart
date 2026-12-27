/// The dish sheet's rows for a dish that is cooked with swaps.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/viewmodels/menu/adapt_dish_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_chevron.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/list/card_row.dart';
import 'package:butlery/widgets/menu/adapt/adapt_cards.dart';
import 'package:butlery/widgets/menu/adapt/adapt_labels.dart';
import 'package:butlery/widgets/menu/adapt/adapt_own_rows.dart';
import 'package:butlery/widgets/menu/adapt/entry_swaps.dart';
import 'package:butlery/widgets/menu/adapt/portion_labels.dart';

/// [idle], stored on the dish but not made at its meal, each told to be unused,
/// and with [onRemove] a row that takes these off.
List<Widget> idleSwapRows(
  BuildContext context,
  List<ShownSwap> idle, {
  VoidCallback? onRemove,
}) {
  if (idle.isEmpty) return const [];
  final l10n = context.l10n;
  return [
    for (final swap in idle)
      ButleryItemRow(
        key: ValueKey('dish-sheet-idle-swap-${swap.index}-${swap.name}'),
        leadingIcon: ButleryIcons.swapHorizontal,
        muted: true,
        title: l10n.adaptIdle(
          capitalised(
            l10n.weeklyMenuChoiceNote(swap.name, lowered(swap.original)),
          ),
        ),
        subtitle: l10n.adaptIdleWhy,
      ),
    if (onRemove != null)
      ButleryItemRow(
        key: const ValueKey('dish-sheet-removeIdleSwaps'),
        leadingIcon: ButleryIcons.undo,
        title: l10n.adaptRemove,
        semanticLabel: l10n.a11yAdaptRemoveIdle,
        excludeTitleSemantics: true,
        onTap: onRemove,
      ),
  ];
}

/// "Havregrädde i stället för grädde, och 1 till". With [vm] a tap opens
/// "Välj själv" under it; without one the row only tells.
class DishSwapSummaryRow extends StatefulWidget with ButleryFullBleedRow {
  const DishSwapSummaryRow({
    required this.swaps,
    required this.onUse,
    this.vm,
    super.key,
  });

  final List<ShownSwap> swaps;
  final AdaptDishViewModel? vm;
  final UseSwaps onUse;

  @override
  State<DishSwapSummaryRow> createState() => _DishSwapSummaryRowState();
}

class _DishSwapSummaryRowState extends State<DishSwapSummaryRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final vm = widget.vm;
    final first = swapText(l10n, widget.swaps.first);
    final row = ButleryItemRow(
      key: const ValueKey('dish-sheet-swaps'),
      leadingIcon: ButleryIcons.swapHorizontal,
      subtitle: apartLine(l10n, widget.swaps),
      title: widget.swaps.length == 1
          ? first
          : l10n.adaptAndMore(first, widget.swaps.length - 1),
      expanded: vm == null ? null : _open,
      trailing: vm == null
          ? null
          : RotatedBox(
              quarterTurns: _open ? 3 : 1,
              child: const ButleryChevron(),
            ),
      onTap: vm == null ? null : () => setState(() => _open = !_open),
    );
    if (vm == null || !_open) return row;
    return ListenableBuilder(
      listenable: vm,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row,
          AdaptOwnRows(vm: vm),
          if (vm.ownChanged)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimensions.space8,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: ButleryTextButton(
                  key: const ValueKey('adapt-use-own'),
                  onPressed: () => widget.onUse(
                    vm.ownSwaps,
                    vm.ownBack,
                    portionFor: vm.ownPortionFor,
                  ),
                  label: l10n.adaptUse,
                  semanticLabel: l10n.a11yAdaptUseOwn,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
