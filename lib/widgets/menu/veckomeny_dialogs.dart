// lib/widgets/menu/veckomeny_dialogs.dart

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/dialogs/dialog_cancel_button.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:flutter/services.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/models/menu/week_template_entry.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/viewmodels/menu/menu_state_manager.dart'
    show SavedMenuInfo;
import 'package:butlery/viewmodels/universal_share_dialog_viewmodel.dart';
import 'package:butlery/widgets/common/layout_components.dart';
import 'package:butlery/widgets/common/universal_share_dialog.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/widgets/common/share_dialog/share_sheet.dart';

/// Dialog helpers for the Veckomeny (weekly menu) view.
/// Extracts dialog logic from the main view for better separation of concerns.
class VeckomenyDialogs {
  /// Shows save menu dialog.
  static Future<void> showSaveMenuDialog(
    BuildContext context, {
    required MenuViewModel viewModel,
    required List<UserProfile> availableFriends,
    List<WeekTemplateEntry> weekEntries = const [],
  }) async {
    if (!viewModel.hasMenu) {
      SnackBarUtils.showWarning(context, context.l10n.menuCreateBeforeSave);
      return;
    }

    await LayoutComponents.showSaveMenuDialog(
      context,
      viewModel: viewModel,
      availableFriends: availableFriends,
      weekEntries: weekEntries,
    );
  }

  /// Shows load menu bottom sheet with saved menus and templates tabs.
  static Future<void> showLoadMenuBottomSheet(
    BuildContext context, {
    required MenuViewModel viewModel,
    ValueChanged<String>? onTemplateSelected,
    ValueChanged<SavedMenuInfo>? onUseWeekTemplate,
    Future<bool> Function(String menuId, String name)? onRenameWeekTemplate,
    ValueChanged<WeeklyMenuPlan>? onUseOwnWeek,
  }) async {
    await LayoutComponents.showLoadMenuDialog(
      context,
      viewModel: viewModel,
      onTemplateSelected: onTemplateSelected,
      onUseWeekTemplate: onUseWeekTemplate,
      onRenameWeekTemplate: onRenameWeekTemplate,
      onUseOwnWeek: onUseOwnWeek,
    );
  }

  /// Shows social menu share dialog with friend selection.
  static Future<void> showSocialMenuShareDialog(
    BuildContext context, {
    required MenuViewModel menuViewModel,
    required UnifiedFriendsService friendsService,
  }) async {
    if (!menuViewModel.hasMenu || menuViewModel.countWithoutSwapped == 0) {
      SnackBarUtils.showWarning(context, context.l10n.menuCreateBeforeShare);
      return;
    }

    final menuName = await showMenuNameDialog(context, menuViewModel);
    if (!context.mounted) return;
    if (menuName == null || menuName.isEmpty) {
      return;
    }

    List<UserProfile> availableFriends = [];
    try {
      if (!friendsService.isInitialized) await friendsService.initialize();
      availableFriends = friendsService.friends;
    } catch (e) {
      AppLogger.warning('Kunde inte hämta vänner: $e');
    }
    if (!context.mounted) return;

    showUniversalShareSheet(
      context,
      builder: (context) => UniversalShareDialog.menu(
        menu: menuViewModel.menuWithoutSwapped,
        menuName: menuName,
        viewModel: ServiceLocator.get<UniversalShareDialogViewModel>(),
        initialMessage: context.l10n.menuShareDefaultMessage,
        availableFriends: availableFriends,
      ),
    );
  }

  /// Shows menu name input dialog for sharing.
  static Future<String?> showMenuNameDialog(
    BuildContext context,
    MenuViewModel menuViewModel,
  ) async {
    final TextEditingController nameController = TextEditingController();

    // Generate default name suggestion
    final recipeCount = menuViewModel.countWithoutSwapped;
    nameController.text = context.l10n.menuDefaultName(recipeCount);

    final result = await showButleryDialog<String>(
      context: context,
      builder: (context) => ButleryDialog(
        title: context.l10n.menuNameYourMenu,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(context.l10n.menuNameBeforeShare),
            const SizedBox(height: AppDimensions.space8),
            StyledInput(
              controller: nameController,
              hint: context.l10n.menuNameHint,
              autofocus: true,
              textInputAction: TextInputAction.done,
            ),
          ],
        ),
        actions: [
          const DialogCancelButton(),
          ButleryDialogPrimary(
            label: context.l10n.commonShare,
            onPressed: () {
              final name = nameController.text.trim();
              if (name.isNotEmpty) {
                Navigator.pop(context, name);
              }
            },
          ),
        ],
      ),
    );

    return result;
  }

  /// Shows exit confirmation dialog.
  static Future<void> showExitDialog(BuildContext context) async {
    final shouldExit = await showButleryDialog<bool>(
      context: context,
      builder: (context) => ButleryDialog.confirm(
        title: context.l10n.menuExitTitle,
        message: context.l10n.menuExitMessage,
        primaryLabel: context.l10n.menuExitConfirm,
      ),
    );

    if (shouldExit == true && context.mounted) {
      SystemNavigator.pop();
    }
  }
}
