/// HM-34: a recipe's menu on Hem, as a sheet from below.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/list/card_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_frame.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_header.dart';

enum RecipeCardAction {
  edit,
  weekMenu,
  shoppingList,
  share,
  copy,
  select,
  delete,
  leave,
}

/// The picked action; null when the sheet is closed without one.
Future<RecipeCardAction?> showRecipeActionsSheet(
  BuildContext context, {
  required String title,
  bool invited = false,
}) {
  final l10n = context.l10n;
  // Someone else's recipe is not edited, shared on or deleted.
  final rows = <(RecipeCardAction, IconData, String)>[
    if (!invited) (RecipeCardAction.edit, ButleryIcons.pencil, l10n.commonEdit),
    (RecipeCardAction.weekMenu, ButleryIcons.calendar, l10n.bulkAddToMenu),
    (
      RecipeCardAction.shoppingList,
      ButleryIcons.shoppingCart,
      l10n.recipeCreateShoppingList,
    ),
    if (!invited)
      (RecipeCardAction.share, ButleryIcons.share2, l10n.commonShare),
    if (invited)
      (RecipeCardAction.copy, ButleryIcons.copy, l10n.recipeCreateCopy),
    (RecipeCardAction.select, ButleryIcons.circleCheck, l10n.selectionEnter),
    if (!invited)
      (RecipeCardAction.delete, ButleryIcons.trash2, l10n.recipeDeleteAction),
    if (invited)
      (RecipeCardAction.leave, ButleryIcons.logOut, l10n.recipeLeave),
  ];
  return showButlerySheet<RecipeCardAction>(
    context: context,
    builder: (sheetContext) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ButlerySheetHeader(
          title: title,
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: ButlerySheetBody.listPadding(),
            child: ButleryRowGroup(
              onCard: true,
              rows: [
                for (final (action, icon, label) in rows)
                  ButleryItemRow(
                    key: ValueKey('recipe-action-${action.name}'),
                    title: label,
                    subtitle: action == RecipeCardAction.leave
                        ? l10n.recipeLeaveSubtitle
                        : null,
                    leadingIcon: icon,
                    danger: action == RecipeCardAction.delete,
                    onTap: () => Navigator.of(sheetContext).pop(action),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
