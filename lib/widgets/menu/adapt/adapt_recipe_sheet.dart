/// "Anpassa receptet" from the recipe page's menu. It closes with what was
/// chosen and changes nothing itself.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/menu/adapt_dish_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_frame.dart';
import 'package:butlery/widgets/menu/adapt/adapt_cards.dart';
import 'package:butlery/widgets/menu/adapt/dish_swap_rows.dart';
import 'package:butlery/widgets/menu/calendar/dish_sheet.dart';

class AdaptRecipeSheet extends StatefulWidget {
  const AdaptRecipeSheet({
    required this.title,
    required this.vm,
    this.swaps = const [],
    this.forWeek = false,
    super.key,
  });

  final String title;

  /// Disposed with the sheet.
  final AdaptDishViewModel vm;

  /// The swaps the week's dish already has.
  final List<ShownSwap> swaps;

  /// Opened from a week's dish, where "Spara som eget recept" is offered once
  /// a swap is made, as in the dish sheet.
  final bool forWeek;

  @override
  State<AdaptRecipeSheet> createState() => _AdaptRecipeSheetState();
}

class _AdaptRecipeSheetState extends State<AdaptRecipeSheet> {
  @override
  void dispose() {
    widget.vm.dispose();
    super.dispose();
  }

  void _close(DishSheetResult result) => Navigator.of(context).pop(result);

  void _use(Map<int, String> swaps, Set<int> back) =>
      _close(DishSheetResult.useSwaps(swaps, back));

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return ButlerySheetFrame(
      title: widget.title,
      child: SingleChildScrollView(
        child: widget.swaps.isEmpty
            ? AdaptCards(
                vm: widget.vm,
                onUse: _use,
                margin: false,
                emptyText: l10n.adaptNothing,
                onSaveOwn: widget.forWeek
                    ? null
                    : (swaps) => _close(DishSheetResult.save(swaps)),
              )
            : Padding(
                padding: const EdgeInsets.only(bottom: AppDimensions.space8),
                child: ButlerySheetCard(
                  margin: false,
                  rows: [
                    DishSwapSummaryRow(
                      swaps: widget.swaps,
                      vm: widget.vm,
                      onUse: _use,
                    ),
                    ButleryItemRow(
                      key: ValueKey(
                        'dish-sheet-${DishAction.removeSwaps.name}',
                      ),
                      leading: ButleryIcon(
                        ButleryIcons.undo,
                        color: cs.secondary,
                      ),
                      title: l10n.adaptRemove,
                      onTap: () => _close(
                        const DishSheetResult.action(DishAction.removeSwaps),
                      ),
                    ),
                    ButleryItemRow(
                      key: ValueKey('dish-sheet-${DishAction.saveOwn.name}'),
                      leading: ButleryIcon(
                        ButleryIcons.copy,
                        color: cs.secondary,
                      ),
                      title: l10n.adaptSaveOwn,
                      onTap: () => _close(
                        const DishSheetResult.action(DishAction.saveOwn),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
