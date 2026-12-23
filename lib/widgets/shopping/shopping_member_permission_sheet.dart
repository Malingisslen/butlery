// lib/widgets/shopping/shopping_member_permission_sheet.dart
//
// The second step of the sharing sheet: one member's permission in plain words
// and the way to take them off the list. It returns the choice; the sharing
// sheet performs the write, because it owns the base the write is judged on.

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';

class ShoppingMemberChoice {
  const ShoppingMemberChoice.permission(SharedListPermission this.permission)
    : remove = false;
  const ShoppingMemberChoice.remove() : permission = null, remove = true;

  final SharedListPermission? permission;
  final bool remove;
}

Future<ShoppingMemberChoice?> showShoppingMemberPermissionSheet(
  BuildContext context, {
  required String memberName,
  required SharedListPermission current,
}) {
  return showButlerySheet<ShoppingMemberChoice>(
    context: context,
    builder: (context) {
      final l10n = context.l10n;
      Widget option(
        SharedListPermission permission,
        String label,
        String description,
      ) {
        final isCurrent = permission == current;
        return ButleryItemRow(
          key: ValueKey('member-permission-${permission.name}'),
          title: label,
          subtitle: description,
          selected: isCurrent,
          showCheck: isCurrent,
          onTap: () => Navigator.of(
            context,
          ).pop(ShoppingMemberChoice.permission(permission)),
        );
      }

      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(AppDimensions.space16),
              child: Text(memberName, style: AppTextStyles.titleLarge),
            ),
            ButlerySheetCard(
              rows: [
                option(
                  SharedListPermission.view,
                  l10n.shoppingPermissionView,
                  l10n.shoppingPermissionViewDescription,
                ),
                option(
                  SharedListPermission.edit,
                  l10n.shoppingPermissionEdit,
                  l10n.shoppingPermissionEditDescription,
                ),
                option(
                  SharedListPermission.admin,
                  l10n.shoppingPermissionAdmin,
                  l10n.shoppingPermissionAdminDescription,
                ),
                ButleryItemRow(
                  key: const ValueKey('member-permission-remove'),
                  title: l10n.shoppingRemoveFromList,
                  leadingIcon: ButleryIcons.userMinus,
                  danger: true,
                  onTap: () => Navigator.of(
                    context,
                  ).pop(const ShoppingMemberChoice.remove()),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}
