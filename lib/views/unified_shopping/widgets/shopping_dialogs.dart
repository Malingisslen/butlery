// lib/views/unified_shopping/widgets/shopping_dialogs.dart

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/stored_display_name.dart';
import 'package:flutter/material.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/viewmodels/universal_share_dialog_viewmodel.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/widgets/common/universal_share_dialog.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/views/unified_shopping/widgets/dialogs/no_friends_dialog.dart';
import 'package:butlery/views/unified_shopping/widgets/dialogs/shopping_item_dialogs.dart';
import 'package:butlery/views/unified_shopping/widgets/dialogs/shopping_list_operations.dart';
import 'package:butlery/widgets/shopping/shopping_sharing_sheet.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/widgets/common/share_dialog/share_sheet.dart';

/// Main facade for shopping dialog coordination
class ShoppingDialogs {
  // Item management dialogs - delegate to ShoppingItemDialogs
  static Future<void> showAddItemDialog(
    BuildContext context,
    UnifiedShoppingViewModel viewModel,
    Function(String) onError,
  ) async {
    return ShoppingItemDialogs.showAddItemDialog(context, viewModel, onError);
  }

  static Future<void> showEditItemDialog(
    BuildContext context,
    UnifiedShoppingItem item,
    UnifiedShoppingViewModel viewModel,
    Function(String) onError,
  ) async {
    return ShoppingItemDialogs.showEditItemDialog(
      context,
      item,
      viewModel,
      onError,
    );
  }

  // List operations - delegate to ShoppingListOperations
  static Future<void> showCreateListDialog(
    BuildContext context,
    UnifiedShoppingViewModel viewModel,
    Function(String) onSuccess,
    Function(String) onError,
  ) async {
    return ShoppingListOperations.showCreateListDialog(
      context,
      viewModel,
      onSuccess,
      onError,
    );
  }

  static Future<void> showClearCompletedConfirmation(
    BuildContext context,
    UnifiedShoppingViewModel viewModel,
    Function(String) onSuccess,
    Function(String) onError, {
    String? listId,
  }) async {
    return ShoppingListOperations.showClearCompletedConfirmation(
      context,
      viewModel,
      onSuccess,
      onError,
      listId: listId,
    );
  }

  static Future<void> showRenameListDialog(
    BuildContext context,
    UnifiedShoppingList list,
    UnifiedShoppingViewModel viewModel,
    Function(String) onSuccess,
    Function(String) onError,
  ) async {
    return ShoppingListOperations.showRenameListDialog(
      context,
      list,
      viewModel,
      onSuccess,
      onError,
    );
  }

  static Future<void> showDeleteListConfirmationDialog(
    BuildContext context,
    UnifiedShoppingList list,
    UnifiedShoppingViewModel viewModel,
    Function(String) onSuccess,
    Function(String) onError,
  ) async {
    return ShoppingListOperations.showDeleteListConfirmationDialog(
      context,
      list,
      viewModel,
      onSuccess,
      onError,
    );
  }

  // List conversion dialogs - delegate to ShoppingListOperations
  static Future<void> showConvertToCollaborativeDialog(
    BuildContext context,
    UnifiedShoppingList list,
    Function(String) onSuccess,
    Function(String) onError,
  ) async {
    return ShoppingListOperations.showConvertToCollaborativeDialog(
      context,
      list,
      onSuccess,
      onError,
    );
  }

  static Future<void> showConvertToPersonalDialog(
    BuildContext context,
    UnifiedShoppingList list,
    Function(String) onSuccess,
    Function(String) onError,
  ) async {
    return ShoppingListOperations.showConvertToPersonalDialog(
      context,
      list,
      onSuccess,
      onError,
    );
  }

  // Sharing dialogs - coordinated here
  static Future<void> showShareDialog(
    BuildContext context,
    UnifiedShoppingViewModel viewModel, {
    String? listId,
  }) async {
    // Held across the load below: another list can open while it runs, and
    // must not be the one shared.
    final list = listId == null
        ? viewModel.activeList
        : viewModel.listById(listId);
    if (list == null) return;

    try {
      final friendsService = ServiceLocator.get<UnifiedFriendsService>();
      AppLogger.info('Initializing friends service for sharing...');
      await friendsService.initialize();
      final availableFriends = friendsService.friends;
      AppLogger.info('Loaded ${availableFriends.length} friends for sharing');

      if (availableFriends.isEmpty) {
        AppLogger.warning('No friends available - showing info dialog');
        if (context.mounted) await showNoFriendsDialog(context);
        return;
      }

      final shareViewModel =
          ServiceLocator.get<UniversalShareDialogViewModel>();
      if (context.mounted) {
        AppLogger.info('Showing share dialog for list: ${list.name}');
        await showUniversalShareSheet(
          context,
          builder: (context) => UniversalShareDialog.shoppingList(
            shoppingList: viewModel.listById(list.id) ?? list,
            viewModel: shareViewModel,
            availableFriends: availableFriends,
          ),
        );
        AppLogger.info('Share dialog completed');
      }
    } catch (e) {
      AppLogger.error('Error showing share dialog: $e');
      if (context.mounted) {
        // The ink snackbar (PQ-09 = A).
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.shoppingCouldNotShowShareDialog(
            SnackBarUtils.userFriendlyMessage(context, e),
          ),
        );
      }
    }
  }

  static Future<void> showSharingStatus(
    BuildContext context,
    UnifiedShoppingViewModel viewModel, {
    String? listId,
  }) async {
    final activeList = listId == null
        ? viewModel.activeList
        : viewModel.listById(listId);
    if (activeList == null) return;

    final Map<String, String> userDisplayNames = {};
    if (!activeList.isCollaborative) {
      final ownerName = knownStoredName(activeList.ownerDisplayName).orEmpty();
      if (ownerName.isNotEmpty) {
        userDisplayNames[activeList.ownerId] = ownerName;
      }
    } else {
      // BUT-1705: trimmed at the door. A profile display name of whitespace
      // clears every `isNotEmpty` guard downstream and then renders as a blank
      // member row, which is the same defect an empty name causes.
      final ownerName = knownStoredName(activeList.ownerDisplayName).orEmpty();
      try {
        final userService = ServiceLocator.get<ProfileDirectory>();
        final allUserIds = <String>{
          activeList.ownerId,
          ...activeList.memberPermissions.keys,
        }.toList();

        final result = await userService.getUserProfiles(allUserIds);
        for (final profile in result.profiles) {
          final name = knownStoredName(profile.displayName).orEmpty();
          if (name.isNotEmpty) userDisplayNames[profile.uid] = name;
        }
        // Logged so a persistently unresolved member is traceable (BUT-2027).
        if (result.unavailableIds.isNotEmpty) {
          AppLogger.warning(
            'Could not resolve ${result.unavailableIds.length}/'
            '${allUserIds.length} member name(s) for the sharing dialog',
          );
        }

        if (!userDisplayNames.containsKey(activeList.ownerId) &&
            ownerName.isNotEmpty) {
          userDisplayNames[activeList.ownerId] = ownerName;
        }
      } catch (e) {
        AppLogger.warning(
          'Could not load user profiles for sharing dialog: $e',
        );
        if (ownerName.isNotEmpty) {
          userDisplayNames[activeList.ownerId] = ownerName;
        }
      }
    }

    if (context.mounted) {
      await showShoppingSharingSheet(
        context,
        list: activeList,
        userDisplayNames: userDisplayNames,
      );
    }
  }
}
