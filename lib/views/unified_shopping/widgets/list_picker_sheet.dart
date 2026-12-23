import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/views/unified_shopping/widgets/shopping_list_header.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_header.dart';

/// The lists as a sheet, opened by the list name in the root bar (Malin
/// 2026-12-07, "Listan är rubriken"): the lists with their count and
/// permission, a tick on the open one, and "Ny lista" last.
class ShoppingListPickerSheet extends StatelessWidget {
  const ShoppingListPickerSheet({
    required this.viewModel,
    required this.onCreateList,
    required this.onPicked,
    super.key,
  });

  final UnifiedShoppingViewModel viewModel;
  final VoidCallback onCreateList;
  final ValueChanged<String> onPicked;

  static Future<void> show(
    BuildContext context,
    UnifiedShoppingViewModel viewModel, {
    required VoidCallback onCreateList,
    required ValueChanged<String> onPicked,
  }) {
    return showButlerySheet<void>(
      context: context,
      builder: (_) => ShoppingListPickerSheet(
        viewModel: viewModel,
        onCreateList: onCreateList,
        onPicked: onPicked,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final activeId = viewModel.activeList?.id;
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppDimensions.space8),
            child: ButlerySheetHeader(title: context.l10n.shoppingTabLists),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                ButlerySheetCard(
                  rows: [
                    for (final list in viewModel.lists)
                      _row(context, list, activeId),
                    ButleryItemRow(
                      title: context.l10n.shoppingNewList,
                      leadingIcon: ButleryIcons.plus,
                      onTap: () {
                        Navigator.of(context).pop();
                        onCreateList();
                      },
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

  Widget _row(
    BuildContext context,
    UnifiedShoppingList list,
    String? activeId,
  ) {
    final option = ShoppingListHeader.listOption(
      context,
      list,
      allLists: viewModel.lists,
    );
    final suffix = option.subtitleSuffix;
    return ButleryItemRow(
      title: option.label,
      subtitle: suffix == null
          ? option.subtitle
          : '${option.subtitle} · $suffix',
      selected: list.id == activeId,
      showCheck: true,
      onTap: () {
        Navigator.of(context).pop();
        onPicked(list.id);
      },
    );
  }
}
