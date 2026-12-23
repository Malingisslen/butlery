// lib/views/unified_shopping/widgets/shopping_app_bar.dart

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/menus/butlery_menu.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/shopping/restorable_rows.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

enum _ShoppingRootAction {
  newList,
  shareWithFriends,
  shareExternally,
  sharingStatus,
  sortCategories,
  uncheckAll,
  restoreItems,
  clearBought,
  renameList,
  convertList,
  deleteList,
}

/// App bar actions for shopping view
class ShoppingAppBar {
  /// The actions on the shopping list's root bar. The bar gives every icon
  /// its foreground, text.primary on the light root bar in both modes
  /// (ButleryTopBar), so no icon sets its own colour.
  static List<Widget> buildHeaderActions(
    BuildContext context,
    UnifiedShoppingViewModel viewModel,
    VoidCallback onCreateList,
    VoidCallback onShowShareDialog,
    VoidCallback onShareExternally,
    VoidCallback onShowSyncStatus, {
    VoidCallback? onSortCategories,
    VoidCallback? onUncheckAll,
    VoidCallback? onRestoreItems,
    VoidCallback? onClearBought,
    VoidCallback? onRenameList,
    VoidCallback? onConvertList,
    VoidCallback? onDeleteList,
  }) {
    final canShare = viewModel.hasItems;
    final hasActiveList = viewModel.activeList != null;
    final hasBoughtItems = viewModel.boughtItems > 0;
    // BUT-2140: the row exists only while something from the last 30 days can
    // be put back, and only for someone who may edit the list.
    final activeList = viewModel.activeList;
    // The household list has no list document: nothing that renames, deletes,
    // converts, shares with friends or restores rows applies to it.
    final isHousehold = activeList?.isHousehold == true;
    final canRestore =
        onRestoreItems != null &&
        !isHousehold &&
        activeList != null &&
        RestorableRows.hasRestorable(activeList, DateTime.now()) &&
        viewModel.canEditActiveList;

    // Five 48 dp icons would leave the title "Inköp" and its
    // count line almost no width on a 320-360 dp phone. Each item keeps the
    // name it had as an icon; the sharing status says what the list is.
    return [
      ButleryMenu<_ShoppingRootAction>(
        key: const ValueKey('shopping-root-more'),
        semanticLabel: context.l10n.rootBarMoreActions,
        onSelected: (action) {
          switch (action) {
            case _ShoppingRootAction.newList:
              onCreateList();
            case _ShoppingRootAction.shareWithFriends:
              onShowShareDialog();
            case _ShoppingRootAction.shareExternally:
              onShareExternally();
            case _ShoppingRootAction.sharingStatus:
              onShowSyncStatus();
            case _ShoppingRootAction.sortCategories:
              onSortCategories?.call();
            case _ShoppingRootAction.uncheckAll:
              onUncheckAll?.call();
            case _ShoppingRootAction.restoreItems:
              onRestoreItems?.call();
            case _ShoppingRootAction.clearBought:
              onClearBought?.call();
            case _ShoppingRootAction.renameList:
              onRenameList?.call();
            case _ShoppingRootAction.convertList:
              onConvertList?.call();
            case _ShoppingRootAction.deleteList:
              onDeleteList?.call();
          }
        },
        choices: [
          ButleryMenuChoice<_ShoppingRootAction>(
            value: _ShoppingRootAction.newList,
            icon: ButleryIcons.plus,
            label: context.l10n.shoppingNewList,
          ),
          // Varor
          if (hasBoughtItems && onClearBought != null)
            ButleryMenuChoice<_ShoppingRootAction>(
              value: _ShoppingRootAction.clearBought,
              icon: ButleryIcons.trash2,
              label: context.l10n.shoppingClearBought,
              dividerBefore: true,
            ),
          if (hasBoughtItems && onUncheckAll != null)
            ButleryMenuChoice<_ShoppingRootAction>(
              value: _ShoppingRootAction.uncheckAll,
              icon: ButleryIcons.square,
              label: context.l10n.shoppingUncheckAll,
              dividerBefore: !(hasBoughtItems && onClearBought != null),
            ),
          if (canRestore)
            ButleryMenuChoice<_ShoppingRootAction>(
              value: _ShoppingRootAction.restoreItems,
              icon: ButleryIcons.history,
              label: context.l10n.shoppingRestoreItems,
              dividerBefore: !hasBoughtItems,
            ),
          // Ordning
          if (hasActiveList && onSortCategories != null)
            ButleryMenuChoice<_ShoppingRootAction>(
              value: _ShoppingRootAction.sortCategories,
              icon: ButleryIcons.arrowUpDown,
              label: context.l10n.shoppingSortCategories,
              dividerBefore: true,
            ),
          // Listan
          if (hasActiveList && !isHousehold && onRenameList != null)
            ButleryMenuChoice<_ShoppingRootAction>(
              value: _ShoppingRootAction.renameList,
              icon: ButleryIcons.pencil,
              label: context.l10n.shoppingRenameList,
              dividerBefore: true,
            ),
          if (hasActiveList && !isHousehold && onConvertList != null)
            ButleryMenuChoice<_ShoppingRootAction>(
              value: _ShoppingRootAction.convertList,
              icon: ButleryIcons.swapHorizontal,
              label: activeList?.isPersonal == true
                  ? context.l10n.shoppingConvertToCollaborative
                  : context.l10n.shoppingConvertToPersonal,
            ),
          if (hasActiveList && !isHousehold && onDeleteList != null)
            ButleryMenuChoice<_ShoppingRootAction>(
              value: _ShoppingRootAction.deleteList,
              icon: ButleryIcons.trash2,
              label: context.l10n.shoppingDeleteList,
              danger: true,
            ),
          if (canShare && !isHousehold)
            ButleryMenuChoice<_ShoppingRootAction>(
              value: _ShoppingRootAction.shareWithFriends,
              icon: ButleryIcons.users,
              label: context.l10n.shoppingShareWithFriends,
            ),
          if (canShare)
            ButleryMenuChoice<_ShoppingRootAction>(
              value: _ShoppingRootAction.shareExternally,
              icon: ButleryIcons.share2,
              label: context.l10n.shoppingShareExternally,
            ),
          ButleryMenuChoice<_ShoppingRootAction>(
            value: _ShoppingRootAction.sharingStatus,
            icon: _getSharingStatusIcon(viewModel),
            label: _getSharingStatusTooltip(context, viewModel),
          ),
        ],
      ),
    ];
  }

  static Widget buildFloatingActionButton(
    BuildContext context,
    VoidCallback onAddItem, {
    bool busy = false,
    String? busyLabel,
  }) {
    // BUT-403: `btn-add-shopping-item` identifier for browser a11y queries.
    return Semantics(
      identifier: 'btn-add-shopping-item',
      // The hero fills what its slot offers, so the margins are set here.
      child: LayoutBuilder(
        builder: (context, constraints) => SizedBox(
          width: constraints.maxWidth - 2 * AppDimensions.space16,
          child: HeroButton(
            key: const ValueKey('test-shopping-list-add'),
            onPressed: onAddItem,
            busy: busy,
            busyLabel: busyLabel,
            icon: ButleryIcons.plus,
            label: context.l10n.shoppingAddItem,
          ),
        ),
      ),
    );
  }

  /// Get the appropriate icon for sharing status based on list type and user permissions
  static IconData _getSharingStatusIcon(UnifiedShoppingViewModel viewModel) {
    final activeList = viewModel.activeList;
    if (activeList == null) return ButleryIcons.user;

    switch (activeList.type) {
      case ListType.personal:
        return ButleryIcons.user;
      case ListType.collaborative:
        final permissionService = ServiceLocator.get<PermissionService>();
        final currentUserId = permissionService.currentUser?.uid;
        if (currentUserId == null) return ButleryIcons.users;

        final userPermission = activeList.memberPermissions[currentUserId];
        switch (userPermission) {
          case SharedListPermission.view:
            return ButleryIcons.eye;
          case SharedListPermission.edit:
            return ButleryIcons.users;
          case SharedListPermission.admin:
            return ButleryIcons.crown; // No SF Symbol equivalent
          default:
            // If not in permissions map, check if owner
            return activeList.ownerId == currentUserId
                ? ButleryIcons.crown
                : ButleryIcons.users;
        }
      case ListType.household:
        return ButleryIcons.users;
      case ListType.template:
        return ButleryIcons.savedTemplate;
    }
  }

  /// Get the appropriate tooltip for sharing status based on list type and user permissions
  static String _getSharingStatusTooltip(
    BuildContext context,
    UnifiedShoppingViewModel viewModel,
  ) {
    final activeList = viewModel.activeList;
    if (activeList == null) return context.l10n.shoppingList;

    switch (activeList.type) {
      case ListType.personal:
        return context.l10n.shoppingPersonalList;
      case ListType.collaborative:
        final permissionService = ServiceLocator.get<PermissionService>();
        final currentUserId = permissionService.currentUser?.uid;
        if (currentUserId == null) return context.l10n.shoppingSharedList;

        final userPermission = activeList.memberPermissions[currentUserId];
        final memberCount =
            activeList.memberPermissions.length +
            (activeList.memberPermissions.containsKey(activeList.ownerId)
                ? 0
                : 1);

        String permissionText;
        switch (userPermission) {
          case SharedListPermission.view:
            permissionText = context.l10n.shoppingPermissionViewOnly;
            break;
          case SharedListPermission.edit:
            permissionText = context.l10n.shoppingPermissionEdit;
            break;
          case SharedListPermission.admin:
            permissionText = context.l10n.shoppingPermissionAdministrator;
            break;
          default:
            // If not in permissions map, check if owner
            permissionText = activeList.ownerId == currentUserId
                ? context.l10n.shoppingPermissionAdministrator
                : context.l10n.shoppingPermissionEdit;
        }

        return context.l10n.shoppingSharedWithMembers(
          memberCount,
          permissionText,
        );
      case ListType.household:
        return context.l10n.shoppingHouseholdListShared;
      case ListType.template:
        return context.l10n.shoppingTemplateList;
    }
  }
}
