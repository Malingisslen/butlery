// lib/widgets/recipe/recipe_share_sheet.dart
//
// What "Dela" on a recipe opens: share with friends in the app, or outside it.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';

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
    builder: (sheetContext) => Padding(
      padding: const EdgeInsets.all(AppDimensions.space16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (onFriends != null) ...[
            ActionButtons.outlinedButton(
              sheetContext,
              label: sheetContext.l10n.recipeShareWithFriends,
              isExpanded: true,
              onPressed: () {
                Navigator.of(sheetContext).pop();
                onFriends();
              },
            ),
            const SizedBox(height: AppDimensions.space8),
          ],
          ActionButtons.outlinedButton(
            sheetContext,
            label: sheetContext.l10n.recipeShareExternal,
            isExpanded: true,
            onPressed: () {
              Navigator.of(sheetContext).pop();
              onExternal();
            },
          ),
          const SizedBox(height: AppDimensions.space8),
          ActionButtons.outlinedButton(
            sheetContext,
            label: sheetContext.l10n.recipeCopyLink,
            isExpanded: true,
            onPressed: () {
              Navigator.of(sheetContext).pop();
              onCopyLink();
            },
          ),
        ],
      ),
    ),
  );
}
