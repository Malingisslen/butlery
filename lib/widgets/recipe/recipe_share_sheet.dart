// lib/widgets/recipe/recipe_share_sheet.dart
//
// What "Dela" on a recipe opens: share with friends in the app, or outside it.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';

/// [onFriends] is null where the recipe is not the viewer's to share inside
/// the app, such as a public copy; the row is then left out.
Future<void> showRecipeShareSheet(
  BuildContext context, {
  required VoidCallback? onFriends,
  required VoidCallback onExternal,
  required VoidCallback onCopyLink,
}) {
  return showButlerySheet<void>(
    context: context,
    builder: (sheetContext) {
      ButleryItemRow row(String label, IconData icon, VoidCallback action) =>
          ButleryItemRow(
            title: label,
            leadingIcon: icon,
            onTap: () {
              Navigator.of(sheetContext).pop();
              action();
            },
          );
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppDimensions.space16),
        child: ButlerySheetCard(
          rows: [
            if (onFriends != null)
              row(
                sheetContext.l10n.recipeShareWithFriends,
                ButleryIcons.users,
                onFriends,
              ),
            row(
              sheetContext.l10n.recipeShareExternal,
              ButleryIcons.share2,
              onExternal,
            ),
            row(
              sheetContext.l10n.recipeCopyLink,
              ButleryIcons.link,
              onCopyLink,
            ),
          ],
        ),
      );
    },
  );
}
