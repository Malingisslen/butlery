// lib/views/unified_shopping/widgets/shopping_list_header.dart

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/menus/butlery_menu.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/views/unified_shopping/widgets/shopping_list_display_name.dart';

/// How a list is described where lists are chosen: icon, count and the
/// signed-in user's permission. The choosing itself is
/// [ShoppingListPickerSheet].
class ShoppingListHeader {
  /// Build enhanced dropdown item with sharing status indicators
  static ButleryDropdownOption<String> listOption(
    BuildContext context,
    UnifiedShoppingList list, {
    Iterable<UnifiedShoppingList> allLists = const [],
  }) {
    final cs = Theme.of(context).colorScheme;
    final permissionService = ServiceLocator.get<PermissionService>();
    final currentUserId = permissionService.currentUser?.uid;

    // Get sharing status
    IconData sharingIcon;
    Color sharingColor;
    Color? permissionTextColor;
    String? permissionText;

    switch (list.type) {
      case ListType.personal:
        sharingIcon = ButleryIcons.user;
        sharingColor = cs.onSurface;
        break;
      case ListType.collaborative:
        if (currentUserId != null) {
          final isOwner = list.ownerId == currentUserId;
          final userPermission = list.memberPermissions[currentUserId];

          if (isOwner) {
            sharingIcon = ButleryIcons.crown;
            sharingColor = cs.onSurface;
            permissionText = context.l10n.shoppingPermissionOwner;
          } else {
            switch (userPermission) {
              case SharedListPermission.view:
                sharingIcon = ButleryIcons.eye;
                sharingColor = cs.onSurfaceVariant;
                permissionText = context.l10n.shoppingPermissionView;
                break;
              case SharedListPermission.edit:
                sharingIcon = ButleryIcons.pencil;
                sharingColor = cs.secondary;
                permissionTextColor = context.modeColors.textAccent;
                permissionText = context.l10n.shoppingPermissionEdit;
                break;
              case SharedListPermission.admin:
                sharingIcon = ButleryIcons.crown;
                sharingColor = cs.onSurface;
                permissionText = context.l10n.shoppingPermissionAdmin;
                break;
              default:
                sharingIcon = ButleryIcons.users;
                sharingColor = cs.onSurface;
                permissionText = context.l10n.shoppingPermissionShared;
            }
          }
        } else {
          sharingIcon = ButleryIcons.users;
          sharingColor = cs.tertiary;
          permissionText = context.l10n.shoppingPermissionShared;
        }
        break;
      case ListType.household:
        sharingIcon = ButleryIcons.users;
        sharingColor = cs.onSurface;
        permissionText = context.l10n.shoppingHouseholdListShared;
        break;
      case ListType.template:
        sharingIcon = ButleryIcons.savedTemplate;
        sharingColor = cs.onSurfaceVariant;
        permissionText = context.l10n.shoppingPermissionTemplate;
        break;
    }

    return ButleryDropdownOption<String>(
      value: list.id,
      label: shoppingListDisplayName(context.l10n, list, allLists),
      icon: sharingIcon,
      iconColor: sharingColor,
      subtitle: list.isHousehold
          ? context.l10n.shoppingHouseholdListProgress(
              list.items.where((i) => i.bought).length,
              list.items.length,
            )
          : context.l10n.shoppingItemCount(list.items.length),
      subtitleSuffix: permissionText,
      subtitleSuffixColor: permissionTextColor ?? sharingColor,
    );
  }
}
