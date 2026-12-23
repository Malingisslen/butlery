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
/// permission, a tick on the open one, and "Ny lista" last where the view can
/// create one.
class ShoppingListPickerSheet extends StatelessWidget {
  const ShoppingListPickerSheet({
    required this.lists,
    required this.activeId,
    required this.onPicked,
    this.onCreateList,
    super.key,
  });

  final List<UnifiedShoppingList> lists;
  final String? activeId;
  final VoidCallback? onCreateList;
  final ValueChanged<String> onPicked;

  static Future<void> show(
    BuildContext context,
    UnifiedShoppingViewModel viewModel, {
    required VoidCallback onCreateList,
    required ValueChanged<String> onPicked,
  }) {
    return showLists(
      context,
      lists: viewModel.lists,
      activeId: viewModel.activeList?.id,
      onCreateList: onCreateList,
      onPicked: onPicked,
    );
  }

  static Future<void> showLists(
    BuildContext context, {
    required List<UnifiedShoppingList> lists,
    required String? activeId,
    required ValueChanged<String> onPicked,
    VoidCallback? onCreateList,
  }) {
    return showButlerySheet<void>(
      context: context,
      builder: (_) => ShoppingListPickerSheet(
        lists: lists,
        activeId: activeId,
        onCreateList: onCreateList,
        onPicked: onPicked,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final create = onCreateList;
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
                    for (final list in lists) _row(context, list),
                    if (create != null)
                      ButleryItemRow(
                        title: context.l10n.shoppingNewList,
                        leadingIcon: ButleryIcons.plus,
                        onTap: () {
                          Navigator.of(context).pop();
                          create();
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

  Widget _row(BuildContext context, UnifiedShoppingList list) {
    final option = ShoppingListHeader.listOption(
      context,
      list,
      allLists: lists,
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
