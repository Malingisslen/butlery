// lib/views/social/collaborative_shopping/collaborative_shopping_actions.dart

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/core/base/base_action_handler.dart';
import 'package:butlery/services/deep_link_service.dart';
import 'package:butlery/viewmodels/collaborative_shopping_viewmodel.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/menus/butlery_menu.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/views/unified_shopping/widgets/list_picker_sheet.dart';
import 'package:butlery/views/unified_shopping/widgets/shopping_dialogs.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';

/// The shared list's menu (share, clear bought) and its view-only strip.
class CollaborativeShoppingActions extends BaseActionHandler
    with ActionStateMixin {
  final CollaborativeShoppingViewModel viewModel;

  @override
  String get serviceName => 'CollaborativeShoppingActions';

  CollaborativeShoppingActions({required this.viewModel});

  Widget buildMenu(BuildContext context) {
    return ButleryMenu<String>(
      semanticLabel: context.l10n.collaborativeMoreActions,
      onSelected: (action) => handleMenuAction(context, action),
      choices: [
        ButleryMenuChoice(
          value: 'share',
          icon: ButleryIcons.share2,
          label: context.l10n.collaborativeShareList,
        ),
        if (viewModel.canEdit)
          ButleryMenuChoice(
            value: 'clear_completed',
            icon: ButleryIcons.listX,
            label: context.l10n.collaborativeClearCompleted,
          ),
      ],
    );
  }

  /// V-170: the lists, opened by the list name in the bar as on Inköp. A
  /// shared list takes this page's place; any other opens on the Inköp tab.
  Future<void> showListPicker(BuildContext context) {
    final openId = viewModel.listId;
    return ShoppingListPickerSheet.showLists(
      context,
      lists: viewModel.lists,
      activeId: openId,
      onCreateList: () => _createList(context),
      onPicked: (listId) async {
        if (listId == openId) return;
        final navigator = Navigator.of(context);
        final shared = viewModel.lists.any(
          (l) => l.id == listId && l.type == ListType.collaborative,
        );
        if (shared) {
          await navigator.pushReplacementNamed(
            Routes.collaborativeShopping,
            arguments: listId,
          );
          return;
        }
        await ServiceLocator.get<UnifiedShoppingService>().setActiveList(
          listId,
        );
        if (!navigator.mounted) return;
        await navigator.pushReplacementNamed(Routes.shoppingList);
      },
    );
  }

  /// "Ny lista": the same dialog as on Inköp, then the new list opens there.
  Future<void> _createList(BuildContext context) async {
    final navigator = Navigator.of(context);
    final lists = ServiceLocator.get<UnifiedShoppingViewModel>();
    final before = {for (final list in lists.lists) list.id};
    var created = false;
    String? newId;
    try {
      await ShoppingDialogs.showCreateListDialog(
        context,
        lists,
        (message) {
          created = true;
          SnackBarUtils.showSuccess(context, message);
        },
        (message) => SnackBarUtils.showFailure(context, what: message),
      );
      newId = lists.lists
          .map((list) => list.id)
          .where((id) => !before.contains(id))
          .firstOrNull;
    } finally {
      lists.dispose();
    }
    if (!created) return;
    // Creating a list does not open it, so it is made the open one here.
    if (newId != null) {
      await ServiceLocator.get<UnifiedShoppingService>().setActiveList(newId);
    }
    if (!navigator.mounted) return;
    await navigator.pushReplacementNamed(Routes.shoppingList);
  }

  Widget buildReadOnlySection(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppDimensions.space16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        border: Border(
          bottom: BorderSide(
            color: Theme.of(context).dividerColor,
            width: AppDimensions.borderWidthThin,
          ),
        ),
      ),
      child: Row(
        children: [
          ButleryIcon(
            ButleryIcons.eye,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            size: AppDimensions.iconSizeM,
          ),
          const SizedBox(width: AppDimensions.space8),
          Text(
            context.l10n.collaborativeViewOnly,
            style: AppTextStyles.titleMedium.copyWith(
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> handleMenuAction(BuildContext context, String action) async {
    if (!validateContext(context)) return;

    switch (action) {
      case 'share':
        await handleShare(context);
      case 'clear_completed':
        await _clearCompletedItems(context);
    }
  }

  /// Clear completed items using BaseActionHandler
  Future<void> _clearCompletedItems(BuildContext context) async {
    if (!validateContext(context)) return;

    final completedItems = viewModel.completedItemsList;

    if (completedItems.isEmpty) {
      showInfoMessage(context, context.l10n.collaborativeNoCompletedItems);
      return;
    }

    await executeWithConfirmation(
      context: context,
      action: () async {
        // A refused clear must end in the error message, not the success one.
        if (!await viewModel.clearCompletedItems()) {
          throw StateError('clear bought refused');
        }
      },
      confirmationTitle: context.l10n.collaborativeClearCompletedConfirm,
      confirmationMessage: context.l10n.collaborativeClearCompletedMessage(
        completedItems.length,
      ),
      confirmActionText: context.l10n.collaborativeClearAll,
      isDangerous: true,
      successMessage: context.l10n.collaborativeCompletedItemsCleared(
        completedItems.length,
      ),
      errorMessage: context.l10n.collaborativeCouldNotClearCompleted,
      metadata: {
        'completed_count': completedItems.length,
        'action': 'clear_completed_items',
      },
    );
  }

  Future<void> handleShare(BuildContext context) async {
    if (!validateContext(context)) return;

    await showButlerySheet<void>(
      context: context,
      builder: (context) => _buildShareSheet(context),
    );
  }

  Widget _buildShareSheet(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppDimensions.space16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n.collaborativeShareList,
            style: AppTextStyles.headlineSmall,
          ),
          const SizedBox(height: AppDimensions.space12),
          ButlerySheetCard(
            margin: false,
            rows: [
              ButleryItemRow(
                padded: false,
                leadingIcon: ButleryIcons.link,
                title: context.l10n.collaborativeCopyLink,
                subtitle: context.l10n.collaborativeCopyLinkDescription,
                onTap: () {
                  Navigator.pop(context);
                  _copyShareLink(context);
                },
              ),
              ButleryItemRow(
                padded: false,
                leadingIcon: ButleryIcons.messageSquare,
                title: context.l10n.collaborativeSendMessage,
                subtitle: context.l10n.collaborativeSendMessageDescription,
                onTap: () {
                  Navigator.pop(context);
                  _shareViaMessage(context);
                },
              ),
              ButleryItemRow(
                padded: false,
                leadingIcon: ButleryIcons.mail,
                title: context.l10n.collaborativeSendEmail,
                subtitle: context.l10n.collaborativeSendEmailDescription,
                onTap: () {
                  Navigator.pop(context);
                  _shareViaEmail(context);
                },
              ),
            ],
          ),
          const SizedBox(height: AppDimensions.space12),
          SizedBox(
            width: double.infinity,
            child: ButleryTextButton(
              onPressed: () => Navigator.pop(context),
              label: context.l10n.commonCancel,
            ),
          ),
        ],
      ),
    );
  }

  String get _shareUrl =>
      '${DeepLinkService.baseUrl}/shopping?id=${Uri.encodeComponent(viewModel.listId)}';

  Future<void> _copyShareLink(BuildContext context) async {
    await executeAction(
      context: context,
      action: () async {
        await Clipboard.setData(ClipboardData(text: _shareUrl));
        return true;
      },
      successMessage: context.l10n.collaborativeLinkCopied,
      metadata: {
        'list_id': viewModel.listId,
        'action': 'copy_share_link',
      },
    );
  }

  Future<void> _shareViaMessage(BuildContext context) async {
    await executeAction(
      context: context,
      action: () async {
        await SharePlus.instance.share(ShareParams(text: _shareUrl));
        return true;
      },
      errorMessage: context.l10n.errorGeneric,
      metadata: {'list_id': viewModel.listId, 'action': 'share_via_message'},
    );
  }

  Future<void> _shareViaEmail(BuildContext context) async {
    await executeAction(
      context: context,
      action: () async {
        final uri = Uri(
          scheme: 'mailto',
          queryParameters: {
            'subject': viewModel.listTitle,
            'body': _shareUrl,
          },
        );
        return await launchUrl(uri);
      },
      errorMessage: context.l10n.errorGeneric,
      metadata: {'list_id': viewModel.listId, 'action': 'share_via_email'},
    );
  }
}
