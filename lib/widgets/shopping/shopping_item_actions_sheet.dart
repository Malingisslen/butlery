// lib/widgets/shopping/shopping_item_actions_sheet.dart
//
// The sheet a long-press on a shopping row opens: the item's own actions,
// now that the row no longer carries a ⋮ menu.

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';

enum ShoppingItemAction { showOrigins, release, edit, move, delete }

/// Opens the actions sheet for [itemName] and returns the chosen action, or
/// null when it is dismissed. [canMove] and [hasOrigins] hide the rows that do
/// not apply to this item.
Future<ShoppingItemAction?> showShoppingItemActionsSheet(
  BuildContext context, {
  required String itemName,
  required bool canMove,
  required bool hasOrigins,
  bool canRelease = false,
}) {
  return showButlerySheet<ShoppingItemAction>(
    context: context,
    builder: (context) {
      final l10n = context.l10n;
      void choose(ShoppingItemAction a) => Navigator.of(context).pop(a);
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(AppDimensions.space16),
              child: Text(itemName, style: AppTextStyles.titleLarge),
            ),
            ButlerySheetCard(
              rows: [
                if (hasOrigins)
                  ButleryListRow(
                    key: const ValueKey('shopping-item-action-origins'),
                    label: l10n.shoppingShowOrigins,
                    onTap: () => choose(ShoppingItemAction.showOrigins),
                  ),
                if (canRelease)
                  ButleryListRow(
                    key: const ValueKey('shopping-item-action-release'),
                    label: l10n.lamnaTillbaka,
                    onTap: () => choose(ShoppingItemAction.release),
                  ),
                ButleryListRow(
                  key: const ValueKey('shopping-item-action-edit'),
                  label: l10n.commonEdit,
                  onTap: () => choose(ShoppingItemAction.edit),
                ),
                if (canMove)
                  ButleryListRow(
                    key: const ValueKey('shopping-item-action-move'),
                    label: l10n.shoppingMoveToCategory,
                    onTap: () => choose(ShoppingItemAction.move),
                  ),
                ButleryListRow.danger(
                  key: const ValueKey('shopping-item-action-delete'),
                  label: l10n.commonDelete,
                  onTap: () => choose(ShoppingItemAction.delete),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}
